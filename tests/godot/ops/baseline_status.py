"""Read original-source baseline evidence without starting Node or Godot."""
import argparse
import json
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from source_baseline import ROOT, OUT, manifest


def tap_counts(segment):
    counts = {}
    for name in ("tests", "pass", "fail", "cancelled", "skipped", "todo"):
        found = re.findall(r"^# " + name + r" (\d+)\s*$", segment, re.MULTILINE)
        if not found:
            return None
        counts[name] = int(found[-1])
    if counts["tests"] < 1 or counts["fail"] or counts["cancelled"]:
        return None
    if counts["tests"] != sum(counts[k] for k in ("pass", "fail", "cancelled", "skipped", "todo")):
        return None
    return counts


def status():
    current = manifest()
    completed = {}
    rejected = []
    for evidence_path in sorted(OUT.glob("baseline-*.json")):
        evidence = json.loads(evidence_path.read_text(encoding="utf-8"))
        if not evidence.get("results"):
            continue
        fingerprint = current["source_sha256"]
        if not evidence.get("source_unchanged") or evidence.get("source_sha256") != fingerprint or evidence.get("after_source_sha256") != fingerprint:
            rejected.append({"evidence": evidence_path.name, "reason": "source fingerprint mismatch"})
            continue
        log_path = (ROOT / evidence["log"]).resolve()
        if not log_path.is_relative_to(OUT.resolve()):
            rejected.append({"evidence": evidence_path.name, "reason": "log outside operations evidence directory"})
            continue
        log = log_path.read_text(encoding="utf-8", errors="replace")
        segments = {}
        for block in log.split("\nSOURCE_FILE ")[1:]:
            name, separator, body = block.partition("\n")
            if separator:
                segments[name.strip()] = body
        for result in evidence["results"]:
            name = result["source"]
            if name not in current["tests"] or result["exit_code"] != 0:
                continue
            counts = tap_counts(segments.get(name, ""))
            if counts is None:
                rejected.append({"evidence": evidence_path.name, "source": name, "reason": "missing or failed TAP summary"})
                continue
            completed[name] = {"evidence": evidence_path.relative_to(ROOT).as_posix(), "counts": counts}
    pending = [{"index": i, "source": name} for i, name in enumerate(current["tests"]) if name not in completed]
    totals = {key: sum(row["counts"][key] for row in completed.values()) for key in ("tests", "pass", "skipped", "todo")}
    return {"source_sha256": current["source_sha256"], "total_files": len(current["tests"]),
            "completed_files": len(completed), "totals": totals,
            "completed": completed, "pending": pending, "rejected_evidence": rejected}


def self_test():
    good = "\n".join("# " + key + " " + str(value) for key, value in
                     {"tests": 2, "pass": 2, "fail": 0, "cancelled": 0, "skipped": 0, "todo": 0}.items())
    assert tap_counts(good)["pass"] == 2
    assert tap_counts(good.replace("# fail 0", "# fail 1")) is None
    assert tap_counts(good.replace("# cancelled 0", "# cancelled 1")) is None
    assert tap_counts(good.replace("# tests 2", "# tests 3")) is None
    assert tap_counts("ok 1 - partial, no final TAP summary") is None
    print("baseline evidence parser: 5 checks passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--summary", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
    else:
        report = status()
        if args.summary:
            report.pop("completed")
            report["pending_indices"] = [row["index"] for row in report.pop("pending")]
        print(json.dumps(report, ensure_ascii=False, indent=2))
