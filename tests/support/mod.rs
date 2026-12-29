//! Bound every wait, drain both output streams and reap only children we own.
use std::{
    fs::File,
    io::{self, Read},
    net::TcpListener,
    os::fd::{AsRawFd, FromRawFd},
    process::{Child, Command, ExitStatus},
    ptr,
    sync::{
        Mutex,
        mpsc::{self, Receiver},
    },
    thread,
    time::{Duration, Instant},
};

const TIMEOUT: Duration = Duration::from_secs(5);

// Darwin's socket() and openpty() initially create inheritable descriptors.
// Serialize that short window with spawn, never the actual test workloads.
static EXEC: Mutex<()> = Mutex::new(());

pub fn spawn(command: &mut Command) -> Child {
    let _guard = EXEC.lock().unwrap();
    command.spawn().unwrap()
}

pub struct Process {
    pub child: Child,
    output: Receiver<Vec<u8>>,
    pending: Vec<u8>,
}

impl Process {
    pub fn spawn(mut command: Command) -> Self {
        let (mut reader, child) = {
            let _guard = EXEC.lock().unwrap();
            let (reader, writer) = io::pipe().unwrap();
            let child = command
                .stdout(writer.try_clone().unwrap())
                .stderr(writer)
                .spawn()
                .unwrap();
            (reader, child)
        };
        let (tx, output) = mpsc::channel();
        thread::spawn(move || {
            let mut buf = [0; 4096];
            while let Ok(n) = reader.read(&mut buf) {
                if n == 0 || tx.send(buf[..n].to_vec()).is_err() {
                    break;
                }
            }
        });
        Self {
            child,
            output,
            pending: Vec::new(),
        }
    }

    pub fn id(&self) -> u32 {
        self.child.id()
    }

    pub fn assert_running(&mut self) {
        assert_eq!(self.child.try_wait().unwrap(), None, "child exited early");
    }

    pub fn until(&mut self, end: &[u8]) -> String {
        let deadline = Instant::now() + TIMEOUT;
        loop {
            if let Some(n) = self.pending.windows(end.len()).position(|s| s == end) {
                return String::from_utf8(self.pending.drain(..n + end.len()).collect()).unwrap();
            }
            let chunk = self
                .output
                .recv_timeout(deadline.saturating_duration_since(Instant::now()))
                .unwrap_or_else(|err| {
                    panic!(
                        "Waiting for {:?}: {err}. Received: {}",
                        String::from_utf8_lossy(end),
                        String::from_utf8_lossy(&self.pending)
                    )
                });
            self.pending.extend(chunk);
        }
    }

    pub fn port(&mut self) -> u16 {
        let line = self.until(b"\n");
        line.trim()
            .parse()
            .unwrap_or_else(|_| panic!("Unexpected server output: {line}"))
    }

    pub fn wait(&mut self) -> ExitStatus {
        let deadline = Instant::now() + TIMEOUT;
        loop {
            if let Some(status) = self.child.try_wait().unwrap() {
                return status;
            }
            assert!(Instant::now() < deadline, "child did not exit in time");
            thread::sleep(Duration::from_millis(5));
        }
    }

    pub fn finish(mut self, success: bool) -> String {
        let status = self.wait();
        let deadline = Instant::now() + TIMEOUT;
        loop {
            match self
                .output
                .recv_timeout(deadline.saturating_duration_since(Instant::now()))
            {
                Ok(chunk) => self.pending.extend(chunk),
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
                Err(mpsc::RecvTimeoutError::Timeout) => panic!("output pipe remained open"),
            }
        }
        let text = String::from_utf8(std::mem::take(&mut self.pending)).unwrap();
        assert!(status.code().is_some(), "{status}: {text}");
        assert_eq!(status.success(), success, "{status}: {text}");
        text
    }
}

impl Drop for Process {
    fn drop(&mut self) {
        if let Ok(None) = self.child.try_wait() {
            let _ = self.child.kill();
        }
        let _ = self.child.wait();
    }
}

// The standard library doesn't expose pseudo-terminals or the interval
// between bind() and listen(). Keep the Darwin calls local to these tests.
unsafe extern "C" {
    fn openpty(
        master: *mut i32,
        slave: *mut i32,
        name: *mut u8,
        termios: *mut (),
        winsize: *mut (),
    ) -> i32;
    fn socket(domain: i32, kind: i32, protocol: i32) -> i32;
    fn bind(fd: i32, address: *const u8, size: u32) -> i32;
    fn listen(fd: i32, backlog: i32) -> i32;
}

pub fn terminal() -> (File, File) {
    let _guard = EXEC.lock().unwrap();
    let (mut master, mut slave) = (-1, -1);
    // SAFETY: openpty initializes two independently owned descriptors on success.
    unsafe {
        assert_eq!(
            openpty(
                &mut master,
                &mut slave,
                ptr::null_mut(),
                ptr::null_mut(),
                ptr::null_mut()
            ),
            0
        );
        let master = File::from_raw_fd(master);
        let slave = File::from_raw_fd(slave);
        // Rust's try_clone marks both new descriptors close-on-exec.
        (master.try_clone().unwrap(), slave.try_clone().unwrap())
    }
}

pub fn bound_tcp() -> TcpListener {
    let _guard = EXEC.lock().unwrap();
    const AF_INET: u8 = 2;
    const SOCK_STREAM: i32 = 1;
    // Darwin sockaddr_in: length, family, port 0, 127.0.0.1 and zero padding.
    let address = [16, AF_INET, 0, 0, 127, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0];
    // SAFETY: socket returns a fresh descriptor. bind only reads address
    // for the supplied length, while the RAII owner keeps the socket alive.
    unsafe {
        let fd = socket(AF_INET.into(), SOCK_STREAM, 0);
        assert!(fd >= 0);
        let sock = TcpListener::from_raw_fd(fd);
        assert_eq!(bind(fd, address.as_ptr(), address.len() as u32), 0);
        sock.try_clone().unwrap()
    }
}

pub fn start_listening(sock: &TcpListener) {
    // SAFETY: the borrowed listener owns the bound socket throughout the call.
    assert_eq!(unsafe { listen(sock.as_raw_fd(), 8) }, 0);
}
