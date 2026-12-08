"""Reuse the shared native log policy without requiring test RESULT on exports."""
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location('mecha_shared_headless', ROOT / 'scripts/godot/headless.py')
SHARED = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SHARED)
normalize_output = SHARED.normalize_output
output_failures = SHARED.output_failures


def engine_failures(output):
    return [failure for failure in output_failures(output) if failure != 'missing-result']
