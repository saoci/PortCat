//! Black-box tests against the real app or the extracted ZIP. No external services.
mod support;

use std::{
    env,
    fs::{self, File},
    io::{Read, Write},
    net::{Ipv4Addr, TcpStream, UdpSocket},
    os::{fd::OwnedFd, unix::process::ExitStatusExt},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{Mutex, OnceLock},
    time::Duration,
};
use support::{Process, bound_tcp, start_listening, terminal};

const LOCAL: Ipv4Addr = Ipv4Addr::LOCALHOST;
// Two tests own sockets in this test process and inspect all of its ports.
static OWN_SOCKETS: Mutex<()> = Mutex::new(());

struct Project(PathBuf);
impl Project {
    fn new(prefix: &str) -> Self {
        let dir = env::temp_dir().join(format!("{prefix}-{}", std::process::id()));
        fs::create_dir(&dir).unwrap();
        Self(dir)
    }
    fn name(&self) -> &str {
        self.0.file_name().unwrap().to_str().unwrap()
    }
}
impl Drop for Project {
    fn drop(&mut self) {
        let _ = fs::remove_dir(&self.0);
    }
}

fn portcat(args: &[&str]) -> Command {
    let exe = env::var_os("PORTCAT").unwrap_or_else(|| env!("CARGO_BIN_EXE_portcat").into());
    let mut cmd = Command::new(exe);
    cmd.args(args).stdin(Stdio::null());
    cmd
}

fn cli(args: &[&str]) -> String {
    Process::spawn(portcat(args)).finish(true)
}

fn rejected(args: &[&str]) -> String {
    Process::spawn(portcat(args)).finish(false)
}

// macOS plutil accepts JSON. Wrap the root array to get a named, typed key path.
struct Rows(String);
impl Rows {
    fn list(filters: &[&str]) -> Self {
        let json = cli(&[&["list", "--json"][..], filters].concat());
        Self(format!(r#"{{"rows":{json}}}"#))
    }
    fn read(&self, key: &str, kind: &str) -> String {
        let mut proc = support::spawn(
            Command::new("plutil")
                .args(["-extract", key, "raw", "-expect", kind, "-"])
                .stdin(Stdio::piped())
                .stdout(Stdio::piped()),
        );
        proc.stdin
            .take()
            .unwrap()
            .write_all(self.0.as_bytes())
            .unwrap();
        let out = proc.wait_with_output().unwrap();
        assert!(out.status.success(), "invalid JSON field {key} ({kind})");
        String::from_utf8(out.stdout)
            .unwrap()
            .trim_end_matches('\n')
            .to_owned()
    }
    fn count(&self) -> usize {
        self.read("rows", "array").parse().unwrap()
    }
    fn number(&self, i: usize, key: &str) -> u64 {
        self.read(&format!("rows.{i}.{key}"), "integer")
            .parse()
            .unwrap()
    }
    fn string(&self, i: usize, key: &str) -> String {
        self.read(&format!("rows.{i}.{key}"), "string")
    }
}

fn ports(pid: u32) -> Vec<u16> {
    let rows = Rows::list(&[&pid.to_string()]);
    (0..rows.count())
        .filter(|&i| rows.number(i, "pid") == u64::from(pid))
        .map(|i| rows.number(i, "port").try_into().unwrap())
        .collect()
}

fn owners(port: u16) -> Vec<u32> {
    let rows = Rows::list(&[&port.to_string()]);
    let mut pids: Vec<_> = (0..rows.count())
        .filter(|&i| rows.number(i, "port") == u64::from(port))
        .map(|i| rows.number(i, "pid").try_into().unwrap())
        .collect();
    pids.sort_unstable();
    pids
}

fn fixture(mode: &str, folder: &Path) -> Process {
    // A focused 'cargo test --test live' does not build examples by default.
    static SERVER: OnceLock<PathBuf> = OnceLock::new();
    let binary = SERVER.get_or_init(|| {
        let target = Path::new(env!("CARGO_MANIFEST_DIR")).join("target");
        let status = support::spawn(
            Command::new(env!("CARGO"))
                .args([
                    "build",
                    "--locked",
                    "--offline",
                    "--example",
                    "loopback",
                    "--target-dir",
                ])
                .arg(&target),
        )
        .wait()
        .unwrap();
        assert!(status.success());
        target.join("debug/examples/loopback")
    });
    let mut cmd = Command::new(binary);
    cmd.arg(mode).current_dir(folder).stdin(Stdio::piped());
    Process::spawn(cmd)
}

fn server(folder: &Path) -> (Process, u16) {
    let mut child = fixture("http", folder);
    let port = child.port();
    assert_eq!(ports(child.id()), [port]);
    (child, port)
}

// Only answer the real interactive prompt after validating an unambiguous
// test-owned listener and checking that the prompt displays its PID.
fn prompt(owner: &mut Process, port: u16) -> (Process, File) {
    owner.assert_running();
    assert_eq!(owners(port), [owner.id()]);
    let (master, slave) = terminal();
    let mut cmd = portcat(&["stop", &port.to_string()]);
    cmd.stdin(slave);
    let mut stop = Process::spawn(cmd);
    let text = stop.until(b"[y/N]");
    assert!(text.contains(&format!("(PID {})", owner.id())));
    owner.assert_running();
    (stop, master)
}

#[test]
fn cli_and_project() {
    let dir = Project::new("portcat \"临时\"");
    let (mut child, port) = server(&dir.0);
    let rows = Rows::list(&["--dev", "临时"]);
    let ids: Vec<_> = (0..rows.count())
        .filter(|&i| rows.number(i, "pid") == child.id().into())
        .collect();
    assert_eq!(ids.len(), 1);
    let i = ids[0];
    assert_eq!(rows.string(i, "runtime"), "Rust");
    assert_eq!(
        fs::canonicalize(rows.string(i, "cwd")).unwrap(),
        dir.0.canonicalize().unwrap()
    );
    assert_eq!(rows.string(i, "name"), dir.name());
    assert_eq!(
        rows.string(i, "address"),
        format!("http://127.0.0.1:{port}")
    );
    assert!(rows.number(i, "memory_bytes") > 0);
    assert!(cli(&["info", &port.to_string()]).contains(&format!("PID {}", child.id())));
    assert!(cli(&["list", "--dev", &child.id().to_string()]).contains(&port.to_string()));
    assert!(!cli(&["list", "wrongword 临时"]).contains("临时"));
    assert!(rejected(&["stop", &port.to_string()]).contains("terminal"));
    child.assert_running();
    // Confirm the fixture actually speaks HTTP, independently of PortCat's scan.
    let mut client = TcpStream::connect((LOCAL, port)).unwrap();
    client
        .set_read_timeout(Some(Duration::from_secs(5)))
        .unwrap();
    client.write_all(b"GET / HTTP/1.0\r\n\r\n").unwrap();
    let mut response = String::new();
    client.read_to_string(&mut response).unwrap();
    assert!(response.starts_with("HTTP/1.0 200 OK") && response.ends_with("PortCat"));
}

#[test]
fn listener_state_dupes_and_udp() {
    let _guard = OWN_SOCKETS.lock().unwrap();
    let pid = std::process::id();
    {
        let _udp = UdpSocket::bind((LOCAL, 0)).unwrap();
        let socket = bound_tcp();
        let addr = socket.local_addr().unwrap();
        assert!(ports(pid).is_empty());
        start_listening(&socket);
        let _dup = socket.try_clone().unwrap();
        let _client = TcpStream::connect(addr).unwrap();
        let _accepted = socket.accept().unwrap();
        assert_eq!(ports(pid), [addr.port()]);
        assert!(rejected(&["stop", &addr.port().to_string()]).contains("protected"));
    }
    assert!(ports(pid).is_empty());
}

#[test]
fn cancel_then_confirm_only_own_process() {
    let (mut child, port) = server(Path::new("."));
    let (stop, mut tty) = prompt(&mut child, port);
    tty.write_all(b"n\n").unwrap();
    assert!(stop.finish(false).contains("Cancelled"));
    child.assert_running();
    let (stop, mut tty) = prompt(&mut child, port);
    tty.write_all(b"y\n").unwrap();
    assert!(stop.finish(true).contains("SIGTERM sent"));
    assert_eq!(child.wait().signal(), Some(15));
    assert!(ports(child.id()).is_empty());
}

#[test]
fn disappeared_service() {
    let (mut child, port) = server(Path::new("."));
    let (stop, mut tty) = prompt(&mut child, port);
    drop(child);
    tty.write_all(b"y\n").unwrap();
    assert!(stop.finish(false).contains("changed"));
}

#[test]
fn stop_refuses_closed_socket_on_still_running_process() {
    let mut child = fixture("close", Path::new("."));
    let port = child.port();
    let (stop, mut tty) = prompt(&mut child, port);
    child
        .child
        .stdin
        .as_mut()
        .unwrap()
        .write_all(b"close\n")
        .unwrap();
    assert_eq!(child.until(b"\n").trim(), "closed");
    tty.write_all(b"y\n").unwrap();
    assert!(stop.finish(false).contains("changed"));
    child.assert_running();
}

#[test]
fn cpu_samples_one_active_thread() {
    let mut child = fixture("busy", Path::new("."));
    let details = cli(&["info", &child.port().to_string()]);
    assert!(details.contains(&format!("PID {}", child.id())));
    let cpu: f32 = details
        .lines()
        .find_map(|line| line.trim().strip_prefix("CPU"))
        .unwrap()
        .trim()
        .strip_suffix('%')
        .unwrap()
        .parse()
        .unwrap();
    assert!(cpu > 0.0 && cpu < 200.0, "one thread used {cpu}%");
}

#[test]
fn shared_port_is_ambiguous() {
    let _guard = OWN_SOCKETS.lock().unwrap();
    let listener = bound_tcp();
    start_listening(&listener);
    let port = listener.local_addr().unwrap().port();
    let mut sleep = Command::new("/bin/sleep");
    sleep
        .arg("20")
        .stdin(OwnedFd::from(listener.try_clone().unwrap()));
    let mut child = Process::spawn(sleep);
    let mut expected = [std::process::id(), child.id()];
    expected.sort_unstable();
    assert_eq!(owners(port), expected);
    for action in ["open", "stop"] {
        assert!(rejected(&[action, &port.to_string()]).contains("More than one"));
    }
    child.assert_running();
}

#[test]
fn watch_follows_start_and_exit() {
    let dir = Project::new("portcat-live");
    let mut watch = Process::spawn(portcat(&["watch", "--dev", dir.name()]));
    watch.until(b"No matching services.");
    let (child, port) = server(&dir.0);
    let sample = watch.until(dir.name().as_bytes());
    assert!(sample.contains(&port.to_string()));
    drop(child);
    watch.until(b"No matching services.");
}

#[test]
fn many_fds_and_multiple_ports() {
    let mut child = fixture("many", Path::new("."));
    let mut announced = [child.port(), child.port(), child.port()];
    announced.sort_unstable();
    let mut actual = ports(child.id());
    actual.sort_unstable();
    assert_eq!(actual, announced);
}

#[test]
fn bad_input() {
    assert!(cli(&["--version"]).contains("PortCat"));
    for args in [
        &["info"][..],
        &["stop", "-1"],
        &["open", "65536"],
        &["list", "--oops"],
        &["watch", "--json"],
    ] {
        assert!(!rejected(args).is_empty());
    }
}
