# Godot 戰鬥模擬

Godot 4.7 的原生戰鬥入口在 [index.gd](index.gd)。手動操作、AI 觀戰和營運出戰共用規則和資料形狀。戰鬥資料鍵沿用 camelCase，GDScript 方法使用 snake_case。狀態含 PCG32 RNG、完整事件日誌和可重播命令。

## 啟動與查詢

[run.gd](run.gd) 的 `scenario_to_setup(db, scenario, seed, opts={})` 接受情境 ID 或含 `mapDef`、`personStates` 的動態情境。可用 `opts.rounds` 覆寫輪數。輸出 `{scenario, setup, slotProfiles, unitPolicies}`，保留分陣營出口、部署區、人物進度和個別策略。

`run_battle({db, sim, seed, players?, maxSteps?})` 接受每陣營的 AI 策略覆寫或指令腳本。輸出 `{state, commands, rejected, stopped, result, hash}`。停止原因為 `outcome`、`stalled` 或 `maxSteps`。命令上限包含被拒絕的嘗試。

[session.gd](session.gd) 的 `create_session({db, sim, seed, human?, maxSteps?})` 建立已開戰的工作階段。使用 `submit(cmd)` 做人類操作，或用 `step_ai()` 每次推進一個成功指令。AI 先在副本規劃整個單位回合，之後依序實行。 `run_ai_until_human()` 回傳本次成功推進數。

`state`、`commands`、`content_db`、`rules_query` 供讀取。使用 `preview(cmd)`、`legal_actions(unit?)`、`movement_budget(id)`、`part_target_info(actor, ability, target, part?)` 與 `damage_factor(actor, ability, target)` 查詢。

`observe(callback)` 在成功套用命令後通知 `{actor, cmd, events}`，回傳解除訂閱的 Callable。 `track_knowledge(slot)` 以同一機制更新指定陣營的戰場情報。 `result()` 在戰況未決時回傳 null，結算後回傳戰果。 `hash()` 回傳事件雜湊的 Result。

原 TypeScript 可能拋出例外的入口改用 [core Result](../core/result.gd)。讀取 `value` 前呼叫 `Result.is_ok(reply)`。命令拒絕保留 `{ok:false,rejection:{code,detail?}}`，內部運算錯誤傳回 `{ok:false,error}`。 `step_ai()` 一般回傳步驟或 null，內部錯誤仍為 Result。舊資料與快照形狀見 [資料契約](../core/data-contract.md)。

## 背景 AI 與逐幀提交

主執行緒呼叫 `start_ai_plan()` 取得 Result 包裝的工作物件。保留該物件並輪詢 `job.is_done()`，完成時呼叫 `accept_ai_plan(job)`。成功為 `Result.success(null)`。工作執行緒擁有戰鬥、AI 策略記憶和 RNG 的副本，以及獨立內容資料庫和查詢快取。只有主執行緒可以驗證票據、接收規劃結果和實行指令。

畫面只在 `has_pending_ai()` 為真時每幀呼叫一次 `step_ai()`，以收到的真事件播放演出。待執行佇列用完時，再開始下一次背景規劃。沒有背景規劃的 CLI 或同步呼叫端可照常使用 `step_ai()`。`job.timings()` 提供 `preparationUs`、`collectUs`、`workerUs` 和規劃起迄時間，工作退出並收回後可讀完整結果。

主執行緒的 `cancel_ai_plan(job=null)` 作廢目前票據。若傳入工作，只有工作仍是目前票據才取消。`close()` 永久停用這個 session 的命令和背景規劃，已公開的狀態、命令、戰果和查詢仍可讀。取消、換頁或關閉後，呼叫端的常駐管理者須保留工作並每幀呼叫 `job.discard()`，直到回傳 `true`。工作仍在執行時它立即回傳 `false`。整個應用程式退出前，維持主迴圈直到已啟動的工作全數收回。取消在命令邊界生效，等待中的單次查詢仍可自然結束。

背景規劃支援正式原生規則、原生內容與查詢，以及內建 AI 策略。自訂內容資料庫、查詢和策略物件回傳錯誤。若主執行緒規則在接收或回放前變成自訂規則，呼叫會收到 `ai-plan-custom-rules`。已接收的命令維持待執行，可在原規則恢復後繼續。`ai-plan-busy` 代表已有工作，`ai-plan-pending` 代表已有待執行命令，`ai-plan-no-turn` 代表此刻沒有 AI 回合，`ai-plan-capacity` 代表兩個工作尚未收回。工作未完成時接收回傳 `ai-plan-not-done`。外來或舊工作、已作廢票據及重複接收回傳 `ai-plan-stale`。從同一個 session 借用工作的畫面可取消自己啟動的規劃，並保留宿主 session 給原呼叫者。

背景測試入口為 `res://tests/godot/sim/async/runner.gd`。可選 `compile` 檢查載入，`boundaries` 執行全部邊界，或選 `tickets`、`recovery`、`registry` 分開驗收。邊界測試透過正式載入器讀取小戰場所需的既有內容原檔，`--full-base` 可切回完整內容。`parity` 用完整內容核對純 AI 與混合人機的結果，以及背景執行期間的畫面迴圈。

不含執行緒支援的 Godot 建置會在準備快照前回傳 `ai-plan-threads-unavailable`。背景入口不會替呼叫端改成同步規劃，Web 建置的執行緒能力須由部署另行驗證。

## 存檔與重播

[save.gd](save.gd) 提供 `pack_hash`、`create_save`、`serialize_save`、`parse_save` 和 `load_save`。版本 1 保留原 `$sim` 非有限數與文字鍵碰撞編碼，沿用內容包載入順序、版本和雜湊。驗證模式 `load_save(db, save, {"verifySnapshot": true})` 在內容相符時核對完整重播快照。內容不符時可由既有快照載入並回傳警告。

[replay.gd](replay.gd) 的 `replay(db, setup, seed, commands)` 依序執行記錄命令。拒絕回傳 `index`、`command` 與 `code`。 `verify_replay` 比對事件雜湊， `rerun_ai_and_compare` 比對 AI 命令與第一個差異位置。兩者以 Result 包裝比較結果。

## 命令列與測試

執行下列命令時，以專案內的 Godot console 取代 `godot`。所有執行均採 headless。加上 `--no-header` 後，`probe --json -` 的 stdout 只輸出 JSON，文字摘要送往 stderr。

```sh
godot --headless --no-header --path . --script res://game/sim/headless.gd -- --scenario scenario/skirmish-whitegloves --seed 1 --rounds 3
godot --headless --no-header --path . --script res://game/sim/headless.gd -- --load path/to/save.json
godot --headless --no-header --path . --script res://game/sim/headless.gd -- measure scenario/quarry-duel 1 2
godot --headless --no-header --path . --script res://game/sim/headless.gd -- probe frame/longspear-v4 --n 2 --jobs 2 --rounds 2 --json -
python -IB scripts/godot/headless.py -- res://tests/godot/sim/suite.gd
```

戰鬥 CLI 支援 `--packs`、`--out` 和 `--save`。 `measure` 輸出各 seed 的等待比例、勝負和事件統計。 `probe` 支援 `--bands`、`--no-retreat` 及重複的 `--content`，每個 worker 使用呼叫端內容快照與獨立快取。最大同時工作數採專案設定，結果依對戰組別與 seed 排序。

測試可指定 `golden`、`traces`、`scenario`、`session`、`tools` 或 `invariants`。以情境 ID 選單一黃金案例。逐步 session 對照可指定 `trace-ai`、`trace-mixed` 或 `trace-formal`，獨立批次執行可指定 `trace-ai-run` 或 `trace-formal-run`，原版存檔及重播可指定 `trace-ai-save`。`traces` 包含這六項。固定資料位於 [oracle](../../tests/godot/oracles/sim/)。Node 僅用於從原 TypeScript 產生驗證資料，原生測試和遊戲入口以 Godot 執行。

性能診斷使用 `python -IB tests/godot/sim/profile_project.py --steps 31 --timeout 160`，在repo內隔離副本保留正式adapter及cache釋放路徑，只加計時與release計數；不改產品來源。snapshot保留來源hash與instrumentation差異。預演時間包含複製，與總clone時間重疊，不可相加。原`trace-ai-profile`直接使用測試subclass，屬custom-query生命週期，不能當正式cache性能證據。兩者提前停止均標示`DIAGNOSTIC PARTIAL`，完整逐步驗收仍使用`trace-ai`。
