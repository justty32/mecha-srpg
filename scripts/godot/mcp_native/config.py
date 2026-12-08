import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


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
                XDG_DATA_HOME=str(RUNTIME), XDG_CACHE_HOME=str(RUNTIME),
                MECHA_GODOT_RUNTIME=RUNTIME.as_posix(),
                MECHA_GODOT_MCP_RUNTIME=RUNTIME.as_posix())


