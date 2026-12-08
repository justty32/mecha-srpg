# 原生戰鬥頁

入口為 `res://scenes/battle/page.tscn`，根是持久 Control。加入樹之前呼叫 `configure(context)`；context 接正式 `db`、`scenario`、`seed`、`spectate`、`playerSlot`，或外來正式 `session`。提供 session 時沿用同一實例，db 從 `session.content_db` 取得，情境載入按鈕停用。

`refresh()`更新資料與既存節點；`handle_key(InputEventKey)->bool`只處理可見頁，輸入框及原生按鈕的 Enter／空白留給 Godot。`route_requested({page})`要求宿主導航；`battle_finished(result)`每個戰局僅發一次正式戰果。`dispose()`冪等停止timer及解除UI observer，不重建或釋放外來session。營運宿主負責唯一一次戰果回寫。

純資料入口 `controller.gd.create(context)`回core風格Result。成功value提供`dispatch(action)`、`snapshot()`、`close()`；`controller.session.inner`是正式sim session。view不直接寫戰鬥state；所有命令走submit，AI走step_ai，移動/部位/預覽走正式查詢。資料鍵沿原camelCase。

控制器、命令目錄、目標與部位、單位情報、可視格、任務、中文事件、演出與按鍵各自分檔。地圖共用shared/grid，僅送viewport格資料；overlay僅畫演出，不造全圖Control。按鍵讀取可攜 `assets/ui/battle-keymap.json`；顯示設定與安全指令偏好分開保存，不是戰鬥存檔codec。

驗證入口在 `tests/godot/ui/battle/runner.gd`，須經全隊序列排程用headless runner執行。完整原案例逐項對照與尚缺證據見交接報告（git 5fca534e：`wf/workflows/dispatch/handoffs/godot-ui-battle/REPORT.md`）。視覺、繁中字形與實體觸控尚未人工驗收。
