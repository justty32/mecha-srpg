"""Supervise native fuzz workers with one initialization-inclusive hard deadline."""
import json
import os
from pathlib import Path
import queue
import subprocess
import sys
import threading
import time

ROOT = Path(__file__).resolve().parents[2]
BOUNDARY = next((path for path in (ROOT, *ROOT.parents) if (path / ".git").exists()), ROOT)
sys.path.insert(0, str(Path(__file__).resolve().parent))
from fuzz_runtime.windows import Ownership


def pump(process, stream, channel, messages):
    try:
        for line in stream:
            actual_channel = channel if line.endswith("\n") else "partial-" + channel
            messages.put((process.pid, actual_channel, line.rstrip("\r\n")))
    except BaseException as error:
        messages.put((process.pid, "failure", str(error)))
    finally:
        messages.put((process.pid, "eof", channel))


def supervise(config):
    # Must precede even the first engine process, content load or DB snapshot.
    started = time.monotonic()
    deadline = None if config["maxMs"] is None else started + config["maxMs"] / 1000
    runs = int(config["runs"])
    count = min(runs, int(config["jobs"]), 2)
    messages = queue.Queue()
    processes, readers, records = [], [], {}
    trials, errors = [], []
    mode_ms = {"ai": 0, "random": 0, "scenario": 0}
    counts = {}
    timed_out = False
    project_raw = Path(config["project"]).absolute()
    engine_raw = Path(config["engine"]).absolute()
    project, engine = project_raw.resolve(), engine_raw.resolve()
    if project != project_raw or engine != engine_raw:
        raise ValueError("fuzz refuses redirected project/engine paths")
    if not project.is_relative_to(BOUNDARY) or not engine.is_relative_to(BOUNDARY) or not engine.is_file():
        raise ValueError("fuzz project/engine must stay inside repository")
    owner = Ownership(config["parentPid"])

    def receive(item):
        nonlocal counts
        pid, channel, line = item
        if channel == "failure":
            errors.append(f"worker {pid} reader: {line}")
        elif channel.startswith("partial-"):
            if not timed_out:
                errors.append(f"worker {pid} incomplete {channel}: {line}")
        elif channel == "stderr":
            if "SCRIPT ERROR" in line or line.startswith("ERROR:"):
                errors.append(f"worker {pid}: {line}")
        elif channel == "stdout":
            if not line.startswith("FUZZ_IPC "):
                if line.strip():
                    errors.append(f"worker {pid} unexpected stdout: {line}")
                return
            try:
                reply = json.loads(line[len("FUZZ_IPC "):])
                if not isinstance(reply, dict):
                    raise ValueError("message must be an object")
                if "error" in reply:
                    errors.append(f"worker {pid}: {reply['error']}")
                elif "trial" in reply:
                    trial = reply["trial"]
                    task = records[pid].get("active")
                    if task is None or trial.get("seed") != task["seed"] or trial.get("mode") != task["mode"]:
                        raise ValueError("trial does not match active seed/mode")
                    if not all(key in trial for key in ("steps", "issues", "midSaveStep", "scenario", "round")):
                        raise ValueError("incomplete trial")
                    trials.append(trial)
                    mode_ms[trial["mode"]] += reply["elapsedMs"]
                    records[pid]["active"] = None
                elif "counts" in reply:
                    counts = reply["counts"]
                    records[pid]["contentReady"] = True
                elif "begin" in reply:
                    task = reply["begin"]
                    record = records[pid]
                    index = record["next"]
                    seeds = config.get("seeds")
                    expected = {"seed": seeds[index] if seeds is not None else config["seed"] + index,
                                "mode": ("ai", "random", "scenario")[index % 3] if config["mode"] == "mix" else config["mode"]}
                    if record.get("active") is not None or index >= record["end"] or task != expected:
                        raise ValueError("unexpected trial start")
                    record["next"] += 1
                    record["active"] = task
                elif reply.get("done") is True:
                    if records[pid]["next"] != records[pid]["end"] or records[pid].get("active"):
                        raise ValueError("worker done before completing tasks")
                    records[pid]["done"] = True
                else:
                    raise ValueError("unknown worker message")
            except (ValueError, TypeError, KeyError, AttributeError) as error:
                errors.append(f"worker {pid} protocol: {error}")

    try:
        runtime = project / ".godot-tools" / "fuzz"
        if runtime.resolve() != runtime:
            raise ValueError("fuzz refuses redirected runtime directory")
        runtime.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ, APPDATA=str(runtime), LOCALAPPDATA=str(runtime),
                   TEMP=str(runtime), TMP=str(runtime), TMPDIR=str(runtime),
                   XDG_DATA_HOME=str(runtime), XDG_CACHE_HOME=str(runtime),
                   MECHA_GODOT_RUNTIME=runtime.as_posix())
        for offset in range(count):
            if deadline is not None and time.monotonic() >= deadline:
                timed_out = True
                break
            begin, end = offset * runs // count, (offset + 1) * runs // count
            command = [str(engine), "--headless", "--no-header",
                       "--path", str(project), "--audio-driver", "Dummy", "--script", "res://game/tools/fuzz_process.gd"]
            process = subprocess.Popen(command, cwd=project, env=env, stdin=subprocess.PIPE,
                                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                                       encoding="utf-8", errors="strict",
                                       creationflags=subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS)
            processes.append(process)
            records[process.pid] = {"next": begin, "end": end, "done": False}
            # Child only blocks on stdin until assignment succeeds; it creates no children.
            owner.add(process)
            for channel in ("stdout", "stderr"):
                reader = threading.Thread(target=pump, args=(process, getattr(process, channel), channel, messages))
                reader.start()
                readers.append(reader)
            process.stdin.write(json.dumps({"go": True, "begin": begin, "end": end,
                                           "seed": config["seed"], "seeds": config.get("seeds"), "mode": config["mode"]}) + "\n")
            process.stdin.flush()
            process.stdin.close()
        while any(process.poll() is None for process in processes):
            if owner.parent_gone():
                errors.append("caller exited")
                break
            if deadline is not None and time.monotonic() >= deadline:
                timed_out = True
                break
            try:
                receive(messages.get(timeout=0.01))
            except queue.Empty:
                pass
            if errors:
                break
    except BaseException as error:
        errors.append(str(error))
    finally:
        # Job owns every gated worker. An assignment failure may leave one ungated
        # child outside the job, so terminate that exact Popen as well.
        def clean(operation):
            try:
                operation()
            except BaseException as error:
                errors.append("cleanup: " + str(error))
        clean(owner.kill)
        for process in processes:
            if process.poll() is None:
                clean(process.kill)
            clean(process.wait)
        for reader in readers:
            clean(reader.join)
        while not messages.empty():
            receive(messages.get_nowait())
        for process in processes:
            for stream in (process.stdin, process.stdout, process.stderr):
                clean(stream.close)
        clean(owner.close)
    evidence = []
    for process in processes:
        record = records[process.pid]
        evidence.append({"pid": process.pid, "actualExit": process.returncode, "done": record["done"],
                         "contentReady": record.get("contentReady", False), "active": record.get("active")})
        if not timed_out and (process.returncode != 0 or not record["done"]):
            errors.append(f"worker {process.pid} exit {process.returncode}; done={record['done']}")
    value = {"trials": trials, "modeMs": mode_ms, "jobs": count, "contentCounts": counts, "supervisorPid": os.getpid(),
             "timedOut": timed_out, "processes": evidence, "elapsedMs": round((time.monotonic() - started) * 1000)}
    return {"ok": False, "error": "; ".join(errors), "evidence": value} if errors else {"ok": True, "value": value}


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    print("FUZZ_SUPERVISOR_PID " + str(os.getpid()), flush=True)
    try:
        request_raw = Path(sys.argv[1]).absolute()
        request = request_raw.resolve()
        if request != request_raw or not request.is_relative_to(BOUNDARY):
            raise ValueError("fuzz refuses redirected or outside-repository IPC request")
        result = supervise(json.loads(request.read_text(encoding="utf-8")))
    except BaseException as failure:
        result = {"ok": False, "error": str(failure)}
    result["supervisorPid"] = os.getpid()
    print("FUZZ_RESULT " + json.dumps(result, ensure_ascii=False))
    sys.exit(0 if result["ok"] else 1)
