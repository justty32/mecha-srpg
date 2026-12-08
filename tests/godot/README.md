# Godot 地基驗證

在 repo 根執行 `python -IB scripts/godot/headless.py`。runner 只啟動 Windows console Godot 的 headless 模式，user data、暫存與 log 都在 .godot-tools/foundation；每次只跑一個 suite workload。可指定 suite，例如 `python -IB scripts/godot/headless.py res://tests/godot/core/basic/suite.gd`。

runner 的正反控制分別為 `python -IB scripts/godot/headless.py -- --self-test` 與 `python -IB scripts/godot/headless.py -- --self-test-fail`。後者預期退出 1。Python runner 也掃描 SCRIPT ERROR/ERROR，沒有 RESULT 標記視為失敗，以防 Godot runtime 錯誤退出 0。

遷移來源基準用 `python -IB tests/godot/source_baseline.py`，只跑既有 core/content 七個測試檔、concurrency=1。此步需本機既有 WSL Node 24.19.0；它是建立期望值的遷移工具，不是 Godot 遊戲或測試執行期依賴。oracle 重現使用同一腳本的 `--oracle basic`、`--oracle canonical` 或 `--oracle content`。各次命令、HEAD 與來源檔案 SHA256 記錄到 repo 內 runtime；原黃金不改寫。

若 PATH 已有 Windows Node 24，可加 `--native` 避免 WSL 掛載 I/O；不下載或安裝任何執行器。本次原基準用 WSL 24.19，oracle 用 Windows 24.16；來源清單與 SHA256 在 [source-manifest.json](source-manifest.json)，兩邊來源 aggregate hash 相同。Node oracle 僅由人工重現時執行，普通 headless 測試直接讀已提交向量。

地基使用 explicit preload，沒有 class_name 或匯入資產，直接跑 script 不需要 editor import。之後加入場景與資產時須另設 headless import gate；本階段不以根目錄 --import 掃描未授權的 art 試作並新增 sidecar。沒有主場景是階段邊界，不能當成整體遷移完成。

正式 MCP/editor 接入根專案前，須由主線核定非遊戲目錄的 .gdignore 或明確匯入範圍，尤其 node_modules、art、wf 與舊 src。不能直接首次 editor import 掃完整棵樹；本階段沒有啟動根 editor，也未擅自新增這些目錄的忽略檔。
