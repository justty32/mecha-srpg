"""Capture original read-only MCP definitions; never invoke screenshot tools."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import hashlib

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "tests/godot/oracles/mcp"
CAPTURE = r'''
import {createEnv} from './src/mcp/tool.ts';
import {createBattleTools} from './src/mcp/battle.ts';
import {createCampaignTools} from './src/mcp/campaign.ts';
import {createUiTools} from './src/mcp/ui.ts';
const env=createEnv();
const definitions=[...createBattleTools(env),...createCampaignTools(env),...createUiTools(env)];
console.log(JSON.stringify(definitions.map(({name,title,description,inputSchema})=>({name,...(title===undefined?{}:{title}),description,inputSchema}))));
'''
FUZZ_CAPTURE = r'''
import {loadContentDirs} from './src/content/loader.ts';
import {generate} from './test/fuzz/gen.ts';
const {db,errors}=loadContentDirs(['content/base']);
if(errors.length)throw Error(JSON.stringify(errors));
console.log(JSON.stringify(generate(db,2218,'random')));
'''


def inventory():
    sys.path.insert(0, str(ROOT / "wf/tools"))
    from tabledb import load
    path = ROOT / "wf/workflows/dispatch/handoffs/godot-runtime-tools/coverage.json"
    previous = {(row["source"], row["case"]): row for row in load(str(path)).rows} if path.exists() else {}
    path.write_text(json.dumps({"contract": "wf-table/1", "source": "REPORT.md",
                               "extracted": "2026-12-08", "columns": ["source", "case", "target", "status"],
                               "rows": []}), encoding="utf-8")
    table = load(str(path))
    files = sorted((ROOT / "src/mcp").glob("*.test.ts")) + [ROOT / "test/fuzz/fuzz.test.ts"]
    for file in files:
        for case in re.findall(r'''(?<![\w])(?:test|it)\(\s*["']([^"']+)''', file.read_text(encoding="utf-8")):
            source = file.relative_to(ROOT).as_posix()
            old = previous.get((source, case), {})
            table.add({"source": source, "case": case,
                       "target": old.get("target", "tests/godot/mcp/protocol_runner.gd" if file.name == "protocol.test.ts" else "pending"),
                       "status": old.get("status", "environment-unverified" if file.name == "ui.test.ts" else "implementation-pending")})
    table.save()
    print(json.dumps({"inventory_cases": len(table.rows)}))


def source_digest():
    paths = sorted(list((ROOT / "src").rglob("*.ts")) +
                   list((ROOT / "test/fuzz").glob("*.ts")) +
                   list((ROOT / "scripts/content").glob("*.ts")) +
                   list((ROOT / "content/lore").glob("*.ts")))
    digest = hashlib.sha256()
    for path in paths:
        digest.update(path.relative_to(ROOT).as_posix().encode("utf-8") + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return len(paths), digest.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--node")
    parser.add_argument("--inventory", action="store_true")
    parser.add_argument("--protocol", action="store_true")
    parser.add_argument("--fuzz-fixture", action="store_true")
    parser.add_argument("--stats", action="store_true")
    parser.add_argument("--fuzz-selftests", action="store_true")
    parser.add_argument("--mcp-tests", action="store_true")
    parser.add_argument("--mcp-e2e", action="store_true")
    parser.add_argument("--lore", action="store_true")
    parser.add_argument("--lore-root")
    parser.add_argument("--timeout", type=int, default=30)
    args = parser.parse_args()
    if args.inventory:
        inventory()
        return 0
    if not args.node:
        parser.error("--node required for source capture")
    runtime = ROOT / ".godot-tools/mcp-baseline"
    runtime.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, TEMP=str(runtime), TMP=str(runtime), TMPDIR=str(runtime),
               APPDATA=str(runtime), LOCALAPPDATA=str(runtime),
               NODE_COMPILE_CACHE=str(runtime / "node-compile-cache"))
    env.pop("NODE_V8_COVERAGE", None)
    if args.lore_root:
        root = (ROOT / args.lore_root).resolve()
        if not root.is_relative_to(ROOT) or not root.is_dir(): parser.error("lore root must be an existing repository-local directory")
        env["MECHA_LORE_REFERENCE_ROOT"] = str(root)
    started = time.monotonic()
    source_count, before_digest = source_digest()
    flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS
    tools_out = ROOT / "tests/godot/oracles/tools"
    if args.lore:
        command = [args.node, "tests/godot/tools/lore_reference.mjs"]
    elif args.mcp_e2e:
        command = [args.node, "--test-concurrency=1", "--test", "src/mcp/e2e.test.ts"]
    elif args.mcp_tests:
        files = [p.relative_to(ROOT).as_posix() for p in sorted((ROOT / "src/mcp").glob("*.test.ts"))
                 if p.name not in {"ui.test.ts", "cli.test.ts", "e2e.test.ts"}]
        command = [args.node, "--import", "./tests/godot/mcp/fs_redirect.mjs", "--test-concurrency=1", "--test", *files]
    elif args.fuzz_selftests:
        command = [args.node, "--test-concurrency=1", "--test-name-pattern=自我測試", "--test", "test/fuzz/fuzz.test.ts"]
    elif args.stats:
        tools_out.mkdir(parents=True, exist_ok=True)
        command = [args.node, "scripts/content/stats.ts", "--json", "tests/godot/oracles/tools/stats.json"]
    elif args.fuzz_fixture:
        command = [args.node, "--input-type=module", "-e", FUZZ_CAPTURE]
    elif args.protocol:
        command = [args.node, "--test-concurrency=1", "--test", "src/mcp/protocol.test.ts"]
    else:
        command = [args.node, "--input-type=module", "-e", CAPTURE]
    with subprocess.Popen(command, cwd=ROOT,
                          env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          text=True, encoding="utf-8", creationflags=flags) as process:
        import ctypes
        kernel = ctypes.windll.kernel32
        kernel.OpenProcess.restype = ctypes.c_void_p
        handle = kernel.OpenProcess(0x0200 | 0x0400, False, process.pid)
        if handle:
            mask = ctypes.c_size_t()
            system = ctypes.c_size_t()
            if kernel.GetProcessAffinityMask(ctypes.c_void_p(handle), ctypes.byref(mask), ctypes.byref(system)):
                bits = [1 << i for i in range(64) if mask.value & (1 << i)][:2]
                kernel.SetProcessAffinityMask(ctypes.c_void_p(handle), ctypes.c_size_t(sum(bits)))
            kernel.CloseHandle(ctypes.c_void_p(handle))
        timed_out = False
        try:
            stdout, stderr = process.communicate(timeout=args.timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           creationflags=subprocess.CREATE_NO_WINDOW, check=False)
            stdout, stderr = process.communicate()
        actual_exit = process.returncode
        code = 124 if timed_out else actual_exit
    OUT.mkdir(parents=True, exist_ok=True)
    record = {"source_exit": actual_exit, "effective_exit": code, "timed_out": timed_out,
              "elapsed_seconds": time.monotonic() - started,
              "stderr": stderr, "screenshot_executed": False, "source_count": source_count,
              "source_before": before_digest, "source_after": source_digest()[1]}
    record["source_unchanged"] = record["source_before"] == record["source_after"]
    record["stdout"] = stdout if args.protocol or args.stats or args.fuzz_selftests or args.mcp_tests or args.mcp_e2e or args.lore else "capture stored separately"
    for stream, output in [("stdout", stdout), ("stderr", stderr)]:
        encoded = output.encode("utf-8")
        record[stream + "_bytes"] = len(encoded)
        record[stream + "_sha256"] = hashlib.sha256(encoded).hexdigest()
        if len(encoded) > 200000:
            record[stream] = output[:25000] + "\n[bounded evidence; see byte count and SHA256]\n" + output[-25000:]
            record[stream + "_bounded"] = True
    evidence_name = "mcp-tests-baseline.json" if args.mcp_tests else "fuzz-tests-baseline.json" if args.fuzz_selftests else "protocol-baseline.json" if args.protocol else "stats-baseline.json" if args.stats else "fuzz-baseline.json" if args.fuzz_fixture else "baseline.json"
    evidence_dir = tools_out if args.stats or args.fuzz_fixture or args.fuzz_selftests else OUT
    if args.lore: evidence_dir, evidence_name = tools_out, "lore-baseline.json"
    if args.mcp_e2e: evidence_name = "mcp-e2e-baseline.json"
    evidence_dir.mkdir(parents=True, exist_ok=True)
    (evidence_dir / evidence_name).write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding="utf-8")
    if code:
        print(record["stderr"], file=sys.stderr)
        return code
    if args.protocol or args.stats or args.fuzz_selftests or args.mcp_tests or args.mcp_e2e or args.lore:
        if record.get("stdout_bounded"):
            print(json.dumps({"source_exit": actual_exit, "stdout_bytes": record["stdout_bytes"],
                              "stdout_sha256": record["stdout_sha256"], "evidence": evidence_name}))
        else:
            print(stdout, end="")
        return 0
    if args.fuzz_fixture:
        fixture = json.loads(stdout)
        (tools_out / "seed2218-random.json").write_text(json.dumps(fixture, ensure_ascii=False, indent=1), encoding="utf-8")
        print(json.dumps({"source_exit": code, "seed": 2218, "mode": "random"}))
        return 0
    definitions = json.loads(stdout)
    (ROOT / "game/mcp/definitions.json").write_text(json.dumps(definitions, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({"exit": code, "tools": len(definitions), "screenshot_executed": False}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
