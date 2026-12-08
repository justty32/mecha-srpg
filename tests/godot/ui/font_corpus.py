"""Build the actual project's CJK character corpus without copying font binaries."""
from pathlib import Path
import hashlib
import json

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / 'tests/godot/oracles/ui/font-characters.json'


def main():
    paths = sorted((ROOT / 'content').rglob('*.json')) + sorted((ROOT / 'game/ui').rglob('*.gd'))
    characters = set()
    visible = set()
    digest = hashlib.sha256()
    for path in paths:
        data = path.read_bytes()
        digest.update(path.relative_to(ROOT).as_posix().encode())
        digest.update(data)
        text = data.decode('utf-8')
        visible.update(char for char in text if char.isprintable() and not char.isspace())
        characters.update(char for char in text
                          if 0x3400 <= ord(char) <= 0x9FFF or 0xF900 <= ord(char) <= 0xFAFF
                          or 0x20000 <= ord(char) <= 0x2FA1F)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(dict(source_files=len(paths), source_sha256=digest.hexdigest(),
                                  characters=''.join(sorted(characters)),
                                  visible_characters=''.join(sorted(visible))), ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(dict(files=len(paths), cjk_characters=len(characters), visible_characters=len(visible))))


if __name__ == '__main__':
    main()
