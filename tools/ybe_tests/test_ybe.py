import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ENGINE = Path(__file__).resolve().parents[1] / "ybe.py"


class YBETests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        (self.root / "input.txt").write_text("alpha", encoding="utf-8")
        self.manifest = self.root / "ybe.json"
        self.manifest.write_text(json.dumps({
            "version": 1,
            "actions": [{
                "id": "copy",
                "command": [sys.executable, "-c",
                    "from pathlib import Path; Path('output.txt').write_text(Path('input.txt').read_text().upper())"],
                "inputs": ["input.txt"],
                "outputs": ["output.txt"]
            }]
        }), encoding="utf-8")
        self.cache = self.root / ".cache"

    def tearDown(self):
        self.temp.cleanup()

    def run_ybe(self):
        return subprocess.run(
            [sys.executable, str(ENGINE), str(self.manifest), "--root", str(self.root),
             "--cache-dir", str(self.cache)],
            text=True, capture_output=True, check=False
        )

    def test_first_build_then_cache_hit(self):
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertIn("1 action(s) executed", first.stdout)
        (self.root / "output.txt").unlink()
        second = self.run_ybe()
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("CACHE copy", second.stdout)
        self.assertEqual((self.root / "output.txt").read_text(), "ALPHA")

    def test_input_change_invalidates_action(self):
        self.assertEqual(self.run_ybe().returncode, 0)
        (self.root / "input.txt").write_text("beta", encoding="utf-8")
        result = self.run_ybe()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("RUN   copy", result.stdout)
        self.assertEqual((self.root / "output.txt").read_text(), "BETA")

    def test_corrupt_blob_is_not_reused(self):
        self.assertEqual(self.run_ybe().returncode, 0)
        blob = next((self.cache / "blobs").iterdir())
        blob.write_text("tampered", encoding="utf-8")
        result = self.run_ybe()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("RUN   copy", result.stdout)
        self.assertEqual((self.root / "output.txt").read_text(), "ALPHA")

    def test_missing_output_does_not_reuse_stale_file(self):
        (self.root / "output.txt").write_text("stale", encoding="utf-8")
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["command"] = [sys.executable, "-c", "pass"]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("did not produce declared output", result.stderr)

    def test_rejects_parent_path(self):
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["inputs"] = ["../outside.txt"]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("may not contain '..'", result.stderr)

    def test_rejects_dependency_cycle(self):
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["depends_on"] = ["copy"]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("cycle", result.stderr)


if __name__ == "__main__":
    unittest.main()
