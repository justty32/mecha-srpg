"""Run native game CLI tools; stdout belongs to the selected GDScript CLI."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
BOUNDARY = next((p for p in [ROOT, *ROOT.parents] if (p / ".git").exists()), ROOT)
RUNTIME = ROOT / ".godot-tools" / "cli"
EXE = BOUNDARY / "Godot_v4.7.2-stable_win64_console.exe"


def local_path(value, kind):
    requested = Path(value)
    path = (ROOT / requested).resolve()
    if not path.is_relative_to(BOUNDARY):
        raise ValueError(kind + " must stay inside the repository")
    # Reject links even when they resolve to another repository-local location.
    lexical = ROOT / requested if not requested.is_absolute() else requested
    for candidate in [lexical, *lexical.parents]:
        if candidate == BOUNDARY.parent:
            break
        if candidate.is_symlink() or candidate.is_junction():
            raise ValueError(kind + " cannot use redirected paths")
    return path


def environment(runtime):
    runtime = local_path(runtime, "runtime")
    runtime.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, APPDATA=str(runtime), LOCALAPPDATA=str(runtime),
               TMP=str(runtime), TEMP=str(runtime), TMPDIR=str(runtime),
               XDG_DATA_HOME=str(runtime), XDG_CACHE_HOME=str(runtime),
               MECHA_GODOT_RUNTIME=runtime.as_posix())
    env.pop("MECHA_CONTENT_ROOT", None)
    return env


def limit_cpus(process):
    if hasattr(os, "sched_setaffinity"):
        os.sched_setaffinity(process.pid, sorted(os.sched_getaffinity(0))[:2])
    elif os.name == "nt":
        import ctypes
        kernel = ctypes.windll.kernel32
        kernel.OpenProcess.restype = ctypes.c_void_p
        handle = kernel.OpenProcess(0x0200 | 0x0400, False, process.pid)
        if not handle:
            raise RuntimeError("Cannot open own Godot process for CPU limit")
        try:
            mask, system = ctypes.c_size_t(), ctypes.c_size_t()
            if not kernel.GetProcessAffinityMask(ctypes.c_void_p(handle), ctypes.byref(mask), ctypes.byref(system)):
                raise RuntimeError("Cannot read own Godot CPU affinity")
            bits = [1 << i for i in range(64) if mask.value & (1 << i)][:2]
            if not kernel.SetProcessAffinityMask(ctypes.c_void_p(handle), ctypes.c_size_t(sum(bits))):
                raise RuntimeError("Cannot limit own Godot CPU affinity")
        finally:
            kernel.CloseHandle(ctypes.c_void_p(handle))


def stop(process):
    if process.poll() is not None:
        return
    if os.name == "nt":
        subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       creationflags=subprocess.CREATE_NO_WINDOW, check=False)
    else:
        process.kill()
    process.wait()


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=str(EXE))
    parser.add_argument("--project", default=str(ROOT))
    parser.add_argument("--timeout", type=float, default=180)
    parser.add_argument("--quiet", action="store_true", help="Suppress launcher evidence announcement")
    parser.add_argument("arguments", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    try:
        executable = local_path(args.godot, "Godot executable")
        project = local_path(Path(args.project).absolute(), "project")
        if not executable.is_file() or not (project / "project.godot").is_file():
            raise ValueError("Godot executable and project.godot must exist")
        if not 0 < args.timeout <= 3600:
            raise ValueError("timeout must be in (0, 3600]")
        runtime = project / ".godot-tools" / "cli"
        env = environment(runtime)
    except (ValueError, OSError) as error:
        parser.error(str(error))
    arguments = args.arguments[1:] if args.arguments[:1] == ["--"] else args.arguments
    if not arguments:
        parser.error("a game tool verb is required")
    try:
        if arguments[0] in ("check-content", "check-world", "check-lore"):
            for value in arguments[1:]:
                if value.startswith("-"):
                    raise ValueError("content validators accept directory arguments only")
                if not local_path(project / value, "content directory").is_dir():
                    raise ValueError("content directory must exist")
        for index, option in enumerate(arguments):
            if option not in ("--content", "--json", "--out"): continue
            if index + 1 >= len(arguments): raise ValueError(option + " requires a path")
            if option == "--json" and arguments[index + 1] == "-": continue
            path = local_path(project / arguments[index + 1], option)
            if option == "--content" and not path.is_dir():
                raise ValueError("--content requires an existing repository-local pack directory")
    except (ValueError, OSError) as error:
        parser.error(str(error))
    stamp = str(time.time_ns())
    out_path, err_path = runtime / (stamp + ".stdout"), runtime / (stamp + ".stderr")
    script = "res://game/sim/headless.gd" if arguments[0] in ("probe", "measure") else "res://game/tools/headless.gd"
    command = [str(executable), "--headless", "--no-header", "--path", str(project),
               "--audio-driver", "Dummy", "--single-threaded-scene", "--script",
               script, "--", *arguments]
    flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS if os.name == "nt" else 0
    started, timed_out = time.monotonic(), False
    with out_path.open("w", encoding="utf-8") as out, err_path.open("w", encoding="utf-8") as err:
        process = subprocess.Popen(command, cwd=project, env=env, stdout=out, stderr=err, creationflags=flags)
        try:
            limit_cpus(process)
            try:
                process.wait(timeout=args.timeout)
            except subprocess.TimeoutExpired:
                timed_out = True
                stop(process)
        finally:
            stop(process)
    stdout = out_path.read_text(encoding="utf-8", errors="replace")
    stderr = err_path.read_text(encoding="utf-8", errors="replace")
    sys.stdout.write(stdout)
    sys.stderr.write(stderr)
    engine_error = bool(re.search(r"SCRIPT ERROR|^ERROR:", stdout + "\n" + stderr, re.MULTILINE))
    code = 124 if timed_out else process.returncode
    if engine_error and code == 0:
        code = 1
    record = runtime / (stamp + ".json")
    record.write_text(json.dumps({"command": command, "pid": process.pid, "waited": True,
                                  "actual_exit": process.returncode, "effective_exit": code,
                                  "timed_out": timed_out, "engine_error": engine_error,
                                  "elapsed_seconds": time.monotonic() - started}, indent=2), encoding="utf-8")
    if not args.quiet:
        print("EVIDENCE", record.relative_to(BOUNDARY).as_posix(), "EFFECTIVE_EXIT", code, file=sys.stderr)
    return code


if __name__ == "__main__":
    raise SystemExit(main())
