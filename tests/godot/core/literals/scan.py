"""Snapshot floating literal tokens in game GDScript, excluding strings/comments."""
import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[4]
OUT = ROOT / "tests/godot/oracles/core"
TOKEN = re.compile(r"(?<![\w.])(?:[0-9][0-9_]*(?:\.[0-9_]*)?|\.[0-9_]+)(?:[eE][+-]?[0-9_]+)?(?![\w.])")


def mask_noncode(source):
    result = list(source)
    index = 0
    while index < len(source):
        if source[index] == "#":
            end = source.find("\n", index)
            end = len(source) if end < 0 else end
        elif source[index] in "\"'":
            quote = source[index]
            delimiter = quote * 3 if source.startswith(quote * 3, index) else quote
            end = index + len(delimiter)
            while end < len(source):
                if source[end] == "\\":
                    end += 2
                elif source.startswith(delimiter, end):
                    end += len(delimiter)
                    break
                else:
                    end += 1
        else:
            index += 1
            continue
        for position in range(index, min(end, len(source))):
            if source[position] != "\n":
                result[position] = " "
        index = end
    return "".join(result)


def write_table(name, columns, rows):
    table = {"contract": "wf-table/1", "source": "tests/godot/core/literals/scan.py",
             "columns": columns, "link_columns": [], "rows": rows}
    payload = json.dumps(table, ensure_ascii=False, indent=2) + "\n"
    if len(payload.encode("utf-8")) >= 1_000_000:
        raise ValueError("literal audit artifact exceeds per-file gate")
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / name).write_text(payload, encoding="utf-8")


def main():
    sample = 'var a = 1.25 # 8.5\nvar b = "9.0"\nvar c = """4e2"""\nvar d = 2e-3\n'
    found = [m.group() for m in TOKEN.finditer(mask_noncode(sample)) if "." in m.group() or "e" in m.group().lower()]
    if found != ["1.25", "2e-3"]:
        raise AssertionError("literal scanner string/comment exclusion")
    literals = {}
    manifest = []
    for path in sorted((ROOT / "game").rglob("*.gd")):
        data = path.read_bytes()
        source = data.decode("utf-8-sig")
        code = mask_noncode(source)
        count = 0
        for match in TOKEN.finditer(code):
            literal = match.group()
            if "." not in literal and "e" not in literal.lower():
                continue
            count += 1
            literals.setdefault(literal, []).append({"path": path.relative_to(ROOT).as_posix(),
                                                     "line": source.count("\n", 0, match.start()) + 1})
        manifest.append({"path": path.relative_to(ROOT).as_posix(),
                         "sha256": hashlib.sha256(data).hexdigest(), "occurrences": count})
    if len(literals) > 512:
        raise ValueError("literal audit candidate gate exceeded")
    rows = [{"literal": key, "locations": locations} for key, locations in sorted(literals.items())]
    write_table("literal-candidates.json", ["literal", "locations"], rows)
    write_table("literal-sources.json", ["path", "sha256", "occurrences"], manifest)
    print(json.dumps({"files": len(manifest), "distinct_literals": len(rows),
                      "occurrences": sum(row["occurrences"] for row in manifest),
                      "rule": "unsigned decimal/scientific tokens; strings/comments/integers excluded; unary operators not evaluated"}))


if __name__ == "__main__":
    main()
