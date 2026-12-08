# 任務：審查 Godot canonical 中間版

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`、wf 派發與資源規矩、Godot GDScript 與 headless 測試技能、game/core 契約。

## 背景與唯一目標

比對遷移地基與 TypeScript canonical 及事件語義，留下有確切反例的差異。

## 範圍

只做：`game/core/canonical_json.gd`、`js_number.gd`、`eventlog.gd`、`undefined.gd`、`result.gd`，對照原來源與 canonical 測試、oracle。
不做：修改產品、補完後續規則或存檔、執行 Godot、Node、全庫 lint。
件數 gate：最多 5 項發現、2 個產物。容量 gate：交接書及報告合計小於 10 KB。

## 必用工具

| 工具 | 用途 |
|---|---|
| `Get-FileHash` | 審查前後確認快照 |
| `rg` | 查原實作及案例位置 |
| `python wf/tools/brief_lint.py` | strict 驗交接書 |

## 資源與禁區

唯讀調查線。只寫本交接書及 REPORT。不開 GUI、不碰鍵鼠螢幕，不上網、不派子代理、不提交或推送。

## 交付

REPORT 寫入 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-canonical-review/REPORT.md`，WSL 路徑為 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-canonical-review/REPORT.md`。具體差異用原生 agent 工具通知主線和 foundation。

## 驗收（固定 2 條）

1. REPORT 記錄來源快照與有反例的發現，或記錄無發現。
2. 交接書 strict lint 回傳 0。
