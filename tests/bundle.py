"""Check the installable app, its icon and the extension without launching a GUI."""
from pathlib import Path
import json
import platform
import plistlib
import struct
import subprocess as sp
import sys
import tempfile


def png_size(path):
    raw = path.read_bytes()
    assert raw[:8] == b"\x89PNG\r\n\x1a\n"
    return struct.unpack_from(">II", raw, 16)


def check(app):
    contents = app / "Contents"
    host = plistlib.loads((contents / "Info.plist").read_bytes())
    assert host["CFBundleIdentifier"] == "dev.portcat.macos"
    assert host["CFBundleURLTypes"][0]["CFBundleURLSchemes"] == ["portcat"]
    metadata = json.loads(sp.check_output([
        "cargo", "metadata", "--no-deps", "--locked", "--offline", "--format-version=1"
    ]))
    version = metadata["packages"][0]["version"]
    assert host["CFBundleShortVersionString"] == version
    executable = contents / "MacOS" / host["CFBundleExecutable"]
    assert sp.check_output([executable, "--version"], text=True).strip() == f"PortCat {version}"
    assert (contents / "Resources/LICENSE.txt").read_bytes() == Path("LICENSE").read_bytes()
    icon = contents / "Resources" / host["CFBundleIconFile"]
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp) / "test.iconset"
        sp.run(["iconutil", "--convert", "iconset", icon, "--output", folder], check=True)
        for points in (16, 32, 128, 256, 512):
            for scale, suffix in ((1, ""), (2, "@2x")):
                image = folder / f"icon_{points}x{points}{suffix}.png"
                assert png_size(image) == (points * scale, points * scale), image
    widget = contents / "PlugIns/PortCatWidget.appex"
    sp.run(["codesign", "--verify", "--strict", widget], check=True)
    info = plistlib.loads((widget / "Contents/Info.plist").read_bytes())
    assert info["CFBundleIdentifier"] == host["CFBundleIdentifier"] + ".widget"
    assert info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
    for key in ("CFBundleShortVersionString", "CFBundleVersion", "LSMinimumSystemVersion"):
        assert host[key] == info[key], key
    entitlements = sp.check_output(["codesign", "-d", "--entitlements", "-", "--xml", widget],
                                   stderr=sp.DEVNULL)
    assert plistlib.loads(entitlements) == {
        "com.apple.security.app-sandbox": True,
        "com.apple.security.temporary-exception.shared-preference.read-only": [
            host["CFBundleIdentifier"] + ".widget-feed"
        ]
    }
    binary = widget / "Contents/MacOS" / info["CFBundleExecutable"]
    for path in (executable, binary):
        assert sp.check_output(["lipo", "-archs", path], text=True).split() == [platform.machine()]
    symbols = sp.check_output(["nm", "-gu", binary]).split()
    assert b"_NSExtensionMain" in symbols
    assert png_size(widget / "Contents/Resources/PortCatMark.png") == (64, 64)
    print(f"Verified PortCat {version}, architecture, license, 10 icon sizes, WidgetKit and sandbox.")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
