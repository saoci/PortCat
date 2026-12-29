#import "Views.h"

BOOL PCChinese;
NSColor *PCInk(void) {
    return NSColor.labelColor;
}
NSColor *PCMuted(void) {
    return [PCInk() colorWithAlphaComponent:.62];
}
NSColor *PCOrange(void) {
    return [NSColor colorWithSRGBRed:1 green:.45 blue:.02 alpha:1];
}
NSFont *PCFont(CGFloat size, CGFloat weight) {
    return [NSFont systemFontOfSize:size weight:weight];
}
void PCLabel(NSString *text, NSFont *font, NSColor *color, NSRect box) {
    static NSMutableParagraphStyle *style;
    if (!style) {
        style = [NSMutableParagraphStyle new];
        style.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    NSDictionary *attrs = @{
        NSFontAttributeName : font,
        NSForegroundColorAttributeName : color,
        NSParagraphStyleAttributeName : style
    };
    CGFloat y = round(NSMidY(box) - (font.ascender - font.descender) / 2.);
    [text drawInRect:NSMakeRect(box.origin.x, y, box.size.width, ceil(font.ascender - font.descender) + 2)
        withAttributes:attrs];
}

void PCSymbol(NSString *symbol, NSRect rect, CGFloat points, NSColor *tint) {
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    if (!image) image = [NSImage imageWithSystemSymbolName:@"square" accessibilityDescription:nil];
    NSImageSymbolConfiguration *style =
        [NSImageSymbolConfiguration configurationWithPointSize:points weight:NSFontWeightMedium];
    style = [style
        configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[
            [tint colorWithAlphaComponent:MIN(1, tint.alphaComponent * 1.23)]
        ]]];
    image = [image imageWithSymbolConfiguration:style];
    NSSize size = image.size;
    CGFloat scale = NSGraphicsContext.currentContext.CGContext
                        ? fabs(CGContextGetCTM(NSGraphicsContext.currentContext.CGContext).a)
                        : 1;
    NSRect dest =
        NSMakeRect(round((NSMidX(rect) - size.width / 2) * scale) / scale,
                   round((NSMidY(rect) - size.height / 2) * scale) / scale, size.width, size.height);
    [image drawInRect:dest
              fromRect:NSZeroRect
             operation:NSCompositingOperationSourceOver
              fraction:1
        respectFlipped:YES
                 hints:nil];
}

void PCFill(NSRect rect, CGFloat radius, NSColor *color) {
    [color setFill];
    [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
}
void PCDot(CGFloat x, CGFloat y, NSColor *color) {
    [color setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x - 3.5, y - 3.5, 7, 7)] fill];
}
void PCRule(CGFloat x, CGFloat y, CGFloat w) {
    [[PCInk() colorWithAlphaComponent:.105] setFill];
    NSRectFillUsingOperation(NSMakeRect(x, y, w, 1), NSCompositingOperationSourceOver);
}

NSString *PCMemory(uint64_t value) {
    if (value > 999950000) return F(@"%.1f GB", value / 1e9);
    if (value > 0 && value < 1000000) return F(@"%.0f KB", value / 1e3);
    return F(@"%.0f MB", value / 1e6);
}
NSString *PCCPU(int32_t tenths) {
    return tenths < 0 ? @"— CPU" : F(@"%d.%d%% CPU", tenths / 10, tenths % 10);
}

@implementation PCButton {
    NSTrackingArea *_tracking;
    BOOL _hover;
}
+ (instancetype)button:(NSRect)frame target:(id)target action:(SEL)action {
    PCButton *b = [[self alloc] initWithFrame:frame];
    b.bordered = NO;
    b.title = @"";
    b.target = target;
    b.action = action;
    b.points = 14;
    b.refusesFirstResponder = YES;
    return b;
}
- (BOOL)isFlipped {
    return YES;
}
- (void)symbol:(NSString *)symbol label:(NSString *)label {
    self.glyph = symbol;
    self.toolTip = label;
    self.accessibilityLabel = label;
    self.needsDisplay = YES;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc]
        initWithRect:NSZeroRect
             options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
               owner:self
            userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event {
    (void)event;
    _hover = YES;
    self.needsDisplay = YES;
}
- (void)mouseExited:(NSEvent *)event {
    (void)event;
    _hover = NO;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)rect {
    (void)rect;
    if (self.enabled && (self.highlighted || _hover))
        PCFill(NSInsetRect(self.bounds, 1, 1), 7,
               [PCInk() colorWithAlphaComponent:self.highlighted ? .12 : .065]);
    if (self.glyph) PCSymbol(self.glyph, self.bounds, self.points, _hover ? PCInk() : PCMuted());
}
@end

@implementation PCSnapshot
- (instancetype)initAfter:(PCSnapshot *)previous {
    if ((self = [super init])) {
        _data = pc_scan(previous.data);
        if (!_data) return nil;
    }
    return self;
}
- (void)dealloc {
    pc_free(_data);
}
@end

@implementation PCService
- (BOOL)sameListener:(PCService *)other {
    return other && _pid == other.pid && _port == other.port && _born == other.born;
}
- (NSString *)summary {
    return F(@"%@ · PID %d   %@   %@", _process, _pid, PCCPU(_cpu), PCMemory(_memory));
}
@end

@implementation PCLine {
    BOOL _hover;
    NSTrackingArea *_tracking;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _primary = [PCButton button:NSMakeRect(301, 11, 32, 32) target:nil action:nil];
        _more = [PCButton button:NSMakeRect(340, 11, 32, 32) target:nil action:nil];
        _more.points = 13;
        [self addSubview:_primary];
        [self addSubview:_more];
        self.accessibilityRole = NSAccessibilityGroupRole;
    }
    return self;
}
- (BOOL)isFlipped {
    return YES;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc]
        initWithRect:NSZeroRect
             options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
               owner:self
            userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event {
    (void)event;
    _hover = YES;
    self.needsDisplay = YES;
}
- (void)mouseExited:(NSEvent *)event {
    (void)event;
    _hover = NO;
    self.needsDisplay = YES;
}
- (void)setService:(PCService *)s {
    _service = s;
    NSString *copy = L("Copy address", "复制地址");
    NSString *open = L("Open in browser", "在浏览器中打开");
    [_primary symbol:s.web ? @"arrow.up.right" : @"doc.on.doc"
               label:F(@"%@ · %@", s.web ? open : copy, s.endpoint)];
    [_more symbol:@"ellipsis" label:F(@"%@ · %@", L("More actions", "更多操作"), s.name)];
    self.toolTip = F(@"%@\n%@", s.endpoint, s.cwd.stringByAbbreviatingWithTildeInPath);
    self.needsDisplay = YES;
}
- (NSString *)accessibilityLabel {
    return F(@"%@, %@, %@, %@", _service.name, _service.runtime, _service.endpoint, _service.summary);
}
- (void)drawRect:(NSRect)rect {
    (void)rect;
    PCService *s = self.service;
    if (_hover) PCFill(NSInsetRect(self.bounds, 6, 1), 9, [PCInk() colorWithAlphaComponent:.038]);
    if (self.superview.frame.origin.y > 0) PCRule(64, 0, 306);
    PCBadge(s.runtime, NSMakeRect(15, 9, 36, 36));
    NSString *runtime = [s.name isEqual:s.runtime] ? s.process : s.runtime;
    PCLabel(s.name, PCFont(14, NSFontWeightSemibold), PCInk(), NSMakeRect(63, 7, 140, 21));
    PCLabel(F(@"%@ · %d", runtime, s.pid), PCFont(11.8, NSFontWeightRegular), PCMuted(),
            NSMakeRect(63, 27, 143, 19));
    PCDot(217, 27, NSColor.systemGreenColor);
    PCLabel(F(@":%u", s.port), [NSFont monospacedSystemFontOfSize:13.5 weight:NSFontWeightMedium], PCInk(),
            NSMakeRect(228, 0, 69, 54));
}
@end
