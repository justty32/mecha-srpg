"""Prepare an isolated native-adapter timing snapshot; never edit product sources."""
import argparse
import difflib
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import sys
import time

ROOT = Path(__file__).resolve().parents[3]
FIELDS = ["previewCalls", "previewCloneUs", "previewExecutionUs", "predictionCalls",
          "predictionCloneUs", "abilityCheckCalls", "abilityCheckUs", "battleCloneCalls",
          "battleCloneUs", "objectiveReleases"]


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError("instrumentation source shape changed: " + old[:100])
    return text.replace(old, new, 1)


def prepare():
    destination = ROOT / ".godot-tools" / ("profile-project-" + str(time.time_ns()))
    destination.mkdir(parents=True)
    folders = ["game/core", "game/content", "game/platform", "game/rules", "game/ai",
               "game/sim", "tests/godot/sim", "tests/godot/oracles/sim", "content/base",
               "schemas", "test/scenarios", "test/golden"]
    files = ["project.godot", "tests/godot/runner.gd", "tests/godot/test_support.gd",
             "tests/godot/value_codec.gd"]
    sources = set(ROOT / file for file in files)
    for folder in folders:
        sources.update(file for file in (ROOT / folder).rglob("*") if file.is_file())
    total = sum(file.stat().st_size for file in sources)
    if total > 40_000_000 or len(sources) > 3000:
        raise ValueError("profile snapshot exceeds 40MB / 3000 files")
    manifest = []
    for file in sorted(sources):
        relative = file.relative_to(ROOT)
        target = destination / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(file, target)
        manifest.append({"path": relative.as_posix(), "sha256": hashlib.sha256(file.read_bytes()).hexdigest()})
    metrics = "static var _profile_metrics: Dictionary = {" + ", ".join('"%s": 0' % key for key in FIELDS) + "}\n"
    adapter_path = destination / "game/ai/adapters/rules_adapter.gd"
    adapter = adapter_path.read_text(encoding="utf-8")
    adapter = replace_once(adapter, "extends RefCounted\n", "extends RefCounted\n" + metrics)
    wrappers = []
    for name, signature, arguments, count, elapsed in [
        ("prediction_state", "s: Dictionary", "s", "predictionCalls", "predictionCloneUs"),
        ("check_ability", "s: Dictionary, id: String, ability: String, target: Variant = null", "s, id, ability, target", "abilityCheckCalls", "abilityCheckUs"),
        ("preview_command", "s: Dictionary, cmd: Dictionary", "s, cmd", "previewCalls", "previewExecutionUs"),
    ]:
        return_type = "Dictionary" if name == "prediction_state" else "Variant"
        header = "func %s(%s) -> %s:" % (name, signature, return_type)
        adapter = replace_once(adapter, header, header.replace("func " + name, "func _profile_original_" + name))
        wrappers.append("\n" + header + "\n\tvar started := Time.get_ticks_usec()\n"
                        "\tvar result: %s = _profile_original_%s(%s)\n" % (return_type, name, arguments)
                        + '\t_profile_metrics["%s"] += 1\n' % count
                        + '\t_profile_metrics["%s"] += Time.get_ticks_usec() - started\n' % elapsed
                        + "\treturn result\n")
    adapter_path.write_text(adapter + "".join(wrappers), encoding="utf-8")
    clone_path = destination / "game/core/clone_state.gd"
    clone = clone_path.read_text(encoding="utf-8")
    header = "static func clone_battle_state(state: Dictionary, keep_history: Callable = Callable()) -> Dictionary:"
    clone = replace_once(clone, header, header.replace("clone_battle_state", "_profile_original_clone_battle_state"))
    clone += "\n" + header + "\n\tvar began := Time.get_ticks_usec()\n"
    clone += "\tvar result := _profile_original_clone_battle_state(state, keep_history)\n"
    clone += '\tvar metrics: Dictionary = load("res://game/ai/adapters/rules_adapter.gd")._profile_metrics\n'
    clone += '\tmetrics["battleCloneCalls"] += 1\n\tmetrics["battleCloneUs"] += Time.get_ticks_usec() - began\n\treturn result\n'
    clone_path.write_text(clone, encoding="utf-8")
    agent_path = destination / "game/ai/agent.gd"
    agent = agent_path.read_text(encoding="utf-8")
    agent = replace_once(agent, "\t\tObjectiveCache.release(_cached.view)",
                         '\t\tObjectiveCache.release(_cached.view)\n\t\t_env.q._profile_metrics["objectiveReleases"] += 1')
    agent_path.write_text(agent, encoding="utf-8")
    trace_path = destination / "tests/godot/sim/trace_spec.gd"
    trace = trace_path.read_text(encoding="utf-8")
    trace = replace_once(trace, "\tvar query_metrics: Dictionary = ProfileQuery.counters() if profile else {}\n\tif profile:\n\t\tsession._query = ProfileQuery.new(db, null, query_metrics)",
                         '\tvar query_metrics: Dictionary = session._query._profile_metrics if profile else {}\n'
                         '\tif profile:\n\t\tt.ok(load("res://game/ai/rules_query.gd").uses_native_adapter(session._query), "profile uses exact native adapter ownership")')
    trace_path.write_text(trace, encoding="utf-8")
    changed = ["game/ai/adapters/rules_adapter.gd", "game/core/clone_state.gd",
               "game/ai/agent.gd", "tests/godot/sim/trace_spec.gd"]
    evidence = {"sourceFiles": manifest, "bytes": total, "modifiedCopies": changed,
                "metricsNote": "previewExecutionUs includes clone; battleCloneUs overlaps preview/prediction. Do not add these timings.",
                "originalSourcesUnchanged": all(hashlib.sha256((ROOT / row["path"]).read_bytes()).hexdigest() == row["sha256"] for row in manifest)}
    (destination / "snapshot.json").write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
    patch = []
    for name in changed:
        patch.extend(difflib.unified_diff((ROOT / name).read_text(encoding="utf-8").splitlines(True),
                                         (destination / name).read_text(encoding="utf-8").splitlines(True),
                                         fromfile=name, tofile="profile/" + name))
    (destination / "instrumentation.patch").write_text("".join(patch), encoding="utf-8")
    print("PROFILE_PROJECT", destination, "files", len(sources), "bytes", total, flush=True)
    return destination


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prepare-only", action="store_true")
    parser.add_argument("--timeout", type=int, default=160)
    parser.add_argument("--steps", type=int, default=31)
    args = parser.parse_args()
    destination = prepare()
    if args.prepare_only:
        return 0
    spec = importlib.util.spec_from_file_location("headless", ROOT / "scripts/godot/headless.py")
    runner = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(runner)
    runner.ROOT = destination
    runner.RUNTIME = destination / ".godot-tools/foundation"
    sys.argv = ["headless.py", "--timeout", str(args.timeout), "--", "res://tests/godot/sim/suite.gd",
                "trace-ai-profile", "--sim-profile-steps=" + str(args.steps)]
    code = runner.main()
    snapshot = destination / "snapshot.json"
    evidence = json.loads(snapshot.read_text(encoding="utf-8"))
    changed = [row["path"] for row in evidence["sourceFiles"]
               if hashlib.sha256((ROOT / row["path"]).read_bytes()).hexdigest() != row["sha256"]]
    evidence.update(sourceChangedDuringRun=changed, effectiveExit=code)
    snapshot.write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
    print("PROFILE_SOURCE_CHANGED", changed, flush=True)
    return code or bool(changed)


if __name__ == "__main__":
    sys.exit(main())
