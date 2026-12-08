"""Pure Python regressions for Godot output gates; no engine is launched."""
import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("headless_gate", ROOT / "scripts/godot/headless.py")
RUNNER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(RUNNER)


class OutputGate(unittest.TestCase):
    def test_success_and_ordinary_warning(self):
        for text in ("RESULT 1 passed, 0 failed\n",
                     "WARNING: Exponent is too high.\nRESULT 1 passed, 0 failed\n",
                     "\x1b[32mRESULT 1 passed, 0 failed\x1b[0m\n"):
            with self.subTest(text=text):
                self.assertEqual(RUNNER.output_failures(text), [])

    def test_engine_errors_including_color_and_indent(self):
        for line in ("ERROR: test", "SCRIPT ERROR: Invalid call",
                     "\x1b[31;1mERROR:\x1b[0m test", "  ERROR: test"):
            with self.subTest(line=line):
                self.assertIn("engine-error", RUNNER.output_failures(line + "\nRESULT 1 passed, 0 failed"))

    def test_explicit_leak_warnings_fail(self):
        for line in ("WARNING: ObjectDB instances leaked at exit (run with --verbose for details).",
                     "WARNING: 7 resources still in use at exit (run with --verbose for details)."):
            for wrapped in (line, "\x1b[33m" + line + "\x1b[0m"):
                with self.subTest(line=wrapped):
                    self.assertIn("unreleased-resources", RUNNER.output_failures(wrapped + "\nRESULT 1 passed, 0 failed"))

    def test_resource_error_and_missing_result_fail(self):
        self.assertEqual(RUNNER.output_failures("ERROR: 7 resources still in use at exit"),
                         ["engine-error", "missing-result"])
        self.assertEqual(RUNNER.output_failures("Godot Engine\n"), ["missing-result"])


if __name__ == "__main__":
    unittest.main()
