"""Reproduce the original core/content baseline using existing WSL Node 24."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / ".godot-tools" / "foundation"
SOURCE_DIRS = ("src/core", "src/content", "schemas", "content/base")


def source_evidence():
    entries = []
    for folder in SOURCE_DIRS:
        for path in sorted((ROOT / folder).rglob("*")):
            if path.is_file():
                entries.append({"path": path.relative_to(ROOT).as_posix(),
                                "bytes": path.stat().st_size,
                                "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
    encoded = json.dumps(entries, ensure_ascii=False, separators=(",", ":")).encode()
    return {"head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT,
                                            text=True).strip(),
            "source_count": len(entries), "source_sha256": hashlib.sha256(encoded).hexdigest(),
            "files": entries}


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--oracle", choices=("basic", "canonical", "content"))
    parser.add_argument("--native", action="store_true", help="Use existing Windows Node 24")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    repo_wsl = "/mnt/" + ROOT.drive[0].lower() + ROOT.as_posix()[2:]
    runtime_wsl = repo_wsl + "/.godot-tools/foundation"
    prefix = ["wsl", "--exec", "env", "TMPDIR=" + runtime_wsl, "TMP=" + runtime_wsl,
              "TEMP=" + runtime_wsl, "XDG_CACHE_HOME=" + runtime_wsl,
              "timeout", "840s", "nice", "-n", "19",
              "/home/guanyu/.nvm/versions/node/v24.19.0/bin/node"]
    env = dict(os.environ, TMPDIR=str(OUT), TMP=str(OUT), TEMP=str(OUT))
    flags = 0
    node_label = "WSL existing v24.19.0"
    if args.native:
        node = shutil.which("node")
        if node is None:
            raise RuntimeError("No existing Windows Node in PATH")
        flags = subprocess.CREATE_NO_WINDOW | subprocess.IDLE_PRIORITY_CLASS
        version = subprocess.check_output([node, "--version"], cwd=ROOT, env=env,
                                          creationflags=flags, text=True).strip()
        if int(version.lstrip("v").split(".")[0]) < 24:
            raise RuntimeError("Native baseline requires Node 24 or newer")
        prefix = [node]
        node_label = "Windows existing " + version
    tests = sorted(p.relative_to(ROOT).as_posix() for folder in ("src/core", "src/content")
                   for p in (ROOT / folder).glob("*.test.ts"))
    arguments = ["tests/godot/oracles/" + args.oracle + ".ts"] if args.oracle else [
        "--test", "--test-concurrency=1", "--test-reporter=tap", *tests]
    command = prefix + arguments
    name = "oracle-" + args.oracle if args.oracle else "source-baseline"
    if args.native:
        name += "-native"
    with (OUT / (name + ".log")).open("w", encoding="utf-8") as log:
        result = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT,
                                timeout=900, creationflags=flags)
    output = (OUT / (name + ".log")).read_text(encoding="utf-8", errors="replace")
    evidence = source_evidence()
    evidence.update(command=command, exit_code=result.returncode,
                    node=node_label, log=name + ".log")
    (OUT / (name + ".json")).write_text(json.dumps(evidence, ensure_ascii=False, indent=2),
                                       encoding="utf-8")
    print(output[-6000:])
    print("SOURCE", evidence["source_count"], evidence["source_sha256"])
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
