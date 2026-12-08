import argparse
import hashlib
import http.client
import json
import os
from pathlib import Path, PurePosixPath
import socket
import subprocess
import time
import uuid
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
LOCAL = ROOT / ".godot-tools"
RUNTIME = LOCAL / "runtime"
PROJECT = LOCAL / "mcp-project"
ARCHIVE = LOCAL / "mcp-source" / "upstream.zip"
CONSOLE = ROOT / "Godot_v4.7.2-stable_win64_console.exe"
REVISION = "eef4807190e7765e69d59c9e707d0ba170f6770d"
ARCHIVE_SHA256 = "bf896c7c76445314b9baf8d91150f416aedf85cd7df134c3ca8dd0e6931b99b2"
HOST = "127.0.0.1"
PORT = 16505
TOOLS = (
    "get_project_info",
    "get_scene_tree",
    "list_project_scenes",
    "get_current_scene",
    "create_scene",
    "open_scene",
    "create_node",
    "save_scene",
    "get_node_properties",
    "list_nodes",
    "rename_node",
    "move_node",
    "duplicate_node",
    "update_node_property",
    "list_project_scripts",
    "create_script",
    "read_script",
    "modify_script",
    "analyze_script",
    "attach_script",
    "list_project_resources",
    "get_resource_dependencies",
    "create_resource",
)

PROJECT_FILE = '''config_version=5

[application]
config/name="Mecha SRPG MCP Tools"
config/features=PackedStringArray("4.7", "GL Compatibility")

[editor_plugins]
enabled=PackedStringArray("res://addons/godot_mcp/plugin.cfg")

[rendering]
renderer/rendering_method="gl_compatibility"
'''


def environment():
    for path in (LOCAL, RUNTIME, PROJECT, ARCHIVE.parent):
        if path.resolve() != path:
            raise RuntimeError(f"Refusing a redirected local directory: {path}")
        path.mkdir(exist_ok=True)
    return dict(os.environ, APPDATA=str(RUNTIME), LOCALAPPDATA=str(RUNTIME),
                TMP=str(RUNTIME), TEMP=str(RUNTIME), TMPDIR=str(RUNTIME),
                MECHA_GODOT_MCP_RUNTIME=RUNTIME.as_posix())


def replace_once(source, original, replacement):
    if source.count(original) != 1:
        raise RuntimeError(f"Expected one upstream match for {original!r}")
    return source.replace(original, replacement)


def adapt(path, source):
    if path.name == "mcp_http_server_legacy.gd":
        source = replace_once(source, '_tcp_server.listen(_port)',
                              '_tcp_server.listen(_port, "127.0.0.1")')
        original = "var parsed: Dictionary = _parse_http_request(request)"
        source = replace_once(source, original, original + '''
	if parsed["path"] != "/mcp":
		_send_http_error(peer, 404, "Use /mcp")
		return
	if parsed["headers"].has("origin"):
		_send_http_error(peer, 403, "Browser origins are disabled")
		return
''')
    elif path.name == "mcp_server_core.gd":
        original = "\tsuper.register_tool(name, description, input_schema, callable, output_schema, annotations, category, group)"
        guard = f"\tif name not in {json.dumps(TOOLS)}:\n\t\treturn\n"
        source = replace_once(source, original, guard + original.replace("category, group", '"core", group'))
        original = '\tvar arguments: Dictionary = params.get("arguments", {})'
        source = replace_once(source, original, original + '''
	for key in ["scene_path", "file_path", "script_path", "resource_path", "search_path"]:
		if arguments.has(key) and not _is_project_path(str(arguments[key])):
			return MCPTypes.create_response(id, {"content": [{"type": "text", "text": "Provide a res:// path inside the project, without traversal or linked components."}], "isError": true})
''')
        source += '''
func _is_project_path(path: String) -> bool:
	if not path.begins_with("res://"):
		return false
	var directory := "res://"
	for component in path.trim_prefix("res://").trim_suffix("/").split("/"):
		if component.is_empty() and path == "res://":
			return true
		if not component.is_valid_filename() or component.contains("..") or component.begins_with(".") or component.ends_with(" ") or component.ends_with("."):
			return false
		var parent := DirAccess.open(directory)
		directory = directory.path_join(component)
		if parent == null or parent.is_link(component) or directory.to_lower() == "res://addons/godot_mcp":
			return false
	return true
'''
    elif path.name == "mcp_server_native.gd":
        original = "func _enter_tree() -> void:"
        source = replace_once(source, original, original + '''
	var runtime_root := OS.get_environment("MECHA_GODOT_MCP_RUNTIME")
	var user_path := OS.get_user_data_dir().replace("\\\\", "/").simplify_path()
	print("MCP repo-local user data: ", user_path)
	if runtime_root.is_empty() or not user_path.to_lower().begins_with(runtime_root.to_lower() + "/"):
		push_error("MCP user data must be under the repo-local runtime directory")
		get_tree().quit(2)
		return
''')
        source = replace_once(source, "\t_create_main_screen_panel()", "\t# Headless startup skips the editor panel and CLI installer.")
        source = replace_once(source, "\t_ensure_runtime_probe_autoload()", "\t# Runtime instrumentation is opt-in for the eventual game project.")
    elif path.name == "scene_tools_native.gd":
        source = replace_once(source, "\troot_node.owner = root_node  # 临时设置\n", "")
    return source


def provision(env, project):
    if not ARCHIVE.exists():
        url = f"https://codeload.github.com/yurineko73/Godot-MCP-Native/zip/{REVISION}"
        subprocess.run(["curl.exe", "--fail", "--silent", "--show-error", "--location",
                        "--output", str(ARCHIVE), url], cwd=ROOT, env=env, check=True)
    if ARCHIVE.is_symlink() or hashlib.sha256(ARCHIVE.read_bytes()).hexdigest() != ARCHIVE_SHA256:
        raise RuntimeError(f"Upstream archive failed SHA-256 verification: {ARCHIVE}")
    addon = PurePosixPath("addons/godot_mcp")
    with ZipFile(ARCHIVE) as archive:
        for member in archive.infolist():
            relative = PurePosixPath(*PurePosixPath(member.filename).parts[1:])
            if member.is_dir() or not relative.is_relative_to(addon):
                continue
            target = project.joinpath(*relative.parts)
            if target.resolve() != target or not target.is_relative_to(project):
                raise RuntimeError(f"Refusing a redirected add-on path: {target}")
            target.parent.mkdir(parents=True, exist_ok=True)
            data = archive.read(member)
            if relative.suffix == ".gd":
                original = data.decode("utf-8")
                data = adapt(relative, original).encode("utf-8")
            if not target.exists() or target.read_bytes() != data:
                target.write_bytes(data)
    project_file = project / "project.godot"
    if not project_file.exists():
        project_file.write_text(PROJECT_FILE, encoding="utf-8")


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


def probe(process):
    deadline = time.monotonic() + 25
    while True:
        if process.poll() is not None or time.monotonic() >= deadline:
            raise RuntimeError(f"Godot exited or did not start within 25 seconds; see {RUNTIME / 'mcp-godot.log'}")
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
    if called.get("isError") or "Mecha SRPG MCP Tools" not in json.dumps(project_info):
        raise RuntimeError(f"Unexpected project info: {called}")
    print("tools/call", json.dumps(project_info, ensure_ascii=True), flush=True)
    rejected = request("tools/call", {"name": "get_project_info", "arguments": {}}, 4,
                       origin="http://example.invalid")
    if rejected != 403:
        raise RuntimeError(f"Expected HTTP 403 for browser origin, received {rejected}")
    print("browser origin rejection", rejected, flush=True)

    fixture_name = "mcp-smoke-" + uuid.uuid4().hex[:8]
    (PROJECT / fixture_name).mkdir()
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


def run_godot(env, project, smoke):
    with socket.socket() as test_socket:
        test_socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        test_socket.bind((HOST, PORT))
    command = [str(CONSOLE), "--headless", "--editor", "--path", str(project),
               "--log-file", str(RUNTIME / "mcp-godot.log"), "--single-threaded-scene",
               "--max-fps", "30"]
    # 用相同入口驗證，讓 Godot 在有上限的 smoke 模式自行正常關閉。
    if smoke:
        command += ["--quit-after", "480"]
    command += ["--", "--mcp-server", f"--mcp-port={PORT}", "--mcp-transport=http"]
    if not smoke:
        return subprocess.run(command, cwd=project, env=env, check=False,
                              creationflags=subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS).returncode
    with (RUNTIME / "mcp-console.log").open("w", encoding="utf-8") as log:
        with subprocess.Popen(command, cwd=PROJECT, env=env, stdout=log,
                              stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS) as process:
            try:
                probe(process)
            finally:
                try:
                    code = process.wait(timeout=40)
                except subprocess.TimeoutExpired:
                    # 只清理本次啟動的 Windows console 包裝程序及其子程序。
                    subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                                   env=env, cwd=PROJECT, timeout=10, check=True)
                    raise
            print(f"Godot PID {process.pid} exited with {code}", flush=True)
            return code


def main():
    parser = argparse.ArgumentParser(description="Repo-local Godot MCP Native tooling (Windows headless)")
    parser.add_argument("action", choices=("prepare", "serve", "smoke"))
    parser.add_argument("--project", type=Path, default=PROJECT)
    options = parser.parse_args()
    env = environment()
    project = options.project.absolute()
    if project.resolve() != project or not project.is_relative_to(ROOT):
        parser.error("Choose an existing Godot project inside this repo, without links.")
    if project != PROJECT and (options.action == "smoke" or not (project / "project.godot").is_file()):
        parser.error("Custom projects need project.godot and support prepare/serve. Smoke uses the isolated project.")
    if options.action == "prepare":
        provision(env, project)
        return 0
    if not (project / "addons/godot_mcp/plugin.cfg").is_file():
        parser.error("Run prepare first.")
    return run_godot(env, project, options.action == "smoke")


if __name__ == "__main__":
    raise SystemExit(main())
