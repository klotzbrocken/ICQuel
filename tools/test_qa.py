"""Regression tests for the test scripts themselves. No real build or GUI required."""
from pathlib import Path
import os
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from PIL import Image
from check_snapshots import expected, verify

TOOLS = Path(__file__).resolve().parent


class Guards(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def test_build_exit_code(self):
        directory = self.root / "tools"
        directory.mkdir()
        fake = self.root / "build.sh"
        fake.write_text("#!/bin/zsh\necho 'Compilation stopped' >&2\nexit 42\n")
        fake.chmod(0o700)
        for script in ("test.sh", "qa.sh", "screenshots.sh"):
            shutil.copy2(TOOLS / script, directory)
            result = subprocess.run([directory / script], capture_output=True, text=True,
                                    env={k: v for k, v in os.environ.items() if not k.startswith("ICQ_")})
            self.assertEqual(result.returncode, 42, script)
            self.assertIn("Compilation stopped", result.stderr)

    def test_missing_and_invalid_snapshots(self):
        for theme in ("classic", "modern", "aqua", "platinum", "xp"):
            folder = self.root / theme
            folder.mkdir()
            for item in expected(theme, "all"):
                name = item.replace("*", "123") + ".png"
                shutil.copyfile(TOOLS.parent / "assets-own/img/xp_avatar.png", folder / name)
            count, errors = verify(folder, theme)
            self.assertEqual(errors, [])
            self.assertGreater(count, 20)
            next(folder.glob("incoming-*.png")).unlink()
            self.assertTrue(any("incoming" in e for e in verify(folder, theme)[1]))
            Image.new("RGB", (96, 96), "white").save(folder / "main-main.png")
            self.assertTrue(any("blank" in e for e in verify(folder, theme)[1]))
            (folder / "main-main.png").write_bytes(b"malformed")
            self.assertTrue(any("main-main.png" in e for e in verify(folder, theme)[1]))


if __name__ == "__main__":
    unittest.main()
