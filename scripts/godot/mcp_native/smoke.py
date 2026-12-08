import http.client
import json
import time
import uuid
from .config import HOST, PORT, TOOLS, RUNTIME, PROJECT

def request(method, params, request_id=None, *, origin=None):
    envelope = {"jsonrpc": "2.0", "method": method, "params": params}
    if request_id is not None:
        envelope["id"] = request_id
    headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream",
               "MCP-Protocol-Version": "2025-11-25"}
    if origin:
        headers["Origin"] = origin
    connection = http.client.HTTPConnection(HOST, PORT, timeout=5)
    try:
        connection.request("POST", "/mcp", json.dumps(envelope), headers)
        reply = connection.getresponse()
        body = reply.read()
        if origin and reply.status == 403:
            return reply.status
        if request_id is None and reply.status == 202:
            return reply.status
        result = json.loads(body)
        if reply.status != 200 or result.get("id") != request_id or "result" not in result:
            raise RuntimeError(f"{method} HTTP {reply.status}: {result}")
        return result["result"]
    finally:
        connection.close()


def probe(process, project=PROJECT, read_only=False):
    deadline = time.monotonic() + 25
    while True:
        if process.poll() is not None or time.monotonic() >= deadline:
            raise RuntimeError(f"Godot exited or did not start within 25 seconds; see logs under {RUNTIME}")
        try:
            initialized = request("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                  "clientInfo": {"name": "mecha-godot-smoke", "version": "1"}}, 1)
            break
        except ConnectionRefusedError:
            time.sleep(0.25)
    if initialized.get("serverInfo", {}).get("name") != "godot-native-mcp" or initialized.get("protocolVersion") != "2025-11-25":
        raise RuntimeError(f"Unexpected initialize result: {initialized}")
    print("initialize", json.dumps(initialized), flush=True)
    print("notifications/initialized", request("notifications/initialized", {}), flush=True)
    listed = request("tools/list", {}, 2)
    names = sorted(tool["name"] for tool in listed["tools"])
    if names != sorted(TOOLS):
        raise RuntimeError(f"Unexpected tool list: {names}")
    print("tools/list", json.dumps(names), flush=True)
    called = request("tools/call", {"name": "get_project_info", "arguments": {}}, 3)
    project_info = json.loads(called["content"][0]["text"])
    from pathlib import Path
    reported = project_info.get("project_path", "")
    if called.get("isError") or not reported or Path(reported).resolve() != project.resolve():
        raise RuntimeError(f"Unexpected project info: {called}")
    print("tools/call", json.dumps(project_info, ensure_ascii=True), flush=True)
    rejected = request("tools/call", {"name": "get_project_info", "arguments": {}}, 4,
                       origin="http://example.invalid")
    if rejected != 403:
        raise RuntimeError(f"Expected HTTP 403 for browser origin, received {rejected}")
    print("browser origin rejection", rejected, flush=True)

    if read_only:
        for request_id, (name, arguments) in enumerate((("list_project_scenes", {"search_path":"res://scenes"}),
                                                       ("list_project_scripts", {"search_path":"res://game/mcp"})), start=5):
            called = request("tools/call", {"name": name, "arguments": arguments}, request_id)
            if called.get("isError"):
                raise RuntimeError(f"Read-only {name} failed: {called}")
            print("read-only", name, "ok", flush=True)
        called = request("tools/call", {"name": "read_script", "arguments": {"script_path": "res://game/mcp/server.gd"}}, 7)
        payload = json.loads(called["content"][0]["text"])
        if called.get("isError") or "extends RefCounted" not in payload.get("content", ""):
            raise RuntimeError(f"Read-only game script check failed: {called}")
        print("read-only root project verified", str(project), flush=True)
        return

    fixture_name = "mcp-smoke-" + uuid.uuid4().hex[:8]
    (project / fixture_name).mkdir()
    fixture = f"res://{fixture_name}"
    script_path = f"{fixture}/probe.gd"
    scene_path = f"{fixture}/probe.tscn"
    resource_path = f"{fixture}/probe.tres"
    steps = (
        ("create_script", {"script_path": script_path, "content": "extends Node\n"}, "status", "success"),
        ("modify_script", {"script_path": script_path, "content": "extends Node\nconst CHECK := 42\n"}, "status", "success"),
        ("read_script", {"script_path": script_path}, "content", "extends Node\nconst CHECK := 42\n"),
        ("create_resource", {"resource_path": resource_path, "resource_type": "Curve"}, "status", "success"),
        ("get_resource_dependencies", {"resource_path": resource_path}, "dependency_count", 0),
        ("create_scene", {"scene_path": scene_path}, "status", "success"),
        ("open_scene", {"scene_path": scene_path, "allow_ui_focus": True}, "status", "success"),
        ("create_node", {"node_name": "ProbeChild"}, "status", "success"),
        ("save_scene", {"file_path": scene_path}, "status", "success"),
    )
    for request_id, (name, arguments, result_key, expected) in enumerate(steps, start=5):
        called = request("tools/call", {"name": name, "arguments": arguments}, request_id)
        payload = json.loads(called["content"][0]["text"])
        if called.get("isError") or payload.get(result_key) != expected:
            raise RuntimeError(f"{name} unexpected result: {called}")
        print(f"tools/call {name}", json.dumps(payload, ensure_ascii=True), flush=True)
    denied = request("tools/call", {"name": "read_script", "arguments": {"script_path": "res://../outside.gd"}}, 14)
    if not denied.get("isError") or "without traversal" not in denied["content"][0]["text"]:
        raise RuntimeError(f"Expected project path rejection: {denied}")
    print("tool path rejection", json.dumps(denied), flush=True)


