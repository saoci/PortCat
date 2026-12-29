#import <AppKit/AppKit.h>
#include <stdint.h>

// The opaque snapshot is allocated in Rust. It is immutable while live.
// Byte spans are borrowed only for the duration of the visit callback.
typedef struct Snapshot Snapshot;
typedef struct {
    const char *ptr;
    size_t len;
} PCText;
typedef struct {
    uint64_t born, memory;
    int32_t pid, cpu;
    uint16_t port;
    bool web, stoppable;
    PCText name, process, runtime, cwd, endpoint;
} PCRow;
typedef struct {
    uint64_t memory;
    int32_t cpu;
} PCSum;
typedef void (*PCVisit)(void *, const PCRow *);

Snapshot *pc_scan(const Snapshot *previous);
void pc_free(Snapshot *);
bool pc_has_dev(const Snapshot *);
PCSum pc_select(const Snapshot *, bool devOnly, const char *query, void *context, PCVisit);
bool pc_stop(const Snapshot *, int32_t pid, uint64_t born, uint16_t port);

void PCHeadPath(CGContextRef c);
void PCPrompt(CGContextRef c, BOOL onTile);
void PCMark(CGContextRef c, CGRect bounds, BOOL monochrome);
NSImage *PCStatusIcon(void);
