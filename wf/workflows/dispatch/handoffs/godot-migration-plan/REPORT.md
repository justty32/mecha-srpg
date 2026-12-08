# 完整移植需覆蓋 12 個領域，工具驗收後可先做決定性地基

## 做了什麼

已親讀 AGENTS、WORKFLOWS、INDEX、STRUCTURE、全部工作流入口與適用子規範：common 的 user/working/art、conventions/code-map/data-files/gotchas/reply-style；planning、refactor/moving、testing、dev-env、resources、dispatch 的交接模板/tool-index/handoffs/lessons、team-model、feature-dev、analysis、investigation、inbox、decisions、patch、tidy、content 的 batch/polish/playtest。已跑開場進度計數及收信唯讀清單；舊信由工具領導統一處理，本線未清理。

靜態檢視原始 RNG/eventlog、content loaders/DB、BattleSession、戰役 tick/replay/save、OpsController、UI main/storage/wiki、MCP 工具契約、CI 及測試入口。`git ls-files '*.gd' '*.tscn' 'project.godot' '*.godot'` 無輸出；產品原始碼尚無既有 Godot 實作可續用。

以 Python/PowerShell 唯讀列檔統計：src 409 檔、371 TS、39,856 行；129 個同目錄測試，test 另有 41 個 TS 測試，e2e 4 檔；非 test TS 合計 26,139 行（包括型別、工具與 fixture）。content 3,181 檔、6,234,188 bytes。數字是本次工作樹靜態快照，不代表測試已通過。

## 產出

[遷移契約](../../../planning/specs/godot-migration.md) 與同名 JSON 明列 12 領域、來源證據、目標、驗收；[執行計畫](../../../planning/plans/godot-migration.md) 與同名 JSON 明列 11 組建議領地與接縫。領地只是提案，尚未派產品實作。

保留原 JSON 與核心分層，Godot 根專案配 `game/`、`scenes/`、`tests/godot/`。先完成指定技能與 MCP，再做 PCG32/canonical JSON/FNV/NumExpr/內容 loader，接全部戰鬥規則、AI、session、完整營運、三頁原生 UI、遊戲工具、匯出/CI及舊棧退役。終態不依賴 Node/TypeScript 執行遊戲；不把 demo、外掛接通或 TS bridge 當成功。

驗收證據：brief strict lint `0 違規／1 檔`；兩份資料表 `tabledb check` 均為 `[]`；兩份 spec/plan 的 big-list 掃描 `0 block(s) >= 1024 bytes`。五份既有產物共 28,099 bytes；加本報告仍低於本線 7 件／80 KB gate。程式目錄 `git diff --name-only -- src content test e2e` 無輸出；本線只寫 6 個授權產物，沒有 commit/push、啟動服務或 node/Godot。

## 沒做到或證據不足的

未跑任何遊戲測試、Godot、匯出或網路查證；未驗 Windows export templates。全 repo wf-lint 由整合領導統一跑，這裡只有本線交接書、資料連結和大小條列驗證。既有 SESSION-LOG 提到的 controller fixture、MCP timeout 與未完基準不可當已修好；要在產品動工時按實際工作樹重建基準。

最關鍵風險是 PCG32 64-bit 帶符號與溢位、UTF-8/FNV及 JSON 數字格式造成 hash 漂移、戰役出戰記錄與重播誤重跑戰鬥、三頁與場景生命週期遺漏、百科隱藏資料洩露。所有風險均已有具體階段驗收，尚無動態通過證據。

## 需要決定的事

目前沒有阻止地基實作的架構決策。預設保留既有 Web 發行能力並新增原生 Windows 執行，若使用者要桌面唯一再變更。晚期舊檔刪除仍需具體授權清單；歷史獨立 art 試作是否繼續作受支援工具要在退役清單標清楚，不能默默算已移植。舊瀏覽器存檔搬到桌面需匯出文字；可先完成 fixture 與新存檔相容驗證。

## 以後交接書該點名的工具

repo-local Godot console headless runner、對照 fixture 產生器、第一個狀態／事件差異報告器、內容 manifest/checker、真實 Godot 場景測試 runner、tracked 檔案大小及 justty32 author/committer gate。後續每個 agent 仍須先親讀 wf 規矩。
