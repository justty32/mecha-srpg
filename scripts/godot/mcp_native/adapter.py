import json
from .config import TOOLS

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
	_mcp_server_mode = "--mcp-server" in OS.get_cmdline_user_args()
	if not _mcp_server_mode:
		return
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
        source = replace_once(source, "func _exit_tree() -> void:", '''func _exit_tree() -> void:
	if not _mcp_server_mode:
		return
	if Engine.has_meta("GodotMCPPlugin") and Engine.get_meta("GodotMCPPlugin") == self:
		Engine.remove_meta("GodotMCPPlugin")
	_tool_instances.clear()''')
        source = replace_once(source, "\t_remove_runtime_probe_autoload()", "\tpass # This adapter never installs runtime instrumentation.")
    elif path.name == "scene_tools_native.gd":
        source = replace_once(source, "\troot_node.owner = root_node  # 临时设置\n", "")
    return source


