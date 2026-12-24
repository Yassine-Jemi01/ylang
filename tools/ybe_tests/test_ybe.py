import hashlib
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

    def run_ybe(self, *extra_args):
        return subprocess.run(
            [sys.executable, str(ENGINE), str(self.manifest), "--root", str(self.root),
             "--cache-dir", str(self.cache), *extra_args],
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

    def test_recursive_yilang_imports_are_hashed(self):
        (self.root / "src").mkdir()
        (self.root / "src" / "main.yl").write_text(
            'import "lib/one.yl" as one;\nfn int main() { return 0; }\n', encoding="utf-8")
        (self.root / "src" / "lib").mkdir()
        (self.root / "src" / "lib" / "one.yl").write_text(
            'from "two.yl" import helper;\n', encoding="utf-8")
        (self.root / "src" / "lib" / "two.yl").write_text(
            'fn int helper() { return 1; }\n', encoding="utf-8")
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["ylang_sources"] = ["src/main.yl"]
        data["actions"][0]["command"] = [sys.executable, "-c",
            "from pathlib import Path; Path('output.txt').write_text('built')"]
        self.manifest.write_text(json.dumps(data))
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        (self.root / "output.txt").unlink()
        second = self.run_ybe()
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("CACHE copy", second.stdout)
        (self.root / "src" / "lib" / "two.yl").write_text(
            'fn int helper() { return 2; }\n', encoding="utf-8")
        third = self.run_ybe()
        self.assertEqual(third.returncode, 0, third.stderr)
        self.assertIn("RUN   copy", third.stdout)

    def test_import_scanner_ignores_comments_and_string_literals(self):
        from importlib.util import module_from_spec, spec_from_file_location
        spec = spec_from_file_location("ybe_module", ENGINE)
        module = module_from_spec(spec)
        sys.modules[spec.name] = module
        spec.loader.exec_module(module)
        source = '''
// import "missing-line.yl";
/* from "missing-block.yl" import nope; */
import "real.yl" as real;
'''
        self.assertEqual(module.import_paths(source), ["real.yl"])

    def test_missing_yilang_import_fails_closed(self):
        (self.root / "main.yl").write_text('import "missing.yl";', encoding="utf-8")
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["ylang_sources"] = ["main.yl"]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("cannot resolve YLang import", result.stderr)

    
    def test_std_import_is_discovered_and_hashed(self):
        (self.root / "stdlib").mkdir()
        (self.root / "stdlib" / "math.yl").write_text(
            "fn int answer() { return 42; }\n", encoding="utf-8")
        (self.root / "main.yl").write_text(
            "import std.math;\nfn int main() { return 0; }\n", encoding="utf-8")
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["ylang_sources"] = ["main.yl"]
        data["actions"][0]["command"] = [sys.executable, "-c",
            "from pathlib import Path; Path('output.txt').write_text('built')"]
        self.manifest.write_text(json.dumps(data))
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        (self.root / "output.txt").unlink()
        (self.root / "stdlib" / "math.yl").write_text(
            "fn int answer() { return 43; }\n", encoding="utf-8")
        second = self.run_ybe()
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("RUN   copy", second.stdout)

    def test_action_environment_yulang_path_is_used_for_discovery(self):
        (self.root / "src").mkdir()
        (self.root / "vendor").mkdir()
        (self.root / "src" / "main.yl").write_text(
            'from "helpers.yl" import helper;\n', encoding="utf-8")
        (self.root / "vendor" / "helpers.yl").write_text(
            "fn int helper() { return 1; }\n", encoding="utf-8")
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["ylang_sources"] = ["src/main.yl"]
        data["actions"][0]["env"] = {"YLANG_PATH": str(self.root / "vendor")}
        data["actions"][0]["command"] = [sys.executable, "-c",
            "from pathlib import Path; Path('output.txt').write_text('built')"]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.root / "output.txt").is_file())

    def test_import_cycle_is_visited_once_by_discovery(self):
        (self.root / "a.yl").write_text('import "b.yl" as b;\n', encoding="utf-8")
        (self.root / "b.yl").write_text('import "a.yl" as a;\n', encoding="utf-8")
        from importlib.util import module_from_spec, spec_from_file_location
        spec = spec_from_file_location("ybe_cycle_test", ENGINE)
        module = module_from_spec(spec)
        sys.modules[spec.name] = module
        spec.loader.exec_module(module)
        self.assertEqual(
            module.discover_yilang_inputs(self.root, ["a.yl"], ""),
            ["a.yl", "b.yl"]
        )

    def test_explain_rejects_malformed_cache_digest(self):
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        metadata_path = next((self.cache / "actions").glob("*.json"))
        metadata = json.loads(metadata_path.read_text())
        output_name = next(iter(metadata["outputs"]))
        metadata["outputs"][output_name] = "../" + ("a" * 61)
        metadata_path.write_text(json.dumps(metadata))
        (self.root / "output.txt").unlink()
        result = self.run_ybe("--explain")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("cache miss; cached output digest is malformed", result.stdout)
        self.assertEqual((self.root / "output.txt").read_text(), "ALPHA")

    def test_graph_prints_action_and_transitive_source_dependencies_without_running(self):
        (self.root / "src").mkdir()
        (self.root / "src" / "main.yl").write_text(
            'import "helper.yl" as helper;\\n', encoding="utf-8")
        (self.root / "src" / "helper.yl").write_text(
            "fn int helper() { return 1; }\\n", encoding="utf-8")
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["ylang_sources"] = ["src/main.yl"]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe("--graph")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("action copy", result.stdout)
        self.assertIn("ylang:src/main.yl", result.stdout)
        self.assertIn("ylang:src/helper.yl", result.stdout)
        self.assertIn("output:output.txt", result.stdout)
        self.assertFalse((self.root / "output.txt").exists())

    def test_explain_reports_cache_miss_then_verified_hit(self):
        cold = self.run_ybe("--explain")
        self.assertEqual(cold.returncode, 0, cold.stderr)
        self.assertIn("EXPLAIN copy: cache miss; no cache entry exists", cold.stdout)
        (self.root / "output.txt").unlink()
        warm = self.run_ybe("--explain")
        self.assertEqual(warm.returncode, 0, warm.stderr)
        self.assertIn("EXPLAIN copy: cache hit;", warm.stdout)
        self.assertTrue((self.root / "output.txt").is_file())

    def test_rejects_non_object_manifest_root(self):
        self.manifest.write_text("[]")
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("manifest root must be a JSON object", result.stderr)

    def test_rejects_workspace_root_as_output(self):
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["outputs"] = ["."]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invalid output path", result.stderr)

    def test_graph_mode_does_not_create_cache_directories(self):
        result = self.run_ybe("--graph")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.cache.exists())

    def test_no_cache_does_not_read_or_write_cache(self):
        result = self.run_ybe("--no-cache")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.cache.exists())
        self.assertTrue((self.root / "output.txt").is_file())

    def test_rejects_duplicate_outputs_across_actions(self):
        data = json.loads(self.manifest.read_text())
        data["actions"].append({
            "id": "duplicate",
            "command": [sys.executable, "-c", "pass"],
            "outputs": ["output.txt"],
        })
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("declared by both copy and duplicate", result.stderr)

    def test_rejects_action_input_output_collision(self):
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["inputs"] = ["output.txt"]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("same path as input and output", result.stderr)

    def test_rejects_parent_path(self):
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["inputs"] = ["../outside.txt"]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("may not contain '..'", result.stderr)

    def test_dag_change_invalidates_only_affected_actions(self):
        (self.root / "a.txt").write_text("alpha", encoding="utf-8")
        (self.root / "b.txt").write_text("bravo", encoding="utf-8")
        data = {
            "version": 1,
            "actions": [
                {
                    "id": "compile-a",
                    "command": [sys.executable, "-c",
                        "from pathlib import Path; Path('a.out').write_text(Path('a.txt').read_text().upper())"],
                    "inputs": ["a.txt"],
                    "outputs": ["a.out"],
                },
                {
                    "id": "compile-b",
                    "command": [sys.executable, "-c",
                        "from pathlib import Path; Path('b.out').write_text(Path('b.txt').read_text().upper())"],
                    "inputs": ["b.txt"],
                    "outputs": ["b.out"],
                },
                {
                    "id": "package",
                    "command": [sys.executable, "-c",
                        "from pathlib import Path; Path('package.out').write_text(Path('a.out').read_text() + ':' + Path('b.out').read_text())"],
                    "depends_on": ["compile-a", "compile-b"],
                    "outputs": ["package.out"],
                },
            ],
        }
        self.manifest.write_text(json.dumps(data), encoding="utf-8")

        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertIn("3 action(s) executed", first.stdout)
        self.assertEqual((self.root / "package.out").read_text(), "ALPHA:BRAVO")

        (self.root / "a.txt").write_text("apricot", encoding="utf-8")
        second = self.run_ybe("--explain")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("RUN   compile-a", second.stdout)
        self.assertIn("CACHE compile-b", second.stdout)
        self.assertIn("RUN   package", second.stdout)
        self.assertEqual((self.root / "package.out").read_text(), "APRICOT:BRAVO")
        self.assertIn("1 cache hit(s), 2 action(s) executed", second.stdout)

    def test_adding_and_removing_imports_invalidates_action(self):
        (self.root / "main.yl").write_text('import "one.yl" as one;\\n', encoding="utf-8")
        (self.root / "one.yl").write_text("fn int one() { return 1; }\\n", encoding="utf-8")
        (self.root / "two.yl").write_text("fn int two() { return 2; }\\n", encoding="utf-8")
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["ylang_sources"] = ["main.yl"]
        data["actions"][0]["command"] = [sys.executable, "-c",
            "from pathlib import Path; Path('output.txt').write_text('built')"]
        self.manifest.write_text(json.dumps(data), encoding="utf-8")

        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        (self.root / "main.yl").write_text("", encoding="utf-8")
        removed = self.run_ybe()
        self.assertEqual(removed.returncode, 0, removed.stderr)
        self.assertIn("RUN   copy", removed.stdout)

        (self.root / "main.yl").write_text('import "two.yl" as two;\\n', encoding="utf-8")
        added = self.run_ybe()
        self.assertEqual(added.returncode, 0, added.stderr)
        self.assertIn("RUN   copy", added.stdout)

    def test_declared_environment_change_invalidates_action(self):
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["env"] = {"YBE_TEST_MODE": "first"}
        data["actions"][0]["command"] = [sys.executable, "-c",
            "import os; from pathlib import Path; Path('output.txt').write_text(os.environ['YBE_TEST_MODE'])"]
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual((self.root / "output.txt").read_text(), "first")

        data["actions"][0]["env"]["YBE_TEST_MODE"] = "second"
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        second = self.run_ybe()
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("RUN   copy", second.stdout)
        self.assertEqual((self.root / "output.txt").read_text(), "second")

    def test_rejects_dependency_cycle(self):
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["depends_on"] = ["copy"]
        self.manifest.write_text(json.dumps(data))
        result = self.run_ybe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("cycle", result.stderr)


    def test_explain_identifies_changed_input_path(self):
        first = self.run_ybe("--explain")
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertIn("no previous successful action record", first.stdout)
        (self.root / "input.txt").write_text("changed", encoding="utf-8")
        second = self.run_ybe("--explain")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("CHANGE input changed: input.txt", second.stdout)

    def test_explain_identifies_environment_name_without_leaking_value(self):
        secret_one = "private-token-one"
        secret_two = "private-token-two"
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["env"] = {"YBE_PRIVATE_TOKEN": secret_one}
        data["actions"][0]["command"] = [sys.executable, "-c",
            "from pathlib import Path; Path('output.txt').write_text('ok')"]
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        state_files = list((self.cache / "actions" / "state").glob("*.json"))
        self.assertEqual(len(state_files), 1)
        self.assertNotIn(secret_one, state_files[0].read_text(encoding="utf-8"))

        data["actions"][0]["env"]["YBE_PRIVATE_TOKEN"] = secret_two
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        second = self.run_ybe("--explain")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("CHANGE environment variable changed: YBE_PRIVATE_TOKEN", second.stdout)
        self.assertNotIn(secret_two, second.stdout)
        self.assertNotIn(secret_two, state_files[0].read_text(encoding="utf-8"))

    def test_explain_identifies_command_change(self):
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        data = json.loads(self.manifest.read_text())
        data["actions"][0]["command"] = [sys.executable, "-c",
            "from pathlib import Path; Path('output.txt').write_text('different')"]
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        second = self.run_ybe("--explain")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("CHANGE command changed", second.stdout)


    def action_state_file(self):
        identity = hashlib.sha256(b"copy").hexdigest()
        return self.cache / "actions" / "state" / (identity + ".json")

    def test_corrupt_cache_does_not_report_false_descriptor_changes(self):
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        blob = next((self.cache / "blobs").iterdir())
        blob.write_text("tampered", encoding="utf-8")

        second = self.run_ybe("--explain")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("cached artifact failed SHA-256 verification", second.stdout)
        self.assertNotIn("  CHANGE", second.stdout)

    def test_malformed_action_state_is_treated_as_missing(self):
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        state_file = self.action_state_file()
        state_file.write_text("{not-json", encoding="utf-8")
        (self.root / "input.txt").write_text("changed", encoding="utf-8")

        result = self.run_ybe("--explain")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("no previous successful action record", result.stdout)
        self.assertNotIn("CHANGE input changed", result.stdout)
        self.assertEqual((self.root / "output.txt").read_text(), "CHANGED")

    def test_invalid_action_state_schema_is_treated_as_missing(self):
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        state_file = self.action_state_file()
        state_file.write_text(json.dumps({
            "schema": -1,
            "descriptor": {"inputs": {"input.txt": "old"}}
        }), encoding="utf-8")
        (self.root / "input.txt").write_text("changed", encoding="utf-8")

        result = self.run_ybe("--explain")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("no previous successful action record", result.stdout)
        self.assertNotIn("CHANGE input changed", result.stdout)

    def test_non_object_action_state_descriptor_is_treated_as_missing(self):
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        self.action_state_file().write_text(json.dumps({
            "schema": 1,
            "descriptor": []
        }), encoding="utf-8")
        (self.root / "input.txt").write_text("changed", encoding="utf-8")

        result = self.run_ybe("--explain")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("no previous successful action record", result.stdout)
        self.assertNotIn("CHANGE input changed", result.stdout)


    def test_non_utf8_action_state_is_treated_as_missing(self):
        first = self.run_ybe()
        self.assertEqual(first.returncode, 0, first.stderr)
        self.action_state_file().write_bytes(b"\\xff\\xfe\\x80")
        (self.root / "input.txt").write_text("changed", encoding="utf-8")

        result = self.run_ybe("--explain")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("no previous successful action record", result.stdout)
        self.assertNotIn("CHANGE input changed", result.stdout)

if __name__ == "__main__":
    unittest.main()
