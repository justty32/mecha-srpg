# 原生營運畫面交接（後端仍驗證中）

畫面先由正式 [load](../../../../../game/ops/content/load.gd) 取得 db/world，再呼叫 [begin_campaign](../../../../../game/ops/content/start.gd)。loader 保留 `{db,world,errors,warnings}`；開局回核心 Result。資料鍵沿用原 camelCase，畫面不得繞過命令交易層改動 CampaignState。

[apply_command](../../../../../game/ops/time/commands.gd) 回 `{state,events,result}`，成功與拒絕都應採用回傳 state。公開 API 不移轉輸入所有權，呼叫端可以保留 undo／分支；因此畫面 session 必須自己記錄何時不再持有舊 state，再呼叫 [forget_state_cache](../../../../../game/ops/world/actors.gd)。關閉 session 時可釋放最後 state 的快取；同 WorldDB 的其他 campaign 不得清除。未知自訂 policy／onDay／battle callback 可能保留引用，不能自動推論可釋放。

[文字入口](../../../../../game/ops/text/index.gd) 已提供 parse、format_command、render、房間與事件篩選，可供原生按鈕與畫面沿用命令、名稱及提示資料。呈現方式可重新設計，但不得將拒絕原因、待選擇、pendingBattle 或八階段待續狀態隱藏成成功。

[存讀](../../../../../game/ops/sim/save.gd) 使用 start、seed、命令紀錄與 snapshotHash；戰鬥命令還需保存原生戰果、RNG 與 effectCounter，才能按 [replay](../../../../../game/ops/sim/replay.gd) 契約重播。正式互動 session 尚未建立，不能把 run_campaign 的批次政策流程直接當已完成的畫面控制器。

來源的 formationVM 兩個 UI 斷言仍由 [services 報告](../godot-ops-services/REPORT.md) 保留，須由 UI 遷移承接。當前後端驗證與實際失敗紀錄見 [REPORT](REPORT.md)；尤其完整長戰役、原生 text 對照與全部來源測例尚未驗收。現階段所有驗證維持 headless，沒有 GUI 視覺驗證證據。
