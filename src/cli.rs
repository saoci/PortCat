use crate::darwin;
use alloc::{ffi::CString, string::String};
use core::{
    ffi::{c_char, c_int, c_void},
    fmt::Write,
};
use portcat::{Service, Snapshot};

unsafe extern "C" {
    fn write(fd: c_int, buf: *const c_void, size: usize) -> isize;
    fn read(fd: c_int, buf: *mut c_void, size: usize) -> isize;
    fn usleep(micros: u32) -> i32;
    fn sleep(seconds: u32) -> u32;
    fn isatty(fd: c_int) -> i32;
    fn execl(path: *const c_char, arg0: *const c_char, ...) -> c_int;
}

const HELP: &str = concat!(
    "PortCat ",
    env!("CARGO_PKG_VERSION"),
    " · local TCP services on macOS

  portcat list [--dev] [--json] [query]   List listeners, optionally filtered
  portcat watch [--dev] [query]           Refresh every two seconds
  portcat info PORT                       Inspect a port and its owners
  portcat open PORT                       Open a web service in your browser
  portcat stop PORT                       Confirm and send SIGTERM
  portcat --menu                          Start the menu bar app
  portcat --version                       Show version
"
);

fn emit(fd: i32, message: &str) {
    let mut rest = message.as_bytes();
    while !rest.is_empty() {
        let written = unsafe { write(fd, rest.as_ptr().cast(), rest.len()) };
        if written <= 0 {
            break;
        }
        rest = &rest[written as usize..];
    }
}

fn error(message: &str) -> i32 {
    emit(2, message);
    emit(2, "\n");
    1
}

fn quoted(out: &mut String, value: &str) {
    out.push('"');
    for c in value.chars() {
        match c {
            '"' | '\\' => {
                out.push('\\');
                out.push(c);
            }
            c if c.is_control() => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            _ => out.push(c),
        }
    }
    out.push('"');
}

fn json(out: &mut String, s: &Service) {
    let _ = write!(
        out,
        "{{\"pid\":{},\"port\":{},\"memory_bytes\":{},\"developer\":{},\"web\":{}",
        s.key.pid, s.key.port, s.footprint, s.kind.dev, s.kind.web
    );
    for (field, value) in [
        ("name", s.name.as_str()),
        ("runtime", s.runtime()),
        ("process", &s.process),
        ("address", &s.endpoint),
        ("cwd", &s.cwd),
    ] {
        let _ = write!(out, ",\"{field}\":");
        quoted(out, value);
    }
    out.push('}');
}

fn cpu(out: &mut String, value: Option<u32>) {
    if let Some(n) = value {
        let _ = write!(out, "{}.{}%", n / 10, n % 10);
    } else {
        out.push('—');
    }
}

fn table(snapshot: &Snapshot, dev: bool, query: &str, as_json: bool, watch: bool) -> String {
    let mut out = String::new();
    if as_json {
        out.push('[');
    } else {
        out.push_str("PORT     PID      MEMORY    ");
        if watch {
            out.push_str("CPU       ");
        }
        out.push_str("RUNTIME       SERVICE\n");
    }
    let mut first = true;
    snapshot.select(dev, query, |s| {
        if as_json {
            if !first {
                out.push(',');
            }
            json(&mut out, s);
        } else {
            let _ = write!(
                out,
                "{:<8} {:<8} {:>4} MB   ",
                s.key.port,
                s.key.pid,
                s.footprint / 1_000_000
            );
            if watch {
                let pos = out.len();
                cpu(&mut out, s.cpu_tenths);
                while out.len() < pos + 10 {
                    out.push(' ');
                }
            }
            let _ = writeln!(out, "{:<13} {}", s.runtime(), s.name);
        }
        first = false;
    });
    if as_json {
        out.push_str("]\n");
    } else {
        if first {
            out.push_str("No matching services.\n");
        }
        sanitize(&mut out);
    }
    out
}

fn sanitize(out: &mut String) {
    out.retain(|c| {
        c == '\n'
            || !(c.is_control() || matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}'))
    });
}

fn inspect(service: &Service) -> String {
    let mut details = String::new();
    let _ = write!(
        details,
        "{} · {}\n  Address   {}\n  Process   {} (PID {})\n  Memory    {} MB\n  CPU       ",
        service.name,
        service.runtime(),
        service.endpoint,
        service.process,
        service.key.pid,
        service.footprint / 1_000_000
    );
    cpu(&mut details, service.cpu_tenths);
    if !service.cwd.is_empty() {
        let _ = write!(details, "\n  Folder    {}", service.cwd);
    }
    details.push('\n');
    sanitize(&mut details);
    details
}

fn port_action(cmd: &str, raw: &str) -> i32 {
    let Ok(port @ 1..=u16::MAX) = raw.parse::<u16>() else {
        return error("Expected a port from 1 to 65535.");
    };
    let Some(mut snapshot) = darwin::scan(None) else {
        return error("Cannot read local services.");
    };
    if cmd == "info" {
        unsafe { usleep(200_000) };
        if let Some(next) = darwin::scan(Some(&snapshot)) {
            snapshot = next;
        }
    }
    let mut matches = snapshot.rows.iter().filter(|s| s.key.port == port);
    let Some(service) = matches.next() else {
        return error("No visible listener on that port.");
    };
    if cmd == "info" {
        emit(1, &inspect(service));
        for s in matches {
            emit(1, &inspect(s));
        }
        return 0;
    }
    if matches.next().is_some() {
        return error("More than one process owns this port. Choose a row in the menu bar.");
    }
    if cmd == "open" {
        if !service.kind.web {
            return error("This is not a recognized web service. Use 'info' to inspect it.");
        }
        let Ok(url) = CString::new(service.endpoint.as_bytes()) else {
            return 1;
        };
        unsafe {
            execl(
                c"/usr/bin/open".as_ptr(),
                c"open".as_ptr(),
                url.as_ptr(),
                core::ptr::null::<c_char>(),
            )
        };
        return error("Could not launch the browser.");
    }
    if !service.stoppable {
        return error("This process is protected.");
    }
    if unsafe { isatty(0) } != 1 {
        return error("Stopping a service requires an interactive terminal.");
    }
    emit(2, &inspect(service));
    emit(
        2,
        "Send SIGTERM to this process, including all its ports? [y/N] ",
    );
    let mut reply = [0_u8; 16];
    let n = unsafe { read(0, reply.as_mut_ptr().cast(), reply.len()) };
    if n <= 0 || !matches!(&reply[..n as usize], b"y\n" | b"Y\n" | b"yes\n") {
        return error("Cancelled.");
    }
    if darwin::stop(service) {
        emit(1, "SIGTERM sent.\n");
        0
    } else {
        error("The service changed or could not be stopped.")
    }
}

pub fn run(args: &[&str]) -> i32 {
    match args {
        ["-h" | "--help" | "help"] => {
            emit(1, HELP);
            return 0;
        }
        ["-V" | "--version"] => {
            emit(1, concat!("PortCat ", env!("CARGO_PKG_VERSION"), "\n"));
            return 0;
        }
        [command @ ("info" | "open" | "stop"), port] => return port_action(command, port),
        [] | ["list" | "watch", ..] => {}
        _ => return error(HELP),
    }
    let watch = args.first() == Some(&"watch");
    let mut dev = false;
    let mut as_json = false;
    let mut query = None;
    for &option in args.iter().skip(1) {
        match option {
            "--dev" => dev = true,
            "--json" if !watch => as_json = true,
            arg if !arg.starts_with('-') && query.is_none() => query = Some(arg),
            _ => return error(HELP),
        }
    }
    let mut previous = None;
    loop {
        let Some(current) = darwin::scan(previous.as_ref()) else {
            return error("Cannot read local services.");
        };
        if watch && unsafe { isatty(1) } == 1 {
            emit(1, "\x1b[2J\x1b[H");
        }
        emit(
            1,
            &table(&current, dev, query.unwrap_or(""), as_json, watch),
        );
        if !watch {
            return 0;
        }
        previous = Some(current);
        unsafe {
            sleep(2);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn safe_json_strings() {
        let mut s = String::new();
        quoted(&mut s, "a\"\\\n仓库\x1b");
        assert_eq!(s, r#""a\"\\\u000a仓库\u001b""#);
    }
}
