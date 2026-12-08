# Godot 正式切換的末端步驟

[本線報告](REPORT.md)｜[逐檔退役資料](retirement.json)｜[舊引用盤點](legacy-references.json)

本頁是待主線執行的具體接線方案，不是已完成證據。舊來源仍供各線產生對照，現在不得刪除或搬走。

## 入口與設定

遊戲入口改為根 `project.godot`／`scenes/main.tscn`；Windows／Web 共用正式場景，開發與發行說明已從 README 導向原生工具。`.github/workflows/pages.yml` 已由 export owner 改為原生 CI，仍須實際 CI／部署證據；本輪不 push。

根 `.mcp.json` 的 `mecha-srpg` 與 `.codex/config.toml` 的 `mecha_srpg` 已由 root 切換成 `python -IB scripts/godot/game-mcp.py`，cwd 為 repo；Codex startup/tool timeout 為 60／180 秒，native HTTP 保留，JSON／TOML 語法已過。先前候選 [.mcp.proposal.json](.mcp.proposal.json)／[.codex.proposal.toml](.codex.proposal.toml) 只作交接歷史，以根設定為準；完整 26 個玩法工具未全驗。新 CLI 的 Python 只處理程序與傳輸，玩法由 GDScript 負責。

Godot MCP Native 的 HTTP `127.0.0.1:16505/mcp` 與遊玩 MCP 是兩套服務。runtime 已完成 opt-in 接線並回報真根專案只讀 gate 通過：initialize／list 23、root project_path、讀遊戲腳本及自然 exit 0／listener 釋放。正式入口為 `serve --project .`；一般 import/editor 不啟動 MCP。證據與限制見 [工具說明](../../../../../scripts/godot/README.md)，root 已同步根設定；隔離專案 smoke 不作真專案證據。

package／Vite／Playwright／index.html 的逐檔處置在 retirement 表；最終刪除批准後撤除舊遊戲入口。批准之前保留檔案，不把 npm 包改成另一套假原生啟動器，也不改歷史美術工具的獨立來源。`content/` JSON、`schemas/`、`art/` 與使用者既有 dirty 不屬整棵退役範圍。

## 原資料已搬到哪裡

AI／情境／戰鬥黃金已由 battle owner 複製到 `tests/godot/fixtures/{ai,scenarios,golden}`，26 檔 SHA 相等；ops grid40／worldgen 複製到 `tests/godot/ops/fixtures/`，25 檔 SHA 相等。原生消費端改讀新位置，舊原檔保留。這是資料複製證據，不是所有搬移後套件已動態跑過。

13 份營運 campaign／hash 原資料以 JSON 子樹保存在 `tests/godot/oracles/ops/integration/sim/goldens.json`，逐欄相等，未偽稱整檔 bytes 相等；runtime 七組黃金仍由 ops 驗收。probe baseline 與三份 keymap 已原樣存在正式 `game/sim`／`assets/ui`，retirement 表記目的地與獨立 SHA 核對。

內容批次活驗收鏈原先呼叫 npm、Node 與 lore TS validator。原生編排已改為 `wf/tools/content_accept_native.py`；`content_accept.sh` 只保留相容轉接。`checks.typecheck` 名稱保持，語義改為 Godot headless import/parse；不是宣稱 GDScript 得到 TS 型別系統。真 CLI／lore／完整 suite 仍須完成整合 gate，缺入口或結果時拒絕通過。

## 選用歷史來源再生

凍結來源 commit 為 `3b07a37aed1ce7677b88806736294aefdba1f601`；來源產品目錄當時沒有 tracked 改動，retirement 表另保每檔 SHA256。Node oracle／source-baseline 是明確選用的稽核工具，不得從預設原生 suite／CI 自動啟動。

再生方案由各 baseline owner 實作 `--source-root` 或等價入口：以 Git archive 從上述 commit 取出所需 src/test/e2e、content/schemas 與 package/lock 到 repo ignored `.godot-tools/legacy-source/<sha>/`，逐 member 檢查路徑、拒絕連結與逃逸，核 source manifest 指紋後才執行。不能使用網路或 npm ci 補環境；需要 Node／happy-dom 時使用已核對的現有本機工具，缺少即明列不可再生。

新 `.mjs` generator 依自己的相對 import 佈局放到快照同路徑，輸出目錄明確指向另一個 repo ignored run，不能覆寫原提交向量。保留產生器 SHA、Node 版本、frozen commit、來源 aggregate SHA 與 argv。只有結果經逐項對照後才由 owner 更新向量；本線未實作此選用 runner，不能把設計寫成已能重現。

## 正式 API 與尚待整合

精確 owner、命令、預期退出／marker、未驗原因與下一步在 [api-pending.json](api-pending.json)（6 列）。共用 `ci.py --godot EXE --project PATH --import-only/--test-only` 已落，唯一階段表是 `native-stages.json`；預設 release 13 項，`--profile full` 保留 66 項嚴格回歸，marker 帶 profile／stageCount。內容 wrapper 沿用預設 release，不複製階段表；本線真 CI 參數／結果與 wrapper 的短契約測試已通過，未啟動 engine。game-tools 位置內容根及 game-mcp `--project` 已有介面，lore／指定專案內容辨識與內容驗收真鏈仍未驗。本輪依使用者裁示只做必要短檢查，不跑完整階段、不建新大快照，不冒稱原完整 sourcecase 門檻通過。

## 無刪除的乾淨驗證

`content_accept_runtime.native_snapshot` 只複製 native 白名單到新 repo ignored 目錄，記逐檔 SHA；包括 addons 與必要的 `wf/tools`、`wf/workflows/content`，不帶整棵 wf、`.git`、`.godot`、src/test/e2e/node_modules。原始工作樹不搬動，匯入與 suite 只寫快照內暫存。預設測試若因缺舊來源失敗，修正依賴，不能把 src 偷放回快照。

最終由排程 owner 以此快照跑共用原生 test runner、Windows／Web 輸出包檢查與正式主入口 gate；實跑才記通過。主線收齊完整行為、工具、存讀、發行、文件 gate 後，以最新逐檔 SHA 清單取得刪除批准；刪前再次核對沒有新來源改動。之後才完整 lint、tracked／index 單檔小於 1,000,000 bytes 與 justty32 身分提交。
