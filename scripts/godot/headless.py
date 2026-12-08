"""Run native Godot tests with repository-local data and reliable exit status."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
RUNTIME = ROOT / ".godot-tools" / "foundation"
EXE = ROOT / "Godot_v4.7.2-stable_win64_console.exe"


def normalize_output(output):
    return re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", output)


def output_failures(output):
    plain = normalize_output(output)
    failures = []
    if re.search(r"SCRIPT ERROR|^\s*ERROR:", plain, re.MULTILINE):
        failures.append("engine-error")
    if re.search(r"^\s*WARNING:.*(?:ObjectDB instances leaked at exit|"
                 r"resources still in use at exit)", plain, re.MULTILINE):
        failures.append("unreleased-resources")
    if "RESULT " not in plain:
        failures.append("missing-result")
    return failures


def environment():
    if RUNTIME.resolve() != RUNTIME:
        raise RuntimeError("Refusing redirected runtime directory")
    RUNTIME.mkdir(parents=True, exist_ok=True)
    return dict(os.environ, APPDATA=str(RUNTIME), LOCALAPPDATA=str(RUNTIME),
                TMP=str(RUNTIME), TEMP=str(RUNTIME), TMPDIR=str(RUNTIME),
                XDG_DATA_HOME=str(RUNTIME), XDG_CACHE_HOME=str(RUNTIME),
                MECHA_GODOT_RUNTIME=RUNTIME.as_posix())


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--timeout", type=int, default=180)
    parser.add_argument("--script", default="res://tests/godot/runner.gd")
    parser.add_argument("arguments", nargs="*")
    args = parser.parse_args()
    if not args.script.startswith("res://") or ".." in args.script:
        parser.error("script must be a repository res:// path")
    env = environment()
    stamp = time.strftime("%Y%m%d-%H%M%S") + "-" + str(time.time_ns() % 1_000_000_000).zfill(9)
    log_path = RUNTIME / ("headless-" + stamp + ".log")
    command = [str(EXE), "--headless", "--path", str(ROOT), "--audio-driver", "Dummy",
               "--script", args.script, "--", *args.arguments]
    flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS
    started = time.monotonic()
    timed_out = False
    with log_path.open("w", encoding="utf-8") as log:
        with subprocess.Popen(command, cwd=ROOT, env=env, stdout=log,
                              stderr=subprocess.STDOUT, creationflags=flags) as process:
            try:
                code = process.wait(timeout=args.timeout)
            except subprocess.TimeoutExpired:
                timed_out = True
                subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               creationflags=subprocess.CREATE_NO_WINDOW, check=False)
                process.wait()
                code = 124
            engine_exit = process.returncode
            pid = process.pid
    output = log_path.read_text(encoding="utf-8", errors="replace")
    print(output, end="")
    print("LOG", log_path.relative_to(ROOT).as_posix())
    failures = output_failures(output)
    if failures:
        code = code or 1
    evidence = {"command": command, "pid": pid, "requested_timeout_seconds": args.timeout,
                "elapsed_seconds": time.monotonic() - started,
                "engine_exit": engine_exit, "effective_exit": code, "timed_out": timed_out,
                "log": log_path.relative_to(ROOT).as_posix(),
                "output_failures": failures}
    record = log_path.with_suffix(".json")
    record.write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
    print("EVIDENCE", record.relative_to(ROOT).as_posix(), "EFFECTIVE_EXIT", code, "TIMED_OUT", timed_out)
    return code


if __name__ == "__main__":
    sys.exit(main())
