//! Policy shared by the menu bar and CLI. No background workers or runtime.
#![no_std]
extern crate alloc;

mod classify;
pub use classify::{Kind, classify, uses_args};

use alloc::{format, string::String, vec::Vec};

/// A port alone is not an identity. PIDs and port numbers can both be recycled.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Identity {
    pub pid: i32,
    pub started: u64,
    pub port: u16,
}

#[derive(Debug)]
pub struct Service {
    pub key: Identity,
    pub name: String,
    pub process: String,
    pub cwd: String,
    pub kind: Kind,
    pub endpoint: String,
    pub ticks: u64,
    pub footprint: u64,
    pub cpu_tenths: Option<u32>,
    pub stoppable: bool,
}

impl Service {
    pub fn runtime(&self) -> &str {
        if self.kind.label.is_empty() {
            &self.process
        } else {
            self.kind.label
        }
    }

    pub fn matches(&self, query: &str) -> bool {
        query.split_whitespace().all(|term| {
            // A single "1" should not select every loopback service.
            if term.as_bytes().iter().all(u8::is_ascii_digit) {
                return term.parse::<i32>().ok() == Some(self.key.pid)
                    || self
                        .endpoint
                        .rsplit(':')
                        .next()
                        .is_some_and(|port| port.contains(term));
            }
            [
                self.name.as_str(),
                &self.process,
                &self.cwd,
                self.runtime(),
                &self.endpoint,
            ]
            .iter()
            .any(|s| contains_folded(s, term))
        })
    }
}

fn contains_folded(haystack: &str, needle: &str) -> bool {
    !needle.is_empty()
        && haystack
            .as_bytes()
            .windows(needle.len())
            .any(|window| window.eq_ignore_ascii_case(needle.as_bytes()))
}

pub fn endpoint(host: &str, port: u16, kind: Kind) -> String {
    let scheme = if kind.tls {
        "https://"
    } else if kind.web {
        "http://"
    } else {
        ""
    };
    // Use literal loopback addresses for wildcard sockets, including v6-only services.
    match host {
        "0.0.0.0" => format!("{scheme}127.0.0.1:{port}"),
        "::" => format!("{scheme}[::1]:{port}"),
        ip if ip.contains(':') => format!("{scheme}[{ip}]:{port}"),
        _ => format!("{scheme}{host}:{port}"),
    }
}

#[derive(Debug, Default)]
pub struct Snapshot {
    pub at: u64,
    pub rows: Vec<Service>,
}

#[derive(Default, Debug, PartialEq)]
pub struct Totals {
    pub footprint: u64,
    pub cpu_tenths: Option<u32>,
}

impl Snapshot {
    /// Choose the default view from the whole snapshot, before any search.
    /// Explicit CLI filters keep their usual meaning even without dev ports.
    pub fn has_dev(&self) -> bool {
        self.rows.iter().any(|row| row.kind.dev)
    }

    /// Both clocks are Mach absolute time ticks. One fully utilized core is 100%.
    pub fn sample(&mut self, previous: &Self) {
        let elapsed = self.at.saturating_sub(previous.at);
        if elapsed == 0 {
            return;
        }
        for row in &mut self.rows {
            if let Some(old) = previous
                .rows
                .iter()
                .find(|r| r.key.pid == row.key.pid && r.key.started == row.key.started)
                && let Some(delta) = row.ticks.checked_sub(old.ticks)
            {
                row.cpu_tenths = Some((delta as f64 * 1000.0 / elapsed as f64 + 0.5) as u32);
            }
        }
    }

    /// A single process may expose many ports. Count its resources only once.
    pub fn select(&self, dev_only: bool, query: &str, mut visit: impl FnMut(&Service)) -> Totals {
        let mut seen = Vec::new();
        let mut sum = Totals::default();
        for row in &self.rows {
            if (dev_only && !row.kind.dev) || !row.matches(query) {
                continue;
            }
            visit(row);
            if !seen.contains(&row.key.pid) {
                seen.push(row.key.pid);
                sum.footprint += row.footprint;
                if let Some(cpu) = row.cpu_tenths {
                    *sum.cpu_tenths.get_or_insert(0) += cpu;
                }
            }
        }
        sum
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec;

    fn server(pid: i32, port: u16) -> Service {
        let kind = classify("node", "/bin/node", b"node\0vite\0", port);
        Service {
            key: Identity {
                pid,
                started: 42,
                port,
            },
            name: "Studio-Web".into(),
            process: "node".into(),
            cwd: "/Users/me/博客".into(),
            kind,
            endpoint: endpoint("127.0.0.1", port, kind),
            ticks: 800,
            footprint: 1200,
            cpu_tenths: None,
            stoppable: true,
        }
    }

    #[test]
    fn default_scope_follows_available_ports_not_search_results() {
        let mut ports = Snapshot::default();
        assert!(!ports.has_dev());
        let mut other = server(10, 54321);
        other.kind = classify("sql", "", b"", 54321);
        ports.rows.push(other);
        assert!(!ports.has_dev());
        assert_eq!(ports.select(true, "", |_| {}), Totals::default());
        ports.rows.push(server(11, 5173));
        assert!(ports.has_dev());
        assert_eq!(ports.select(true, "54321", |_| {}), Totals::default());
        assert!(ports.has_dev());
        ports.rows.pop();
        assert!(!ports.has_dev());
    }

    #[test]
    fn local_endpoints() {
        let http = server(20, 5173).kind;
        assert_eq!(endpoint("::", 5173, http), "http://[::1]:5173");
        assert_eq!(endpoint("::1", 5173, http), "http://[::1]:5173");
        assert_eq!(endpoint("0.0.0.0", 3000, http), "http://127.0.0.1:3000");
        assert_eq!(endpoint("127.0.0.2", 8080, http), "http://127.0.0.2:8080");
        let db = classify("postgres", "", b"", 5432);
        assert_eq!(endpoint("::1", 5432, db), "[::1]:5432");
    }

    #[test]
    fn search_project_pid_folder_port_and_runtime() {
        let s = server(1234, 5173);
        for query in [
            " ",
            "博客",
            "STUdio Vite",
            "1234",
            "node",
            ":517",
            "5173 博客",
        ] {
            assert!(s.matches(query), "{query}");
        }
        assert!(!s.matches("vite 8080"));
        assert!(!s.matches("127"));
        assert!(s.matches("127.0.0.1"));
        assert!(s.matches("51"));
    }

    #[test]
    fn account_for_each_pid_once_even_when_filtered() {
        let before = Snapshot {
            at: 1,
            rows: vec![server(11, 3000)],
        };
        let mut after = Snapshot {
            at: 1001,
            rows: vec![server(11, 3000), server(11, 3001), server(22, 8080)],
        };
        after.rows[0].ticks += 45;
        after.rows[1].ticks += 45;
        after.sample(&before);
        assert_eq!(after.rows[2].cpu_tenths, None);
        assert_eq!(
            after.select(true, "", |_| {}),
            Totals {
                footprint: 2400,
                cpu_tenths: Some(45)
            }
        );
        assert_eq!(after.select(false, "3001", |_| {}).footprint, 1200);
        after.rows[2].kind = classify("Other", "", b"", 30566);
        assert_eq!(after.select(true, "", |_| {}).footprint, 1200);
    }

    #[test]
    fn never_use_an_old_pid_as_a_cpu_baseline() {
        let before = Snapshot {
            at: 1,
            rows: vec![server(11, 3000)],
        };
        let mut after = Snapshot {
            at: 99,
            rows: vec![server(11, 3000)],
        };
        after.rows[0].key.started += 1;
        after.sample(&before);
        assert_eq!(after.rows[0].cpu_tenths, None);
    }
}
