# 原報告歷史 2

此附件逐字保存分拆前報告；目前狀態以 [REPORT](REPORT.md) 為準。

initial嚴格codec重錄exit0、15.694秒，242227bytes、原hash仍`27a1c0793460437a`（`.godot-tools/ops/oracle-foundation-20261208-110923.json`）。實測ownUndefined=0、aliases=1、negativeZero=0、nonfinite=0；別名為`rifts/rift-11/at/cell`指向`patches/patch-12/cells/0`。此身份需獨立native斷言，不能只靠深值或canonical/hash驗證。

integration受影響腳本compile65pass/1fail、exit1（`headless-20261208-111938-769750800`），唯一policy_cases動態call的靜態型別錯誤已修，待重驗。services native-only首輪62pass/3fail、exit1且有SCRIPT ERROR（`headless-20261208-112131-292349000`），WorldAdapter欄位撞原生_get方法與負零fixture已修；改用IEEE位元先確證負零，未放寬精確比較，待同組短重驗。

services修後native-only98pass/0fail、effective exit0、無SCRIPT ERROR（`.godot-tools/foundation/headless-20261208-114445-261988400.log/json`），涵蓋八個source assertion helper解析與三域native正反案例；146個來源測例的完整oracle parity仍未完成。

services交接後再驗新修正：model_parameter來源補向量14筆、3787bytes、exit0（`oracle-services-20261208-122058.json`），隨後native-only148pass/0fail、effective exit0、無SCRIPT ERROR（`headless-20261208-122140-727120300.log/json`）。新案例涵蓋真WorldDB可達的非數字工時／材料拒絕純度、原property求值失敗順序及Number字串語義。來源Node4896與原生PID3936工作樹均已離場，時槽交還；148個小斷言不等於完整146個來源測例parity。

codec v2再次順序實跑source exit0（`oracle-foundation-20261208-113327.json`）後才啟native49pass/0fail、effective exit0（`headless-20261208-113337-093681800.log/json`），同時驗獨立snapshot IEEE bits與產品decimal parser bits，不以bits掩蓋save字串解析問題。

actor cache原source診斷exit0（`oracle-foundation-20261208-114350.json`，2651bytes）：A/B交替、同日同count、跨日與新增patch、舊closure、path副本隔離共14觀察皆保原斷言。原WeakMap的stale結果是可觀測行為，有界最近state重算不等價；現Godot metadata強持有歷史state有長期記憶體風險，已交root決策，長native campaign暫不跑。

text正式v2 source錄製exit0（`oracle-integration-20261208-114656.json`），四產物582872bytes，77parse/39format/12names/7rooms、四screens及完整event輸出，包含197個reference marker；native完整對照尚待執行。foundation修後testcompile33pass/0fail、effective exit0、無SCRIPT ERROR（`headless-20261208-115047-223280700.log/json`），15個測試腳本與graph/numeric比較器反例均通過。

state/world短probe254pass/1fail、effective exit1、無SCRIPT ERROR（`headless-20261208-115725-662247200.log/json`）。唯一calendar字典期望int1與實際float1.0的測試比較方式需改既定精確JS Number比較器；不是可見文字差異，不修改clock產品。WorldDB graph與錯誤前狀態變更案例未列失敗；整組仍未通過，待修後短重驗。

兩個Node監督器現把APPDATA/LOCALAPPDATA與TMP/TEMP一併限制在`.godot-tools/ops/`，證據增加實參timeout_seconds，未收集完整環境值。先前靜掃來源沒有APPDATA寫入呼叫；不清理或修改repo外內容。

root已選定明確ownership釋放方案：`Actors.forget_state_cache(state, world)`只按容器身份清指定WorldDB的depth/route項，保留原快取失效規則與其他campaign。公開`apply_command`預設仍保留輸入；正式runner只在內建或明確承諾不保留引用的callback路徑釋放已丟棄狀態。未知custom callback保持原保留語義，呼叫端負責release。helper與原14點、多state/跨world隔離、24次暫態釋放測試已實作，尚待實跑；正式runner接線尚在進行。長campaign與896日驗證須等有界項數及retain對照通過，不能用此設計決策當已完成證據。

快取helper後續已序列實跑：foundation testcompile34pass/0fail、exit0（`headless-20261208-121703-814760000.log/json`）；state/world/cache355pass/0fail、exit0、無SCRIPT ERROR（`headless-20261208-121713-297062700.log/json`），包含原14點source向量、多state/跨world隔離、24次暫態釋放與舊closure。engine耗時2.219秒，PID2068及其子樹唯讀確認離場，唯一時槽已交還。前次clock比較fixture失敗已收斂；正式runner ownership整合、有界項數及retain hash對照仍未驗，長戰役禁跑門檻未解除。

正式owner整合首次實跑exit1、7pass/1fail、無SCRIPT ERROR（`headless-20261208-124135-089333900.log/json`），39.060秒。正式base載入與小WorldDB開局已完成，但第一條預期成功的raw wait命令回失敗；原Result.error診斷交integration定位，尚不判定是fixture或產品問題。PID26668樹核清、時槽交還；不能把355個helper斷言當正式長戰役owner已驗。

文字轉Number靜查另找到templates的Number(toFixed)、campaign CLI數值參數、health CLI membership三個語義差異，正與battle共用精確Number文字helper協調。ASCII digits加safeinteger檢查的text命令整數路徑維持原解析，不放寬精度比較。

foundation交接後有限數字來源補向量已exit0（`oracle-foundation-20261208-123038.json`）：57 queries、49349bytes，涵蓋callback undefined/null、road除法的型別轉換、mover mp與reveal原Number.isInteger/Number.isFinite差異。Node6396樹已離場且時槽交還；相應native consumer與新safeInteger接線尚待驗。Start建立失敗時的內部state cache回收已按root授權補上，保原error並保留成功state；將併正式owner gate驗證，不增加全suite。

正式 owner fixture 補回來源 daily5 必需的 `job/repair` 定義後，實跑 235pass/0fail、actual/effective exit0、無 SCRIPT ERROR（`headless-20261208-125928-141316400.log/json`），耗時23.246秒。成功／拒絕的公開 input 保留、runner 有界快取、retain 全狀態／事件／指令／summary／hash 對照、custom callbacks 保留、同World多campaign隔離、replay/load與Start未外洩失敗回收皆通過；PID19448及其12344/27408工作樹核清，時槽交還。其後依root授權將九個內建 `command_legal` 探測改為總是釋放自己的working/output（僅回bool且無callback，永不清input）；移除本輪人造raw探測漏存期望，增加六次成功/拒絕完整input圖不變，修訂仍待受影響重驗。

