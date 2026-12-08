"""Native GDScript MCP transport. Python handles processes/stdio only."""
import argparse
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import threading
import time

ROOT = Path(__file__).resolve().parents[2]
BOUNDARY = next((p for p in [ROOT, *ROOT.parents] if (p / ".git").exists()), ROOT)
PROJECT = ROOT
EXE = BOUNDARY / "Godot_v4.7.2-stable_win64_console.exe"
RUNTIME = ROOT / ".godot-tools" / "mcp"


def local_path(value, label):
    requested = Path(value)
    lexical = PROJECT / requested if not requested.is_absolute() else requested
    resolved = lexical.resolve()
    if not resolved.is_relative_to(BOUNDARY):
        raise ValueError(label + " must be repository-local")
    for path in [lexical, *lexical.parents]:
        if path == BOUNDARY.parent: break
        if path.is_symlink() or path.is_junction():
            raise ValueError(label + " cannot use redirected paths")
    return resolved


def environment():
    if RUNTIME.resolve() != RUNTIME:
        raise RuntimeError("Refusing redirected runtime directory")
    RUNTIME.mkdir(parents=True, exist_ok=True)
    return dict(os.environ, APPDATA=str(RUNTIME), LOCALAPPDATA=str(RUNTIME),
                TMP=str(RUNTIME), TEMP=str(RUNTIME), TMPDIR=str(RUNTIME),
                XDG_DATA_HOME=str(RUNTIME), XDG_CACHE_HOME=str(RUNTIME),
                MECHA_GODOT_RUNTIME=RUNTIME.as_posix())


def launch():
    flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS
    process = subprocess.Popen(
        [str(EXE), "--headless", "--no-header", "--path", str(PROJECT),
         "--audio-driver", "Dummy", "--single-threaded-scene",
         "--script", "res://game/mcp/stdio.gd"], cwd=PROJECT, env=environment(),
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=None,
        text=True, encoding="utf-8", bufsize=1, creationflags=flags)
    process.stdin.reconfigure(newline="\n")
    process.mcp_started = time.monotonic()
    if hasattr(os, "sched_setaffinity"):
        os.sched_setaffinity(process.pid, sorted(os.sched_getaffinity(0))[:2])
    elif os.name == "nt":
        import ctypes
        kernel = ctypes.windll.kernel32
        kernel.OpenProcess.restype = ctypes.c_void_p
        handle = kernel.OpenProcess(0x0200 | 0x0400, False, process.pid)
        if handle:
            mask = ctypes.c_size_t()
            system = ctypes.c_size_t()
            if kernel.GetProcessAffinityMask(ctypes.c_void_p(handle), ctypes.byref(mask), ctypes.byref(system)):
                bits = [1 << i for i in range(64) if mask.value & (1 << i)][:2]
                kernel.SetProcessAffinityMask(ctypes.c_void_p(handle), ctypes.c_size_t(sum(bits)))
            kernel.CloseHandle(ctypes.c_void_p(handle))
    return process


def frame(process, value):
    payload = json.dumps(value, ensure_ascii=True, separators=(",", ":"))
    # Windows native stdin may wait for the requested read buffer to fill.
    # JSON whitespace gives each internal frame a whole number of 512-byte blocks.
    padding = (511 - len(payload) % 512) % 512
    process.stdin.write(payload + " " * padding + "\n")


def send(process, line=None):
    if line is None:
        frame(process, {"eof": True})
    else:
        line = line.rstrip("\r\n")
        if "\x00" in line:
            frame(process, {"invalid": True})
            process.stdin.flush()
            return
        # Keep individual native stdin reads bounded without limiting public JSON.
        for offset in range(0, len(line), 512):
            envelope = {"chunk": line[offset:offset + 512]}
            frame(process, envelope)
        frame(process, {"commit": True})
    process.stdin.flush()


def finish_record(process, code):
    value = os.environ.get("MECHA_MCP_EVIDENCE")
    if value:
        path = local_path(value, "MCP evidence")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"native_pid": process.pid, "native_exit": process.returncode,
                                    "effective_exit": code, "waited": True, "project": str(PROJECT),
                                    "elapsed_seconds": time.monotonic() - process.mcp_started}), encoding="utf-8")
    return code


def finish(process):
    try:
        if process.poll() is None:
            send(process)
    except (BrokenPipeError, OSError, ValueError):
        pass
    try:
        process.stdin.close()
    except (BrokenPipeError, OSError, ValueError):
        pass
    try:
        return finish_record(process, process.wait(timeout=10))
    except subprocess.TimeoutExpired:
        subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       creationflags=subprocess.CREATE_NO_WINDOW, check=False)
        process.wait()
        return finish_record(process, 124)


def responses(process):
    for line in process.stdout:
        try:
            parsed = json.loads(line)
            valid = isinstance(parsed, dict) and parsed.get("jsonrpc") == "2.0"
        except ValueError:
            valid = False
        if valid:
            yield line
        else:
            # Startup/engine diagnostics never enter the public protocol stream.
            sys.stderr.write(line)
            sys.stderr.flush()


def stdio():
    process = launch()
    errors = []

    def input_loop():
        try:
            for line in sys.stdin:
                send(process, line)
            send(process)
            process.stdin.close()
        except (BrokenPipeError, OSError, ValueError) as error:
            errors.append(str(error))

    thread = threading.Thread(target=input_loop, daemon=True)
    thread.start()
    try:
        for line in responses(process):
            sys.stdout.write(line)
            sys.stdout.flush()
    finally:
        code = finish(process)
    return code or bool(errors)


def endpoint_path(value):
    return local_path(value, "endpoint file")


def serve(value):
    path = endpoint_path(value)
    process = launch()
    reader = responses(process)
    try:
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            listener.listen(1)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps({"host": "127.0.0.1", "port": listener.getsockname()[1],
                                        "pid": os.getpid()}), encoding="utf-8")
            for connection, _address in iter(listener.accept, None):
                with connection, connection.makefile("r", encoding="utf-8") as incoming:
                    line = incoming.readline()
                    if not line:
                        continue
                    request = json.loads(line)
                    if isinstance(request, dict) and request.get("_transport") == "close":
                        connection.sendall(b'{"closed":true}\n')
                        return 0
                    send(process, line)
                    if isinstance(request, dict) and "id" not in request:
                        continue
                    response = next(reader, None)
                    if response is None:
                        raise RuntimeError("native MCP exited")
                    connection.sendall(response.encode("utf-8"))
    except KeyboardInterrupt:
        return 0
    finally:
        code = finish(process)
        if code:
            return code


def client(args):
    address = json.loads(endpoint_path(args.socket).read_text(encoding="utf-8"))
    if address.get("host") != "127.0.0.1":
        raise ValueError("refusing non-loopback endpoint")
    params = {} if args.command == "list" else {"name": args.name, "arguments": json.loads(args.arguments)}
    request = ({"_transport": "close"} if args.command == "stop" else
               {"jsonrpc": "2.0", "id": 1,
                "method": "tools/list" if args.command == "list" else "tools/call", "params": params})
    with socket.create_connection(("127.0.0.1", address["port"]), timeout=60) as connection:
        # Source CLI has no gameplay request deadline; bounded tests own theirs.
        connection.settimeout(None)
        connection.sendall((json.dumps(request, ensure_ascii=False) + "\n").encode("utf-8"))
        with connection.makefile("r", encoding="utf-8") as incoming:
            line = incoming.readline()
    if not line:
        raise RuntimeError("empty MCP response")
    reply = json.loads(line)
    if args.rpc_json or args.command == "stop":
        print(line, end="")
    elif "error" in reply:
        print(f'{reply["error"]["code"]}：{reply["error"]["message"]}', file=sys.stderr)
    elif args.command == "list":
        for tool in reply["result"]["tools"]:
            print(tool["name"] + "\t" + tool["description"])
    else:
        for content in reply["result"]["content"]:
            if content.get("type") == "text":
                print(content["text"])
    return int("error" in reply or reply.get("result", {}).get("isError", False))


def main():
    global PROJECT, RUNTIME
    sys.stdin.reconfigure(encoding="utf-8")
    sys.stdout.reconfigure(encoding="utf-8", newline="\n")
    sys.stderr.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", nargs="?", choices=["stdio", "serve", "list", "call", "stop"], default="stdio")
    parser.add_argument("name", nargs="?")
    parser.add_argument("arguments", nargs="?", default="{}")
    parser.add_argument("--socket", default=".godot-tools/mcp/endpoint.json")
    parser.add_argument("--project", default=str(ROOT), help="repository-local Godot project; default is this script's project")
    parser.add_argument("--rpc-json", action="store_true", help="print the complete JSON-RPC reply")
    args = parser.parse_intermixed_args()
    if args.command != "call" and args.name is not None:
        parser.error(args.command + " does not accept tool arguments")
    try:
        PROJECT = local_path(Path(args.project).absolute(), "project")
        if not (PROJECT / "project.godot").is_file():
            raise ValueError("project.godot must exist in selected project")
        RUNTIME = PROJECT / ".godot-tools" / "mcp"
        if args.command == "stdio": return stdio()
        if args.command == "serve": return serve(args.socket)
        if args.command == "call" and not args.name: parser.error("call requires tool name")
        return client(args)
    except (ValueError, RuntimeError, OSError) as error:
        print(str(error), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
