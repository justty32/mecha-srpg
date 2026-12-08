"""Inventory actual source cases using tabledb; evidence stays explicitly partial."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / "wf/tools"))
from tabledb_table import Table

TARGET = Path(__file__).with_name("coverage.json")
table = Table(str(TARGET), ["source", "line", "case", "native", "status", "gap"], meta={
    "contract": "wf-table/1", "source": "REPORT.md", "extracted": "2026-12-08", "link_columns": []})
files = sorted((ROOT / "src/ui-adapter/vm").glob("*.test.ts"))
files += sorted((ROOT / "src/ui-adapter/dom").glob("*.test.ts"))
files += [ROOT / "e2e/battle.spec.ts"]
files += [ROOT / "src/ops/world/lords.test.ts"]
for path in files:
    if path.name in {"route.test.ts", "shell.test.ts"}:
        continue
    source = path.read_text(encoding="utf-8")
    for match in re.finditer(r"\btest\(\s*([\"'`])(.+?)\1", source):
        case = match.group(2)
        if path.name == "lords.test.ts" and not case.startswith("UI：presence"):
            continue
        native = "tests/godot/ui/battle/runner.gd + contracts.gd"
        status = "partial-unverified"
        gap = "原案例斷言尚未全部逐項原生重建；目前只能算部分覆蓋，待完整驗證。"
        if path.name == "lords.test.ts":
            native = "tests/godot/ui/battle/presence_spec.gd"
            gap = "完整原案例原生controller與真pageButton路由測項已寫，待實跑。"
        if any(word in case for word in ["拖", "滾輪", "縮放", "viewport", "平移", "dirty", "格數"]):
            native = "game/ui/shared/grid.gd + tests/godot/ui/shared_suite.gd（父整合）"
            gap = "共用grid由父驗證；需另核大地圖與page整合，不以來源DOM節點策略當原生等價。"
        elif "keymap" in path.name:
            native = "tests/godot/ui/battle/key_spec.gd"
            status = "verified-native"
            gap = "原6案涵蓋於key_spec：headless-20261208-125118-024399500已執行，合法/非法鍵圖均符合；整runner仍effective1（另一presence錯誤）。"
        elif "preference" in path.name:
            native = "game/ui/shared/preferences.gd + storage.gd（父整合）"
            gap = "共用scope/store由父驗證；本頁shortcut場景測試仍待完整映射。"
        elif "text" in path.name:
            native = "game/ui/battle/text.gd"
            gap = "事件已逐類翻譯；完整中文文本與物件/人物細節對照未執行。"
        cases = [case.replace("${input}", value) for value in ("mouse", "touch")] if "${input}" in case else [case]
        for name in cases:
            table.add({"source": path.relative_to(ROOT).as_posix(), "line": source[:match.start()].count("\n") + 1,
                       "case": name, "native": native, "status": status, "gap": gap})
table.save()
print(f"source cases={len(table.rows)}, files={len(set(r['source'] for r in table.rows))}")
