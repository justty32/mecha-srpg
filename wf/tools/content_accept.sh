#!/usr/bin/env bash
# content_accept — 相容入口；邏輯由原生 Python 編排，無 npm/Node。
# 用法：bash wf/tools/content_accept.sh <repo內worktree> <manifest> [--record] [--godot EXE]
# Windows 可直接：python -IB wf/tools/content_accept_native.py <worktree> <manifest> ...
# Linux/WSL 使用 repo 內 Linux Godot 並明給 --godot；不以 interop 啟動 Windows exe。
set -eu
TOOLS=$(cd "$(dirname "$0")" && pwd)
if command -v python3 >/dev/null 2>&1; then
  exec python3 -IB "$TOOLS/content_accept_native.py" "$@"
else
  exec python -IB "$TOOLS/content_accept_native.py" "$@"
fi
