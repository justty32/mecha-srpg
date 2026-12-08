# Godot 遷移續作資料

本目錄保留尚未完成的來源案例對照、精確覆蓋與驗證紀錄、fixtures 來源指紋及逐檔退休候選；不保存整份交接 REPORT。歷史報告與領地契約見 git 5fca534e 的 `wf/workflows/dispatch/handoffs/godot-*`。本次複製前 SHA 與列數見 [provenance.json](provenance.json)。

未完成工作歸 [engine-backlog](../../../wf/workflows/planning/engine-backlog.md) 98–107。既有通過、紅燈、未跑各自保留，不能把累計 assert 或 release 13 項當 full 66 項／完整來源回歸。正式命令見 [測試入口](../README.md)、[發行工具](../../../scripts/godot/export/README.md) 與各 game README。

Node/TS 來源再生與 coverage 產生器是明確選用的維護工具，不在預設原生執行鏈。它們改寫本目錄工作表；執行前核來源 SHA、保原斷言，勿為取得綠燈重錄 expected。舊 TS 保留，沒有隨交接書退役。
