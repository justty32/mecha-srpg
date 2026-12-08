"""Record real wrapper exit plus per-case assertions, never just RESULT green."""
from pathlib import Path
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / "wf/tools"))
from tabledb import load
from tabledb_table import Table

folder = Path(__file__).parent
target = folder / "runs.json"
runs = load(str(target)) if target.exists() else Table(str(target),
    ["run", "command", "log", "engine_exit", "effective_exit", "timed_out", "seconds", "cases", "status", "issues"],
    meta={"contract": "wf-table/1", "source": "REPORT.md", "extracted": "2026-12-08", "link_columns": ["log"]})
known = {row["run"] for row in runs.rows}
for arg in sys.argv[1:]:
    path = ROOT / arg
    item = json.loads(path.read_text(encoding="utf-8"))
    if path.stem in known:
        continue
    output = (ROOT / item["log"]).read_text(encoding="utf-8")
    cases = [json.loads(match.group(1)) for match in re.finditer(r"^CASE_RESULT (.+)$", output, re.M)]
    issues = [line for line in output.splitlines() if re.search(r"SCRIPT ERROR|^ERROR:|leaked at exit|resources still in use", line)]
    summary = re.search(r"^RESULT \d+ passed, (\d+) failed", output, re.M)
    if summary:
        unscoped = int(summary.group(1)) - sum(case['failed'] for case in cases)
        if unscoped > 0:
            issues.append(f'Unscoped fixture/base assertion failures: {unscoped}; no source-case promotion')
    expected_red = "self-red" in item["command"] and item["effective_exit"] == 1 and not issues and "FAIL runner deliberately discriminates" in output
    status = "expected-negative" if expected_red else ("clean-green" if item["effective_exit"] == 0 and not issues else "red")
    runs.add({"run": path.stem, "command": item["command"], "log": {"$fmt": "${gitRoot}/" + item["log"]},
              "engine_exit": item["engine_exit"], "effective_exit": item["effective_exit"], "timed_out": item["timed_out"],
              "seconds": item["elapsed_seconds"], "cases": cases, "status": status, "issues": issues})
runs.save()
cases = {}
small_setup_runs = {"headless-20261208-143859-365275900", "headless-20261208-144443-081299400"}
for row in runs.rows:
    if row["issues"] or row["timed_out"]:
        continue
    for case in row["cases"]:
        cases[case["id"]] = (case, row["run"])
coverage = load(str(folder / "coverage.json"))
for index, row in enumerate(coverage.rows):
    refs = [ref.rsplit(": ", 1)[-1] for ref in row["native_tests"].split(" | ") if ": " in ref]
    if not refs or not all(ref in cases for ref in refs):
        continue
    found = [cases[ref] for ref in refs]
    failed = sum(value[0]["failed"] for value in found)
    setup_probe = any(value[1] in small_setup_runs for value in found)
    probe = row.get("completeness") == "small-probe-only" or setup_probe
    coverage.update(index, status=("native-red-probe" if failed else "native-green-probe") if probe else ("native-red" if failed else "native-green"),
                    evidence=[{"case": value[0], "run": value[1]} for value in found],
                    completeness="small-setup-evidence-only" if setup_probe else "source-assertions" if row["completeness"] == "small-setup-evidence-only" else row["completeness"],
                    gap="Historical 213/0 proves assertions on 8x8/2-round variant only; original setup fresh-instance rerun required. Do not count as full source case." if setup_probe else row["gap"] if probe else ("Original expectation fails in native product; first-difference repair requires parent file grant" if failed else ""))
coverage.save()
print("runs", len(runs.rows), "case results", len(cases), "coverage", len(coverage.rows))
