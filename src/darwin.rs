//! Local, current-user TCP discovery. No subprocesses, DNS or socket probes.
use alloc::{string::String, vec, vec::Vec};
use core::mem;
use portcat::{Identity, Kind, Service, Snapshot, classify, endpoint, uses_args};

#[repr(C)]
struct Process {
    started: u64,
    ticks: u64,
    footprint: u64,
    name: [u8; 64],
    cwd: [u8; 1024],
    exe: [u8; 4096],
    stoppable: bool,
}

#[derive(Default, Copy, Clone)]
#[repr(C)]
struct File {
    fd: i32,
    kind: u32,
}

unsafe extern "C" {
    fn mac_pids(out: *mut i32, capacity: i32) -> i32;
    fn mac_fds(pid: i32, out: *mut File, capacity: i32) -> i32;
    fn mac_listener(pid: i32, fd: i32, addr: *mut u8) -> u16;
    fn mac_process(pid: i32, out: *mut Process) -> bool;
    fn mac_args(pid: i32, out: *mut u8, capacity: usize) -> usize;
    fn mac_erase(buf: *mut u8, size: usize);
    fn mac_ticks() -> u64;
    fn mac_term(pid: i32, started: u64) -> bool;
}

fn text(bytes: &[u8]) -> &str {
    let data = bytes.split(|b| *b == 0).next().unwrap_or_default();
    core::str::from_utf8(data).unwrap_or("")
}

/// Extract only argv. Never parse the environment or turn arbitrary arguments
/// into user-visible labels. Missing or truncated vectors are fine.
fn argv(raw: &[u8]) -> &[u8] {
    let Some((count, rest)) = raw.split_first_chunk::<4>() else {
        return &[];
    };
    let argc = i32::from_ne_bytes(*count);
    if argc <= 0 {
        return &[];
    }
    let Some(end) = rest.iter().position(|&b| b == 0) else {
        return &[];
    };
    let tail = &rest[end..];
    let Some(first) = tail.iter().position(|&b| b != 0) else {
        return &[];
    };
    let args = &tail[first..];
    let mut offset = 0;
    for _ in 0..argc.min(20) {
        let Some(len) = args[offset..].iter().position(|&b| b == 0) else {
            break;
        };
        offset += len + 1;
    }
    &args[..offset]
}

/// SDK list calls can fill the whole buffer when results race with a size
/// query. Grow and retry. One fd allocation is reused across all processes.
fn fill<T: Copy + Default>(
    v: &mut Vec<T>,
    mut read: impl FnMut(*mut T, i32) -> i32,
) -> Option<&[T]> {
    loop {
        let n = usize::try_from(read(v.as_mut_ptr(), v.len() as i32)).ok()?;
        if n < v.len() {
            return Some(&v[..n]);
        }
        if v.len() >= 1 << 20 {
            return None;
        }
        v.resize(v.len() * 2, T::default());
    }
}

fn tools_allowed(exe: &str) -> bool {
    exe.starts_with('/')
        && !["/System/", "/usr/libexec/", "/usr/sbin/", "/Library/Apple/"]
            .iter()
            .any(|p| exe.starts_with(p))
        && (!exe.contains(".app/Contents/") || exe.ends_with("/Python.app/Contents/MacOS/Python"))
}

fn useful_cwd(path: &str) -> bool {
    path.starts_with('/') && !matches!(path, "/" | "/private" | "/usr" | "/System" | "/Users")
}

fn title<'a>(kind: Kind, name: &'a str, cwd: &'a str) -> &'a str {
    if kind.project
        && useful_cwd(cwd)
        && let Some(folder) = cwd.rsplit('/').next()
        && !folder.is_empty()
    {
        return folder;
    }
    if kind.label.is_empty() {
        name
    } else {
        kind.label
    }
}

struct Binding {
    port: u16,
    host: [u8; 48],
}

impl Binding {
    // Prefer a v4 loopback URL for dual-stack servers.
    fn rank(&self) -> u8 {
        match text(&self.host) {
            "127.0.0.1" => 0,
            "0.0.0.0" => 1,
            "::1" => 2,
            "::" => 3,
            _ => 4,
        }
    }
}

#[derive(Default)]
struct Scan {
    fds: Vec<File>,
    bindings: Vec<Binding>,
    args: Vec<u8>,
}

impl Scan {
    fn listeners(&mut self, pid: i32) -> bool {
        self.bindings.clear();
        let Some(files) = fill(&mut self.fds, |out, cap| unsafe { mac_fds(pid, out, cap) }) else {
            return false;
        };
        for file in files.iter().filter(|f| f.kind == 2) {
            let mut host = [0; 48];
            let port = unsafe { mac_listener(pid, file.fd, host.as_mut_ptr()) };
            if port == 0 {
                continue;
            }
            let binding = Binding { host, port };
            if let Some(first) = self.bindings.iter_mut().find(|s| s.port == port) {
                if first.rank() > binding.rank() {
                    *first = binding;
                }
            } else {
                self.bindings.push(binding);
            }
        }
        !self.bindings.is_empty()
    }

    fn add(&mut self, pid: i32, rows: &mut Vec<Service>) {
        if pid <= 1 || !self.listeners(pid) {
            return;
        }
        // All-zero is valid for the integer fields, boolean and byte arrays.
        let mut info: Process = unsafe { mem::zeroed() };
        if !unsafe { mac_process(pid, &mut info) } {
            return;
        }
        let name = text(&info.name);
        let exe = text(&info.exe);
        let cwd = text(&info.cwd);
        let count = if uses_args(name) {
            if self.args.is_empty() {
                self.args.resize(16384, 0);
            }
            unsafe { mac_args(pid, self.args.as_mut_ptr(), self.args.len()) }
        } else {
            0
        };
        let args = argv(&self.args[..count]);
        for binding in &self.bindings {
            let port = binding.port;
            let kind = classify(name, exe, args, port);
            rows.push(Service {
                key: Identity {
                    pid,
                    started: info.started,
                    port,
                },
                name: title(kind, name, cwd).into(),
                process: name.into(),
                cwd: if useful_cwd(cwd) {
                    cwd.into()
                } else {
                    String::new()
                },
                kind,
                endpoint: endpoint(text(&binding.host), port, kind),
                ticks: info.ticks,
                footprint: info.footprint,
                cpu_tenths: None,
                stoppable: info.stoppable && tools_allowed(exe),
            });
        }
        if uses_args(name) {
            unsafe { mac_erase(self.args.as_mut_ptr(), self.args.len()) };
        }
    }

    fn new() -> Self {
        Self {
            fds: vec![File::default(); 128],
            ..Self::default()
        }
    }
}

pub fn scan(previous: Option<&Snapshot>) -> Option<Snapshot> {
    let mut result = Snapshot::default();
    let mut pids = vec![0; 1024];
    let mut scan = Scan::new();
    for &pid in fill(&mut pids, |out, cap| unsafe { mac_pids(out, cap) })? {
        scan.add(pid, &mut result.rows);
    }
    result.at = unsafe { mac_ticks() };
    if let Some(old) = previous {
        result.sample(old);
    }
    result
        .rows
        .sort_unstable_by_key(|s| (!s.kind.dev, !s.kind.web, s.key.port, s.key.pid));
    Some(result)
}

pub fn stop(selected: &Service) -> bool {
    if !selected.stoppable {
        return false;
    }
    let mut current = Vec::new();
    Scan::new().add(selected.key.pid, &mut current);
    current.iter().any(|s| {
        s.stoppable
            && s.key == selected.key
            && s.endpoint == selected.endpoint
            && s.process == selected.process
    }) && unsafe { mac_term(selected.key.pid, selected.key.started) }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_argv_reaches_the_classifier() {
        assert_eq!(
            argv(b"\x02\0\0\0/bin/node\0\0node\0file.js\0KEY=vite\0"),
            b"node\0file.js\0"
        );
        for input in [
            b"".as_slice(),
            b"\xff\xff\xff\xffa\0b\0",
            b"\x01\0\0\0a\0b",
            b"\x01\0\0\0a",
        ] {
            assert!(argv(input).is_empty());
        }
    }
    #[test]
    fn system_processes_and_apps_are_read_only() {
        assert!(!tools_allowed("/System/foo"));
        assert!(!tools_allowed(
            "/Applications/Example.app/Contents/MacOS/Example"
        ));
        assert!(!tools_allowed(""));
        assert!(tools_allowed("/opt/homebrew/bin/node"));
    }
    #[test]
    fn descriptor_buffer_retries_truncated_reads() {
        let mut v = vec![0; 2];
        let rows = fill(&mut v, |_, cap| cap.min(99)).unwrap();
        assert_eq!(rows.len(), 99);
    }
}
