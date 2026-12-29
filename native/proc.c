// Only decode SDK structures here. Enumeration, service policy and storage
// live in Rust. Compiling against the local SDK avoids guessing struct offsets.
#include <arpa/inet.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <signal.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>

typedef struct {
    uint64_t started, ticks, footprint;
    char name[64], cwd[1024], exe[4096];
    bool stoppable;
} Process;

_Static_assert(sizeof(struct proc_fdinfo) == 8 && PROX_FDTYPE_SOCKET == 2, "Unexpected proc_fdinfo ABI");

int mac_pids(pid_t *out, int size) {
    int n = proc_listpids(PROC_UID_ONLY, getuid(), out, size * sizeof(*out));
    return n <= 0 ? -1 : (int)(n / sizeof(*out));
}

int mac_fds(pid_t pid, struct proc_fdinfo *out, int size) {
    int n = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, out, size * sizeof(*out));
    return n <= 0 ? 0 : (int)(n / sizeof(*out));
}

// Returns the port in host byte order, with a numeric address from the kernel.
uint16_t mac_listener(pid_t pid, int fd, char *addr) {
    struct socket_fdinfo s;
    if (proc_pidfdinfo(pid, fd, PROC_PIDFDSOCKETINFO, &s, sizeof(s)) != sizeof(s)) return 0;
    const struct tcp_sockinfo *tcp = &s.psi.soi_proto.pri_tcp;
    if (s.psi.soi_kind != SOCKINFO_TCP || s.psi.soi_protocol != IPPROTO_TCP ||
        tcp->tcpsi_state != TSI_S_LISTEN)
        return 0;
    const struct in_sockinfo *ip = &tcp->tcpsi_ini;
    int family = s.psi.soi_family;
    const void *bytes;
    if (family == AF_INET)
        bytes = &ip->insi_laddr.ina_46.i46a_addr4;
    else if (family == AF_INET6)
        bytes = &ip->insi_laddr.ina_6;
    else
        return 0;
    if (!inet_ntop(family, bytes, addr, INET6_ADDRSTRLEN)) return 0;
    return ntohs((uint16_t)ip->insi_lport);
}

static uint64_t lifetime(pid_t pid) {
    struct proc_bsdinfo b;
    uid_t uid = getuid();
    if (pid <= 1 || pid == getpid() || getuid() != geteuid() ||
        proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &b, sizeof(b)) != sizeof(b) || (pid_t)b.pbi_pid != pid ||
        b.pbi_uid != uid || b.pbi_ruid != uid || b.pbi_svuid != uid ||
        (b.pbi_flags & (PROC_FLAG_SYSTEM | PROC_FLAG_INEXIT)))
        return 0;
    return b.pbi_start_tvsec * 1000000ULL + b.pbi_start_tvusec;
}

bool mac_process(pid_t pid, Process *out) {
    out->started = lifetime(pid);
    if (!out->started || proc_name(pid, out->name, sizeof(out->name)) <= 0) return false;
    struct proc_vnodepathinfo paths;
    if (proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &paths, sizeof(paths)) == sizeof(paths))
        strlcpy(out->cwd, paths.pvi_cdir.vip_path, sizeof(out->cwd));
    struct rusage_info_v0 usage;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V0, (rusage_info_t *)&usage) == 0) {
        out->ticks = usage.ri_user_time + usage.ri_system_time;
        out->footprint = usage.ri_phys_footprint;
    }
    out->stoppable = proc_pidpath(pid, out->exe, sizeof(out->exe)) > 0 && getuid() != 0 && pid != getppid();
    return true;
}

// KERN_PROCARGS2 includes data after argv. Caller only parses argc arguments
// and zeroes the entire scratch buffer immediately after classification.
size_t mac_args(pid_t pid, void *out, size_t capacity) {
    int mib[] = {CTL_KERN, KERN_PROCARGS2, pid};
    size_t n = capacity;
    return sysctl(mib, 3, out, &n, NULL, 0) == 0 && n <= capacity ? n : 0;
}

void mac_erase(void *buffer, size_t size) {
    memset_s(buffer, size, 0, size);
}

uint64_t mac_ticks(void) {
    return mach_absolute_time();
}

// Only called after re-discovering the socket and matching the original row.
bool mac_term(pid_t pid, uint64_t started) {
    return getuid() != 0 && pid != getppid() && started && lifetime(pid) == started &&
           kill(pid, SIGTERM) == 0;
}
