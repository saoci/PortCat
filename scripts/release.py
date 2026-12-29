"""Prepare local downloads or assemble the two verified macOS builds in CI."""
import argparse
import hashlib
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess as sp
import tempfile


def app_version(plist):
    version = plistlib.loads(plist.read_bytes())["CFBundleShortVersionString"]
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        raise ValueError("Expected a numeric app version")
    return version


def check_tag(tag, version):
    if tag != f"v{version}":
        raise ValueError(f"Expected tag v{version}, got {tag!r}")
    notes = Path("docs/releases") / f"{tag}.md"
    if not notes.read_text(encoding="utf-8").strip():
        raise ValueError(f"Empty release notes in {notes}")
    return notes


def stage_packages(source, stage, version, architectures):
    packages = [f"PortCat-{arch}.{ext}" for arch in architectures for ext in ("dmg", "zip")]
    packages.append("PortCat-source.zip")
    lines = []
    for src in packages:
        name = src.replace("PortCat-", f"PortCat-{version}-", 1)
        dest = stage / name
        shutil.copyfile(source / src, dest)
        digest = hashlib.sha256(dest.read_bytes()).hexdigest()
        checksum = (source / (src + ".sha256")).read_text().strip()
        if not dest.stat().st_size or checksum != f"{digest}  {src}":
            raise ValueError(f"Invalid archive or checksum for {src}")
        lines.append(f"{digest}  {name}\n")
    (stage / "SHA256SUMS.txt").write_text("".join(lines))


def prepare(source, version, architectures, preview=False):
    output = Path("dist/github")
    assets = output / f"v{version}"
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output) as tmp:
        stage = Path(tmp) / "files"
        stage.mkdir()
        stage_packages(source, stage, version, architectures)
        sp.run(["shasum", "-a", "256", "-c", "SHA256SUMS.txt"], cwd=stage, check=True)
        if preview:
            card = Path(tmp) / "social-preview.png"
            tool = Path(tmp) / "preview"
            sp.run(["xcrun", "swiftc", "-parse-as-library", "-warnings-as-errors",
                    "scripts/SocialPreview.swift", "-o", tool], check=True)
            sp.run([tool, card], check=True)
            card.replace(output / card.name)
            print(f"Repository social preview: {output / card.name}")
        assets.mkdir(exist_ok=True)
        for file in stage.iterdir():
            file.replace(assets / file.name)
    print(f"Prepared downloads in {assets}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check-tag", help="validate a pushed tag and its release notes")
    mode.add_argument("--from-artifacts", type=Path, help="combine verified arm64 and x86_64 archives")
    args = parser.parse_args()
    version = app_version(Path("resources/Info.plist"))
    if args.check_tag is not None:
        print(f"Release notes: {check_tag(args.check_tag, version)}")
    elif args.from_artifacts:
        prepare(args.from_artifacts, version, ("arm64", "x86_64"))
    else:
        dist = Path("dist")
        built = app_version(dist / "PortCat.app/Contents/Info.plist")
        print(f"Release notes: {check_tag('v' + built, version)}")
        prepare(dist, version, (platform.machine(),), preview=True)


if __name__ == "__main__":
    main()
