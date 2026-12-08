# 任務：準備 godot-mcp-1208

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，再親讀 wf/WORKFLOWS.md、INDEX.md、STRUCTURE.md 與 common/user 全部、conventions、code-map、data-files、dev-env、testing、resources、team-model、dispatch、inbox、refactor、planning、feature-dev 入口規矩，不只靠摘要。

## 背景與唯一目標
完成本專案 Godot 轉移前的工具準備，使用者 2026-12-08 已要求 skills/MCP 先行、可派 agent、Windows console Godot 只 headless。

## 範圍
只做：scripts/godot/、.godot-tools/mcp-source/、.godot-tools/mcp-project/、.godot-tools/runtime/、wf/workflows/dispatch/handoffs/godot-mcp-1208/。
不做：src/content/test、其他未列路徑、既有未提交內容、全域設定與 repo 外寫入。
件數 gate：新增或修改最多 160 檔；容量 gate：產物最多 10 MB，單檔不得超過 1 MB；任一觸發停下回報。原始下載與引擎二進位僅在忽略的暫存區，不得追蹤；ignored 原始下載不計產物件數。完整原生 addon 不為件數裁切，接入層只啟用符合 headless/repo 範圍的能力。

## 必用工具
| 工具 | 用途 |
|---|---|
| `rg` | 檔案與引用盤點 |
| `git diff --check` | 空白檢查 |
| `python3 wf/tools/brief_lint.py` | 交接書驗證 |
| `bash wf/tools/wf-lint.sh --strict .` | 整合文件驗證由領導最後跑 |

## 資源與禁區
可跑 godot headless 線。不開 GUI、不碰鍵鼠螢幕；Godot 只可使用根目錄 console exe 加 --headless。一次一個重負載／Node/npm工作，由領導排程。禁止 commit/push、分支/rebase/reset、刪既有檔、安裝全域依賴、修改 repo 外或全域 Codex 設定。子代理上限 0 個。網路只准指定 GitHub 原始碼的 git/curl/Invoke-WebRequest 讀取；不執行上游 setup。快取、TEMP、使用者資料放 repo 內。保留所有既有 dirty。

## 工作
審查 yurineko73/Godot-MCP-Native；提出 repo-local MCP 接法，必要時使用隔離工具專案。沿用提供的 Godot_v4.7.2-stable_win64_console.exe，實測 initialize/list/call。先回報方案、需要檔案與設定，再實作。只能下載指定來源，不能跑上游安裝器。不要修改 .gitignore/.mcp.json/.codex/config.toml，由領導整合。Godot啟動前通知領導。

## 交付
REPORT 寫至 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-mcp-1208/REPORT.md`；WSL 絕對路徑 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-mcp-1208/REPORT.md`。報告包含做了什麼／產出／未做到或證據不足／需要決定／以後交接書該點名的工具。原生 agent 用工具回報與等待。

## 驗收（固定 3 條）
1. 上游來源commit、授權、執行邊界審查記錄存在。
2. headless MCP initialize/list/call 有真實證據或具體阻塞與可重現命令。
3. 本線啟動的程序已終止，使用者資料未設到 repo 外，提供接入設定與使用說明。
