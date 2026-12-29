"""Exercise the release gate and manifest independently of GitHub."""
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from scripts.release import check_tag, stage_packages


class ReleaseTests(unittest.TestCase):
    def test_wrong_tag(self):
        for tag in ("v0.2.1", "v0.2.0-rc1", "0.2.0", "v../../notes", ""):
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                check_tag(tag, "0.2.0")

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.source = Path(folder.name)
        self.stage = self.source / "stage"
        self.stage.mkdir()
        self.archs = ("arm64", "x86_64")
        self.files = ["arm64.dmg", "arm64.zip", "x86_64.dmg", "x86_64.zip", "source.zip"]
        # Distinct byte sequences exercise the same sidecar format as shasum.
        for suffix in self.files:
            self.write_pair(suffix, suffix.encode())

    def write_pair(self, suffix, data):
        name = "PortCat-" + suffix
        (self.source / name).write_bytes(data)
        digest = hashlib.sha256(data).hexdigest()
        (self.source / (name + ".sha256")).write_text(f"{digest}  {name}\n")

    def test_both_architectures_and_one_source(self):
        (self.source / "unrelated.txt").write_text("ignore")
        stage_packages(self.source, self.stage, "1.2.3", self.archs)
        names = ["PortCat-1.2.3-" + suffix for suffix in self.files]
        self.assertCountEqual([p.name for p in self.stage.iterdir()], names + ["SHA256SUMS.txt"])
        manifest = (self.stage / "SHA256SUMS.txt").read_text().splitlines()
        self.assertEqual(len(manifest), len(names))
        for line, name, suffix in zip(manifest, names, self.files):
            data = (self.stage / name).read_bytes()
            self.assertEqual(data, suffix.encode())
            self.assertEqual(line, f"{hashlib.sha256(data).hexdigest()}  {name}")

    def test_missing_intel_build(self):
        (self.source / "PortCat-x86_64.dmg").unlink()
        with self.assertRaises(FileNotFoundError):
            stage_packages(self.source, self.stage, "1.2.3", self.archs)

    def test_corrupt_archive(self):
        (self.source / "PortCat-arm64.zip").write_bytes(b"changed")
        with self.assertRaises(ValueError):
            stage_packages(self.source, self.stage, "1.2.3", self.archs)

    def test_empty_archive_even_with_matching_hash(self):
        self.write_pair("source.zip", b"")
        with self.assertRaises(ValueError):
            stage_packages(self.source, self.stage, "1.2.3", self.archs)


if __name__ == "__main__":
    unittest.main()
