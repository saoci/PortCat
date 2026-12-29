//! The UI holds opaque, immutable snapshots. All pointers in a Row are
//! borrowed for a single synchronous call. AppKit copies their UTF-8 bytes.
use crate::darwin;
use alloc::boxed::Box;
use core::{
    ffi::{CStr, c_char, c_void},
    ptr,
};
use portcat::{Identity, Snapshot};

#[repr(C)]
struct Text {
    ptr: *const u8,
    len: usize,
}

impl From<&str> for Text {
    fn from(s: &str) -> Self {
        Self {
            ptr: s.as_ptr(),
            len: s.len(),
        }
    }
}

#[repr(C)]
struct Row {
    born: u64,
    memory: u64,
    pid: i32,
    cpu: i32,
    port: u16,
    web: bool,
    stoppable: bool,
    name: Text,
    process: Text,
    runtime: Text,
    cwd: Text,
    endpoint: Text,
}

#[repr(C)]
struct Sum {
    memory: u64,
    cpu: i32,
}

#[unsafe(no_mangle)]
unsafe extern "C" fn pc_scan(previous: *const Snapshot) -> *mut Snapshot {
    darwin::scan(unsafe { previous.as_ref() })
        .map_or(ptr::null_mut(), |s| Box::into_raw(Box::new(s)))
}

#[unsafe(no_mangle)]
unsafe extern "C" fn pc_free(snapshot: *mut Snapshot) {
    if !snapshot.is_null() {
        drop(unsafe { Box::from_raw(snapshot) });
    }
}

#[unsafe(no_mangle)]
extern "C" fn pc_has_dev(snapshot: &Snapshot) -> bool {
    snapshot.has_dev()
}

#[unsafe(no_mangle)]
unsafe extern "C" fn pc_select(
    snapshot: &Snapshot,
    dev_only: bool,
    query: *const c_char,
    context: *mut c_void,
    visit: unsafe extern "C" fn(*mut c_void, &Row),
) -> Sum {
    let term = unsafe { CStr::from_ptr(query) }.to_str().unwrap_or("");
    let sum = snapshot.select(dev_only, term, |service| {
        let row = Row {
            born: service.key.started,
            memory: service.footprint,
            pid: service.key.pid,
            cpu: service.cpu_tenths.map_or(-1, |v| v as i32),
            port: service.key.port,
            web: service.kind.web,
            stoppable: service.stoppable,
            name: service.name.as_str().into(),
            process: service.process.as_str().into(),
            runtime: service.runtime().into(),
            cwd: service.cwd.as_str().into(),
            endpoint: service.endpoint.as_str().into(),
        };
        unsafe {
            visit(context, &row);
        }
    });
    Sum {
        memory: sum.footprint,
        cpu: sum.cpu_tenths.map_or(-1, |v| v as i32),
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn pc_stop(snapshot: &Snapshot, pid: i32, started: u64, port: u16) -> bool {
    let key = Identity { pid, started, port };
    snapshot
        .rows
        .iter()
        .find(|s| s.key == key)
        .is_some_and(darwin::stop)
}
