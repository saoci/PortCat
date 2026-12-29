"""Check real IPC from a dedicated app into an independently sandboxed reader."""
from pathlib import Path
import os
import plistlib
import re
import select
import shutil
import subprocess as sp
import sys
import tempfile
from desktop import owned, ROOT, EXEC

ID = "dev.portcat.widget-test"
SUITE = ID + ".widget-feed"


def app(folder, name, identifier, executable, entitled=False, sandbox=False):
    path = folder / (name + ".app")
    binary = path / EXEC
    binary.parent.mkdir(parents=True)
    info = plistlib.loads(Path("resources/Info.plist").read_bytes())
    info.update(CFBundleIdentifier=identifier, CFBundleDisplayName=name, CFBundleName=name)
    info.pop("CFBundleURLTypes")
    (path / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    shutil.copy2(executable, binary)
    cmd = ["codesign", "-f", "-s", "-", "--timestamp=none"]
    if sandbox:
        ent = plistlib.loads(Path("widget/Widget.entitlements").read_bytes())
        key = "com.apple.security.temporary-exception.shared-preference.read-only"
        assert ent[key] == ["dev.portcat.macos.widget-feed"]
        if entitled:
            ent[key] = [SUITE]
        else:
            del ent[key]
        file = folder / (name + ".entitlements")
        file.write_bytes(plistlib.dumps(ent))
        cmd += ["--entitlements", file]
    sp.run([*cmd, path], check=True)
    return str(binary)


def main():
    os.chdir(ROOT)
    with tempfile.TemporaryDirectory(dir=ROOT / "target") as tmp:
        folder = Path(tmp)
        reader = folder / "read"
        sp.run(["xcrun", "swiftc", "-application-extension", "-warnings-as-errors",
                "-parse-as-library", "widget/Feed.swift", "tests/WidgetFeedCheck.swift",
                "-o", reader], check=True)
        host = app(folder, "Host", ID, "target/release/portcat")
        check = app(folder, "Reader", ID + ".reader", reader, entitled=True, sandbox=True)
        denied = app(folder, "Control", ID + ".control", reader, sandbox=True)
        project = folder / "portcat-widget-check"
        project.mkdir()
        # Remove only our single test value, never real PortCat preferences.
        def clear():
            sp.run(["defaults", "delete", SUITE, "sample"], stdout=sp.DEVNULL, stderr=sp.DEVNULL)

        clear()
        try:
            sp.run([check, "0", "empty"], check=True, timeout=8)
            with owned(sys.executable, "-u", "-m", "http.server", "0", "--bind", "127.0.0.1",
                       cwd=project, stdout=sp.PIPE, stderr=sp.STDOUT, text=True) as service:
                assert select.select([service.stdout], [], [], 5)[0]
                port = re.search(r"port (\d+)", service.stdout.readline()).group(1)
                with owned(host, "--menu") as menu:
                    # Let AppKit register the on-demand listener.
                    try:
                        menu.wait(timeout=1)
                        raise RuntimeError("Menu bar exited unexpectedly")
                    except sp.TimeoutExpired:
                        pass
                    sp.run([check, port, "fresh"], check=True, timeout=8)
                    sp.run([denied, port, "unentitled"], check=True, timeout=8)
                sp.run([check, port, "cached"], check=True, timeout=8)
        finally:
            clear()


if __name__ == "__main__":
    main()
