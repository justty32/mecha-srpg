import hashlib
import subprocess
from pathlib import PurePosixPath
from zipfile import ZipFile
from .adapter import adapt
from .config import ARCHIVE, ARCHIVE_SHA256, REVISION, ROOT, PROJECT_FILE

def provision(env, project):
    if not ARCHIVE.exists():
        raise RuntimeError(f"Pinned upstream archive is absent; announce item/source/purpose and obtain revision {REVISION} within the current authorized scope")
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


