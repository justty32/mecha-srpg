# MCP 內部接縫

`Server.new(env?, capture?)` 建立 Environment、共用 BattleHub、battle/campaign tools 與 protocol；結束必呼 `close()`。`protocol.handle(line)` 回 JSON-RPC 字串或 notification 的 null。內部操作失敗回 tool result 的 `isError`，參數格式／未知方法／未知工具沿用來源 JSON-RPC code。

`Environment.battle_db()` 與 `world()` lazy 載入，回 core Result。`local_path()` 將讀寫限制專案內。本線測試與本次 session 不授權 repo 外輸出；此項為平台安全限制，來源的任意絕對 path 不視為已驗等價。

`BattleHub.build(sim,seed,player,spectate,auto)` 回 Result，`register(battle)` 配發 bN。`get_battle(id)` 回 Result；`close/close_all` 先解除 knowledge observer 再移除 session。`advance` 呼正式 `step_ai`，query 不額外推進。

campaign session 持有 state、commands、viewed cursor、pending sortie。每次正式命令採 returned state；只有 owner 不再保留舊 state 時精確呼 Actors.forget_state_cache。close 回收最後 state；不清共用 thread cache。互動 begin 在回滾交易內取得正式 sortie setup，finish 用記錄戰果回寫同一指令，cancel 保持戰役不變。存讀使用原生 save/replay API。

Python wrapper 向原生 stdin 傳 512字元的`{chunk:string}`、`{commit:true}` 與 `{eof:true}`，避免 Windows Godot stdin 空字串無法區分空白 request／EOF；分塊不限制public JSON行長；Godot處理 public request，wrapper不解析玩法。EOF 呼 server.close，10秒內未停才終止自身 PID tree。執行環境、暫存與使用者資料限 `.godot-tools/mcp`，低優先權與最多兩個CPU affinity。
