"""Normal root editor import must remain inert without MCP opt-in/environment."""
import json
from pathlib import Path
import re
import socket
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/godot"))
from mcp_native.config import CONSOLE, HOST, PORT, RUNTIME, environment
from mcp_native.process import launch, stop


def assert_port_free():
    with socket.socket() as listener:
        listener.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        listener.bind((HOST, PORT))


def main():
    env = environment()
    env.pop("MECHA_GODOT_MCP_RUNTIME", None)
    assert_port_free()
    stamp = str(time.time_ns())
    log_path = RUNTIME / ("normal-import-" + stamp + ".log")
    command = [str(CONSOLE), "--headless", "--no-header", "--editor", "--path", str(ROOT),
               "--audio-driver", "Dummy", "--single-threaded-scene", "--import", "--quit"]
    started, timed_out = time.monotonic(), False
    with log_path.open("w", encoding="utf-8") as log:
        process = launch(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            try:
                process.wait(timeout=120)
            except subprocess.TimeoutExpired:
                timed_out = True
        finally:
            stop(process)
    output = log_path.read_text(encoding="utf-8", errors="replace")
    failures = []
    if timed_out or process.returncode != 0: failures.append("engine exit/timeout")
    if re.search(r"SCRIPT ERROR|^ERROR:", output, re.MULTILINE): failures.append("engine errors")
    if "MCP repo-local user data:" in output or "MCP Plugin initialized" in output:
        failures.append("plugin initialized without opt-in")
    try:
        assert_port_free()
    except OSError:
        failures.append("MCP listener remains")
    record = {"failures": failures, "command": command, "pid": process.pid,
              "actual_exit": process.returncode, "effective_exit": int(bool(failures)),
              "waited": True, "timed_out": timed_out, "mcp_runtime_env_present": False,
              "elapsed_seconds": time.monotonic() - started,
              "log": log_path.relative_to(ROOT).as_posix()}
    evidence = log_path.with_suffix(".json")
    evidence.write_text(json.dumps(record, indent=2), encoding="utf-8")
    print(json.dumps(record))
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
