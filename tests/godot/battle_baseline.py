"""Run the unchanged battle baseline with repository-local temporary paths."""
import argparse
import difflib
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / ".godot-tools" / "battle-source"
SOURCE_DIRS = ("src/rules", "src/ai", "src/sim", "test/rules", "test/ai", "test/sim", "test/scenarios", "test/golden")


def manifest():
    paths = [ROOT / "test/golden.test.ts"]
    for folder in SOURCE_DIRS:
        paths.extend(p for p in (ROOT / folder).rglob("*") if p.is_file())
    rows = [{"path": p.relative_to(ROOT).as_posix(), "bytes": p.stat().st_size,
             "sha256": hashlib.sha256(p.read_bytes()).hexdigest()} for p in sorted(paths)]
    digest = hashlib.sha256(json.dumps(rows, ensure_ascii=False, separators=(",", ":")).encode()).hexdigest()
    return {"source_sha256": digest, "files": rows, "source_count": len(rows)}


def local_test(path):
    original = path.read_text(encoding="utf-8")
    transformed = original.replace("/tmp/", OUT.as_posix() + "/tmp/")
    if transformed == original:
        return path.relative_to(ROOT).as_posix(), None
    # Both original test/sim and target .godot-tools/battle-source have depth two;
    # existing ../../src imports therefore retain their exact targets.
    target = OUT / path.name
    target.write_text(transformed, encoding="utf-8")
    patch = "".join(difflib.unified_diff(original.splitlines(True), transformed.splitlines(True),
                                      fromfile=path.relative_to(ROOT).as_posix(), tofile=target.relative_to(ROOT).as_posix()))
    (OUT / (path.name + ".diff")).write_text(patch, encoding="utf-8")
    restored = transformed.replace(OUT.as_posix() + "/tmp/", "/tmp/")
    if restored != original:
        raise RuntimeError("Test rewrite changed more than temporary path prefixes")
    return target.relative_to(ROOT).as_posix(), {"original": path.relative_to(ROOT).as_posix(),
        "copy": target.relative_to(ROOT).as_posix(), "source_sha256": hashlib.sha256(original.encode()).hexdigest(),
        "copy_sha256": hashlib.sha256(transformed.encode()).hexdigest(), "path_only_roundtrip": True}


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--timeout", type=int, default=1200)
    parser.add_argument("--manifest-only", action="store_true")
    parser.add_argument("--group", choices=("rules", "ai", "sim", "all"), default="all")
    parser.add_argument("--oracle", help="Repository-local tests/godot/oracles TypeScript producer")
    parser.add_argument("--oracle-arg", action="append", default=[], help="One producer argument; repeat for multiple arguments")
    args = parser.parse_args()
    if args.oracle and (not args.oracle.startswith(("tests/godot/oracles/", "tests/godot/core/js_json/", "tests/godot/rules/")) or ".." in args.oracle):
        parser.error("oracle must be inside an approved Godot test producer directory")
    if args.oracle_arg and not args.oracle:
        parser.error("--oracle-arg requires --oracle")
    OUT.mkdir(parents=True, exist_ok=True)
    evidence = manifest()
    evidence["head"] = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    tests = []
    if args.group in ("all", "rules"):
        tests += sorted((ROOT / "src/rules").glob("*.test.ts"))
        tests += sorted((ROOT / "test/rules").glob("*.test.ts"))
        tests += [ROOT / "test/golden.test.ts"]
    for group in ("ai", "sim"):
        if args.group in ("all", group):
            tests += sorted((ROOT / ("test/" + group)).glob("*.test.ts"))
    copies = [] if args.oracle else [local_test(p) for p in tests]
    evidence["tests"] = [p.relative_to(ROOT).as_posix() for p in tests]
    evidence["temporary_path_adapters"] = [copy for _, copy in copies if copy]
    stamp = time.strftime("%Y%m%d-%H%M%S")
    label = "oracle-" + Path(args.oracle).parent.name if args.oracle else args.group
    record = OUT / (label + "-" + stamp + ".json")
    if args.manifest_only:
        record.write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
        print("MANIFEST", record, "FILES", len(tests), evidence["source_sha256"])
        return 0
    node = shutil.which("node")
    if not node:
        raise RuntimeError("Existing native Node 24 required")
    env = dict(os.environ, TMPDIR=str(OUT), TMP=str(OUT), TEMP=str(OUT),
               APPDATA=str(OUT), LOCALAPPDATA=str(OUT), XDG_CACHE_HOME=str(OUT))
    env.pop("GOLDEN_UPDATE", None)
    flags = subprocess.CREATE_NO_WINDOW | subprocess.IDLE_PRIORITY_CLASS
    version = subprocess.check_output([node, "--version"], cwd=ROOT, env=env, creationflags=flags, text=True).strip()
    if int(version.lstrip("v").split(".")[0]) < 24:
        raise RuntimeError("Node 24 required")
    command = ([node, args.oracle, *args.oracle_arg] if args.oracle else
               [node, "--test", "--test-concurrency=1", "--test-reporter=tap", *[path for path, _ in copies]])
    log_path = OUT / (label + "-" + stamp + ".log")
    started = time.monotonic()
    with log_path.open("w", encoding="utf-8") as log:
        with subprocess.Popen(command, cwd=ROOT, env=env, creationflags=flags,
                              stdout=log, stderr=subprocess.STDOUT) as process:
            print("PID", process.pid, "LOG", log_path.relative_to(ROOT).as_posix(), flush=True)
            try:
                code = process.wait(timeout=args.timeout)
            except subprocess.TimeoutExpired:
                subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               creationflags=subprocess.CREATE_NO_WINDOW, check=False)
                process.wait()
                code = 124
    after = manifest()
    evidence.update(command=command, node=version, exit_code=code,
                    elapsed_seconds=time.monotonic()-started, log=log_path.relative_to(ROOT).as_posix(),
                    after_source_sha256=after["source_sha256"],
                    source_unchanged=evidence["source_sha256"] == after["source_sha256"])
    record.write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
    print(log_path.read_text(encoding="utf-8", errors="replace")[-6500:])
    print("EVIDENCE", record.relative_to(ROOT).as_posix(), "SOURCE_UNCHANGED", evidence["source_unchanged"], "EXIT", code)
    return code if evidence["source_unchanged"] else 1


if __name__ == "__main__":
    sys.exit(main())
