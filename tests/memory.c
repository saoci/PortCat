// Uses the same per-task physical footprint metric that PortCat displays.
#include <CoreGraphics/CoreGraphics.h>
#include <libproc.h>
#include <stdio.h>
#include <stdlib.h>
#include <mach/mach_time.h>

int main(int argc, char **argv) {
    CGDirectDisplayID display = CGMainDisplayID();
    if (!CGDisplayIsActive(display) || CGDisplayIsAsleep(display)) {
        fputs("An awake, active display is required to profile the popover.\n", stderr);
        return 2;
    }
    if (argc == 1) return 0;
    struct rusage_info_v4 r;
    if (argc != 2 || proc_pid_rusage(atoi(argv[1]), RUSAGE_INFO_V4, (rusage_info_t *)&r)) return 1;
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    printf("{\"physical\":%llu,\"rss\":%llu,\"peak\":%llu,\"cpu_ns\":%llu,\"wakeups\":%llu}\n",
           r.ri_phys_footprint, r.ri_resident_size, r.ri_lifetime_max_phys_footprint,
           (r.ri_user_time + r.ri_system_time) * tb.numer / tb.denom, r.ri_pkg_idle_wkups);
    return 0;
}
