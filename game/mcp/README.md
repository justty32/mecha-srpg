# 原生遊戲 MCP（整合驗證中）

遊玩工具以 GDScript 維持 battle/campaign sessions，正式操作共用 `game/sim` 與 `game/ops` API。Godot MCP Native 開發外掛是另一套服務。

啟動 stdio：`python -IB scripts/godot/game-mcp.py`。Python 只傳送文字、管理程序與過濾引擎診斷，不執行遊戲邏輯；26 個工具的原 schema 與說明保存在 [definitions.json](definitions.json)。stdout 僅 JSON-RPC，每行一則；stderr 承接引擎啟動與診斷。支援版本沿用 `2025-06-18`、`2025-03-26`、`2024-11-05`。來源的 batch 陣列回 `-32600`，通知不回覆。

沒有 MCP 用戶端時，使用同一 Python 入口的 `serve --socket .godot-tools/mcp/endpoint.json` 常駐服務，再用 `list --socket ...` 或 `call battle_new '{"scenario":"scenario/skirmish-whitegloves"}' --socket ...`。list/call預設沿來源印工具說明／文字內容；`--rpc-json`可印完整協定回覆。原 Unix socket 改為 loopback TCP；endpoint 檔限制專案內，host 固定 `127.0.0.1`。`stop --socket ...`會關閉自有服務和原生程序。停止服務後 endpoint 檔可保留但不代表服務仍在線；連線失敗回非零。

`--project PATH`選擇repo內具project.godot且無連結元件的原生專案；預設為這份script所屬project，與呼叫時cwd無關。battle/campaign共讀選定project的content，runtime/cache預設在其`.godot-tools/mcp`，相對endpoint亦以它為基準。跨WT服務與client請傳相同project或明確absolute endpoint。主repo可啟其內的快照project；launcher找最近.git ancestor中的既有Godot binary，不下載。此參數已靜態接線，獨立內容marker的真stdio／loopback驗證仍待排。

`ui_screenshot` 保留原 schema；本次只允許 headless，沒有真實渲染 provider 時回 `isError`。`Ui.new(capture: Callable)` 是未來原生 PNG 擷取的接縫，呼叫前補齊原預設值。不產生假 PNG；成功圖片測項仍為 environment-unverified。

所有驗證負載仍須向排程 owner 申請，不直接啟動。協定單元在 [protocol_runner.gd](../../tests/godot/mcp/protocol_runner.gd)，真程序測項在 [process_test.py](../../tests/godot/mcp/process_test.py)。完整狀態與缺口見 REPORT（git 5fca534e：`wf/workflows/dispatch/handoffs/godot-runtime-tools/REPORT.md`）。
