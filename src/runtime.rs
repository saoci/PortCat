//! Use the system heap directly. We need alloc's Vec/String/Box, but no std
//! startup, file I/O, panic formatting, async executor or thread pool.
use core::{
    alloc::{GlobalAlloc, Layout},
    ffi::c_void,
    panic::PanicInfo,
    ptr,
};

unsafe extern "C" {
    fn malloc(size: usize) -> *mut u8;
    fn free(ptr: *mut u8);
    fn posix_memalign(pointer: *mut *mut u8, alignment: usize, size: usize) -> i32;
    fn abort() -> !;
}

struct DarwinHeap;
// SAFETY: Darwin malloc guarantees 16-byte alignment. Both allocation paths
// transfer a fresh block of at least layout.size() bytes and pair with free.
unsafe impl GlobalAlloc for DarwinHeap {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        if layout.align() <= 16 {
            return unsafe { malloc(layout.size()) };
        }
        let mut result = ptr::null_mut();
        if unsafe { posix_memalign(&mut result, layout.align(), layout.size()) } == 0 {
            result
        } else {
            ptr::null_mut()
        }
    }
    unsafe fn dealloc(&self, address: *mut u8, _: Layout) {
        unsafe { free(address) }
    }
}

#[global_allocator]
static HEAP: DarwinHeap = DarwinHeap;

#[panic_handler]
fn panic(_: &PanicInfo) -> ! {
    unsafe { abort() }
}

// Unwinding is disabled. Some versions of liballoc still reference this symbol.
#[unsafe(no_mangle)]
extern "C" fn rust_eh_personality(
    _version: i32,
    _actions: i32,
    _class: u64,
    _exception: *mut c_void,
    _context: *mut c_void,
) -> i32 {
    unsafe { abort() }
}
