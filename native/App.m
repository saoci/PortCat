#import "Views.h"
#include <malloc/malloc.h>

// Only a macOS login launch should suppress the initial popover. The user's
// registration status alone cannot distinguish it from a normal Finder open.
BOOL PCLoginLaunch(NSAppleEventDescriptor *event) {
    return event.eventID == kAEOpenApplication &&
           [event paramDescriptorForKeyword:keyAEPropData].enumCodeValue == keyAELaunchedAsLogInItem;
}

@interface PCApp : NSObject <NSApplicationDelegate, NSPopoverDelegate> {
    NSTimeInterval _lastClose;
    BOOL _widgetLaunch;
}
@property NSStatusItem *item;
@property NSPopover *popover;
@property BOOL showAtLaunch;
@property BOOL opening;
@end

@implementation PCApp
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    (void)note;
    BOOL login = PCLoginLaunch(NSAppleEventManager.sharedAppleEventManager.currentAppleEvent);
    PCChinese = PCUsesChinese();
    self.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSStatusBarButton *button = self.item.button;
    button.image = PCStatusIcon();
    button.imageScaling = NSImageScaleNone;
    button.toolTip = @"PortCat";
    button.accessibilityLabel = @"PortCat";
    button.target = self;
    button.action = @selector(toggle:);
    [button sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown];
    PCWidgetStart();
    if (_widgetLaunch) PCWidgetRefresh();
    if (_widgetLaunch || (_showAtLaunch && !login))
        [self performSelector:@selector(show:) withObject:nil afterDelay:.08];
}

- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls {
    (void)app;
    for (NSURL *url in urls) {
        if (![url.absoluteString isEqualToString:@"portcat://show"]) continue;
        if (_item) {
            [self show:nil];
            PCWidgetRefresh();
        } else {
            _widgetLaunch = YES;
        }
        break;
    }
}

- (void)show:(id)sender {
    (void)sender;
    if (_popover || _opening) return;
    _opening = YES;
    // Measure the initial list before showing it. This avoids a placeholder
    // popover that immediately changes size on the first scan.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        PCSnapshot *first = [[PCSnapshot alloc] initAfter:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.opening = NO;
            NSStatusBarButton *button = self.item.button;
            if (!button.window) return;
            PCPopoverContent *body = [[PCPopoverContent alloc] initWithSnapshot:first];
            NSPopover *p = [NSPopover new];
            self.popover = p;
            p.behavior = NSPopoverBehaviorTransient;
            p.delegate = self;
            p.contentViewController = body;
            body.popover = p;
            [p showRelativeToRect:button.bounds
                           ofView:button
                    preferredEdge:button.isFlipped ? NSMaxYEdge : NSMinYEdge];
            if (!p.isShown) self.popover = nil;
        });
    });
}

- (void)toggle:(id)sender {
    NSEvent *event = NSApp.currentEvent;
    if (event.type == NSEventTypeRightMouseDown || (event.modifierFlags & NSEventModifierFlagControl)) {
        if (_popover.shown) [_popover performClose:sender];
        NSMenu *menu = [NSMenu new];
        [menu addItemWithTitle:@"PortCat" action:@selector(show:) keyEquivalent:@""].target = self;
        [menu addItem:NSMenuItem.separatorItem];
        [menu addItemWithTitle:L("Quit PortCat", "退出 PortCat")
                        action:@selector(terminate:)
                 keyEquivalent:@"q"]
            .target = NSApp;
        [NSMenu popUpContextMenu:menu withEvent:event forView:_item.button];
    } else if (_popover.shown)
        [_popover performClose:sender];
    // AppKit can dismiss a transient popover before delivering its originating click.
    else if (event.type != NSEventTypeLeftMouseDown || event.timestamp > _lastClose)
        [self show:nil];
}

- (void)popoverDidShow:(NSNotification *)notification {
    NSPopover *p = notification.object;
    [(PCPopoverContent *)p.contentViewController start];
}
- (BOOL)popoverShouldClose:(NSPopover *)sender {
    return !((PCPopoverContent *)sender.contentViewController).interacting;
}
- (void)popoverWillClose:(NSNotification *)notification {
    NSPopover *p = notification.object;
    [(PCPopoverContent *)p.contentViewController stopMonitoring];
}
- (void)popoverDidClose:(NSNotification *)notification {
    if (notification.object != _popover) return;
    _lastClose = NSProcessInfo.processInfo.systemUptime;
    _popover.delegate = nil;
    _popover = nil;
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"OnDemand"])
        [NSApp terminate:nil];
    else
        dispatch_async(dispatch_get_main_queue(), ^{
            malloc_zone_pressure_relief(NULL, 0);
        });
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    (void)app;
    (void)visible;
    [self show:nil];
    return NO;
}
@end

int pc_application(bool show) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (NSApp.activationPolicy != NSApplicationActivationPolicyAccessory)
            [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) PCApp *delegate = [PCApp new];
        delegate.showAtLaunch = show;
        NSApp.delegate = delegate;
        [NSApp run];
    }
    return 0;
}
