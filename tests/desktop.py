"""Exercise native components and, optionally, profile our own app in a logged-in session."""
from contextlib import contextmanager
import json
import os
from pathlib import Path
import plistlib
import select
import shutil
from statistics import median
import subprocess as sp
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
APP = ROOT / "dist" / "PortCat.app"
EXEC = Path("Contents/MacOS/PortCat")
CHECK = ROOT / "target/check/release/portcat"


@contextmanager
def owned(*args, **kwargs):
    with sp.Popen(args, **kwargs) as proc:
        try:
            yield proc
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=5)


def ui_checks(pid):
    sp.run([str(CHECK), "--check-ui"], check=True, timeout=25,
           env={**os.environ, "PORTCAT_TEST_PID": str(pid)})


def stats(pid):
    return json.loads(sp.check_output(["target/memory", str(pid)]))


def test_bundle(directory, name, executable=None):
    # Keep snapshots of test listeners out of any installed widget. Never
    # register an extra handler for the production URL scheme.
    bundle = Path(directory) / f"{name}.app"
    shutil.copytree(APP, bundle)
    info_path = bundle / "Contents/Info.plist"
    info = plistlib.loads(info_path.read_bytes())
    info["CFBundleIdentifier"] = "dev.portcat." + name.lower()
    info.pop("CFBundleURLTypes")
    shutil.rmtree(bundle / "Contents/PlugIns")
    info_path.write_bytes(plistlib.dumps(info))
    if executable:
        shutil.copy2(executable, bundle / EXEC)
    sp.run(["codesign", "-f", "-s", "-", str(bundle)], check=True)
    return bundle, info


def measure_release(directory):
    sp.run(["xcrun", "clang", "-O2", "tests/memory.c", "-framework", "CoreGraphics",
            "-o", "target/memory"], check=True)
    sp.run(["target/memory"], check=True)
    bundle, info = test_bundle(directory, "PortCatProfile")
    env = {**os.environ, **info.get("LSEnvironment", {})}
    runs = max(1, int(os.environ.get("PC_RUNS", "1")))
    samples = {"Menu only": [], "Open on launch": []}
    for _ in range(runs):
        for description, args in (("Menu only", ["--menu"]), ("Open on launch", [])):
            with owned(str(bundle / EXEC), *args, env=env) as proc:
                time.sleep(1.0)
                initial = stats(proc.pid)
                time.sleep(4.5)
                last = stats(proc.pid)
                row = (last["physical"] / 2**20, last["rss"] / 2**20, last["peak"] / 2**20,
                       (last["cpu_ns"] - initial["cpu_ns"]) / 1e6)
                samples[description].append(row)
                print(f"{description:16}  footprint {row[0]:.2f} MiB  "
                      f"RSS {row[1]:.2f} MiB  peak {row[2]:.2f} MiB  "
                      f"CPU {row[3]:.1f} ms over 4.5s", flush=True)
    if runs > 1:
        for title, series in samples.items():
            physical, rss, peak, cpu = map(median, zip(*series))
            print(f"{title} median of {runs}: footprint {physical:.2f} MiB, "
                  f"RSS {rss:.2f} MiB, peak {peak:.2f} MiB, CPU {cpu:.1f} ms", flush=True)


def lifecycle(directory):
    bundle, info = test_bundle(directory, "PortCatCheck", CHECK)
    env = {"PC_CYCLES": "3", "PC_SETTLE": "5", **os.environ, **info["LSEnvironment"]}
    sp.run([str(bundle / EXEC), "--lifecycle"], check=True, env=env, timeout=90)
    print("Checking widget link and quit on dismiss", flush=True)
    # A timeout or fallback exit code indicates that on-demand mode didn't quit.
    try:
        sp.run([str(bundle / EXEC), "--lifecycle"], check=True, timeout=10,
               env={**env, "PC_CYCLES": "1", "PC_ONCE": "1"})
    finally:
        suite = info["CFBundleIdentifier"] + ".widget-feed"
        sp.run(["defaults", "delete", suite, "sample"], stdout=sp.DEVNULL, stderr=sp.DEVNULL)


def main():
    sp.run(["cargo", "build", "--release", "--locked", "--offline", "--features",
            "ui-check", "--target-dir", "target/check"], check=True)
    with tempfile.TemporaryDirectory(dir=ROOT / "target") as tmp:
        project = Path(tmp) / "portcat-test"
        project.mkdir()
        with owned(sys.executable, "-u", "-m", "http.server", "0", "--bind", "127.0.0.1",
                   cwd=project, stdout=sp.PIPE, stderr=sp.STDOUT, text=True) as server:
            if not select.select([server.stdout], [], [], 5)[0] or "port " not in server.stdout.readline():
                raise RuntimeError("Loopback test server did not start")
            ui_checks(server.pid)
            if "--profile" in sys.argv:
                measure_release(tmp)
                lifecycle(tmp)


if __name__ == "__main__":
    try:
        main()
    except sp.CalledProcessError as error:
        if error.returncode == 2 and error.cmd[0] == "target/memory":
            sys.exit(2)
        raise
