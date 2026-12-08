# dev-env — 開發環境、指令、外部工具

[WORKFLOWS](../WORKFLOWS.md)｜[INDEX](../INDEX.md)

目前遊戲技術棧為 Godot 4.7／GDScript，Windows 與 Web 共用根專案。完整遷移仍在驗收；新開發與操作以本頁原生入口為準。歷史 Node／Vite 工具只供唯讀來源對照，不是 fresh clone 的遊戲前置。

**何時用**：fresh clone、換機器、確認開發入口或外部工具。
**何時不用**：驗證怎麼跑 → [testing](testing.md)；寫碼慣例 → [conventions](common/conventions.md)。

## Done when

- Godot 版本為 4.7.2，headless import 及受影響原生 suite 的實際與有效退出碼均為 0。
- 輸出、快取與 user data 限 repo；所需帳號、授權或金鑰若不能由 agent 完成，記入 [WAIT_USER](../WAIT_USER.md)。

## 流程（fresh clone 後）

1. 使用已備妥的 Godot 4.7.2 standard 與 Python；本機引擎是根目錄 `Godot_v4.7.2-stable_win64_console.exe`。引擎二進位不進 Git，不需要 .NET 或 Node 執行遊戲。缺工具時先查 [Godot 工具](dev-env/godot.md)，下載前遵守 [使用者邊界](common/user.md)，不自動安裝全域套件。
2. 由 [匯出工具](../../scripts/godot/export/README.md) 執行 `python -IB scripts/godot/export.py --import-only`，匯入場景與字型。所有 Godot 驗證使用 `--headless`，同時只跑一個 workload。
3. 依 [testing](testing.md) 選領域 suite；`python -IB scripts/godot/headless.py` 是共用 runner，不代表所有領域已全跑。
4. 使用者遊玩入口為根 `project.godot` 的 `scenes/main.tscn`，或已匯出的 Windows／Web 產物。agent 不開 GUI、鍵鼠或截圖；畫風評閱與手感由使用者確認。

## 正式入口

<!-- wf-nav -->
| 需求 | 入口與命令說明 |
|---|---|
| 主場景、戰鬥／營運／百科 | [UI 說明](../../game/ui/README.md) |
| 戰鬥模擬、存讀、重播、measure／probe | [sim CLI](../../game/sim/README.md) |
| 營運命令、出戰、戰果與存讀 | [ops API](../../game/ops/README.md) |
| 內容／世界檢查、worldgen、stats／sweep／fuzz | [原生工具](../../game/tools/README.md)，逐項驗證狀態由 owner 記錄 |
| 遊戲 MCP | [原生遊戲 MCP](../../game/mcp/README.md)，`python -IB scripts/godot/game-mcp.py`（stdio） |
| Windows／Web 建置與啟動驗證 | [release 流程](../../scripts/godot/export/README.md) |
| 內容索引 | [內容批次流程](content/batch.md)，既有 `wf/tools/content_index.py` 繼續獨立運作 |
| Skills、Godot 編輯器 MCP | [Godot 開發工具](dev-env/godot.md)，與遊戲 MCP 分開驗收 |

Godot MCP Native 目前以其 owner 說明的專案為準；隔離工具專案 smoke 不代表已控制真實遊戲。根 [.mcp.json](../../.mcp.json) 舊 Node 接線須待原生協定 gate 後由主線切換，不能把文件更新當接線完成。

## 資源與資料位置

Windows headless wrapper 採低優先權，Godot worker pool 為 2；目前由 battle leader 排程，Node／Godot 驗證不重疊。只清理自己啟動且可核對的 PID 樹，不按程序名稱終止其他工作。`.godot/`、`.godot-tools/`、引擎與匯出產物不進版控；測試 user data／TEMP 由 wrapper 導向 repo。

正式存檔由原生 adapter 管理。舊瀏覽器 localStorage 不能由桌面程式自動讀取；要帶入實際舊檔，先由使用者匯出 JSON，再經正式匯入驗證，不默默開新局。

## Web 發行

沿用 [GitHub Pages 網址](https://justty32.github.io/mecha-srpg/) 與 `/mecha-srpg/` 子路徑；目前線上版本不等於本機未推送的 Godot 改動。新 [Pages workflow](../../.github/workflows/pages.yml) 使用固定 Godot editor、原生測試與 Web 匯出，尚須實際 CI／部署證據。

Web 使用 threads 模板與 Godot 內建 PWA 隔離，固定 worker 配置；必須驗證 service worker 接管、cross-origin isolation 與真背景 AI 工作完成，不能以匯出成功代替瀏覽器功能驗證。詳細命令與狀態見 release 說明。此次不 push／部署。

## 歷史環境

2026-10-23 至 11 月使用 Node 24、TypeScript＋Vite、happy-dom／Playwright；10/29 使用者曾指定 Ubuntu WSL 避開 Windows Vite 問題。這些是舊技術棧基準，不能套成 Godot 的安裝要求。當時公司局部美術工具仍是獨立試作，來源與核驗見 [Canvas REPORT](../../art/canvas-mech/viewer/REPORT.md)／[3D REPORT](../../art/mech-3d/viewer/REPORT.md)，不納入原生發行。

## 交接

- 環境就緒 → [feature-dev](feature-dev/README.md)；執行驗證 → [testing](testing.md)。
- 同一裝機坑再次出現 → [gotchas](common/gotchas.md)。
