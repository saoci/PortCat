// Native view-level QA. These fixtures are never linked into the app.
#import "../native/Views.h"
#import <ServiceManagement/SMAppService.h>
#include <assert.h>
#include <stdio.h>

extern Snapshot *pc_demo(size_t count, bool onlyOther);

@interface PCPopoverContent (Check)
@property (nonatomic, direct) PCSnapshot *snapshot;
@property (nonatomic, direct) NSArray<PCService *> *rows;
@property (nonatomic, direct) NSScrollView *scroll;
@property (nonatomic, direct) NSTableView *table;
@property (nonatomic, direct) NSSearchField *search;
@property (nonatomic, direct) NSButton *emptyAction;
@property (nonatomic, direct) PCButton *liveButton;
@property (nonatomic, direct) PCButton *filterButton;
@property (nonatomic, direct) PCSum sum;
@property (nonatomic, direct) BOOL all, manual, failed;
- (void)applyFilter;
- (void)updateRows:(BOOL)sampling;
- (void)setFilter:(BOOL)all;
- (NSMenu *)settingsMenu;
- (void)searchChanged;
- (void)localize;
- (void)clear:(id)sender;
- (BOOL)handleKey:(NSEvent *)event;
@end

// Exercise the controller synchronously. The event is a method argument
// only. Nothing is posted to the event queue or sent to other applications.
static BOOL key(PCPopoverContent *p, NSString *text, unsigned short code, NSEventModifierFlags flags) {
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown
                                      location:NSZeroPoint
                                 modifierFlags:flags
                                     timestamp:0
                                  windowNumber:p.view.window.windowNumber
                                       context:nil
                                    characters:text
                   charactersIgnoringModifiers:text
                                     isARepeat:NO
                                       keyCode:code];
    return [p handleKey:event];
}

@interface PCFixture : PCSnapshot
- (instancetype)initWithCount:(size_t)count;
- (instancetype)initWithCount:(size_t)count onlyOther:(BOOL)onlyOther;
@end
@implementation PCFixture {
    Snapshot *_demo;
}
- (instancetype)initWithCount:(size_t)count {
    return [self initWithCount:count onlyOther:NO];
}
- (instancetype)initWithCount:(size_t)count onlyOther:(BOOL)onlyOther {
    if ((self = [super init])) _demo = pc_demo(count, onlyOther);
    return self;
}
- (Snapshot *)data {
    return _demo;
}
- (void)dealloc {
    pc_free(_demo);
}
@end

static void capture(PCPopoverContent *panel, NSString *name) {
    NSView *view = panel.view;
    [view layoutSubtreeIfNeeded];
    NSRect r = view.bounds;
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil
                                                                       pixelsWide:r.size.width * 2
                                                                       pixelsHigh:r.size.height * 2
                                                                    bitsPerSample:8
                                                                  samplesPerPixel:4
                                                                         hasAlpha:YES
                                                                         isPlanar:NO
                                                                   colorSpaceName:NSCalibratedRGBColorSpace
                                                                      bytesPerRow:0
                                                                     bitsPerPixel:0];
    bitmap.size = r.size;
    [view cacheDisplayInRect:r toBitmapImageRep:bitmap];
    // The transparent view normally sits over macOS's live popover
    // material. Give the documentation bitmap a neutral opaque background.
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    BOOL dark = [view.appearance.name isEqual:NSAppearanceNameDarkAqua];
    [[NSColor colorWithWhite:dark ? .145 : .975 alpha:1] setFill];
    NSRectFillUsingOperation(r, NSCompositingOperationDestinationOver);
    [NSGraphicsContext restoreGraphicsState];
    NSData *data = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSString *path =
        [@"target/renders" stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
    assert([data writeToFile:path atomically:YES]);
}

static PCPopoverContent *makePanel(NSString *language, BOOL dark) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setVolatileDomain:@{
        @"Language" : language,
        // An older build may have persisted a choice of All ports.
        @"AllPorts" : @YES,
        @"Manual" : @NO
    }
                        forName:NSArgumentDomain];
    PCPopoverContent *p = [[PCPopoverContent alloc] initWithSnapshot:nil];
    p.failed = NO;
    p.view.appearance =
        [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    return p;
}

static NSEvent *trackingEvent(NSEventType type) {
    return [NSEvent enterExitEventWithType:type
                                  location:NSZeroPoint
                             modifierFlags:0
                                 timestamp:0
                              windowNumber:0
                                   context:nil
                               eventNumber:0
                            trackingNumber:0
                                  userData:NULL];
}

static void checkLiveButton(PCPopoverContent *panel, NSString *title) {
    PCButton *button = panel.liveButton;
    NSRect frame = button.frame;
    CGFloat label = [title sizeWithAttributes:@{NSFontAttributeName : button.font}].width;
    assert([button.title isEqual:title] && button.accessibilityLabel.length);
    assert(button.target == panel && button.action == @selector(toggleLive:));
    assert(NSWidth(frame) >= label + 20 && NSWidth(frame) <= label + 28);
    assert(NSHeight(frame) >= 22 && NSHeight(frame) <= 25);
    assert(NSMaxX(frame) == PCWidth - 8);
    assert(NSMidY(frame) == NSHeight(panel.view.bounds) - PCFooter / 2.);
    printf("%s control %.0f × %.0f pt\n", title.UTF8String, NSWidth(frame), NSHeight(frame));
}

static void statusIcon(int scale) {
    NSImage *image = PCStatusIcon();
    assert(image.template && NSEqualSizes(image.size, NSMakeSize(18, 16)));
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil
                                                                       pixelsWide:18 * scale
                                                                       pixelsHigh:16 * scale
                                                                    bitsPerSample:8
                                                                  samplesPerPixel:4
                                                                         hasAlpha:YES
                                                                         isPlanar:NO
                                                                   colorSpaceName:NSDeviceRGBColorSpace
                                                                      bytesPerRow:0
                                                                     bitsPerPixel:0];
    bitmap.size = image.size;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    [image drawInRect:NSMakeRect(0, 0, 18, 16)];
    int ink = 0, holes = 0;
    for (int y = 0; y < 16 * scale; y++)
        for (int x = 0; x < 18 * scale; x++) {
            CGFloat a = [bitmap colorAtX:x y:y].alphaComponent;
            if (a > .8) ink++;
            if (x >= 4 * scale && x < 14 * scale && y >= 6 * scale && y < 12 * scale && a < .3) holes++;
        }
    assert(ink > 130 * scale * scale && holes >= 8 * scale * scale);
    [NSColor.whiteColor setFill];
    NSRectFillUsingOperation(NSMakeRect(0, 0, 18, 16), NSCompositingOperationDestinationOver);
    [NSGraphicsContext restoreGraphicsState];
    NSString *path = F(@"target/renders/status-%dx.png", scale);
    assert([[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path
                                                                                      atomically:YES]);
}

static void checkScope(PCPopoverContent *panel, NSString *title, BOOL canChoose) {
    PCButton *b = panel.filterButton;
    assert(!b.hidden && b.enabled == canChoose && [b.title isEqual:title]);
    assert([b.accessibilityLabel isEqual:title] && b.action == @selector(filterMenu:));
    assert(b.target == panel && NSMaxX(b.frame) == PCWidth - 8);
    CGFloat padding =
        NSWidth(b.frame) - ceil([title sizeWithAttributes:@{NSFontAttributeName : b.font}].width);
    assert(canChoose ? (padding >= 24 && padding <= 34) : (padding >= 12 && padding <= 18));
    printf("%s %s %.0f × %.0f pt\n", title.UTF8String, canChoose ? "filter" : "label", NSWidth(b.frame),
           NSHeight(b.frame));
}

static void checkSwitching(void) {
    PCPopoverContent *p = makePanel(@"zh-Hans", NO);
    p.snapshot = [[PCFixture alloc] initWithCount:1 onlyOther:YES];
    [p applyFilter];
    assert(p.all && p.rows.count == 1 && p.rows.firstObject.port == 54321);
    checkScope(p, @"全部端口", NO);
    capture(p, @"zh-no-dev");
    p.snapshot = [[PCFixture alloc] initWithCount:11];
    [p updateRows:YES];
    assert(!p.all && p.rows.count == 10);
    checkScope(p, @"开发端口", YES);
    [p.filterButton mouseEntered:trackingEvent(NSEventTypeMouseEntered)];
    capture(p, @"zh-filter-dev");
    p.search.stringValue = @"54321";
    [p searchChanged];
    assert(!p.all && p.rows.count == 0 && !p.emptyAction.hidden);
    checkScope(p, @"开发端口", YES);
    [p setFilter:YES];
    [p updateRows:YES];
    assert(p.all && p.rows.count == 1 && p.rows.firstObject.port == 54321);
    checkScope(p, @"全部端口", YES);
    capture(p, @"zh-filter-all");
    // Even if the one visible result is unchanged, update the selector.
    p.snapshot = [[PCFixture alloc] initWithCount:1 onlyOther:YES];
    [p updateRows:YES];
    checkScope(p, @"全部端口", NO);
    p.snapshot = [[PCFixture alloc] initWithCount:5];
    [p updateRows:YES];
    assert(!p.all && !p.rows.count);
    [p clear:nil];
    assert(p.rows.count == 5);
    checkScope(p, @"开发端口", YES);
    [p stopMonitoring];
}

static void checkLogin(PCPopoverContent *p, NSString *title) {
    // Inspect the real system status without ever registering a test app.
    NSMenuItem *login = [[p settingsMenu] itemWithTitle:title];
    if (!login)
        login = [[p settingsMenu]
            itemWithTitle:PCChinese ? @"登录时启动（待允许）…" : @"Open at login (approval needed)…"];
    assert(login && login.target == p && login.action == @selector(toggleLogin:));
    SMAppServiceStatus state = SMAppService.mainAppService.status;
    assert(login.state == (state == SMAppServiceStatusRequiresApproval
                               ? NSControlStateValueMixed
                               : state == SMAppServiceStatusEnabled));
    NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass
                                                                             eventID:kAEOpenApplication
                                                                    targetDescriptor:nil
                                                                            returnID:kAutoGenerateReturnID
                                                                       transactionID:kAnyTransactionID];
    assert(!PCLoginLaunch(nil) && !PCLoginLaunch(event));
    [event setParamDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:keyAELaunchedAsLogInItem]
                   forKeyword:keyAEPropData];
    assert(PCLoginLaunch(event));
}

int pc_check_ui(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        [NSFileManager.defaultManager createDirectoryAtPath:@"target/renders"
                                withIntermediateDirectories:YES
                                                 attributes:nil
                                                      error:nil];
        statusIcon(1);
        statusIcon(2);
        checkSwitching();
        PCPopoverContent *p = makePanel(@"en", NO);
        checkLogin(p, @"Open at login");
        p.snapshot = [[PCSnapshot alloc] initAfter:nil];
        assert(p.snapshot.data);
        p.all = YES;
        [p applyFilter];
        for (PCService *s in p.rows)
            assert(s.pid > 1 && s.port && s.endpoint.length);
        if (getenv("PORTCAT_TEST_PID")) {
            p.search.stringValue = @(getenv("PORTCAT_TEST_PID"));
            [p searchChanged];
            assert(p.rows.count == 1 && p.rows[0].pid == atoi(getenv("PORTCAT_TEST_PID")));
            assert(p.rows[0].web && [p.rows[0].runtime isEqual:@"Python"]);
            capture(p, @"live");
            [p clear:nil];
        }
        p.all = NO;
        p.snapshot = [[PCFixture alloc] initWithCount:5];
        [p applyFilter];
        assert(p.rows.count == 5 && p.sum.memory == 348000000 && p.sum.cpu == 24);
        assert(p.view.frame.size.height == 449);
        checkLiveButton(p, @"Live");
        checkScope(p, @"Dev ports", YES);
        capture(p, @"light");
        assert(key(p, @"\uF701", 125, 0) && p.table.selectedRow == 0);
        assert(key(p, @"\uF701", 125, 0) && p.table.selectedRow == 1);
        assert(key(p, @"\uF700", 126, 0) && p.table.selectedRow == 0);
        assert(key(p, @"\uF700", 126, 0) && p.table.selectedRow == 0);
        assert(!key(p, @"z", 6, NSEventModifierFlagCommand));
        p.search.stringValue = @"vite 5173";
        [p searchChanged];
        assert(p.rows.count == 1 && p.rows[0].port == 5173 && p.table.selectedRow == 0);
        checkLiveButton(p, @"Live");
        capture(p, @"search");
        p.search.stringValue = @"nonexistent";
        [p searchChanged];
        assert(p.rows.count == 0 && !p.emptyAction.hidden);
        capture(p, @"none");
        assert(key(p, @"\033", 53, 0));
        assert(!p.search.stringValue.length && p.rows.count == 5);
        p.snapshot = [[PCFixture alloc] initWithCount:11];
        [p applyFilter];
        assert(p.rows.count == 10 && p.scroll.contentView.bounds.size.height <= 7 * PCRowHeight);
        p.all = YES;
        [p applyFilter];
        assert(p.rows.count == 11);
        checkScope(p, @"All ports", YES);
        [p.table scrollRowToVisible:10];
        capture(p, @"scrolled");
        // Regression: replacing a long table while its last row is visible
        // must resize the popover only after publishing the new row count.
        p.search.stringValue = @"vite 53042";
        [p searchChanged];
        assert(p.rows.count == 1 && p.rows[0].port == 57321);
        [p clear:nil];
        assert(p.rows.count == 11);
        // A window kept off screen gives NSSearchField its real field editor.
        // Verify command routing independently of the frontmost application.
        NSWindow *host = [[NSWindow alloc] initWithContentRect:p.view.bounds
                                                     styleMask:NSWindowStyleMaskTitled
                                                       backing:NSBackingStoreBuffered
                                                         defer:YES];
        host.contentViewController = p;
        assert([host makeFirstResponder:p.view]);
        assert(key(p, @"f", 3, NSEventModifierFlagCommand));
        assert(p.search.currentEditor && host.firstResponder == p.search.currentEditor);
        p.search.stringValue = @"_missing_";
        [p searchChanged];
        assert(!p.rows.count && key(p, @"\033", 53, 0));
        assert(p.rows.count == 11 && p.search.currentEditor);
        host.contentViewController = nil;
        [p stopMonitoring];
        for (int i = 0; i < 3; i++) {
            p = makePanel(i == 2 ? @"en" : @"zh-Hans", i != 1);
            p.snapshot = [[PCFixture alloc] initWithCount:5];
            [p applyFilter];
            if (i == 1) checkLogin(p, @"登录时启动");
            capture(p, (@[ @"zh-dark", @"zh-light", @"dark" ])[i]);
            checkLiveButton(p, i == 2 ? @"Live" : @"实时");
            [p.liveButton mouseEntered:trackingEvent(NSEventTypeMouseEntered)];
            capture(p, (@[ @"zh-hover-dark", @"zh-hover-light", @"hover-dark" ])[i]);
            p.manual = YES;
            [p applyFilter];
            checkLiveButton(p, i == 2 ? @"Paused" : @"已暂停");
            capture(p, (@[ @"zh-paused-dark", @"zh-paused-light", @"paused-dark" ])[i]);
            [p.liveButton mouseExited:trackingEvent(NSEventTypeMouseExited)];
            p.manual = NO;
            p.snapshot = [[PCFixture alloc] initWithCount:0];
            [p applyFilter];
            assert(p.all && p.emptyAction.hidden && !p.filterButton.enabled);
            capture(p, (@[ @"empty-dark", @"empty-light", @"empty-en" ])[i]);
            p.failed = YES;
            p.snapshot = nil;
            [p applyFilter];
            assert(p.filterButton.hidden);
            checkLiveButton(p, i == 2 ? @"Offline" : @"读取失败");
            if (i == 1) capture(p, @"error");
            [p stopMonitoring];
        }
        puts("Native view checks passed.");
    }
    return 0;
}

// Exercise the real NSStatusItem + NSPopover in-process, including the
// transition to/from the idle state. No input injection or screen capture.
#include <libproc.h>
#include <unistd.h>
extern int pc_application(bool show);

@interface PCApp : NSObject
@property NSStatusItem *item;
@property NSPopover *popover;
@property BOOL opening;
- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls;
- (void)show:(id)sender;
@end
@interface PCPopoverContent (Life)
@property (nonatomic, direct) NSTimer *timer;
@property (nonatomic, direct) id keys;
@end

static void report(const char *phase) {
    struct rusage_info_v4 r;
    assert(proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&r) == 0);
    printf("%-14s footprint %.2f MiB    resident %.2f MiB    peak %.2f MiB\n", phase,
           r.ri_phys_footprint / 1048576., r.ri_resident_size / 1048576.,
           r.ri_lifetime_max_phys_footprint / 1048576.);
    fflush(stdout);
}
static void after(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), block);
}
static void cycle(PCApp *app, int count) {
    if (getenv("PC_ONCE")) {
        [app application:NSApp
                openURLs:@[
                    [NSURL URLWithString:@"portcat://show?port=1234"],
                    [NSURL URLWithString:@"portcat://stop"]
                ]];
        assert(!app.opening && !app.popover);
        [app application:NSApp openURLs:@[ [NSURL URLWithString:@"portcat://show"] ]];
        assert(app.opening);
    } else {
        [app show:nil];
    }
    after(.85, ^{
        CGDirectDisplayID display = CGMainDisplayID();
        if (!CGDisplayIsActive(display) || CGDisplayIsAsleep(display)) {
            fputs("Display went to sleep. Discard this run and profile in an active session.\n", stderr);
            exit(2);
        }
        NSPopover *p = app.popover;
        PCPopoverContent *content = (PCPopoverContent *)p.contentViewController;
        assert(p.isShown && p.behavior == NSPopoverBehaviorTransient);
        assert([app.item.button isKindOfClass:NSStatusBarButton.class]);
        assert(app.item.button.target == app && app.item.button.action == @selector(toggle:));
        assert(!p.isDetached && p.contentViewController && content.popover == p);
        NSRect frame = content.view.window.frame, icon = app.item.button.window.frame;
        NSLog(@"Popover %@, status item %@, key %d, focus %d", NSStringFromRect(frame),
              NSStringFromRect(icon), content.view.window.isKeyWindow, content.search.currentEditor != nil);
        assert(content.view.window.visible && frame.size.width >= PCWidth);
        assert(content.view.window.isKeyWindow);
        assert([content.search isKindOfClass:NSSearchField.class]);
        assert(content.timer.valid && content.keys && content.snapshot.data);
        if (content.rows.count) assert(content.sum.cpu >= 0);
        assert(NSMinY(frame) < NSMinY(icon));
        assert(NSMinX(frame) <= NSMidX(icon) && NSMaxX(frame) >= NSMidX(icon));
        report("Shown");
        __weak PCPopoverContent *watcher = content;
        after(count == 1 ? 2.45 : .05, ^{
            PCPopoverContent *body = watcher;
            assert(body);
            if (count == 1 && body.rows.count) assert(body.sum.cpu >= 0);
            report("Before close");
            if (getenv("PC_ONCE")) {
                assert(key(body, @"f", 3, NSEventModifierFlagCommand));
                assert(body.search.currentEditor);
                body.search.stringValue = @"__portcat_no_service_with_this_name__";
                [body searchChanged];
                assert(body.rows.count == 0 && app.popover.contentSize.height == 395);
                assert(key(body, @"\033", 53, 0));
                assert(body.rows.count && body.search.currentEditor);
                assert(app.popover.contentSize.height == body.view.frame.size.height);
            }
            assert(key(body, @"\033", 53, 0));
            after(.85, ^{
                if (getenv("PC_ONCE")) exit(3);
                assert(!app.popover);
                assert(!watcher.timer && !watcher.keys);
                report("Dismissed");
                assert(!watcher);
                puts("Released content and stopped refresh.");
                if (count > 1)
                    cycle(app, count - 1);
                else
                    after(getenv("PC_SETTLE") ? atof(getenv("PC_SETTLE")) : 1.1, ^{
                        report("Settled");
                        exit(0);
                    });
            });
        });
    });
}
int pc_lifecycle(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults setVolatileDomain:@{
            @"Manual" : @NO,
            @"OnDemand" : @(getenv("PC_ONCE") != NULL)
        }
                            forName:NSArgumentDomain];
        int n = getenv("PC_CYCLES") ? atoi(getenv("PC_CYCLES")) : 1;
        after(.75, ^{
            report("Idle");
            cycle((PCApp *)NSApp.delegate, n);
        });
        return pc_application(false);
    }
}
