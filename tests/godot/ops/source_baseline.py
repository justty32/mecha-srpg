"""Record the unchanged operations TypeScript baseline with existing native Node."""
import argparse
import difflib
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
SOURCE_DIRS = ("src/ops", "test/campaigns", "content/base/world")
REDIRECTED_TESTS = ("src/ops/content/load.test.ts", "src/ops/content/worldgen.test.ts")


def prepare_tests(evidence):
    """Copy only tests with hard-coded /tmp writes; keep all assertions unchanged."""
    copied = OUT / "source-copies"
    copied.mkdir(parents=True, exist_ok=True)
    replacements = {}
    records = []
    for relative in REDIRECTED_TESTS:
        original = ROOT / relative
        before = original.read_text(encoding="utf-8")
        edits = [('mkdtempSync("/tmp/', 'mkdtempSync("' + OUT.as_posix() + '/')]
        after = before
        # A copied test resolves source imports and its original fixtures at their
        # original location. Only temporary writes move into this repository.
        for match in re.finditer(r'from "(\.[^"]+)"', before):
            edits.append((match[0], 'from "' + (original.parent / match[1]).resolve().as_uri() + '"'))
        edits.append(("import.meta.dirname", json.dumps(original.parent.as_posix())))
        for old, new in edits:
            after = after.replace(old, new)
        recovered = after
        for old, new in reversed(edits):
            recovered = recovered.replace(new, old)
        if recovered != before:
            raise RuntimeError("Source copy transformation is not exactly reversible: " + relative)
        target = copied / original.name
        target.write_text(after, encoding="utf-8")
        difference = "".join(difflib.unified_diff(before.splitlines(keepends=True),
                                                after.splitlines(keepends=True),
                                                fromfile=relative, tofile=target.relative_to(ROOT).as_posix()))
        (copied / (original.name + ".patch")).write_text(difference, encoding="utf-8")
        replacements[relative] = target.relative_to(ROOT).as_posix()
        records.append({"source": relative, "copy": replacements[relative],
                        "source_sha256": hashlib.sha256(original.read_bytes()).hexdigest(),
                        "copy_sha256": hashlib.sha256(after.encode()).hexdigest(),
                        "reverse_text_identity": recovered == before,
                        "changed_lines": len(difference.splitlines())})
    evidence["redirected_tests"] = records
    # Inspection evidence covers the entire source dependency directories, not only
    # the two known writers. False positives (domain spawnActor) remain reviewable.
    pattern = re.compile(r"mkdtemp|mkdir|writeFile|appendFile|rmSync|unlink|rename|copyFile|"
                         r"spawnSync|execSync|child_process|/tmp|tmpdir|GOLDEN_UPDATE")
    hits = []
    for folder in ("src/core", "src/content", "src/rules", "src/ai", "src/sim", "src/ops", "test/campaigns"):
        for path in sorted((ROOT / folder).rglob("*.ts")):
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if pattern.search(line):
                    hits.append({"path": path.relative_to(ROOT).as_posix(), "line": number, "text": line})
    (OUT / "source-side-effects.json").write_text(json.dumps(hits, ensure_ascii=False, indent=2),
                                                 encoding="utf-8")
    return [replacements.get(test, test) for test in evidence["tests"]]


def manifest():
    files = []
    for folder in SOURCE_DIRS:
        for path in sorted((ROOT / folder).rglob("*")):
            if path.is_file():
                raw = path.read_bytes()
                files.append({"path": path.relative_to(ROOT).as_posix(),
                              "bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest()})
    encoded = json.dumps(files, ensure_ascii=False, separators=(",", ":")).encode()
    tests = sorted(p.relative_to(ROOT).as_posix()
                   for folder in ("src/ops", "test/campaigns")
                   for p in (ROOT / folder).rglob("*.test.ts"))
    return {"head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT,
                                             text=True).strip(),
            "source_sha256": hashlib.sha256(encoded).hexdigest(),
            "source_count": len(files), "files": files, "tests": tests}


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest-only", action="store_true")
    parser.add_argument("--prepare-only", action="store_true")
    parser.add_argument("--timeout", type=int, default=1200)
    parser.add_argument("--start", type=int, default=0, help="First source file index (inclusive)")
    parser.add_argument("--stop", type=int, help="Last source file index (exclusive)")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    evidence = manifest()
    stop = len(evidence["tests"]) if args.stop is None else args.stop
    if not 0 <= args.start < stop <= len(evidence["tests"]):
        parser.error("source file slice must be nonempty and within the original test list")
    evidence["selected_tests"] = evidence["tests"][args.start:stop]
    evidence["slice"] = {"start": args.start, "stop": stop}
    stamp = time.strftime("%Y%m%d-%H%M%S")
    record = OUT / ("baseline-" + stamp + ".json")
    arguments = prepare_tests(evidence)[args.start:stop] if not args.manifest_only else []
    if args.manifest_only or args.prepare_only:
        record.write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
        print("MANIFEST", record.relative_to(ROOT).as_posix(), evidence["source_count"],
              evidence["source_sha256"], "TEST_FILES", len(evidence["tests"]))
        return 0
    node = shutil.which("node")
    if not node:
        raise RuntimeError("Existing native Node 24 is required; no installation is performed")
    env = dict(os.environ, TMPDIR=str(OUT), TMP=str(OUT), TEMP=str(OUT),
               APPDATA=str(OUT), LOCALAPPDATA=str(OUT),
               XDG_CACHE_HOME=str(OUT), NODE_DISABLE_COMPILE_CACHE="1")
    env.pop("GOLDEN_UPDATE", None)
    env.pop("NODE_OPTIONS", None)
    flags = subprocess.CREATE_NO_WINDOW | subprocess.IDLE_PRIORITY_CLASS
    version = subprocess.check_output([node, "--version"], cwd=ROOT, env=env,
                                      creationflags=flags, text=True).strip()
    if int(version.lstrip("v").split(".")[0]) < 24:
        raise RuntimeError("Existing native Node must be version 24 or newer")
    prefix = [node, "--test", "--test-isolation=none", "--test-concurrency=1", "--test-reporter=tap"]
    log_path = OUT / ("baseline-" + stamp + ".log")
    started = time.monotonic()
    results = []
    code = 0
    with log_path.open("w", encoding="utf-8") as log:
        for original, argument in zip(evidence["selected_tests"], arguments):
            remaining = args.timeout - (time.monotonic() - started)
            if remaining <= 0:
                code = 124
                break
            log.write("\nSOURCE_FILE " + original + "\n")
            log.flush()
            command = prefix + [argument]
            with subprocess.Popen(command, cwd=ROOT, env=env, creationflags=flags,
                                  stdout=log, stderr=subprocess.STDOUT) as process:
                print("RUN", original, "PID", process.pid, flush=True)
                try:
                    file_code = process.wait(timeout=remaining)
                except subprocess.TimeoutExpired:
                    # Retained live handle: never kill by name or PGID.
                    subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                   creationflags=subprocess.CREATE_NO_WINDOW, check=False)
                    process.wait()
                    file_code = 124
            results.append({"source": original, "command": command, "exit_code": file_code})
            code = code or file_code
            if file_code == 124:
                break
    after = manifest()
    evidence.update(results=results, node=version, exit_code=code,
                    timeout_seconds=args.timeout,
                    elapsed_seconds=time.monotonic() - started,
                    log=log_path.relative_to(ROOT).as_posix(),
                    after_source_sha256=after["source_sha256"],
                    source_unchanged=evidence["source_sha256"] == after["source_sha256"])
    record.write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
    print(log_path.read_text(encoding="utf-8", errors="replace")[-6500:])
    print("EVIDENCE", record.relative_to(ROOT).as_posix())
    print("SOURCE_UNCHANGED", evidence["source_unchanged"], "EXIT", code)
    return code if evidence["source_unchanged"] else 1


if __name__ == "__main__":
    sys.exit(main())
