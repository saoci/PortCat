// The widget has no process access. It may request one bounded sample by
// posting an empty notification. All results stay in a separate local suite.
#import "Views.h"

extern void pc_reload_widget(void);
extern void pc_check_widget(void (*refresh)(void));

typedef struct {
    __unsafe_unretained NSMutableArray *items;
    NSUInteger count;
} WidgetRows;

static void appendRow(void *context, const PCRow *row) {
    WidgetRows *rows = context;
    if (++rows->count > 7) return;
    NSString *name = [[NSString alloc] initWithBytes:row->name.ptr
                                              length:row->name.len
                                            encoding:NSUTF8StringEncoding];
    name = name.lastPathComponent;
    if (name.length > 48)
        name = [name substringToIndex:[name rangeOfComposedCharacterSequenceAtIndex:48].location];
    [rows->items addObject:@{
        @"name" : name ?: @"",
        @"port" : @(row->port),
        @"memory" : @(row->memory),
        @"cpu" : @(row->cpu)
    }];
}

static NSString *domain;
static BOOL sampling, reloadAfterSample, hasExtension;
static NSTimeInterval nextRequest;

// Main queue only. All widget sizes share one sample, regardless of search text.
static void publish(PCSnapshot *snapshot) {
    BOOL all = !pc_has_dev(snapshot.data);
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:7];
    WidgetRows rows = {items, 0};
    PCSum sum = pc_select(snapshot.data, !all, "", &rows, appendRow);
    NSUserDefaults *store = [[NSUserDefaults alloc] initWithSuiteName:domain];
    [store setObject:@{
        @"version" : @1,
        @"date" : NSDate.date,
        @"all" : @(all),
        @"zh" : @(PCUsesChinese()),
        @"count" : @(rows.count),
        @"memory" : @(sum.memory),
        @"cpu" : @(sum.cpu),
        @"items" : items
    }
              forKey:@"sample"];
    // The reader runs in a separate, short-lived extension process.
    [store synchronize];
}

static void sample(BOOL explicitUpdate) {
    if (!domain || (!explicitUpdate && NSProcessInfo.processInfo.systemUptime < nextRequest)) return;
    reloadAfterSample |= explicitUpdate;
    if (sampling) return;
    sampling = YES;
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
    dispatch_async(queue, ^{
        PCSnapshot *first = [[PCSnapshot alloc] initAfter:nil];
        // Two readings make CPU meaningful even if the panel has never opened.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), queue, ^{
            PCSnapshot *second = [[PCSnapshot alloc] initAfter:first];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (second) publish(second);
                nextRequest = NSProcessInfo.processInfo.systemUptime + 30;
                sampling = NO;
                if (reloadAfterSample && hasExtension) pc_reload_widget();
                reloadAfterSample = NO;
            });
        });
    });
}

static void refreshInstalled(void) {
    // WidgetKit or an explicit widget click may already have requested a sample.
    if (!sampling && NSProcessInfo.processInfo.systemUptime >= nextRequest) PCWidgetRefresh();
}

void PCWidgetStart(void) {
    NSString *identifier = NSBundle.mainBundle.bundleIdentifier;
    if (!identifier) return;
    hasExtension = [identifier isEqualToString:@"dev.portcat.macos"];
    domain = [identifier stringByAppendingString:@".widget-feed"];
    // Only accept an empty signal. Never act on commands, PIDs or URLs.
    void (^request)(NSNotification *) = ^(NSNotification *note) {
        if (!note.object && !note.userInfo.count) sample(NO);
    };
    [NSDistributedNotificationCenter.defaultCenter addObserverForName:domain
                                                               object:nil
                                                                queue:NSOperationQueue.mainQueue
                                                           usingBlock:request];
    if (hasExtension) pc_check_widget(refreshInstalled);
}

void PCWidgetRefresh(void) {
    sample(YES);
}

void PCWidgetLanguageChanged(void) {
    if (domain && [[[NSUserDefaults alloc] initWithSuiteName:domain] objectForKey:@"sample"])
        PCWidgetRefresh();
}
