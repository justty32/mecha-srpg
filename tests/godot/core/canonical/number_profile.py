"""Count exact binary64 values in the unchanged base content."""
from collections import Counter
import hashlib
import json
from pathlib import Path
import struct
import sys

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT / "wf/tools"))
from tabledb import Table


def main():
    counts = Counter()
    total = 0
    digest = hashlib.sha256()
    paths = sorted((ROOT / "content/base").rglob("*.json"))

    def visit(value):
        nonlocal total
        if isinstance(value, bool):
            return
        if isinstance(value, (float, int)):
            total += 1
            number = float(value)
            if not number.is_integer():
                counts[struct.pack("<d", number).hex()] += 1
        elif isinstance(value, dict):
            for child in value.values():
                visit(child)
        elif isinstance(value, list):
            for child in value:
                visit(child)

    for path in paths:
        raw = path.read_bytes()
        digest.update(path.relative_to(ROOT).as_posix().encode() + b"\0" + hashlib.sha256(raw).digest())
        visit(json.loads(raw))
    rows = [{"bits_le": bits, "value": repr(struct.unpack("<d", bytes.fromhex(bits))[0]), "count": count}
            for bits, count in counts.most_common()]
    target = ROOT / "tests/godot/core/canonical/number-profile.json"
    Table(str(target), ["bits_le", "value", "count"], rows, {
        "contract": "wf-table/1", "source": "number_profile.py", "extracted": "2026-12-08",
        "source_sha256": digest.hexdigest(), "source_files": len(paths), "total_numbers": total,
        "fractional_numbers": sum(counts.values()), "distinct_fractional": len(counts),
    }).save()
    print("NUMBER_PROFILE", len(paths), total, sum(counts.values()), len(counts), digest.hexdigest())


if __name__ == "__main__":
    main()
