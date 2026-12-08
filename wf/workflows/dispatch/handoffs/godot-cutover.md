# 任務：準備Godot正式切換文件與舊入口退役

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀wf路由的refactor/moving-things/testing/dev-env/dispatch/common/user與data-files規矩、遷移spec/plan。不要只靠上層摘要。

## 背景與唯一目標

技術棧已大部分移植為GDScript，Windows首版已實際匯出/啟動，但完整回歸、async與Web仍在驗。使用者最新裁示美化延後、先完成遷移。本線準備可審核的正式切換文件與舊檔處置清單；不冒稱遷移完成，也不先刪舊來源。

## 範圍

可寫頂層 `README.md`、`PROJECT.md`、`SPEC.md`、`AGENTS.md`、`CLAUDE.md`；`wf/workflows/common/conventions.md`、`wf/workflows/dev-env.md`、`wf/workflows/testing.md`及這兩者實際直接引用的命令資料表（先列具體檔通知root）；`wf/workflows/planning/specs/core/README.md`、`architecture.md`、`constraints.json`；本線交接附件。只改技術選型、原生入口/命令、測試環境與路由，保留玩法/世界觀/使用者邊界/角色規則/歷史原意。若需其他檔先回報。

不做：game/tests/scripts/CI/.gitignore/.mcp.json/.codex的修改、任何舊檔刪除、SOURCE/黃金修改、commit/push、分支/rebase/reset。code-map/CLAIMS/SESSION與migration spec/plan由battle持有，給它明確建議不要跨寫。件數gate 40追蹤檔、容量gate 2MB；每追蹤檔小於1,000,000bytes，wf單份md不超過8192bytes，資料清單超過1KB用tabledb JSON，不能塞大md表。

## 工作

先向各leader取已穩定的命令與目前gate狀態，不猜參數。battle持core/rules/ai/sim/runner，ops持營運，UI持scene/project，runtime-tools持MCP/工具，export持發行/CI。鏈接其正式README即可，不複製整份API。清楚區分目前原生入口、仍待驗證項與唯讀舊TS遷移基準；測試舊數字不可寫成最新全套綠。

入口文字改成Godot4.7/GDScript、game/scenes/assets/content/schemas與headless。語言慣例改snake_case GDScript、明確preload與pure RefCounted領域/UI Control分離；既有TS型別片段若作資料模型概念仍可保留，但明列不是目前runtime。來源code/tests優先的規矩不改。不要清掉歷史decisions或幾百份歷史報告，也不要把使用者原話改寫成不同意思。

列精確退役manifest：舊src/test/e2e、package/lock/tsconfig/Vite/Playwright/index.html與scripts/content等逐路徑分類『移植後可刪／仍有資料需要保留或遷移／歷史獨立art保留／原生必要不可刪』，附tracked狀態/bytes/sha/引用理由。先靜查新game/tests/scripts/CI是否仍讀舊路徑。特別處理新oracles/*.mjs與baseline Python的舊TS來源依賴：它們可作選用歷史稽核，不能讓預設原生測試/CI必須有舊src或Node；提出以git歷史還原到repo ignored snapshot的可重現方案，不擅自實作其他owner腳本或刪來源。

只準備範圍與具體patch需求：old Vite/package入口如何停止作主入口、.mcp.json/.codex如何接原生遊戲MCP；由root在協定/完整gate後統一接線。node_modules/dist等既有ignored資料不要因退役清單就掃除，repo外資料更不動。舊檔刪除須root按使用者規矩最後取得明確授權，本線不提早向使用者問批准。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg`、`git ls-files` | 引用與實際tracked盤點 |
| `python -B wf/tools/tabledb.py` | 退役/命令資料清單 |
| `python -B wf/tools/brief_lint.py` | 本線局部strict |

## 資源與禁區

**可寫程式碼線**但本線只改列明文件/資料：不啟Node/npm/Godot、GUI/鍵鼠/螢幕/截圖、網路、安裝、刪檔、git commit/push或repo外寫入；全庫wf-lint由root最後一次。可做有界Python/hash/read-only文字檢查，勿掃node_modules/art大樹來估算非任務內容。子代理上限0。

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-cutover/REPORT.md`（同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-cutover/REPORT.md`），含做了什麼/產出/未完成與證據不足/需要決定/以後應點名工具。配置patch與退休manifest同目錄；不要把可刪清單當已刪證據。

## 驗收（固定4條）

1. 活入口/操作文件已與Godot/GDScript路由一致，玩法與歷史原意不變，未知命令/未驗狀態不虛寫成功。
2. 精確tracked退役manifest、容量/sha與仍讀舊路徑的引用證據齊，明確排除content/schema/art及使用者既有dirty材料。
3. 原生MCP/舊入口停止使用/歷史oracle再生有可審核具體接線需求，不擅改別線產品或提前刪檔。
4. 文件連結/資料表結構/本線brief/容量局部檢查綠，REPORT清楚列最終全套gate與刪除授權仍待root，不跑全庫lint。
