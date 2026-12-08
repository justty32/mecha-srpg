"""Own-loopback MCP serve/list/call/stop lifecycle; no UI capture."""
import json
from pathlib import Path
import socket
import subprocess
import sys
import time
import os
import argparse

ROOT = Path(__file__).resolve().parents[3]
RUNTIME = ROOT / ".godot-tools/mcp"
ENDPOINT = RUNTIME / "test-endpoint.json"
ENTRY = [sys.executable, "-IB", "scripts/godot/game-mcp.py"]
FLAGS = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", default=str(ROOT))
    parser.add_argument("--marker")
    args = parser.parse_args()
    entry = ENTRY + ["--project", args.project]
    RUNTIME.mkdir(parents=True, exist_ok=True)
    failures = []
    stamp = str(time.time_ns())
    native_evidence = RUNTIME / ("loopback-native-" + stamp + ".json")
    with (RUNTIME / "loopback-stdout.log").open("w", encoding="utf-8") as stdout, \
            (RUNTIME / "loopback-stderr.log").open("w", encoding="utf-8") as stderr:
        process = subprocess.Popen(entry + ["serve", "--socket", str(ENDPOINT)], cwd=ROOT,
                                   stdout=stdout, stderr=stderr, creationflags=FLAGS,
                                   env=dict(os.environ, MECHA_MCP_EVIDENCE=str(native_evidence)))
        address = None
        try:
            deadline = time.monotonic() + 20
            while time.monotonic() < deadline:
                if process.poll() is not None:
                    raise RuntimeError("serve exited before endpoint")
                try:
                    candidate = json.loads(ENDPOINT.read_text(encoding="utf-8"))
                    if candidate.get("pid") == process.pid:
                        address = candidate
                        break
                except (ValueError, OSError):
                    pass
                time.sleep(0.05)
            if address is None or address.get("host") != "127.0.0.1":
                raise RuntimeError("missing own loopback endpoint")

            def cli(*args, rpc=True):
                flags = ["--rpc-json"] if rpc else []
                return subprocess.run(entry + list(args) + ["--socket", str(ENDPOINT)] + flags,
                                      cwd=ROOT, text=True, encoding="utf-8", capture_output=True,
                                      creationflags=FLAGS, timeout=70)

            listed = cli("list")
            if listed.returncode or len(json.loads(listed.stdout)["result"]["tools"]) != 26:
                failures.append("list")
            if args.marker:
                scenarios = cli("call", "battle_list_scenarios", "{}")
                if scenarios.returncode or args.marker not in scenarios.stdout:
                    failures.append("selected project content marker")
            created = cli("call", "battle_new", json.dumps({"scenario": "scenario/skirmish-whitegloves",
                                                           "seed": 1, "rounds": 1, "autoAdvance": False}))
            initial = json.loads(created.stdout).get("result", {}).get("structuredContent", {})
            if created.returncode or not initial.get("id"):
                failures.append("shared session create")
            else:
                observed = cli("call", "battle_observe", json.dumps({"id": initial["id"]}), rpc=False)
                state = json.loads(observed.stdout.strip().splitlines()[-1])
                if observed.returncode or state.get("id") != initial["id"] or state.get("hash") != initial["hash"]:
                    failures.append("shared session observe/human CLI")
            plain_list = cli("list", rpc=False)
            if plain_list.returncode or "battle_act\t" not in plain_list.stdout:
                failures.append("human CLI list")
            invalid = cli("call", "battle_new", "{}")
            if invalid.returncode != 1 or not json.loads(invalid.stdout)["result"]["isError"]:
                failures.append("invalid args exit1")
            missing = cli("call", "missing", "{}")
            if missing.returncode != 1 or json.loads(missing.stdout)["error"]["code"] != -32602:
                failures.append("unknown tool exit1")
            stopped = cli("stop")
            if stopped.returncode or not json.loads(stopped.stdout).get("closed"):
                failures.append("stop")
            process.wait(timeout=15)
            if process.returncode:
                failures.append("serve exit " + str(process.returncode))
            try:
                with socket.create_connection(("127.0.0.1", address["port"]), timeout=1):
                    failures.append("listener remains")
            except OSError:
                pass
        except (ValueError, RuntimeError, OSError, subprocess.TimeoutExpired) as error:
            failures.append(str(error))
        finally:
            if process.poll() is None:
                subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               creationflags=subprocess.CREATE_NO_WINDOW, check=False)
                process.wait()
    diagnostic = (RUNTIME / "loopback-stderr.log").read_text(encoding="utf-8")
    if "SCRIPT ERROR" in diagnostic or "ERROR:" in diagnostic:
        failures.append("engine errors")
    if "ObjectDB instances leaked" in diagnostic or "resources still in use" in diagnostic:
        failures.append("engine resource leaks")
    native = json.loads(native_evidence.read_text(encoding="utf-8")) if native_evidence.exists() else None
    if native is None or native.get("native_exit") != 0 or not native.get("waited"):
        failures.append("native process exit evidence")
    record = {"failures": failures, "pid": process.pid, "exit": process.returncode,
              "waited": True, "address": address, "screenshot_executed": False, "native": native}
    (RUNTIME / ("loopback-" + stamp + ".json")).write_text(json.dumps(record, indent=2), encoding="utf-8")
    print(json.dumps(record))
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
