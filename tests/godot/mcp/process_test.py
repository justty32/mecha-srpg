"""Real native MCP subprocess contract; no renderer or screenshot invocation."""
import json
from pathlib import Path
import subprocess
import sys
import os
import time
import argparse

ROOT = Path(__file__).resolve().parents[3]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", default=str(ROOT))
    parser.add_argument("--marker")
    parser.add_argument("--timeout", type=float, default=60)
    args = parser.parse_args()
    lines = [
        {"jsonrpc": "2.0", "id": "init", "method": "initialize", "params": {"protocolVersion": "2024-11-05"}},
        {"jsonrpc": "2.0", "method": "notifications/initialized"},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
        {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "ui_screenshot", "arguments": {}}},
        [],
        {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "battle_new", "arguments": {}}},
        {"jsonrpc": "2.0", "id": 5, "method": "missing"},
    ]
    source = "\n".join(json.dumps(line, ensure_ascii=False) for line in lines) + "\n\n{\n"
    source += json.dumps({"jsonrpc": "2.0", "id": "long", "method": "ping",
                          "params": {"padding": "戰" * 400000}}, ensure_ascii=False) + "\n"
    whitespace_id = "  戰\t\n \\\"  " * 100
    source += json.dumps({"jsonrpc": "2.0", "id": whitespace_id, "method": "ping"}, ensure_ascii=False) + "\n"
    if args.marker:
        source += json.dumps({"jsonrpc":"2.0", "id":"project", "method":"tools/call",
                                    "params":{"name":"battle_list_scenarios", "arguments":{}}}) + "\n"
    source += "\x00\n{\"jsonrpc\":"  # malformed final request deliberately has no newline
    flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS
    command = [sys.executable, "-IB", "scripts/godot/game-mcp.py", "--project", args.project]
    stamp = str(time.time_ns())
    native_evidence = ROOT / ".godot-tools/mcp" / ("native-" + stamp + ".json")
    started = time.monotonic()
    with subprocess.Popen(command, cwd=ROOT, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          text=True, encoding="utf-8", creationflags=flags,
                          env=dict(os.environ, MECHA_MCP_EVIDENCE=str(native_evidence))) as process:
        try:
            stdout, stderr = process.communicate(source, timeout=args.timeout)
        except subprocess.TimeoutExpired:
            subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           creationflags=subprocess.CREATE_NO_WINDOW, check=False)
            process.wait()
            print("FAIL timeout", file=sys.stderr)
            return 1
        code = process.returncode
        pid = process.pid
    failures = []
    try:
        replies = [json.loads(line) for line in stdout.splitlines()]
        if len(replies) != (13 if args.marker else 12): failures.append("response count")
        if replies[0]["result"]["protocolVersion"] != "2024-11-05": failures.append("initialize")
        if len(replies[1]["result"]["tools"]) != 26: failures.append("tools/list")
        if not replies[2]["result"]["isError"]: failures.append("capture unavailable")
        if replies[3]["error"]["code"] != -32600: failures.append("batch invalid")
        if not replies[4]["result"]["isError"]: failures.append("schema invalid")
        if replies[5]["error"]["code"] != -32601: failures.append("unknown method")
        if any(reply["error"]["code"] != -32700 for reply in replies[6:8]): failures.append("blank/malformed")
        if replies[8].get("id") != "long" or replies[8].get("result") != {}: failures.append("long UTF-8 request")
        if replies[9].get("id") != whitespace_id: failures.append("whitespace/escape id fidelity")
        start = 11 if args.marker else 10
        if any(reply.get("error", {}).get("code") != -32700 for reply in replies[start:start + 2]): failures.append("NUL/final partial JSON")
        if args.marker and (replies[10].get("id") != "project" or args.marker not in json.dumps(replies[10], ensure_ascii=False)):
            failures.append("selected project content marker")
    except (ValueError, KeyError, IndexError, TypeError) as error:
        failures.append(str(error))
    if code: failures.append("exit " + str(code))
    if "SCRIPT ERROR" in stderr or "ERROR:" in stderr: failures.append("engine errors")
    if "ObjectDB instances leaked" in stderr or "resources still in use" in stderr: failures.append("engine resource leaks")
    native = json.loads(native_evidence.read_text(encoding="utf-8")) if native_evidence.exists() else None
    if native is None or native.get("native_exit") != 0 or not native.get("waited"):
        failures.append("native process exit evidence")
    elif Path(native.get("project", "")).resolve() != Path(args.project).resolve():
        failures.append("native project evidence")
    record = {"exit": code, "pid": pid, "waited": True, "stdout": stdout,
              "stderr": stderr, "failures": failures, "screenshot_executed": False,
              "native": native, "input_bytes": len(source.encode("utf-8")),
              "elapsed_seconds": time.monotonic() - started}
    target = ROOT / ".godot-tools/mcp" / ("process-" + stamp + ".json")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({"exit": code, "failures": failures, "evidence": str(target.relative_to(ROOT))}))
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
