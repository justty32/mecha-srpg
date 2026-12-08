# Phase 2 戰鬥接縫

依據 3b07a37a 地基及原 src/rules、src/ai、src/sim；只改語言，不改資料鍵、排序與 RNG 順序。函式名稱轉 snake_case，資料仍 camelCase。地基 Result、undefined、binary64 與 String 鍵契約沿用 game/core/README.md。

## 規則

game/rules/index.gd 為 facade，供 AI adapter 與 sim 明確 preload。原 index.ts 匯出的函式皆提供 snake_case 同參數；ctx 維持 {db,s}。create_battle(db,setup,seed) 回 core Result 包 BattleState；start_battle(ctx) 回 core Result 包 null。try_command(ctx,cmd) 正常返回 {ok:true,events} 或 {ok:false,rejection:{code,detail?}}；內部資料錯誤為 {ok:false,error}，不得偽裝命令拒絕；唯原TS明確catch轉域拒絕的邊界照原行為（battlefield互動預演失效仍bad-target／invalid-object-effect），實體結算錯誤則傳Result。preview_command(ctx,cmd) 回 {result,state}，僅在 clone 上執行。current_actor(state)、battle_result(ctx) 未有值時仍 null。一般正常查詢與內部 helpers 保持原值形狀；依地基 Result 的失敗必顯式向呼叫邊界傳遞，不得取空 value、預設假資料後繼續運算。rules owner 需提出可驗的內部錯誤短路實作並文件化。

hooks 的 verb/signal/command 註冊順序、signal key 排序與 pending 延遲語義保留。避免互相 preload 的循環；可在 facade 一次初始化、透過注入或執行期 load 接線，不能省略規則。

## AI

game/ai/adapters/rules_adapter.gd 提供 create_rules_query(db,snapshot=null) 回查詢物件；方法逐一對應 src/ai/rules-query.ts，僅名稱 snake_case。create_rules_exec(db) 回 Callable(s,cmd)；只有此 adapter 可依賴 rules。for_snapshot、prediction_state、exits_for、retreat_cells_for、frame_ai_profile、species_intent 皆需保留。game/ai/index.gd 提供 create_faction_ai(opts)、start_round(ai,q,s)、run_unit_turn(ai,q,s,unit_id,exec,opts={})、observe_events(ai,q,s,events)，正常形狀與原 TS 相同。run_unit_turn 正常 Array／失敗 core Result；start_round/observe_events 正常 null／失敗 core Result，失敗立即短路，query 的 first-error holder 不得清除上層錯誤或繼續寫記憶。AI 隨機流101與策略記憶保持；若 maxSteps callback 回 {ok:false,error,stop:true}，必立即停止本次 turn，讓 sim 分類 maxSteps，不能當普通拒絕繼續耗 RNG。

## Session 與存檔

game/sim/run.gd 的 scenario_to_setup(db,scenario,seed,opts={}) 回 core Result 包完整 SimSetup（scenario/setup/slotProfiles/unitPolicies）；run_battle(opts) 回 core Result 包原 RunResult。scenario 可是 id 或動態 Dictionary，支援 mapDef/personStates。game/sim/session.gd 的 create_session(opts) 回 core Result 包 RefCounted session；opts 為 db/sim/seed/human/maxSteps。實例 state/commands 為讀取介面；current_actor/is_human_turn/outcome/result/hash/preview/legal_actions/submit/step_ai/run_ai_until_human/observe/track_knowledge/content_db/rules_query/movement_budget/part_target_info/damage_factor 保持原語義。observe 回解除訂閱 Callable。result 未結束時 null，hash 回 core Result 包字串（地基 hash_log 會失敗），step_ai 正常為 SessionStep 或 null，內部失敗使用 core Result，呼叫端須辨別；submit 保留命令拒絕。

game/sim/exits.gd 的 edge_cells(width,height,edge) 與 materialize_exits(map) 保留原參數及形狀。

原生 UI 的背景計畫另有 `start_ai_plan()->Result(job)`、`accept_ai_plan(job)->Result(null)`、`has_pending_ai()`、`cancel_ai_plan(job=null)`、`close()`。job 只在完成後 join；`is_done()`／`timings()` 可輪詢，`discard()` 在未完成時只標取消並回 false。UI owner 必須保留 job 至安全回收。此 opt-in 路徑限定正式 DB/query/default strategy/native policy 與 hooks；worker 私有 state/AI/RNG/DB及thread registry，主線驗 ticket 後才接 pending，每 frame 用原 step_ai 回放。同步 API 保持原行為；fullbase兩路原生差分與真正planning心跳/Input已通過，原TS66步新聯合圖與真UI/Web另待回歸。

game/sim/save.gd 提供 pack_hash/create_save/serialize_save/parse_save/load_save，原會 throw 的函式皆 core Result；load_save value={state,warnings}。replay.gd 的 replay/verify_replay/rerun_ai_and_compare 同理，錯誤保留 index/command/code 診斷。$sim 特殊數值與碰撞轉義依原 source，解析使用既有 platform JSON adapter。沒有執行期 Node／TS 依賴。

## 測試邊界

工人寫各自 suite.gd 和 oracle，領導唯一跑重負載。共同 runner 路由歸領導。所有新測試回 true 且以 test_support 計數。每步比較完整狀態、事件、RNG，先報首差路徑再 hash；特殊數字用 codec，不能略掉欄位。任何接縫變更先傳領導並同步消費者。
