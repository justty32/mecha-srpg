"""Run native Godot tests with repository-local data and reliable exit status."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
RUNTIME = ROOT / ".godot-tools" / "foundation"
EXE = ROOT / "Godot_v4.7.2-stable_win64_console.exe"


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
    log_path = RUNTIME / ("headless-" + time.strftime("%Y%m%d-%H%M%S") + ".log")
    command = [str(EXE), "--headless", "--path", str(ROOT), "--audio-driver", "Dummy",
               "--script", args.script, "--", *args.arguments]
    flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS
    with log_path.open("w", encoding="utf-8") as log:
        with subprocess.Popen(command, cwd=ROOT, env=env, stdout=log,
                              stderr=subprocess.STDOUT, creationflags=flags) as process:
            try:
                code = process.wait(timeout=args.timeout)
            except subprocess.TimeoutExpired:
                subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               creationflags=subprocess.CREATE_NO_WINDOW, check=False)
                process.wait()
                code = 124
    output = log_path.read_text(encoding="utf-8", errors="replace")
    print(output, end="")
    print("LOG", log_path.relative_to(ROOT).as_posix())
    if re.search(r"SCRIPT ERROR|^ERROR:", output, re.MULTILINE):
        code = code or 1
    if "RESULT " not in output:
        code = code or 1
    return code


if __name__ == "__main__":
    sys.exit(main())
