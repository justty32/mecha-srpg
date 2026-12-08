"""Run one authorized source slice with local temp and captured real TAP exit."""
from pathlib import Path
import argparse
import json
import os
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[5]
HERE = Path(__file__).parent
SLICES = {"viewmodel-info": ("src/ui-adapter/vm/viewmodel.test.ts", "B04|B05|B06|目標出口|敵方未偵察層")}


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("slice", choices=SLICES)
    parser.add_argument("--timeout", type=int, default=60)
    args = parser.parse_args()
    runtime = ROOT / ".godot-tools/foundation/ui-parity-node"
    if runtime.resolve() != runtime:
        raise RuntimeError("Refusing redirected runtime directory")
    runtime.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, TEMP=str(runtime), TMP=str(runtime), TMPDIR=str(runtime),
               APPDATA=str(runtime), LOCALAPPDATA=str(runtime), NODE_DISABLE_COMPILE_CACHE="1")
    filename, pattern = SLICES[args.slice]
    command = [shutil.which("node") or "node", "--test", "--test-concurrency=1", "--test-isolation=none",
               "--test-reporter=tap", "--test-name-pattern=" + pattern, filename]
    stamp = "node-" + time.strftime("%Y%m%d-%H%M%S")
    log_path = runtime / (stamp + ".log")
    started = time.monotonic()
    flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS
    timeout = False
    with log_path.open("wb") as output:
        with subprocess.Popen(command, cwd=ROOT, env=env, stdout=output, stderr=subprocess.STDOUT,
                              creationflags=flags) as process:
            try:
                actual = process.wait(timeout=args.timeout)
            except subprocess.TimeoutExpired:
                timeout = True
                subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                               creationflags=subprocess.CREATE_NO_WINDOW, stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, check=False)
                process.wait()
                actual = process.returncode
            pid = process.pid
    effective = 124 if timeout else actual
    record = {"command": command, "pid": pid, "engine_exit": actual, "effective_exit": effective,
              "timed_out": timeout, "elapsed_seconds": time.monotonic() - started,
              "log": log_path.relative_to(ROOT).as_posix()}
    log_path.with_suffix(".json").write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding="utf-8")
    print(log_path.read_text(encoding="utf-8", errors="replace"))
    print("EVIDENCE", log_path.with_suffix(".json").relative_to(ROOT).as_posix(), "EFFECTIVE_EXIT", effective)
    return effective


if __name__ == "__main__":
    sys.exit(main())
