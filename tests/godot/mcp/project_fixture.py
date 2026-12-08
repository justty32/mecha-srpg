"""Build an exact native-code fixture with a distinct copied scenario name."""
import hashlib
import json
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[3]


def create():
    destination = ROOT / ".godot-tools" / ("mcp-project-fixture-" + str(time.time_ns()))
    destination.mkdir()
    sources = [ROOT / "project.godot"]
    for folder in ("game", "content/base", "schemas"):
        sources.extend(p for p in (ROOT / folder).rglob("*") if p.is_file())
    hashes = {}
    for source in sources:
        if source.resolve() != source:
            raise ValueError("Refusing linked fixture source")
        relative = source.relative_to(ROOT)
        target = destination / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        data = source.read_bytes()
        hashes[relative.as_posix()] = hashlib.sha256(data).hexdigest()
        target.write_bytes(data)
    for relative, digest in hashes.items():
        if hashlib.sha256((ROOT / relative).read_bytes()).hexdigest() != digest:
            raise RuntimeError("Source changed while snapshotting: " + relative)
    scenario = destination / "content/base/scenarios/skirmish-whitegloves.json"
    record = json.loads(scenario.read_text(encoding="utf-8"))
    marker = "MCP-WT-" + destination.name.rsplit("-", 1)[-1][-10:]
    record["name"] = marker
    scenario.write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding="utf-8")
    evidence = {"project": str(destination), "marker": marker, "source_hashes": hashes,
                "changed_fixture_only": "content/base/scenarios/skirmish-whitegloves.json"}
    (destination / "fixture-manifest.json").write_text(json.dumps(evidence, indent=2), encoding="utf-8")
    return destination, marker


if __name__ == "__main__":
    project, marker = create()
    print(json.dumps({"project": str(project), "marker": marker}))
