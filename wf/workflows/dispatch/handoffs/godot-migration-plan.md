# 任務：盤點完整 Godot GDScript 遷移並建立執行契約

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀全部 wf 工作流入口及本線適用的 planning、analysis、refactor、testing、dispatch、resources、common/user、user/working、conventions、code-map、data-files 規範。

## 背景與唯一目標

使用者要求完整替換技術棧為 Godot GDScript，工具準備由 godot_tools 負責。本線只產出保持現有玩法與世界觀的完整遷移規劃，不能將成功縮成示範或 TypeScript 橋接。

## 範圍（排除法寫死）

只讀本 repo 原始碼、測試、規格及設定。只可寫本交接書、同名目錄 REPORT.md、`wf/workflows/planning/specs/godot-migration.md` 與同名 json、`wf/workflows/planning/plans/godot-migration.md` 與同名 json。不做：其餘檔案一律不寫；不實作、不改既有資料、不清理他人改動。件數 gate：產物最多 7 件；容量 gate：總共最多 80 KB，任一超過即回報。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg`、`git ls-files`、PowerShell 唯讀指令 | 靜態盤點原始證據 |
| `python3 wf/tools/brief_lint.py --strict` | 交接書驗證 |
| `wf/tools/tabledb.py` | 規格資料表讀寫 |
| 原生 collaboration 工具 | 回報與領地協調 |

## 資源與禁區

**唯讀調查線**：原始 repo 唯讀；僅寫上述指定規劃產物。角色為原生規劃 agent，模型承襲主線；子代理上限 0 個。不跑 node/npm、Godot 或遊戲測試，不上網，不安裝依賴，不開 GUI，不碰鍵盤、滑鼠、螢幕。不 commit、不 push、不建分支、不 rebase/reset、不刪檔、不改 repo 外任何檔案、不改全域設定與 `.gitignore`。CLAIMS 由 godot_tools 代登記。

## 工作

1. 讀規矩、既有 Godot 檔案與 TypeScript 實作及驗證入口。
2. 建立完整範圍、契約、路徑切分、驗證與切換計畫。
3. 寫 REPORT 並向主線回報，等候後續指示，不開始實作。

## 交付

REPORT 直接寫到 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-migration-plan/REPORT.md`。規格在 `C:/code/mine/mecha-srpg/wf/workflows/planning/specs/godot-migration.md`，計畫在 `C:/code/mine/mecha-srpg/wf/workflows/planning/plans/godot-migration.md`；同質表大於 1 KB 抽到各自同名 JSON。

REPORT 的 WSL 絕對路徑是 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-migration-plan/REPORT.md`。

## 驗收（固定 5 條）

1. 交接書 strict lint 回傳 0。
2. 規格包含現有戰鬥、AI、營運、百科、存檔、內容、工具、建置與 CI 的來源及目標對應。
3. 計畫包含逐階段驗證與明列路徑寫入分工，最終遊戲不依賴 Node/TypeScript。
4. REPORT 明列未執行的動態驗證與真正未決事項，不聲稱遊戲已遷移。
5. 產物不超過 7 件與 80 KB，且所有本線寫入在上述授權範圍。

## 失敗與回報

證據不足時保留規劃並明列缺口；不回滾他人檔案。原生工具向主線回報 DONE 或 BLOCKED 及五行摘要、REPORT 路徑，不用 inbox。
