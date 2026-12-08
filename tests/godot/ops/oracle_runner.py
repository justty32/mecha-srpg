"""Run an operations source-oracle generator in a single scheduled Node tree."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / ".godot-tools" / "ops"


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("area", choices=("foundation", "services", "integration", "validation"))
    parser.add_argument("--script", help="Explicit recorder; required for integration v2 routes")
    parser.add_argument("--timeout", type=int, default=180)
    parser.add_argument("--argument", action="append", default=[], help="One generator argument; repeat as needed")
    args = parser.parse_args()
    if args.area == "integration" and not args.script:
        parser.error("integration requires --script time_source.mjs, sortie_source.mjs, or text/source_oracle.mjs; the unused generic prototype is preserved under .godot-tools/superseded/ops-integration")
    args.script = args.script or "generate.mjs"
    directory = ROOT / "tests" / "godot" / "oracles" / "ops" / args.area
    script = (directory / args.script).resolve()
    if not script.is_relative_to(directory.resolve()) or script.suffix not in (".mjs", ".ts", ".js"):
        parser.error("generator must be a script inside its assigned oracle directory")
    if not script.is_file():
        parser.error("generator does not exist")
    node = shutil.which("node")
    if not node:
        raise RuntimeError("Existing native Node 24 is required")
    if OUT.resolve() != OUT:
        raise RuntimeError("Refusing redirected runtime directory")
    OUT.mkdir(parents=True, exist_ok=True)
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
    stem = "oracle-" + args.area + "-" + time.strftime("%Y%m%d-%H%M%S")
    log_path = OUT / (stem + ".log")
    command = [node, str(script), *args.argument]
    started = time.monotonic()
    with log_path.open("w", encoding="utf-8") as log:
        with subprocess.Popen(command, cwd=ROOT, env=env, creationflags=flags,
                              stdout=log, stderr=subprocess.STDOUT) as process:
            print("ORACLE", args.area, "PID", process.pid, flush=True)
            try:
                code = process.wait(timeout=args.timeout)
            except subprocess.TimeoutExpired:
                subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               creationflags=subprocess.CREATE_NO_WINDOW, check=False)
                process.wait()
                code = 124
    evidence = {"command": command, "timeout_seconds": args.timeout,
                "node": version, "exit_code": code,
                "elapsed_seconds": time.monotonic() - started,
                "log": log_path.relative_to(ROOT).as_posix()}
    record = OUT / (stem + ".json")
    record.write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
    print(log_path.read_text(encoding="utf-8", errors="replace")[-5000:])
    print("EVIDENCE", record.relative_to(ROOT).as_posix())
    return code


if __name__ == "__main__":
    sys.exit(main())
