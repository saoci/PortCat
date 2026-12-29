//! Representative data for documentation. Compiled only with ui-check.
use alloc::{boxed::Box, format};
use portcat::{Identity, Service, Snapshot, classify, endpoint};

unsafe extern "C" {
    fn pc_check_ui() -> i32;
    fn pc_lifecycle() -> i32;
}
pub fn profile() -> i32 {
    unsafe { pc_lifecycle() }
}
pub fn check() -> i32 {
    unsafe { pc_check_ui() }
}

#[unsafe(no_mangle)]
extern "C" fn pc_demo(rows: usize, only_other: bool) -> *mut Snapshot {
    let cases = [
        ("studio-web", "node", "vite", 4218, 5173, ""),
        ("storefront", "node", "next", 8192, 3000, ""),
        (
            "gateway",
            "gateway",
            "",
            5031,
            8080,
            "/dev/gateway/target/debug/gateway",
        ),
        ("PostgreSQL", "postgres", "", 1179, 5432, ""),
        ("Redis", "redis-server", "", 2894, 6379, ""),
        ("ml-playground", "Python", "http.server", 7214, 8000, ""),
        ("portfolio", "node", "astro", 8425, 4321, ""),
        ("worker", "node", "", 3425, 12201, ""),
        (
            "a-very-long-name-for-a-little-service",
            "java",
            "",
            19893,
            65535,
            "",
        ),
        (
            "混合语言与标点的项目 · My project",
            "node",
            "vite",
            53042,
            57321,
            "",
        ),
        ("foo", "sql", "", 8842, 54321, ""),
    ];
    let mut data = Snapshot::default();
    let start = if only_other { cases.len() - 1 } else { 0 };
    for &(name, process, arg, pid, port, exe) in cases.iter().skip(start).take(rows) {
        let kind = classify(process, exe, arg.as_bytes(), port);
        data.rows.push(Service {
            name: name.into(),
            process: process.into(),
            cwd: format!("/Users/dev/Code/{name}"),
            key: Identity {
                pid,
                port,
                started: 1,
            },
            kind,
            endpoint: endpoint("127.0.0.1", port, kind),
            ticks: 0,
            footprint: if data.rows.is_empty() {
                68_000_000
            } else {
                70_000_000
            },
            cpu_tenths: Some(if data.rows.is_empty() { 8 } else { 4 }),
            stoppable: false,
        });
    }
    Box::into_raw(Box::new(data))
}
