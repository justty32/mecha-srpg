import argparse
import socket
import subprocess
import re
import sys
import json
import time
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from mcp_native.config import ROOT, PROJECT, RUNTIME, CONSOLE, HOST, PORT, environment
from mcp_native.provision import provision
from mcp_native.smoke import probe
from mcp_native.process import launch, stop

def run_godot(env, project, smoke, read_only=False):
    stamp = str(time.time_ns())
    started = time.monotonic()
    with socket.socket() as test_socket:
        test_socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        test_socket.bind((HOST, PORT))
    command = [str(CONSOLE), "--headless", "--editor", "--path", str(project),
               "--audio-driver", "Dummy",
               "--log-file", str(RUNTIME / ("mcp-godot-" + stamp + ".log")), "--single-threaded-scene",
               "--max-fps", "30"]
    # 用相同入口驗證，讓 Godot 在有上限的 smoke 模式自行正常關閉。
    if smoke:
        command += ["--quit-after", "480"]
    command += ["--", "--mcp-server", f"--mcp-port={PORT}", "--mcp-transport=http"]
    if not smoke:
        process = launch(command, cwd=project, env=env)
        try:
            return process.wait()
        finally:
            stop(process)
    log_path = RUNTIME / ("mcp-console-" + stamp + ".log")
    failure, timed_out = None, False
    with log_path.open("w", encoding="utf-8") as log:
        with launch(command, cwd=project, env=env, stdout=log,
                    stderr=subprocess.STDOUT) as process:
            try:
                probe(process, project, read_only)
            except KeyboardInterrupt:
                failure = "interrupted"
                stop(process)
            except Exception as error:
                failure = str(error)
            finally:
                try:
                    code = process.wait(timeout=40)
                except subprocess.TimeoutExpired:
                    timed_out = True
                    stop(process)
            code = process.returncode
    diagnostic = log_path.read_text(encoding="utf-8", errors="replace")
    engine_error = bool(re.search(r"SCRIPT ERROR|^ERROR:|ObjectDB instances leaked|resources still in use", diagnostic, re.MULTILINE))
    effective = 124 if timed_out else code or int(bool(failure or engine_error))
    evidence = {"command": command, "project": str(project), "read_only": read_only,
                "pid": process.pid, "actual_exit": code, "effective_exit": effective,
                "waited": True, "timed_out": timed_out, "probe_error": failure,
                "engine_error": engine_error, "elapsed_seconds": time.monotonic() - started,
                "log": log_path.relative_to(ROOT).as_posix()}
    record = log_path.with_suffix(".json")
    record.write_text(json.dumps(evidence, indent=2), encoding="utf-8")
    print("EVIDENCE", record.relative_to(ROOT).as_posix(), json.dumps(evidence), flush=True)
    return effective


def main():
    parser = argparse.ArgumentParser(description="Repo-local Godot MCP Native tooling (Windows headless)")
    parser.add_argument("action", choices=("prepare", "serve", "smoke"))
    parser.add_argument("--project", type=Path, default=PROJECT)
    parser.add_argument("--read-only", action="store_true", help="Smoke only: use read-only project probes")
    options = parser.parse_args()
    env = environment()
    project = options.project.absolute()
    if project.resolve() != project or not project.is_relative_to(ROOT):
        parser.error("Choose an existing Godot project inside this repo, without links.")
    if project != PROJECT and not (project / "project.godot").is_file():
        parser.error("Custom projects need project.godot.")
    if options.read_only and options.action != "smoke": parser.error("--read-only applies to smoke only")
    if options.action == "prepare":
        provision(env, project)
        return 0
    if not (project / "addons/godot_mcp/plugin.cfg").is_file():
        parser.error("Run prepare first.")
    return run_godot(env, project, options.action == "smoke", options.read_only or project != PROJECT)


if __name__ == "__main__":
    raise SystemExit(main())
