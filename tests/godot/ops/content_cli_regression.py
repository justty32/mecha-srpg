"""Original ops content CLI positive/negative cases through real headless processes."""
import argparse
import copy
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / ".godot-tools" / "ops"
FINGERPRINTS = ROOT / "tests/godot/ops/fixtures/manifest.json"


def fixture_hashes():
    rows = json.loads(FINGERPRINTS.read_text(encoding="utf-8"))["rows"]
    values = {}
    fixture_root = (ROOT / "tests/godot/ops/fixtures").resolve()
    for row in rows:
        path = (FINGERPRINTS.parent / row["destination_path"]).resolve()
        if not path.is_relative_to(fixture_root):
            raise RuntimeError("expected fixture fingerprint escaped native fixtures")
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if digest != row["sha256"]:
            raise RuntimeError("native fixture differs from recorded source fingerprint: " + row["destination_path"])
        values[row["destination_path"]] = digest
    if len(values) != 25:
        raise RuntimeError("native fixture fingerprint manifest incomplete")
    return values


def put(root, relative, value):
    target = (root / relative).resolve()
    if not target.is_relative_to(root.resolve()):
        raise RuntimeError("fixture target escaped repository-local case root")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=["all", "worldgen", "check"], default="all")
    parser.add_argument("--timeout", type=int, default=180)
    parser.add_argument("--godot", default=os.environ.get("MECHA_GODOT_EXE"),
                        help="Portable CI engine; otherwise use the existing Windows headless wrapper")
    args = parser.parse_args()
    if args.timeout < 1:
        parser.error("timeout must be positive")
    stamp = time.strftime("%Y%m%d-%H%M%S") + "-" + str(time.time_ns() % 1000000000)
    root = OUT / ("content-cli-" + stamp)
    if not root.resolve().is_relative_to(OUT.resolve()):
        raise RuntimeError("fixture root escaped local runtime")
    root.mkdir(parents=True, exist_ok=False)
    engine = shutil.which(args.godot) if args.godot else None
    if args.godot and not engine:
        candidate = Path(args.godot).resolve()
        if candidate.is_file():
            engine = str(candidate)
        else:
            parser.error("Godot executable does not exist")
    local_env = dict(os.environ, TMPDIR=str(root), TMP=str(root), TEMP=str(root),
                     APPDATA=str(root), LOCALAPPDATA=str(root),
                     XDG_CACHE_HOME=str(root), XDG_DATA_HOME=str(root), XDG_CONFIG_HOME=str(root))
    started = time.monotonic()
    evidence = {"fixture_hashes": fixture_hashes(), "case": args.case, "timeout_seconds": args.timeout, "results": []}
    evidence_path = root / "evidence.json"

    def save():
        evidence["elapsed_seconds"] = time.monotonic() - started
        evidence["fixture_unchanged"] = evidence["fixture_hashes"] == fixture_hashes()
        evidence_path.write_text(json.dumps(evidence, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    def run(label, mode, argv, expected, pattern):
        remaining = args.timeout - (time.monotonic() - started)
        if remaining < 1:
            raise TimeoutError("natural CLI case boundary: " + label)
        case_timeout = min(30, int(remaining))
        entry = "res://tests/godot/ops/content/cli_entry.gd"
        command = ([engine, "--headless", "--path", str(ROOT), "--script", entry, "--", mode, *argv]
                   if engine else [sys.executable, "-IB", "scripts/godot/headless.py", "--timeout",
                                   str(case_timeout), "--script", entry, "--", mode, *argv])
        print("CLI_CASE", label, flush=True)
        # The wrapper waits for and, on timeout, reaps only its own Godot tree.
        # This process waits synchronously and never starts a second engine.
        flags = (subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS) if os.name == "nt" else 0
        case_start = time.monotonic()
        timed_out = False
        with subprocess.Popen(command, cwd=ROOT, env=local_env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              encoding="utf-8", errors="replace", creationflags=flags) as process:
            child_pid = process.pid
            print("CLI_PROCESS", child_pid, label, flush=True)
            try:
                output, _ = process.communicate(timeout=case_timeout if engine else None)
                actual_exit = process.returncode
            except subprocess.TimeoutExpired:
                # Only the retained direct engine is killed and waited for.
                # These pure CLI entry points create no subprocesses.
                process.kill()
                output, _ = process.communicate()
                timed_out = True
                actual_exit = 124
            raw_exit = process.returncode
        log = root / (str(len(evidence["results"])).zfill(2) + ".log")
        log.write_text(output, encoding="utf-8")
        marker = re.search(r"^EVIDENCE (.+\.json) EFFECTIVE_EXIT (-?\d+) TIMED_OUT (True|False)$", output, re.MULTILINE)
        sidecar = None
        if engine:
            sidecar = {"engine_exit": raw_exit, "effective_exit": actual_exit,
                       "timed_out": timed_out, "elapsed_seconds": time.monotonic() - case_start,
                       "timeout_seconds": case_timeout, "portable": True, "pid": child_pid}
        elif marker:
            path = (ROOT / marker[1]).resolve()
            if not path.is_relative_to((ROOT / ".godot-tools" / "foundation").resolve()):
                raise RuntimeError("unexpected headless evidence path")
            sidecar = json.loads(path.read_text(encoding="utf-8"))
        passed = (actual_exit == expected and sidecar is not None and
                  sidecar["engine_exit"] == expected and sidecar["effective_exit"] == expected and
                  not sidecar["timed_out"] and not re.search(r"SCRIPT ERROR|^ERROR:", output, re.MULTILINE) and
                  f"RESULT CLI exit={expected}" in output and re.search(pattern, output) is not None)
        evidence["results"].append({"label": label, "command": command, "expected_exit": expected,
                                    "actual_exit": actual_exit, "pattern": pattern, "passed": passed,
                                    "pid": child_pid, "process_exit": raw_exit, "headless": sidecar,
                                    "log": log.relative_to(ROOT).as_posix()})
        save()
        if not passed:
            raise AssertionError(f"{label}: expected exit {expected} and /{pattern}/; see {log.relative_to(ROOT)}")

    try:
        if args.case in ("all", "worldgen"):
            run("original base world", "worldgen", ["--check", "res://content/base/world"], 0, r"0 errors")
            world = root / "world"
            for folder in ["maps", "regions", "wterrains", "places", "lanes"]:
                (world / folder).mkdir(parents=True)
            clean_map = {"id": "map/test", "name": "測試", "oldName": "", "width": 8, "height": 8,
                         "cellKm": 40, "fog": "charted", "darkRects": [{"x": 4, "y": 0, "w": 4, "h": 8}],
                         "riftRate": 1, "legend": {".": "wterrain/plain", "~": "wterrain/tidesea", "A": "wterrain/cloudwall"},
                         "base": {"rows": [".8"] * 8}, "region": {"legend": {"a": "test"}, "rows": ["a8"] * 8}}
            clean_place = {"id": "place/test", "name": "測試", "kind": "city", "at": {"x": 1, "y": 1},
                           "size": 3, "map": "map/test", "services": [], "tags": []}
            clean_lane = {"id": "lane/test", "a": "place/test", "b": "place/test", "kind": "orbital"}
            for name in ["plain", "tidesea", "cloudwall"]:
                put(world, f"wterrains/{name}.json", {"id": "wterrain/" + name})
            put(world, "regions/test.json", {"id": "regions/test", "map": "map/test", "regions": {"test": {"name": "測試"}}})

            def reset():
                put(world, "maps/test.json", clean_map)
                put(world, "places/test.json", clean_place)
                put(world, "lanes/test.json", clean_lane)

            reset()
            run("generated eight by eight clean fixture", "worldgen", ["--check", str(world)], 0, r"0 errors")
            mutations = [
                ("列寬", "maps/test.json", {**clean_map, "base": {"rows": [".7", *clean_map["base"]["rows"][1:]]}}, r"width"),
                ("列數", "maps/test.json", {**clean_map, "base": {"rows": clean_map["base"]["rows"][1:]}}, r"row count"),
                ("未知字元", "maps/test.json", {**clean_map, "base": {"rows": ["x8", *clean_map["base"]["rows"][1:]]}}, r"unknown layer glyph"),
                ("不存在地形", "maps/test.json", {**clean_map, "legend": {".": "wterrain/missing"}}, r"missing terrain"),
                ("地點越界", "places/test.json", {**clean_place, "at": {"x": 8, "y": 0}}, r"outside map"),
                ("footprint 越界", "places/test.json", {**clean_place, "at": {"x": 0, "y": 0}}, r"footprint outside"),
                ("潮海", "maps/test.json", {**clean_map, "base": {"rows": ["~8"] * 8}}, r"forbidden terrain"),
                ("雲嶂", "maps/test.json", {**clean_map, "base": {"rows": ["A8"] * 8}}, r"forbidden terrain"),
                ("航道端點", "lanes/test.json", {**clean_lane, "b": "place/missing"}, r"lane endpoint"),
                ("無 charted 地點", "places/test.json", {**clean_place, "at": {"x": 5, "y": 1}}, r"charted place"),
            ]
            for label, path, value, pattern in mutations:
                reset()
                put(world, path, value)
                run(label, "worldgen", ["--check", str(world)], 1, pattern)
            reset()
            put(world, "places/other.json", {**clean_place, "id": "place/other", "at": {"x": 2, "y": 1}})
            run("overlapping footprint", "worldgen", ["--check", str(world)], 1, r"overlap|one-cell gap")
            put(world, "places/other.json", {**clean_place, "id": "place/other", "at": {"x": 5, "y": 5}})
            run("footprint repaired without deleting test file", "worldgen", ["--check", str(world)], 0, r"0 errors")
        if args.case in ("all", "check"):
            fixture = ROOT / "tests/godot/ops/fixtures/grid40"
            pack = root / "pack"
            for path in fixture.rglob("*.json"):
                target = pack / path.relative_to(fixture)
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(path.read_bytes())
            map_path = pack / "world/maps/test40.json"
            clean = json.loads(map_path.read_text(encoding="utf-8"))
            broken = copy.deepcopy(clean)
            broken["base"]["rows"][0] = ".39"
            put(pack, "world/maps/test40.json", broken)
            run("check-world broken row", "check", [str(pack)], 1, r"row length")
            put(pack, "world/maps/test40.json", clean)
            run("check-world repaired row", "check", [str(pack)], 0, r"OK 0 errors")
        evidence["exit_code"] = 0
    except (AssertionError, TimeoutError, OSError, RuntimeError, ValueError, KeyError) as error:
        evidence["error"] = str(error)
        evidence["exit_code"] = 124 if isinstance(error, TimeoutError) else 1
        print(str(error), file=sys.stderr)
    finally:
        save()
    if not evidence["fixture_unchanged"]:
        evidence["exit_code"] = 1
        save()
    print("CONTENT_CLI", len(evidence["results"]), "cases", "EVIDENCE", evidence_path.relative_to(ROOT))
    return evidence["exit_code"]


if __name__ == "__main__":
    sys.exit(main())
