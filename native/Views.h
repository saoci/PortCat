#import "PortCat.h"

// All custom layout uses flipped point coordinates.
enum { PCWidth = 384, PCHeader = 138, PCRowHeight = 54, PCFooter = 41 };
extern BOOL PCChinese;
BOOL PCUsesChinese(void);
void PCWidgetStart(void);
void PCWidgetRefresh(void);
void PCWidgetLanguageChanged(void);
BOOL PCLoginLaunch(NSAppleEventDescriptor *event);
#define L(en, zh) (PCChinese ? @zh : @en)
#define F(...) [NSString stringWithFormat:__VA_ARGS__]

NSColor *PCMuted(void);
NSColor *PCOrange(void);
NSColor *PCInk(void);
NSFont *PCFont(CGFloat size, CGFloat weight);
void PCLabel(NSString *text, NSFont *font, NSColor *color, NSRect box);
void PCSymbol(NSString *symbol, NSRect rect, CGFloat points, NSColor *tint);
void PCDot(CGFloat x, CGFloat y, NSColor *color);
void PCRule(CGFloat x, CGFloat y, CGFloat w);
void PCFill(NSRect rect, CGFloat radius, NSColor *color);
void PCBadge(NSString *runtime, NSRect rect);
void PCSleepingCat(CGRect bounds);
NSString *PCMemory(uint64_t value);
NSString *PCCPU(int32_t tenths);

@interface PCButton : NSButton
@property (copy) NSString *glyph;
@property CGFloat points;
+ (instancetype)button:(NSRect)frame target:(id)target action:(SEL)action;
- (void)symbol:(NSString *)symbol label:(NSString *)label;
@end

@interface PCSnapshot : NSObject
@property (readonly) Snapshot *data;
- (instancetype)initAfter:(PCSnapshot *)previous;
@end

__attribute__((objc_direct_members))
@interface PCService : NSObject
@property (nonatomic) uint64_t born, memory;
@property (nonatomic) int32_t pid, cpu;
@property (nonatomic) uint16_t port;
@property (nonatomic) BOOL web, stoppable;
@property (nonatomic, copy) NSString *name, *process, *runtime, *cwd, *endpoint;
- (BOOL)sameListener:(PCService *)other;
- (NSString *)summary;
@end

@interface PCLine : NSView
@property (nonatomic) PCService *service;
@property (readonly) PCButton *primary, *more;
@end

@interface PCPopoverContent : NSViewController
@property (nonatomic, weak) NSPopover *popover;
@property (nonatomic, readonly) BOOL interacting;
- (instancetype)initWithSnapshot:(PCSnapshot *)snapshot;
- (void)start;
- (void)stopMonitoring;
@end
