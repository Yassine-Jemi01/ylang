import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

VERIFY = Path(__file__).resolve().parents[1] / "ybe_verify.py"


class YBEVerifyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        (self.root / "input.txt").write_text("stable input", encoding="utf-8")
        self.manifest = self.root / "ybe.json"
        self.manifest.write_text(json.dumps({
            "version": 1,
            "actions": [{
                "id": "build",
                "command": [sys.executable, "-c",
                    "from pathlib import Path; Path('out.txt').write_text(Path('input.txt').read_text().upper())"],
                "inputs": ["input.txt"],
                "outputs": ["out.txt"],
            }],
        }), encoding="utf-8")

    def tearDown(self):
        self.temp.cleanup()

    def run_verify(self, *args):
        return subprocess.run(
            [sys.executable, str(VERIFY), str(self.manifest), "--root", str(self.root), *args],
            text=True, capture_output=True, check=False,
        )

    def test_identical_outputs_pass_across_clean_workspaces(self):
        result = self.run_verify()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("REPRODUCIBLE:", result.stdout)
        self.assertFalse((self.root / "out.txt").exists())

    def test_nondeterministic_output_is_detected(self):
        data = json.loads(self.manifest.read_text(encoding="utf-8"))
        data["actions"][0]["command"] = [sys.executable, "-c",
            "import uuid; from pathlib import Path; Path('out.txt').write_text(uuid.uuid4().hex)"]
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        result = self.run_verify()
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("NON-REPRODUCIBLE", result.stdout)
        self.assertIn("out.txt", result.stdout)

    def test_verification_requires_two_runs(self):
        result = self.run_verify("--runs", "1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("--runs must be at least 2", result.stderr)

    def test_failed_build_is_reported(self):
        data = json.loads(self.manifest.read_text(encoding="utf-8"))
        data["actions"][0]["command"] = [sys.executable, "-c", "raise SystemExit(7)"]
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        result = self.run_verify()
        self.assertEqual(result.returncode, 1)
        self.assertIn("YBE execution failed", result.stderr)


if __name__ == "__main__":
    unittest.main()
