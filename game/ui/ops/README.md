# 原生艦隊營運

`controller.gd` 是純資料戰役控制器；`viewmodel.gd` 與 details/formation/world/calendar 將正式查詢轉成可讀資料。`scenes/ops/page.tscn` 使用持久 Control、鍵控列表與共享 theme/widgets/grid。世界圖只交付目前 viewport 的格子，以 Canvas 繪製；區域標籤及全圖縮圖另由小型資料模型提供。

## API

`Controller.create({db, world, seed?, start?, spectate?, errors?})` 回 Result。正式開局呼叫 `Start.begin_campaign`，不跳過序章。載入器 raw errors 必須先判斷；shell bootstrap 負責正式內容載入。`Controller.from_save(options, text)` 走正式 parse/replay 建立載入局。`state()` 與 `snapshot()` 回深複本；`dispatch(action)` 及 `key(InputEventKey)` 是操作入口。命令拒絕仍採用交易層回傳 state，呈現保留原始錯誤對應的中文原因。

頁面在入樹前 `configure(context)`，context 同上述工廠參數，測試可注入 `controller`，存檔路徑可傳 `save_path`。公開 `refresh()`、`handle_key(event)->bool`、`complete_battle()`、`dispose()` 與 `route_requested`。八頁籤與房間操作走 controller；360px 透過全頁捲動與「切換詳情」保留操作，960px 起呈現詳情側欄。隱藏頁不消費按鍵，輸入框與原生選單保留文字輸入。

互動出戰由正式 `sortie_battle_setup` 建 `game/sim/session.gd` session，在同一 ops page 內嵌 battle scene。戰鬥完成只啟用返回，使用者按返回或 Enter 才重送原 sortie 命令並登錄結果；第二次返回不追加命令。戰果附完整 events，scenario 消耗營運 RNG/effectCounter，戰鬥用自己的 RNG。戰役紀錄保存原始結果、營運 RNG 及 effectCounter，供正式重播 codec 使用。

## 所有權與存讀

controller 只公開 CampaignState 複本，沒有 undo。內建命令換狀態時釋放已不再使用的舊快取；報告先讀 before 再釋放。ui-deferred callback 只捕獲經 `Clone.clone_value({setup,sortie})` 隔離的純資料，不儲存工作 state、ctx 或 callback；丟棄 rollback 前先比對 current identity。未知外來 battle callback 預設 retain，不能以自動推論釋其舊/工作 state；`audited_callback` 是內建接縫專用參數，外部不可任意開啟。

本機存檔 adapter 只寫正式 codec 字串，預設 `user://campaign-save.json`；JSON 文字框支援手動匯入匯出，匯入錯誤保留原局。戰鬥進行中與自填命名後拒絕序列化。prefs 使用共用 allowlist，與戰役 codec 分開。`dispose()`/離樹冪等釋放頁面 observer 與最後 owned state 的快取，不釋別的 campaign。

動態證據與原案例對應見 交接報告（git 5fca534e：`wf/workflows/dispatch/handoffs/godot-ui-ops/REPORT.md`）。字形、觀感及觸控手感未經人工驗收。
