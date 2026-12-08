"""Build the rules test plan and attach source-oracle recording evidence."""

import argparse
import gzip
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "wf/tools"))

from tabledb import Table


ORACLES = ROOT / "tests/godot/oracles/rules"
REPORT = ROOT / "wf/workflows/dispatch/handoffs/godot-rules"
COLUMNS = [
    "id", "name", "original_path", "oracle_path", "expected_shard",
    "calls", "supplement", "source_error_or_exclusion", "verification", "status",
]
TEST_CALL = re.compile(r'^test\(("(?:[^"\\]|\\.)*")')


def reference(path, line=None):
    anchor = f"#L{line}" if line else ""
    return {"$fmt": "${gitRoot}/" + path.relative_to(ROOT).as_posix() + anchor}


def supplement(source, name):
    path = Path(source).name
    if path == "hooks.test.ts":
        if "signal" in name:
            return "_signal_metadata verifies order/key, replacement and callbacks"
        if "指令覆寫" in name:
            return "_hooks verifies command replacement; builtin verbs replay source oracle"
        return "_hooks verifies order/id/UID, uses and delayed duplicate suppression"
    if path == "turn.test.ts" and "輪末信號" in name:
        return "_turn_stop verifies externally decided outcome and no later events"
    if path == "monster-def.test.ts" and "快取" in name:
        return "_cache_identity verifies synthesized DB-scoped object identity"
    if path == "perf.test.ts":
        if "快照的" in name:
            return "perf_supplement._query_snapshot verifies copied cache output, path parity and AP update"
        if "堆積搜尋" in name:
            return ""
        return "perf_supplement verifies cloned mutations or full-versus-filtered history and sequence"
    if path == "pools.test.ts" and "onDepleted" in name:
        return "_signal_metadata verifies depletion crossing and callback payload"
    if path == "conduct.test.ts" and "包含 amount" in name:
        return "_signal_metadata verifies conducted amount reaching callback"
    return ""


def special_behavior(path, body):
    notes = []
    if re.search(r"\b(?:onSignal|registerVerb|registerCommand|commandHandler)\(", body):
        notes.append("callback/Callable checked by native supplement where externally observed")
    if "new Set(" in body:
        notes.append("fixture reference sets stay in source; rule results replay independently")
    if "assert.throws(" in body:
        notes.append("TypeScript throw replayed as core Result error with same diagnostic")
    if path.name == "perf.test.ts" and "stepCost(" in body:
        notes.append("independent reference stepCost edges omitted; complete reachable result/order replayed")
    return "; ".join(notes)


def original_cases():
    for folder in ("src/rules", "test/rules"):
        for path in sorted((ROOT / folder).glob("*.test.ts")):
            contents = path.read_text(encoding="utf-8").splitlines()
            matches = [(index, TEST_CALL.match(line)) for index, line in enumerate(contents) if line.startswith("test(")]
            for number, (index, match) in enumerate(matches):
                if match is None:
                    raise ValueError(f"unrecognized source case: {path}:{index + 1}")
                following = matches[number + 1][0] if number + 1 < len(matches) else len(contents)
                name = json.loads(match.group(1))
                body = "\n".join(contents[index:following])
                yield path, index + 1, name, special_behavior(path, body)


def safe_integer(text):
    value = int(text)
    if abs(value) > 9007199254740991:
        raise ValueError("rules oracle JSON contains an unsafe integer")
    return value


def invalid_number(text):
    raise ValueError(f"rules oracle JSON contains a raw non-integer {text}")


def recorded_cases():
    recorded = {}
    for path in sorted(ORACLES.glob("*.json.gz")):
        with gzip.open(path, "rt", encoding="utf-8") as source:
            shard = json.load(source, parse_int=safe_integer, parse_float=invalid_number, parse_constant=invalid_number)
        current_format = (shard.get("format") == 4 and shard.get("valueCodec") == "ops-oracle-value/2"
                          and shard.get("finiteNumbers") == "binary64-le-or-safe-integer"
                          and all("idsSha256" in db for db in shard["databases"]))
        if path.name == "aura-order.json.gz" and shard["source"] == "tests/godot/rules/aura-order.test.ts":
            if not current_format or len(shard["cases"]) != 1:
                raise ValueError("invalid aura order supplementary source recording")
            continue
        for case in shard["cases"]:
            if case["name"] == "(setup)":
                continue
            key = (shard["source"], case["name"])
            row = recorded.setdefault(key, {
                "path": path, "calls": 0, "excluded": set(), "errors": set(), "overrides": 0, "current": current_format,
            })
            if not case.get("continuation"):
                row["path"] = path
            row["calls"] += len(case["calls"])
            row["excluded"].update(case["excluded"])
            row["errors"].update(call["operation"] for call in case["calls"] if "error" in call)
            row["overrides"] += sum(bool(call.get("lookups")) for call in case["calls"])
            row["current"] &= current_format
    return recorded


def shard_progress(name):
    with gzip.open(ORACLES / name, "rt", encoding="utf-8") as source:
        main = json.load(source)
    rows = list(main["cases"])
    for continuation in main.get("continuations", []):
        with gzip.open(ORACLES / continuation, "rt", encoding="utf-8") as source:
            rows.extend(json.load(source)["cases"])
    cases = sum(row["name"] != "(setup)" and not row.get("continuation") for row in rows)
    return cases, sum(len(row["calls"]) for row in rows)


def verification_logs(paths):
    verified = {}
    supplements = {}
    for path in paths:
        result = json.loads(path.with_suffix(".json").read_text(encoding="utf-8"))
        log = path.read_text(encoding="utf-8-sig")
        before_error = log.split("SCRIPT ERROR", 1)[0]
        clean = result["effective_exit"] == 0 and not result["timed_out"] and before_error == log
        clean = clean and re.search(r"^RESULT \d+ passed, 0 failed$", log, re.M)
        ends = re.findall(r"^RULES_ORACLE shard END ([\w-]+\.json\.gz) cases=(\d+) calls=(\d+) failed=(\d+)$", before_error, re.M)
        lines = set(before_error.splitlines())
        for marker, kind in (("RULES_SOURCE_CALLBACKS", "callbacks"), ("RULES_PERF_SUPPLEMENT", "perf")):
            completed = f"{marker} complete" in lines
            has_end = any(line.startswith(f"{marker} END ") for line in lines)
            if completed and (f"{marker} END failed=0" in lines or (clean and not has_end)):
                supplements[kind] = path.name
        if ends:
            for shard, cases, calls, failed in ends:
                if int(failed) == 0 and (int(cases), int(calls)) == shard_progress(shard):
                    verified[shard] = path.name
        elif clean:
            for shard in re.findall(r"^RULES_ORACLE shard ([\w-]+\.json\.gz)$", log, re.M):
                verified[shard] = path.name
        else:
            raise ValueError(f"rules replay has no passing terminal or shard result: {path}")
    return verified, supplements


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--plan", action="store_true", help="include source cases awaiting oracle recording")
    parser.add_argument("--require-verified", action="store_true", help="require successful replay and all applicable supplements")
    parser.add_argument("--verified-log", type=Path, action="append", default=[])
    args = parser.parse_args()
    verified, supplements = verification_logs(args.verified_log)
    table = Table(str(REPORT / "coverage.json"), columns=COLUMNS, meta={
        "contract": "wf-table/1",
        "source": "REPORT.md",
        "extracted": "2026-12-08",
        "link_columns": ["original_path", "oracle_path"],
    })
    recorded = recorded_cases()
    current = 0
    replayed = 0
    complete = 0
    for path, line, name, notes in original_cases():
        source = path.relative_to(ROOT).as_posix()
        oracle = recorded.pop((source, name), None)
        native = supplement(source, name)
        status = "planned"
        evidence = ""
        if oracle:
            if oracle["current"] and oracle["calls"]:
                current += 1
                status = "recorded-with-supplement" if native else "recorded"
                main_shard = path.name.removesuffix(".test.ts") + ".json.gz"
                if main_shard in verified:
                    replayed += 1
                    evidence = verified[main_shard]
                    additional = supplements.get("perf" if path.name == "perf.test.ts" else "callbacks")
                    if not native:
                        status = "verified"
                        complete += 1
                    elif additional:
                        evidence += " + " + additional
                        status = "verified-with-supplement"
                        complete += 1
                    else:
                        status = "replayed-awaiting-supplement"
            else:
                status = "recording-needs-refresh"
            if oracle["excluded"]:
                notes += " | external callbacks: " + ", ".join(sorted(oracle["excluded"]))
            if oracle["errors"]:
                notes += " | recorded errors: " + ", ".join(sorted(oracle["errors"]))
            if oracle["overrides"]:
                notes += f" | {oracle['overrides']} calls replay source lookup overrides"
        table.add({
            "id": str(len(table) + 1),
            "name": name,
            "original_path": reference(path, line),
            "oracle_path": reference(oracle["path"]) if oracle else "",
            "expected_shard": path.name.removesuffix(".test.ts") + ".json.gz",
            "calls": str(oracle["calls"]) if oracle else "",
            "supplement": native,
            "source_error_or_exclusion": notes,
            "verification": evidence,
            "status": status,
        })
    if recorded:
        raise SystemExit(f"oracle contains {len(recorded)} cases absent from source")
    if len(table) != 173 or (current != len(table) and not args.plan):
        raise SystemExit(f"Expected 173 current rules cases, found {len(table)} source and {current} recorded")
    table.save()
    print(f"{len(table)} mapped, {current} recorded, {replayed} replayed, {complete} fully verified")
    if args.require_verified and complete != len(table):
        raise SystemExit(f"Native verification pending for {len(table) - complete} cases")


if __name__ == "__main__":
    main()
