# 營運整合 API

精確回傳對照見 [api.json](api.json)。方法與檔名 snake_case，資料鍵保留 camelCase。ctx 為 Dictionary，emit 為 Callable；Result 失敗立即傳回，不取缺失 value。

run_sortie 與 sortie_battle_setup 保留原 ok/result 與 ok/scenario/sim/seed 外形；合法純 CampaignState 的 apply_command 拒絕或依賴錯誤皆完整回滾。

clone_value 邊界拒絕含 Callable／原生物件等非法非純狀態時，apply_command 保留 `{state, events, result}`：state 是未修改的原輸入 reference、events 為空、result 為失敗，絕不 dispatch。這是 Godot 邊界契約；原 TypeScript 此處 structuredClone 會丟例外。合法狀態保留 clone 內 alias／cycle，且與輸入分離；mutation 對照待 native 驗證。

正式 runner 的 `stateCacheOwnership` 預設 `auto`，只對可證不保留中間 state 的內建流程釋放快取；未知 callback 保留。`runner` 是呼叫者明確不保留中間 root 的承諾，`retain` 保留 runner 的歷史 state。成功最後 state、raw command 輸入與同 world 的其他 campaign 一律保留。replay 第 7、load 第 5 參數新增 options，既有參數位置不變。逐 callsite 與九個 policy probe 的生命期見 [cache-ownership.json](cache-ownership.json)。正式接線短 gate 已實跑 235/0、exit0（125928）；之後九個內建 `command_legal` 探測改為總是釋放未外洩暫存，因該 helper 不傳 callback 且僅回 bool，此受影響修訂待重驗。UI/session owner 必須在自身 history 生命期結束後再明確釋放，不可推論 undo 或 callback 已不保留 root。
