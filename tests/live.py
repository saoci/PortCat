"""Black-box tests against real sockets. Bind loopback only, never signal strangers."""
import json
import os
from pathlib import Path
import pty
import re
import select
import signal
import socket
import subprocess
import sys
import tempfile
import time
import unittest

BINARY = Path(os.environ.get("PORTCAT", "target/release/portcat")).resolve()


def cli(*args, ok=True):
    p = subprocess.run([str(BINARY), *map(str, args)], stdin=subprocess.DEVNULL,
                       text=True, capture_output=True, timeout=5)
    if ok != (p.returncode == 0):
        raise AssertionError(f"{args} returned {p.returncode} {p.stderr}")
    return p.stdout if ok else p.stderr


def rows(*args):
    return json.loads(cli("list", "--json", *args))


def mine(pid, *args):
    return [s for s in rows(*args) if s["pid"] == pid]


def child(*args, folder=None):
    return subprocess.Popen(args, cwd=folder, text=True, stdout=subprocess.PIPE,
                            stdin=subprocess.DEVNULL, stderr=subprocess.STDOUT)


def reap(p):
    if p.poll() is None:
        p.terminate()
    p.wait(timeout=5)
    p.stdout.close()


class LocalTests(unittest.TestCase):
    def server(self, folder=None):
        p = child(sys.executable, "-u", "-m", "http.server", "0", "--bind",
                  "127.0.0.1", folder=folder)
        self.addCleanup(reap, p)
        self.assertTrue(select.select([p.stdout], [], [], 5)[0])
        line = p.stdout.readline()
        self.assertIn("port ", line)
        port = int(re.search(r"port (\d+)", line).group(1))
        self.assertEqual([s["port"] for s in mine(p.pid)], [port])
        return p, port

    def confirm(self, p, port, answer, before_answer=None):
        # Confirm only an unambiguous socket on our test child.
        self.assertIsNone(p.poll())
        self.assertEqual([s["pid"] for s in rows() if s["port"] == port], [p.pid])
        master, slave = pty.openpty()
        try:
            with subprocess.Popen([str(BINARY), "stop", str(port)], stdin=slave,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE) as cmd:
                try:
                    prompt = b""
                    deadline = time.monotonic() + 5
                    while b"[y/N]" not in prompt:
                        self.assertTrue(select.select([cmd.stderr], [], [],
                                        max(0, deadline - time.monotonic()))[0])
                        data = os.read(cmd.stderr.fileno(), 4096)
                        self.assertTrue(data, prompt)
                        prompt += data
                    self.assertIn(f"(PID {p.pid})".encode(), prompt)
                    if before_answer:
                        before_answer()
                    os.write(master, answer + b"\n")
                    msg, err = cmd.communicate(timeout=5)
                    return cmd.returncode, msg + err
                finally:
                    if cmd.poll() is None:
                        cmd.terminate()
        finally:
            os.close(master)
            os.close(slave)

    def test_cli_and_project(self):
        with tempfile.TemporaryDirectory(prefix='portcat "临时" ') as tmp:
            p, port = self.server(tmp)
            result = mine(p.pid, "--dev", "临时")
            self.assertEqual(len(result), 1)
            service = result[0]
            self.assertEqual(service["runtime"], "Python")
            self.assertEqual(Path(service["cwd"]).resolve(), Path(tmp).resolve())
            self.assertEqual(service["name"], Path(tmp).name)
            self.assertEqual(service["address"], f"http://127.0.0.1:{port}")
            self.assertGreater(service["memory_bytes"], 0)
            self.assertIn(f"PID {p.pid}", cli("info", port))
            self.assertIn(str(port), cli("list", "--dev", str(p.pid)))
            self.assertNotIn("临时", cli("list", "wrongword 临时"))
            self.assertIn("terminal", cli("stop", port, ok=False))
            self.assertIsNone(p.poll())

    def test_listener_state_dupes_and_udp(self):
        with socket.socket() as a, socket.socket(type=socket.SOCK_DGRAM) as udp:
            udp.bind(("127.0.0.1", 0))
            a.bind(("127.0.0.1", 0))
            port = a.getsockname()[1]
            self.assertFalse(mine(os.getpid()))
            a.listen()
            with a.dup(), socket.create_connection(a.getsockname()), a.accept()[0]:
                self.assertEqual([s["port"] for s in mine(os.getpid())], [port])
            self.assertIn("protected", cli("stop", port, ok=False))
        self.assertFalse(mine(os.getpid()))

    def test_cancel_then_confirm_only_own_process(self):
        p, port = self.server()
        result, msg = self.confirm(p, port, b"n")
        self.assertNotEqual(result, 0, msg)
        self.assertIsNone(p.poll())
        result, msg = self.confirm(p, port, b"y")
        self.assertEqual(result, 0, msg)
        self.assertEqual(p.wait(timeout=5), -signal.SIGTERM)
        self.assertFalse(mine(p.pid))

    def test_disappeared_service(self):
        p, port = self.server()
        result, msg = self.confirm(p, port, b"y", before_answer=lambda: reap(p))
        self.assertNotEqual(result, 0)
        self.assertIn(b"changed", msg)

    def test_stop_refuses_closed_socket_on_still_running_process(self):
        # The process remains alive, with the same user, name and start time.
        # Only the original listener disappears while the prompt is up.
        code = """
import socket, sys, time
with socket.socket() as s:
    s.bind(("127.0.0.1", 0))
    s.listen()
    print(s.getsockname()[1])
    sys.stdin.readline()
print("closed")
time.sleep(20)
"""
        p = subprocess.Popen([sys.executable, "-u", "-c", code], stdin=subprocess.PIPE,
                             stdout=subprocess.PIPE, text=True)
        self.addCleanup(reap, p)
        self.addCleanup(p.stdin.close)
        self.assertTrue(select.select([p.stdout], [], [], 5)[0])
        port = int(p.stdout.readline())

        def close_socket():
            p.stdin.write("close\n")
            p.stdin.flush()
            self.assertTrue(select.select([p.stdout], [], [], 5)[0])
            self.assertEqual(p.stdout.readline().strip(), "closed")

        result, msg = self.confirm(p, port, b"y", before_answer=close_socket)
        self.assertNotEqual(result, 0)
        self.assertIn(b"changed", msg)
        self.assertIsNone(p.poll())

    def test_cpu_samples_one_active_thread(self):
        # A mistaken conversion between Mach ticks and nanoseconds makes
        # this value thousands of percent on Apple Silicon.
        code = """
import socket, time
with socket.socket() as s:
    s.bind(("127.0.0.1", 0))
    s.listen()
    print(s.getsockname()[1])
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline:
        pass
"""
        p = child(sys.executable, "-u", "-c", code)
        self.addCleanup(reap, p)
        self.assertTrue(select.select([p.stdout], [], [], 5)[0])
        port = int(p.stdout.readline())
        details = cli("info", port)
        self.assertIn(f"PID {p.pid}", details)
        cpu = re.search(r"CPU\s+(\d+\.\d+)%", details)
        self.assertIsNotNone(cpu)
        self.assertGreater(float(cpu.group(1)), 0)
        self.assertLess(float(cpu.group(1)), 200)

    def test_shared_port_is_ambiguous(self):
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            sock.listen()
            p = subprocess.Popen([sys.executable, "-c", "import time;time.sleep(20)"],
                                 pass_fds=(sock.fileno(),), stdout=subprocess.PIPE, text=True)
            try:
                port = sock.getsockname()[1]
                owners = {s["pid"] for s in rows() if s["port"] == port}
                self.assertEqual(owners, {os.getpid(), p.pid})
                for command in ("open", "stop"):
                    self.assertIn("More than one", cli(command, port, ok=False))
                self.assertIsNone(p.poll())
            finally:
                reap(p)

    def test_watch_follows_start_and_exit(self):
        with tempfile.TemporaryDirectory(prefix="portcat-live-") as folder:
            watch = child(str(BINARY), "watch", "--dev", Path(folder).name)
            self.addCleanup(reap, watch)

            def sample():
                self.assertTrue(select.select([watch.stdout], [], [], 5)[0])
                return os.read(watch.stdout.fileno(), 4096).decode()

            self.assertIn("No matching services", sample())
            p, port = self.server(folder)
            self.assertIn(str(port), sample())
            reap(p)
            self.assertIn("No matching services", sample())

    def test_many_fds_and_multiple_ports(self):
        code = """
import os,socket,time
files = [open(os.devnull, 'rb') for _ in range(130)]
socks = [socket.socket() for _ in range(3)]
for s in socks:
    s.bind(('127.0.0.1',0))
    s.listen()
print(*[s.getsockname()[1] for s in socks])
time.sleep(30)
"""
        p = child(sys.executable, "-u", "-c", code)
        self.addCleanup(reap, p)
        self.assertTrue(select.select([p.stdout], [], [], 5)[0])
        ports = [int(x) for x in p.stdout.readline().split()]
        self.assertEqual(len(ports), 3)
        self.assertEqual(sorted(ports), sorted(s["port"] for s in mine(p.pid)))

    def test_bad_input(self):
        self.assertIn("PortCat", cli("--version"))
        for args in [("info",), ("stop", "-1"), ("open", "65536"), ("stop", "0"),
                     ("list", "--oops"), ("watch", "--json")]:
            self.assertTrue(cli(*args, ok=False))


if __name__ == "__main__":
    unittest.main(verbosity=2)
