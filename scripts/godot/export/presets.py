"""Regenerate release presets from a sorted, explicit production resource manifest."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


def generate():
    resources = sorted('res://' + p.relative_to(ROOT).as_posix()
                       for folder in ('game', 'scenes', 'assets')
                       for p in (ROOT / folder).rglob('*')
                       if p.is_file() and not p.relative_to(ROOT).as_posix().startswith(('game/tools/', 'game/mcp/'))
                       and p.suffix in ('.gd', '.tscn', '.tres', '.png', '.svg', '.woff2', '.ttf'))
    files = ', '.join('"' + p + '"' for p in resources)
    data = sorted(p.relative_to(ROOT).as_posix()
                  for folder in ('content/base', 'content/lore', 'schemas', 'assets', 'game')
                  for p in (ROOT / folder).rglob('*')
                  if p.is_file() and p.suffix in ('.json', '.txt', '.css')
                  and not p.relative_to(ROOT).as_posix().startswith(('game/tools/', 'game/mcp/')))
    includes = ','.join(data)
    common = f'''runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="resources"
export_files=PackedStringArray({files})
include_filter="{includes}"
exclude_filter="*.test.*,*.ts,*.py,*.md,src/*,node_modules/*,wf/*,art/*,test/*,tests/*,e2e/*,scripts/*,game/tools/*,game/mcp/*,addons/godot_mcp/*,.godot-tools/*,.agents/*,.github/*,dist/*"
encryption_include_filters=""
encryption_exclude_filters=""
encrypt_pck=false
encrypt_directory=false
script_export_mode=2
'''
    windows = '''custom_template/debug=""
custom_template/release=".godot-tools/export-templates/windows_release_x86_64.exe"
debug/export_console_wrapper=2
binary_format/embed_pck=false
binary_format/architecture="x86_64"
codesign/enable=false
application/modify_resources=false
texture_format/s3tc_bptc=true
texture_format/etc2_astc=false
'''
    web = '''custom_template/debug=""
custom_template/release=".godot-tools/export-templates/web_release.zip"
variant/extensions_support=false
variant/thread_support=true
threads/emscripten_pool_size=8
threads/godot_pool_size=2
vram_texture_compression/for_desktop=true
vram_texture_compression/for_mobile=false
html/export_icon=false
html/custom_html_shell="res://scripts/godot/export/web_shell.html"
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
progressive_web_app/enabled=true
progressive_web_app/ensure_cross_origin_isolation_headers=true
'''
    result = ''
    for i, (name, platform, path, options) in enumerate((
        ('Windows Release', 'Windows Desktop', '.godot-tools/export-build/windows/mecha-srpg.exe', windows),
        ('Web Release', 'Web', '.godot-tools/export-build/web/index.html', web))):
        result += f'[preset.{i}]\nname="{name}"\nplatform="{platform}"\n' + common
        result += f'export_path="{path}"\n\n[preset.{i}.options]\n' + options + '\n'
    return result


if __name__ == '__main__':
    (ROOT / 'export_presets.cfg').write_text(generate(), encoding='utf-8')
