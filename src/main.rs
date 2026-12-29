#![cfg_attr(not(test), no_std)]
#![cfg_attr(not(test), no_main)]
extern crate alloc;

mod bridge;
mod darwin;
#[cfg(feature = "ui-check")]
#[path = "../tests/ui/fixture.rs"]
mod fixture;
unsafe extern "C" {
    fn pc_application(show: bool) -> c_int;
}

mod cli;
#[cfg(not(test))]
mod runtime;

use alloc::vec::Vec;
use core::ffi::{CStr, c_char, c_int};

/// # Safety
/// Called by dyld with argc valid, NUL-terminated C strings.
#[cfg_attr(not(test), unsafe(export_name = "main"))]
pub unsafe extern "C" fn entry(argc: c_int, argv: *const *const c_char) -> c_int {
    let args: Vec<_> = unsafe { core::slice::from_raw_parts(argv, argc as usize) }
        .iter()
        .skip(1)
        .map(|&s| unsafe { CStr::from_ptr(s) }.to_str().unwrap_or(""))
        .collect();
    #[cfg(feature = "ui-check")]
    if args == ["--check-ui"] {
        return fixture::check();
    }
    #[cfg(feature = "ui-check")]
    if args == ["--lifecycle"] {
        return fixture::profile();
    }
    let exe = unsafe { CStr::from_ptr(*argv) }.to_bytes();
    if args == ["--menu"]
        || (exe.ends_with(b"/Contents/MacOS/PortCat")
            && (args.is_empty() || args[0].starts_with("-psn")))
    {
        return unsafe { pc_application(args != ["--menu"]) };
    }
    cli::run(&args)
}
