# 原生戰鬥 AI

[公開入口](index.gd) 保留原陣營策略、搜索記憶、每單位代理及獨立 PCG32 串流 101。函式名稱用 snake_case，狀態、指令、記憶和事件的資料鍵沿用 TypeScript。

- `create_faction_ai(opts)` 回陣營代理資料，seed 無效時回 core Result。可預先指定尚未出場單位的 policy 和記憶。
- `start_round(ai, q, s)` 更新情報、策略分配與代理，`observe_events(ai, q, s, events)` 更新情報和策略事件。成功回 null。
- `run_unit_turn(ai, q, s, unit_id, exec, opts={})` 回成功指令的陣列。一般命令拒絕會剔除該候選再選。
- 查詢、資料求值和執行的內部失敗回 `{ok:false,error}`，逐層返回第一個錯誤。執行回 `{ok:false,error,stop:true}` 時立即離開單位回合，供 session 區分步數上限。

[RulesQuery](rules_query.gd) 以方法與 Callable 隔離 AI。[正式 adapter](adapters/rules_adapter.gd) 是 AI 唯一依賴 rules 的模組，提供 `create_rules_query(db, snapshot=null)` 和 `create_rules_exec(db)`。每次估值使用獨立的遮蔽快照，預覽以固定 seed 取樣。規則 RNG 由成功命令推進，AI RNG 由候選抽樣推進。

公開目標資訊在呼叫執行緒內依快照身分與陣營快取。快照與回傳的目標資訊供唯讀使用，同一快照換查詢物件仍共用同一份資訊。原生決策在私有快照離開作用域時釋放條目。直接查詢或自訂策略與查詢物件可保留快照，應在最後一次使用後於原執行緒呼叫 `release_objective_snapshot(view)`。Godot Dictionary 無弱引用，因此這類條目仰賴顯式釋放。探測 worker 確定資料未外流時，在執行緒結束前清除當地快取。

[策略登記](policy.gd) 由公開入口載入 tactical、berserk、swarm、sentinel、flee、regroup、scripted。可用 `register_policy` 登記同形狀策略，未知 id 回 tactical。策略的分數和候選不推進腳本或搜索航點。協調層在建議前初始化搜索路線，在成功命令後依實際終點與感知推進。成功施放才登記同輪已使用的支援，成功候選才執行腳本完成鉤子。Sentinel 首次成功建立候選時記住守點。

原 `localeCompare` 的四個用途透過共用 [collation](../core/collation/collation.gd)，固定本輪 Windows Node 的 zh-TW／ICU 78.3 語義，候選陣列以穩定排序保持同等鍵的原次序；不是將內容 id 的 ASCII 限制外推到單位 id。比較器的正規化、漢字與數值模式有獨立差分證據，並非窮舉所有 Unicode 字串。

背景工作先在主執行緒呼叫 `capture_policy_snapshot()`，取得七種原生策略的純資料設定 Result。worker 呼叫 `install_policy_snapshot(config)` 重建自身回呼與登記表，結束前必須 `clear_policy_snapshot()`。同執行緒重複安裝及攜帶自訂回呼的快照會拒絕；全域 `register_policy` 不改已安裝的 worker 快照。[雙執行緒回歸](../../tests/godot/ai/policy_snapshot.gd)涵蓋全域變更隔離、拒絕與清理；完整非阻塞 session 驗收另見 sim。

[原生測試入口](../../tests/godot/ai/suite.gd) 對照原 TS 快照的全候選、評分、成功與拒絕指令、事件、戰鬥狀態和雙 RNG。正式規則另由[戰鬥整合](../../tests/godot/ai/integration_spec.gd)與[效果估值](../../tests/godot/ai/effects_spec.gd)驗收。來源對應與驗證狀態見交付報告（git 5fca534e：`wf/workflows/dispatch/handoffs/godot-ai/REPORT.md`）。

[正式案例](../../tests/godot/ai/formal_cases.gd)涵蓋機型角色、情境設定及 20 輪和 60 輪戰鬥。預設執行全部案例。可在 runner 的套件路徑後加上 `--ai-formal-case=roles`、`--ai-formal-case=profile`、`--ai-formal-case=round20` 或 `--ai-formal-case=round60` 個別執行。

效果對照可按自然向量分片，例如`--ai-effects-cases=0:6 --ai-effects-skip-tail`；範圍含起點、不含終點。預設仍執行全部26個向量及尾部支援重入等回歸。只跑尾部用`--ai-effects-cases=26:26`，每片須保留實際退出碼與BEGIN/END，不能以部分完成取代整套。
