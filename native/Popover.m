#import "Views.h"
#import <ServiceManagement/SMAppService.h>

// Leave an easy click target around the dot and its localized status.
enum { PCLiveInset = 8, PCLiveHeight = 23, PCLiveDot = 5, PCLiveGap = 5 };
enum { PCFilterInset = 8, PCFilterArrow = 10, PCFilterGap = 5, PCFilterHeight = 26 };

static NSString *scopeTitle(BOOL all) {
    return all ? L("All ports", "全部端口") : L("Dev ports", "开发端口");
}

static CGFloat textWidth(NSString *text, NSFont *font) {
    return [text sizeWithAttributes:@{NSFontAttributeName : font}].width;
}

@interface PCEmptyAction : NSButton
@end

@implementation PCEmptyAction
- (BOOL)isFlipped {
    return YES;
}
- (void)drawRect:(NSRect)rect {
    (void)rect;
    PCFill(self.bounds, 9, [PCOrange() colorWithAlphaComponent:self.highlighted ? .27 : .13]);
    NSFont *font = PCFont(12.5, NSFontWeightMedium);
    CGFloat w = ceil(textWidth(self.title, font));
    PCLabel(self.title, font, PCInk(), NSMakeRect(round((self.bounds.size.width - w) / 2), 0, w + 2, 29));
}
@end

@interface PCPopoverContent () <NSSearchFieldDelegate, NSTableViewDelegate, NSTableViewDataSource>
@property (nonatomic, direct) NSArray<PCService *> *rows;
@property (nonatomic, direct) PCSnapshot *snapshot;
@property (nonatomic, direct) PCSum sum;
@property (nonatomic, direct) NSSearchField *search;
@property (nonatomic, direct) PCButton *refreshButton, *settingsButton, *filterButton, *liveButton;
@property (nonatomic, direct) NSButton *emptyAction;
@property (nonatomic, direct) NSScrollView *scroll;
@property (nonatomic, direct) NSTableView *table;
@property (nonatomic, direct) NSTimer *timer;
@property (nonatomic, direct) NSString *notice;
@property (nonatomic, direct) id keys;
@property (nonatomic, direct) BOOL all, hasDev, manual, busy, failed, closed;
@property (nonatomic, readwrite) BOOL interacting;
- (void)more:(PCButton *)sender;
- (void)refresh;
- (void)applyFilter;
@end

// Transparent content lets NSPopover provide the system material and arrow.
@interface PCCanvas : NSView
@property (weak) PCPopoverContent *panel;
@end

@implementation PCCanvas
- (BOOL)acceptsFirstResponder {
    return YES;
}
- (BOOL)isFlipped {
    return YES;
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    PCPopoverContent *p = self.panel;
    CGFloat h = self.bounds.size.height;
    PCMark(NSGraphicsContext.currentContext.CGContext, CGRectMake(15, 12, 38, 34), false);
    PCLabel(@"PortCat", PCFont(19, NSFontWeightBold), PCInk(), NSMakeRect(61, 0, 160, 57));

    NSString *heading = L("Services", "服务");
    NSFont *headingFont = PCFont(14, NSFontWeightSemibold);
    CGFloat start = 14;
    PCLabel(heading, headingFont, PCInk(), NSMakeRect(start, 97, 93, 39));
    start += ceil(textWidth(heading, headingFont)) + 7;
    PCLabel(F(@"%lu", (unsigned long)p.rows.count), PCFont(13, NSFontWeightMedium), PCMuted(),
            NSMakeRect(start, 97, 56, 39));
    PCButton *filter = p.filterButton;
    if (!filter.hidden) {
        NSRect label = NSInsetRect(filter.frame, PCFilterInset, 0);
        if (p.hasDev) {
            NSRect arrow =
                NSMakeRect(NSMaxX(label) - PCFilterArrow, NSMinY(label), PCFilterArrow, NSHeight(label));
            PCSymbol(@"chevron.up.chevron.down", arrow, 10, PCMuted());
            label.size.width -= PCFilterGap + PCFilterArrow;
        }
        PCLabel(filter.title, filter.font, PCMuted(), label);
    }
    PCRule(12, 137, 360);

    if (p.rows.count == 0) {
        BOOL searching = p.search.stringValue.length > 0;
        NSString *title, *hint;
        if (p.failed) {
            title = L("Couldn’t read local services", "暂时无法读取本机服务");
            hint = L("Refresh to try again.", "请刷新后重试。");
        } else if (!p.snapshot) {
            title = L("Checking local ports…", "正在检查本机端口…");
            hint = @"";
        } else if (searching) {
            title = L("No matches", "未找到匹配的服务");
            hint = L("Try a port, PID, folder or runtime.", "试试端口号、PID、目录名或运行环境。");
        } else {
            title = L("No listeners yet", "暂无监听端口");
            hint = p.manual ? L("Refresh after starting a local server.", "启动本地服务后，点击刷新。")
                            : L("Start a local server and it’ll appear here.",
                                "启动本地服务后，它会自动出现在这里。");
        }
        CGFloat mid = (PCHeader + h - PCFooter) / 2 - (p.emptyAction.hidden ? 0 : 16);
        PCSleepingCat(CGRectMake(135, mid - 63, 114, 67));
        NSFont *bold = PCFont(15, NSFontWeightSemibold), *small = PCFont(12.5, NSFontWeightRegular);
        CGFloat w = textWidth(title, bold);
        PCLabel(title, bold, PCInk(), NSMakeRect(round((PCWidth - w) / 2), mid + 10, w + 3, 22));
        w = textWidth(hint, small);
        PCLabel(hint, small, PCMuted(), NSMakeRect(round((PCWidth - w) / 2), mid + 34, w + 3, 20));
    }

    CGFloat y = h - PCFooter;
    [[PCOrange() colorWithAlphaComponent:.032] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, y, PCWidth, PCFooter), NSCompositingOperationSourceOver);
    PCRule(0, y, PCWidth);
    NSFont *small = PCFont(11.8, NSFontWeightMedium);
    if (p.notice) {
        PCSymbol(@"checkmark.circle", NSMakeRect(12, y, 24, 41), 13, PCMuted());
        PCLabel(p.notice, small, PCInk(), NSMakeRect(40, y, 235, 41));
    } else {
        PCSymbol(@"cpu", NSMakeRect(13, y, 22, 41), 12, PCMuted());
        PCLabel(PCCPU(p.sum.cpu), small, PCMuted(), NSMakeRect(40, y, 85, 41));
        [[PCInk() colorWithAlphaComponent:.16] setFill];
        NSRectFillUsingOperation(NSMakeRect(125, y + 13, 1, 15), NSCompositingOperationSourceOver);
        PCSymbol(@"memorychip", NSMakeRect(136, y, 24, 41), 13, PCMuted());
        PCLabel(PCMemory(p.sum.memory), small, PCMuted(), NSMakeRect(165, y, 104, 41));
    }
    PCButton *live = p.liveButton;
    NSRect status = NSInsetRect(live.frame, PCLiveInset, 0);
    PCFill(NSMakeRect(NSMinX(status), NSMidY(status) - PCLiveDot / 2., PCLiveDot, PCLiveDot),
           PCLiveDot / 2., (p.failed || p.manual) ? NSColor.systemOrangeColor : NSColor.systemGreenColor);
    status.origin.x += PCLiveDot + PCLiveGap;
    status.size.width -= PCLiveDot + PCLiveGap;
    PCLabel(live.title, live.font, PCMuted(), status);
}
@end

@interface PCStripe : NSTableRowView
@end
@implementation PCStripe
- (void)drawSelectionInRect:(NSRect)dirty {
    (void)dirty;
    PCFill(NSInsetRect(self.bounds, 6, 1), 9, [PCOrange() colorWithAlphaComponent:.13]);
}
- (NSBackgroundStyle)interiorBackgroundStyle {
    return NSBackgroundStyleNormal;
}
@end

@interface PCList : NSTableView
@end
@implementation PCList
- (void)rightMouseDown:(NSEvent *)event {
    NSInteger r = [self rowAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (r < 0) return;
    PCLine *line = [self viewAtColumn:0 row:r makeIfNecessary:NO];
    if (line) [(PCPopoverContent *)self.delegate more:line.more];
}
@end

static NSString *string(PCText text) {
    return [[NSString alloc] initWithBytes:text.ptr length:text.len encoding:NSUTF8StringEncoding] ?: @"";
}
static void collect(void *context, const PCRow *row) {
    PCService *s = [PCService new];
    s.pid = row->pid;
    s.born = row->born;
    s.port = row->port;
    s.memory = row->memory;
    s.cpu = row->cpu;
    s.web = row->web;
    s.stoppable = row->stoppable;
    s.name = string(row->name);
    s.runtime = string(row->runtime);
    s.process = string(row->process);
    s.cwd = string(row->cwd);
    s.endpoint = string(row->endpoint);
    [(__bridge NSMutableArray *)context addObject:s];
}

BOOL PCUsesChinese(void) {
    NSString *language = [NSUserDefaults.standardUserDefaults stringForKey:@"Language"]
                             ?: NSLocale.preferredLanguages.firstObject;
    return [language hasPrefix:@"zh"];
}

static NSMenuItem *item(NSMenu *menu, NSString *title, NSString *symbol, id target, SEL action) {
    NSMenuItem *i = [menu addItemWithTitle:title action:action keyEquivalent:@""];
    i.target = target;
    if (symbol) i.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    return i;
}

@implementation PCPopoverContent
- (instancetype)initWithSnapshot:(PCSnapshot *)snapshot {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _snapshot = snapshot;
    _failed = !snapshot;
    _manual = [NSUserDefaults.standardUserDefaults boolForKey:@"Manual"];
    PCCanvas *canvas =
        [[PCCanvas alloc] initWithFrame:NSMakeRect(0, 0, PCWidth, PCHeader + 216 + PCFooter)];
    canvas.panel = self;
    self.view = canvas;
    _refreshButton = [PCButton button:NSMakeRect(302, 12, 33, 33) target:self action:@selector(updateNow:)];
    _settingsButton = [PCButton button:NSMakeRect(339, 12, 33, 33) target:self action:@selector(settings:)];
    _settingsButton.points = 15;
    _filterButton = [PCButton button:NSZeroRect target:self action:@selector(filterMenu:)];
    _filterButton.font = PCFont(13, NSFontWeightMedium);
    _liveButton = [PCButton button:NSZeroRect target:self action:@selector(toggleLive:)];
    _liveButton.font = PCFont(10.5, NSFontWeightMedium);
    for (PCButton *b in @[ _refreshButton, _settingsButton, _filterButton, _liveButton ])
        [canvas addSubview:b];

    _search = [[NSSearchField alloc] initWithFrame:NSMakeRect(13, 58, 358, 35)];
    _search.controlSize = NSControlSizeLarge;
    _search.maximumRecents = 0;
    _search.sendsSearchStringImmediately = YES;
    _search.font = PCFont(13, NSFontWeightRegular);
    _search.delegate = self;
    _search.toolTip = @"⌘F";
    [canvas addSubview:_search];

    _emptyAction = [[PCEmptyAction alloc] initWithFrame:NSZeroRect];
    _emptyAction.target = self;
    _emptyAction.action = @selector(emptyClick:);
    _emptyAction.bordered = NO;
    _emptyAction.bezelStyle = NSBezelStyleRounded;
    _emptyAction.font = PCFont(12.5, NSFontWeightMedium);
    [canvas addSubview:_emptyAction];

    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, PCHeader, PCWidth, 216)];
    _scroll.borderType = NSNoBorder;
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    _table = [[PCList alloc] initWithFrame:_scroll.contentView.bounds];
    _table.delegate = self;
    _table.dataSource = self;
    _table.backgroundColor = NSColor.clearColor;
    _table.headerView = nil;
    _table.rowHeight = PCRowHeight;
    _table.style = NSTableViewStylePlain;
    _table.intercellSpacing = NSZeroSize;
    _table.focusRingType = NSFocusRingTypeNone;
    _table.allowsMultipleSelection = NO;
    _table.allowsEmptySelection = YES;
    _table.target = self;
    _table.action = @selector(clicked:);
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"service"];
    col.width = PCWidth;
    col.resizingMask = NSTableColumnAutoresizingMask;
    [_table addTableColumn:col];
    _scroll.documentView = _table;
    [canvas addSubview:_scroll];

    [self localize];
    [self applyFilter];
    // Start the CPU interval before the popover animation. With periodic
    // updates paused we still need two readings for the initial display.
    if (_snapshot && _rows.count && _sum.cpu < 0) {
        __weak PCPopoverContent *panel = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            PCPopoverContent *body = panel;
            if (body.popover && body.sum.cpu < 0) [body refresh];
        });
    }
    return self;
}

- (void)localize {
    PCChinese = PCUsesChinese();
    NSString *placeholder = L("Search services or ports", "搜索服务、端口或 PID");
    _search.placeholderString = placeholder;
    _search.accessibilityLabel = placeholder;
    _table.accessibilityLabel = L("Services", "服务");
    [_refreshButton symbol:@"arrow.triangle.2.circlepath" label:L("Refresh now (⌘R)", "立即刷新 (⌘R)")];
    [_settingsButton symbol:@"gearshape" label:L("Settings", "设置")];
}

- (void)start {
    if (_keys || _closed) return;
    [self.view.window makeKeyWindow];
    [self.view.window makeFirstResponder:self.view];
    __weak PCPopoverContent *weakSelf = self;
    _keys = [NSEvent
        addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
                                     handler:^NSEvent *(NSEvent *e) {
                                         PCPopoverContent *body = weakSelf;
                                         if (body && e.window == body.view.window && [body handleKey:e])
                                             return nil;
                                         return e;
                                     }];
    [self schedule];
}
- (void)stopMonitoring {
    _closed = YES;
    [_timer invalidate];
    _timer = nil;
    if (_keys) {
        [NSEvent removeMonitor:_keys];
        _keys = nil;
    }
}
- (void)dealloc {
    [self stopMonitoring];
}
- (void)dismiss {
    [_popover close];
}

- (void)schedule {
    [_timer invalidate];
    _timer = nil;
    if (_manual || _closed) return;
    __weak PCPopoverContent *panel = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:2
                                             repeats:YES
                                               block:^(NSTimer *timer) {
                                                   (void)timer;
                                                   [panel refresh];
                                               }];
    _timer.tolerance = .35;
}

- (void)refresh {
    if (_closed || _busy || _interacting) return;
    _busy = YES;
    PCSnapshot *last = _snapshot;
    __weak PCPopoverContent *panel = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        PCSnapshot *next = [[PCSnapshot alloc] initAfter:last];
        dispatch_async(dispatch_get_main_queue(), ^{
            PCPopoverContent *p = panel;
            if (!p || p.closed) return;
            p.busy = NO;
            if (p.interacting) return;
            BOOL stable = p.snapshot && next;
            p.snapshot = next;
            p.failed = !next;
            [p updateRows:stable];
        });
    });
}

- (void)updateNow:(id)sender {
    (void)sender;
    [self refresh];
}

- (void)sizeContent {
    NSScreen *screen = self.view.window.screen ?: NSScreen.mainScreen;
    NSInteger fits =
        MAX(1, floor((NSHeight(screen.visibleFrame) - PCHeader - PCFooter - 40) / PCRowHeight));
    CGFloat height = _rows.count ? PCRowHeight * MIN(MIN(_rows.count, 7), (NSUInteger)fits) : 216;
    CGFloat h = PCHeader + height + PCFooter;
    NSSize size = NSMakeSize(PCWidth, h);
    if (!NSEqualSizes(size, self.view.frame.size)) {
        if (_popover.isShown) {
            _popover.contentSize = size;
        } else
            [self.view setFrameSize:size];
    }
    _scroll.frame = NSMakeRect(0, PCHeader, PCWidth, height);
    // Align the same right edge across both languages and both scopes. With
    // only one scope left the text is a static label, without a hover target.
    NSString *scope = scopeTitle(_all);
    _filterButton.title = scope;
    _filterButton.hidden = !_snapshot;
    _filterButton.enabled = _hasDev;
    _filterButton.accessibilityRole =
        _hasDev ? NSAccessibilityPopUpButtonRole : NSAccessibilityStaticTextRole;
    _filterButton.accessibilityLabel = scope;
    _filterButton.toolTip = _hasDev ? L("Filter ports", "筛选端口") : nil;
    CGFloat filterWidth = ceil(textWidth(scope, _filterButton.font)) + 2 * PCFilterInset +
                          (_hasDev ? PCFilterGap + PCFilterArrow : 0);
    _filterButton.frame = NSMakeRect(PCWidth - 8 - filterWidth, 104, filterWidth, PCFilterHeight);
    _liveButton.title =
        _failed ? L("Offline", "读取失败") : (_manual ? L("Paused", "已暂停") : L("Live", "实时"));
    CGFloat labelWidth = textWidth(_liveButton.title, _liveButton.font);
    CGFloat liveWidth = ceil(labelWidth) + 2 * PCLiveInset + PCLiveDot + PCLiveGap;
    _liveButton.frame =
        NSMakeRect(PCWidth - 8 - liveWidth, h - (PCFooter + PCLiveHeight) / 2., liveWidth, PCLiveHeight);
    [_liveButton symbol:nil
                  label:_manual ? L("Resume live updates", "恢复自动刷新")
                                : L("Pause live updates", "暂停自动刷新")];
    CGFloat width = textWidth(_emptyAction.title, _emptyAction.font);
    size = NSMakeSize(ceil(width) + 28, 29);
    _emptyAction.frame =
        NSMakeRect(round((PCWidth - size.width) / 2), PCHeader + 163, size.width, size.height);
    self.view.needsDisplay = YES;
}

- (void)applyFilter {
    [self updateRows:NO];
}
- (void)updateRows:(BOOL)sampling {
    NSInteger selected = _table.selectedRow;
    PCService *old = selected >= 0 && (NSUInteger)selected < _rows.count ? _rows[selected] : nil;
    NSMutableArray *next = [NSMutableArray array];
    BOOL searching = _search.stringValue.length > 0;
    _sum = (PCSum){0, -1};
    if (_snapshot) {
        // A manual choice lasts for this panel while development ports exist.
        // Never let an empty search change the scope or a saved preference
        // from an older version hide the automatic default.
        BOOL hasDev = pc_has_dev(_snapshot.data);
        if (!hasDev || hasDev != _hasDev) _all = !hasDev;
        if (hasDev != _hasDev) sampling = NO;
        _hasDev = hasDev;
        _sum = pc_select(_snapshot.data, !_all, _search.stringValue.UTF8String ?: "", (__bridge void *)next,
                         collect);
    } else {
        _hasDev = NO;
        _all = YES;
    }
    if (sampling && next.count == _rows.count) {
        // Update counters without rebuilding an unchanged table. In particular,
        // a live sample must not move the keyboard selection or reset a hover.
        BOOL same = YES;
        for (NSUInteger i = 0; i < _rows.count; ++i) {
            PCService *a = _rows[i], *b = next[i];
            if (![a sameListener:b] || a.stoppable != b.stoppable || ![a.name isEqual:b.name] ||
                ![a.process isEqual:b.process] || ![a.runtime isEqual:b.runtime] ||
                ![a.cwd isEqual:b.cwd] || ![a.endpoint isEqual:b.endpoint]) {
                same = NO;
                break;
            }
            a.cpu = b.cpu;
            a.memory = b.memory;
        }
        if (same) {
            [self.view setNeedsDisplayInRect:NSMakeRect(0, NSHeight(self.view.bounds) - PCFooter, PCWidth,
                                                        PCFooter)];
            return;
        }
    }
    _rows = next;
    _scroll.hidden = !_rows.count;
    _emptyAction.hidden = _rows.count || (!_failed && !_snapshot) || (_all && !searching && !_failed);
    _emptyAction.title =
        _failed ? L("Try again", "重试")
                : (searching && _all ? L("Clear search", "清空搜索") : L("Show all ports", "查看全部端口"));
    // NSWindow can synchronously lay out an existing row while resizing.
    // Publish the new row count to the table before changing the panel height.
    [_table reloadData];
    [self sizeContent];
    NSInteger index = -1;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        if ([_rows[i] sameListener:old]) {
            index = (NSInteger)i;
            break;
        }
    }
    if (index < 0 && searching && _rows.count) index = 0;
    if (index < 0)
        [_table deselectAll:nil];
    else
        [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table {
    (void)table;
    return _rows.count;
}
- (NSTableRowView *)tableView:(NSTableView *)table rowViewForRow:(NSInteger)row {
    (void)row;
    PCStripe *stripe = [table makeViewWithIdentifier:@"stripe" owner:self];
    if (!stripe) {
        stripe = [PCStripe new];
        stripe.identifier = @"stripe";
    }
    return stripe;
}
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)col row:(NSInteger)row {
    (void)col;
    PCLine *line = [table makeViewWithIdentifier:@"line" owner:self];
    if (!line) {
        line = [[PCLine alloc] initWithFrame:NSMakeRect(0, 0, PCWidth, PCRowHeight)];
        line.identifier = @"line";
        line.primary.target = self;
        line.primary.action = @selector(primary:);
        line.more.target = self;
        line.more.action = @selector(more:);
    }
    line.service = _rows[row];
    return line;
}

- (void)controlTextDidChange:(NSNotification *)note {
    (void)note;
    [self searchChanged];
}
- (void)searchChanged {
    [_table deselectAll:nil];
    [self applyFilter];
    if (_rows.count) [_table scrollRowToVisible:0];
}
- (void)clear:(id)sender {
    (void)sender;
    _search.stringValue = @"";
    [self searchChanged];
    [self.view.window makeFirstResponder:_search];
}
- (void)emptyClick:(id)sender {
    if (_failed)
        [self refresh];
    else if (_all)
        [self clear:sender];
    else
        [self setFilter:YES];
}

// Keep the displayed snapshot alive and menus stationary during tracking.
- (void)popup:(NSMenu *)menu below:(NSView *)anchor {
    if (_interacting || _closed) return;
    _interacting = YES;
    CGFloat x = anchor == _filterButton ? NSWidth(anchor.bounds) - menu.size.width : 0;
    [menu popUpMenuPositioningItem:nil
                        atLocation:NSMakePoint(x, anchor.bounds.size.height + 2)
                            inView:anchor];
    _interacting = NO;
    if (!_closed) [self.view.window makeKeyWindow];
}
- (void)filterMenu:(PCButton *)sender {
    if (!_hasDev) return;
    NSMenu *menu = [NSMenu new];
    item(menu, scopeTitle(NO), nil, self, @selector(chooseFilter:)).state = !_all;
    NSMenuItem *all = item(menu, scopeTitle(YES), nil, self, @selector(chooseFilter:));
    all.tag = 1;
    all.state = _all;
    [self popup:menu below:sender];
}
- (void)chooseFilter:(NSMenuItem *)sender {
    [self setFilter:sender.tag != 0];
}
- (void)setFilter:(BOOL)all {
    _all = !_hasDev || all;
    [self searchChanged];
    [self.view.window makeFirstResponder:_search];
}
- (void)toggleLive:(id)sender {
    (void)sender;
    _manual = !_manual;
    [NSUserDefaults.standardUserDefaults setBool:_manual forKey:@"Manual"];
    [self schedule];
    if (!_manual) [self performSelector:@selector(refresh) withObject:nil afterDelay:0];
    [self sizeContent];
}

- (NSMenu *)settingsMenu {
    NSMenu *menu = [NSMenu new];
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    item(menu, F(@"PortCat  %@", version ?: @""), nil, nil, nil);
    item(menu, L("Refresh every 2 seconds", "每 2 秒自动刷新"), @"arrow.triangle.2.circlepath", self,
         @selector(toggleLive:))
        .state = !_manual;
    // Read the system's actual state every time. The user can change it
    // directly in System Settings while PortCat is running.
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    BOOL pending = status == SMAppServiceStatusRequiresApproval;
    NSString *loginTitle = pending ? L("Open at login (approval needed)…", "登录时启动（待允许）…")
                                   : L("Open at login", "登录时启动");
    NSMenuItem *login = item(menu, loginTitle, @"person.badge.clock", self, @selector(toggleLogin:));
    login.state = pending ? NSControlStateValueMixed : status == SMAppServiceStatusEnabled;
    item(menu, L("Quit when panel closes", "收起面板时退出"), @"moon", self, @selector(toggleOnce:)).state =
        [NSUserDefaults.standardUserDefaults boolForKey:@"OnDemand"];
    item(menu, L("Refresh widget", "刷新小组件"), @"rectangle.3.group", self, @selector(refreshWidget:));
    NSMenu *languages = [NSMenu new];
    NSString *language = [NSUserDefaults.standardUserDefaults stringForKey:@"Language"] ?: @"";
    NSArray *names = @[ L("System", "跟随系统"), @"简体中文", @"English" ];
    NSArray *ids = @[ @"", @"zh-Hans", @"en" ];
    for (int i = 0; i < 3; i++) {
        NSMenuItem *choice = item(languages, names[i], nil, self, @selector(language:));
        choice.representedObject = ids[i];
        choice.state = [language isEqual:ids[i]];
    }
    item(menu, L("Language", "语言"), @"globe", nil, nil).submenu = languages;
    [menu addItem:NSMenuItem.separatorItem];
    item(menu, L("Quit PortCat", "退出 PortCat"), @"power", NSApp, @selector(terminate:)).keyEquivalent =
        @"q";
    return menu;
}
- (void)settings:(PCButton *)sender {
    [self popup:[self settingsMenu] below:sender];
}
- (void)toggleLogin:(NSMenuItem *)sender {
    SMAppService *service = SMAppService.mainAppService;
    SMAppServiceStatus status = service.status;
    BOOL enable = sender.state == NSControlStateValueOff;
    NSError *error = nil;
    if (status != SMAppServiceStatusRequiresApproval && (status == SMAppServiceStatusEnabled) != enable) {
        if (enable)
            [service registerAndReturnError:&error];
        else
            [service unregisterAndReturnError:&error];
        status = service.status;
    }
    BOOL pending = status == SMAppServiceStatusRequiresApproval;
    if (!pending && (status == SMAppServiceStatusEnabled) == enable && !error) {
        [self feedback:enable ? L("Open at login enabled", "已开启登录时启动")
                              : L("Open at login disabled", "已关闭登录时启动")];
        return;
    }
    NSAlert *alert = [NSAlert new];
    alert.messageText = pending ? L("Allow PortCat to open at login", "允许 PortCat 在登录时启动")
                                : L("Couldn’t change login items", "无法更改登录项");
    alert.informativeText = pending
        ? L("Allow PortCat in System Settings → General → Login Items.",
            "请在「系统设置 → 通用 → 登录项」中允许 PortCat。")
        : error.localizedDescription ?: L("Copy PortCat to Applications and open it there.",
                                           "请将 PortCat 拖到「应用程序」后再打开。");
    [alert addButtonWithTitle:L("Open System Settings", "打开系统设置")];
    [alert addButtonWithTitle:L("Cancel", "取消")];
    alert.window.level = self.view.window.level + 1;
    if ([alert runModal] == NSAlertFirstButtonReturn) [SMAppService openSystemSettingsLoginItems];
}
- (void)language:(NSMenuItem *)sender {
    NSString *value = sender.representedObject;
    [NSUserDefaults.standardUserDefaults setObject:value.length ? value : nil forKey:@"Language"];
    [self localize];
    [self applyFilter];
    PCWidgetLanguageChanged();
}
- (void)refreshWidget:(id)sender {
    (void)sender;
    PCWidgetRefresh();
    [self feedback:L("Widget update requested", "已请求更新小组件")];
}
- (void)toggleOnce:(id)sender {
    (void)sender;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setBool:![d boolForKey:@"OnDemand"] forKey:@"OnDemand"];
}
- (void)feedback:(NSString *)text {
    _notice = text;
    self.view.needsDisplay = YES;
    __weak PCPopoverContent *weakPanel = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(NSEC_PER_SEC * 1.65)),
                   dispatch_get_main_queue(), ^{
                       PCPopoverContent *p = weakPanel;
                       if (p.notice == text) {
                           p.notice = nil;
                           p.view.needsDisplay = YES;
                       }
                   });
}
- (void)copyValue:(NSString *)text {
    NSPasteboard *pb = NSPasteboard.generalPasteboard;
    [pb clearContents];
    BOOL copied = [pb setString:text forType:NSPasteboardTypeString];
    [self feedback:copied ? L("Copied to clipboard", "已复制到剪贴板") : L("Copy failed", "复制失败")];
}
- (void)act:(PCService *)service {
    if (service.web) {
        NSURL *url = [NSURL URLWithString:service.endpoint];
        if (url && [NSWorkspace.sharedWorkspace openURL:url])
            [self dismiss];
        else
            [self feedback:L("Couldn’t open URL", "无法打开网址")];
    } else
        [self copyValue:service.endpoint];
}
- (void)clicked:(NSTableView *)table {
    NSInteger i = table.clickedRow;
    if (i < 0 || (NSUInteger)i >= _rows.count) return;
    [self act:_rows[i]];
}
- (void)primary:(PCButton *)sender {
    [self act:((PCLine *)sender.superview).service];
}
- (void)more:(PCButton *)sender {
    PCService *s = ((PCLine *)sender.superview).service;
    if (!s) return;
    NSMenu *menu = [NSMenu new];
    item(menu, s.summary, nil, nil, nil);
    item(menu, s.endpoint, nil, nil, nil);
    [menu addItem:NSMenuItem.separatorItem];
    if (s.web)
        item(menu, L("Open in browser", "在浏览器中打开"), @"arrow.up.right", self, @selector(openWeb:));
    item(menu, L("Copy address", "复制地址"), @"doc.on.doc", self, @selector(copyAddress:));
    item(menu, L("Copy port", "复制端口号"), @"number", self, @selector(copyPort:));
    item(menu, L("Copy PID", "复制 PID"), @"terminal", self, @selector(copyPID:));
    if (s.cwd.length) {
        [menu addItem:NSMenuItem.separatorItem];
        NSString *shortPath = s.cwd.stringByAbbreviatingWithTildeInPath;
        if (shortPath.length > 45) {
            NSRange suffix = [shortPath rangeOfComposedCharacterSequenceAtIndex:shortPath.length - 44];
            shortPath = [@"…" stringByAppendingString:[shortPath substringFromIndex:suffix.location]];
        }
        item(menu, shortPath, nil, nil, nil).toolTip = s.cwd;
        item(menu, L("Show in Finder", "在访达中显示"), @"folder", self, @selector(showFolder:));
        item(menu, L("Copy folder path", "复制目录路径"), @"doc.on.doc", self, @selector(copyFolder:));
        NSArray *editors = @[ @"com.microsoft.VSCode", @"com.todesktop.230313mzl4w4u92", @"dev.zed.Zed" ];
        for (NSString *bundle in editors) {
            NSURL *editor = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bundle];
            if (!editor) continue;
            NSString *title =
                F(L("Open in %@", "在 %@ 中打开"), editor.lastPathComponent.stringByDeletingPathExtension);
            item(menu, title, @"chevron.left.forwardslash.chevron.right", self, @selector(openEditor:))
                .representedObject = @[ s, editor ];
        }
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSString *stop = s.stoppable ? L("Stop process…", "停止进程…") : L("Protected process", "受保护的进程");
    item(menu, stop, @"stop.circle", self, s.stoppable ? @selector(stop:) : nil);
    for (NSMenuItem *i in menu.itemArray)
        if (i.action && !i.representedObject) i.representedObject = s;
    [self popup:menu below:sender];
}

- (void)openWeb:(NSMenuItem *)sender {
    [self act:sender.representedObject];
}
- (void)copyAddress:(NSMenuItem *)sender {
    [self copyValue:((PCService *)sender.representedObject).endpoint];
}
- (void)copyPort:(NSMenuItem *)sender {
    [self copyValue:F(@"%u", ((PCService *)sender.representedObject).port)];
}
- (void)copyPID:(NSMenuItem *)sender {
    [self copyValue:F(@"%d", ((PCService *)sender.representedObject).pid)];
}
- (void)copyFolder:(NSMenuItem *)sender {
    [self copyValue:((PCService *)sender.representedObject).cwd];
}

- (void)reveal:(PCService *)s {
    if (!s.cwd.length) return;
    NSURL *directory = [NSURL fileURLWithPath:s.cwd isDirectory:YES];
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[ directory ]];
    [self dismiss];
}
- (void)showFolder:(NSMenuItem *)sender {
    [self reveal:sender.representedObject];
}
- (void)openEditor:(NSMenuItem *)sender {
    NSArray *pair = sender.representedObject;
    PCService *s = pair[0];
    NSURL *folder = [NSURL fileURLWithPath:s.cwd isDirectory:YES];
    [NSWorkspace.sharedWorkspace openURLs:@[ folder ]
                     withApplicationAtURL:pair[1]
                            configuration:NSWorkspaceOpenConfiguration.configuration
                        completionHandler:^(NSRunningApplication *app, NSError *error) {
                            (void)app;
                            dispatch_async(dispatch_get_main_queue(), ^{
                                if (error)
                                    [self feedback:L("Couldn’t open editor", "无法打开编辑器")];
                                else
                                    [self dismiss];
                            });
                        }];
}

- (void)stop:(NSMenuItem *)sender {
    PCService *s = sender.representedObject;
    if (!s.stoppable || !_snapshot) return;
    PCSnapshot *active = _snapshot;
    NSAlert *alert = [NSAlert new];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = F(L("Stop %@ on port %u?", "停止端口 %2$u 上的 %1$@？"), s.name, s.port);
    alert.informativeText =
        F(L("This sends SIGTERM to %@ (PID %d). All ports it serves may close. Unsaved work may be lost.",
            "将向 %@（PID %d）发送 SIGTERM。该进程监听的所有端口都可能关闭，未保存的工作可能丢失。"),
          s.process, s.pid);
    [alert addButtonWithTitle:L("Cancel", "取消")];
    NSButton *confirm = [alert addButtonWithTitle:L("Stop process", "停止进程")];
    confirm.hasDestructiveAction = YES;
    alert.window.level = self.view.window.level + 1;
    if ([alert runModal] == NSAlertSecondButtonReturn) {
        BOOL sent = pc_stop(active.data, s.pid, s.born, s.port);
        [self feedback:sent ? L("SIGTERM sent", "已发送停止信号")
                            : L("Process changed or protected", "进程已变更或受保护")];
        [self performSelector:@selector(refresh) withObject:nil afterDelay:.25];
    }
}
- (PCService *)selected {
    NSInteger row = MAX(0, _table.selectedRow);
    return (NSUInteger)row < _rows.count ? _rows[row] : nil;
}
- (BOOL)handleKey:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown && !_interacting) {
        NSTextView *field = (NSTextView *)_search.currentEditor;
        NSString *key = event.charactersIgnoringModifiers.lowercaseString;
        if (event.modifierFlags & NSEventModifierFlagCommand) {
            if ([key isEqual:@"f"]) {
                [_search selectText:nil];
                return YES;
            }
            if ([key isEqual:@"q"]) {
                [NSApp terminate:nil];
                return YES;
            }
            if ([key isEqual:@"r"]) {
                [self refresh];
                return YES;
            }
            if ([key isEqual:@"o"]) {
                [self reveal:[self selected]];
                return YES;
            }
            if ([key isEqual:@"a"]) {
                [_search selectText:nil];
                return YES;
            }
            if ([key isEqual:@"v"]) {
                [self.view.window makeFirstResponder:_search];
                [_search.currentEditor paste:nil];
                return YES;
            }
            if ([key isEqual:@"x"] && field) {
                [field cut:nil];
                return YES;
            }
            if ([key isEqual:@"c"]) {
                if (field.selectedRange.length)
                    [field copy:nil];
                else if ([self selected])
                    [self copyValue:self.selected.endpoint];
                return YES;
            }
        } else if (!field.hasMarkedText) {
            if (event.keyCode == 53) {
                if (_search.stringValue.length)
                    [self clear:nil];
                else
                    [self dismiss];
                return YES;
            }
            if ((event.keyCode == 125 || event.keyCode == 126) && _rows.count) {
                NSInteger i = _table.selectedRow + (event.keyCode == 125 ? 1 : -1);
                i = MAX(0, MIN(i, (NSInteger)_rows.count - 1));
                [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO];
                [_table scrollRowToVisible:i];
                return YES;
            }
            if ((event.keyCode == 36 || event.keyCode == 76) && [self selected]) {
                [self act:[self selected]];
                return YES;
            }
            // Delay the input method and its caret timer until typing starts.
            if (!field && key.length && [key characterAtIndex:0] >= ' ' &&
                !(event.modifierFlags & (NSEventModifierFlagControl | NSEventModifierFlagFunction)) &&
                (self.view.window.firstResponder == self.view ||
                 self.view.window.firstResponder == _table)) {
                [self.view.window makeFirstResponder:_search];
            }
        }
    }
    return NO;
}
@end
