# 任務：準備 godot-tools-1208

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，再親讀 wf/WORKFLOWS.md、INDEX.md、STRUCTURE.md 與 common/user 全部、conventions、code-map、data-files、dev-env、testing、resources、team-model、dispatch、inbox、refactor、planning、feature-dev 入口規矩，不只靠摘要。

## 背景與唯一目標
完成本專案 Godot 轉移前的工具準備，使用者 2026-12-08 已要求 skills/MCP 先行、可派 agent、Windows console Godot 只 headless。

## 範圍
只做：.gitignore、wf/SESSION-LOG.md、本線及子線交接書、CLAIMS、wf/workflows/dev-env.md、wf/workflows/dev-env/godot.md、scripts/godot/、.codex/config.toml、.mcp.json、.agents/skills/、.godot-tools/。
不做：src/content/test、其他未列路徑、既有未提交內容、全域設定與 repo 外寫入。
件數 gate：新增或修改最多 220 檔；容量 gate：產物最多 20 MB，單檔不得超過 1 MB；任一觸發停下回報。原始下載與引擎二進位僅在忽略的暫存區，不得追蹤。

## 必用工具
| 工具 | 用途 |
|---|---|
| `rg` | 檔案與引用盤點 |
| `git diff --check` | 空白檢查 |
| `python3 wf/tools/brief_lint.py` | 交接書驗證 |
| `bash wf/tools/wf-lint.sh --strict .` | 整合文件驗證由領導最後跑 |

## 資源與禁區
可跑 godot headless 線。不開 GUI、不碰鍵鼠螢幕；Godot 只可使用根目錄 console exe 加 --headless。一次一個重負載／Node/npm工作，由領導排程。禁止 commit/push、分支/rebase/reset、刪既有檔、安裝全域依賴、修改 repo 外或全域 Codex 設定。子代理上限 2 個。網路只准指定 GitHub 原始碼的 git/curl/Invoke-WebRequest 讀取；不執行上游 setup。快取、TEMP、使用者資料放 repo 內。保留所有既有 dirty。

## 工作
分派 skill 審查與 MCP 準備；核 Git 身分與 tracked 大檔；協調 headless smoke、文件與設定。

## 交付
REPORT 寫至 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-tools-1208/REPORT.md`；WSL 絕對路徑 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-tools-1208/REPORT.md`。報告包含做了什麼／產出／未做到或證據不足／需要決定／以後交接書該點名的工具。原生 agent 用工具回報與等待。

## 驗收（固定 3 條）
1. 子線 REPORT 齊備且所有工具產物有來源與授權。
2. MCP initialize/list/call headless 實測有退出碼與輸出；限制據實記錄。
3. tracked 大檔與 Git 身分檢查、diff --check、wf-lint 結果已記錄。

## 準備階段整合提交補充授權

主線於本輪明確撤銷本線這一步的不commit限制，授權在全庫strict exit0及完整index／tracked工作檔均小於1,000,000 bytes後，使用justty32身分提交57個已審明列路徑。排除foundation產品與未完稿文件、SESSION／CLAIMS、使用者既有dirty及舊untracked。只做一次本地commit，不push、不刪handoff／REPORT。
