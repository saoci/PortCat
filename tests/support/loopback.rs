//! A separate process so PortCat discovers a real listener, project and PID.
//! This test-only Cargo example never enters the application bundle.
use std::fs::File;
use std::io::{self, Read, Write};
use std::net::{Ipv4Addr, TcpListener};
use std::time::{Duration, Instant};

const LOCAL: Ipv4Addr = Ipv4Addr::LOCALHOST;

fn announce(listener: &TcpListener) -> io::Result<()> {
    println!("{}", listener.local_addr()?.port());
    io::stdout().flush()
}

fn http() -> io::Result<()> {
    // Like a Rust development server, use a free known HTTP port. Binding
    // reserves it atomically. Never probe or displace an existing service.
    let ports = (8000..=8010)
        .chain(8080..=8090)
        .chain(5173..=5180)
        .chain(3000..=3010);
    let listener = ports
        .filter_map(|port| TcpListener::bind((LOCAL, port)).ok())
        .next()
        .ok_or_else(|| io::Error::new(io::ErrorKind::AddrInUse, "no free HTTP test port"))?;
    announce(&listener)?;
    for client in listener.incoming() {
        let mut client = client?;
        client.set_read_timeout(Some(Duration::from_secs(1)))?;
        if let Ok(1..) = client.read(&mut [0; 1024]) {
            let _ = client.write_all(b"HTTP/1.0 200 OK\r\nContent-Length: 7\r\n\r\nPortCat");
        }
    }
    Ok(())
}

fn main() -> io::Result<()> {
    match std::env::args().nth(1).as_deref() {
        Some("http") => http(),
        Some("busy") => {
            let listener = TcpListener::bind((LOCAL, 0))?;
            announce(&listener)?;
            let deadline = Instant::now() + Duration::from_secs(3);
            while Instant::now() < deadline {
                std::hint::spin_loop();
            }
            Ok(())
        }
        Some("close") => {
            let listener = TcpListener::bind((LOCAL, 0))?;
            announce(&listener)?;
            io::stdin().read_line(&mut String::new())?;
            drop(listener);
            println!("closed");
            io::stdout().flush()?;
            io::stdin().read_line(&mut String::new())?;
            Ok(())
        }
        Some("many") => {
            let _files = (0..130)
                .map(|_| File::open("/dev/null"))
                .collect::<io::Result<Vec<_>>>()?;
            let sockets = (0..3)
                .map(|_| TcpListener::bind((LOCAL, 0)))
                .collect::<io::Result<Vec<_>>>()?;
            for listener in &sockets {
                announce(listener)?;
            }
            io::stdin().read_line(&mut String::new())?;
            Ok(())
        }
        _ => Err(io::Error::other("expected http, busy, close or many")),
    }
}
