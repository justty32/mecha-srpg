# 營運核心（驗證中）

本目錄移植原 `src/ops`，產品執行不依賴 TypeScript。資料鍵與事件名稱保留原 camelCase；GDScript 函式採 snake_case。完整來源測例與未完成驗收見[營運報告](../../wf/workflows/dispatch/handoffs/godot-ops/REPORT.md)及[覆蓋表](../../wf/workflows/dispatch/handoffs/godot-ops/coverage.json)，不可把腳本可編譯當作完整行為通過。

[內容入口](content/load.gd)的 `load_world_dirs` 回傳原形 `{db, world, errors, warnings}`；先檢查 errors，內部資料庫建構失敗時 world 可以是 null。一般驗證錯誤仍可能附帶部分資料庫。[開局入口](content/start.gd)的 `new_campaign`／`begin_campaign` 回傳核心 Result；[命令入口](time/commands.gd)的 `apply_command` 維持 `{state, events, result}`，其中 result 是原 CmdResult。畫面應採用回傳 state，不能繞過命令交易邊界修改遊戲狀態。

[每日流程](time/tick.gd)保留八階段與待選擇後續跑；[出戰入口](sortie/run.gd)接原生戰鬥層。[存檔](sim/save.gd)與[重播](sim/replay.gd)保存命令、戰果與 snapshot hash。[文字層](text/index.gd)提供原解析／格式／房間／事件輸出，後續視覺介面可在其資料與命令接縫上建立。

純資料圖複製使用[核心 clone_value](../core/clone_state.gd)並處理 Result，保留別名與循環；undefined 使用[核心 sentinel](../core/undefined.gd)，不得混成 null 或缺鍵。一般 JSON 字串使用[JS 相容序列化](../core/js_json.gd)，snapshot hash 使用 canonical 格式；兩者不可互換。原生狀態與 oracle 比較同時檢查數值、鍵存在性及容器引用身份。

Actor 快取具有原版可觀察的同日／同數量失效規則。釋放必須由明確不再使用舊 state 的 owner 執行；公開命令預設不轉移輸入所有權，不能清掉呼叫端保留的復原／分支狀態。自訂回呼的引用生命期不能自行推測。內建 `command_legal` 只回傳布林且不傳入 callback，因此總是釋放自己未外洩的暫存 state，保留輸入。正式 runner／replay／load 的 ownership 已通過有界項數、retain 結果與 hash 對照；這不代表長戰役與所有來源回歸已驗完。
