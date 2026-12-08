# 世界回歸稽核交接

本輪只改 world 測試、world recorder 與附件，所有 game 產品唯讀；未啟動 Node／Godot、未 commit。親讀新 brief 與來源後，已完成 actors 4、encounter 10、lords 前 10、pressure 2、rep-gate 6、fog 2 案共 34 案的原斷言、fixture 與 Result 靜態核對。[逐案表](audit.json) 同時保留 4 個外線 UI／E5／長 replay 案，不能視為 38 案通過。

修正原 `x === undefined` 的測試語義：容許缺鍵或 CoreUndefined，但拒絕 null；原 `!!pendingEncounter`／`!patch` 用精確 JS truthiness。presence termination 的原 `actual === undefined` 不再把 null 當合法。rep-gate 的零值 Result 改用既有精確數字／雙向圖比較器。完整快照 comparator、來源期望、35／35／14×2 日數、真 spawn 至 200 與 speed 的 int1／float1.0 全 state 比較全部保留。未確認產品缺陷，不改 oracle 掩蓋產品。

七域 source recorder 保持原 fixture／操作順序，採共用 codec v2，增 import 前後／各域進度。七片全部算完、逐片小於 1 MB 且 world tests＋本附件＋recorder＋七片總計不超 2 MB 才寫入；目前七片產物仍不存在。來源 sourceHash、seed7、canonicalHash 各片保留，canonical 不以 codec bits 取代。初始 oracle v1 與其他領地不碰。

fog 兩案已補真 add_rift 與 far 的 rift.at 來源、所有 known 格的 blight 真值、reveal 後 seen 新位置；第二案用獨立初始 clone，依原順序真 spawnActor→setGoal→不存在 actor 拒絕→reveal 成功→days0 拒絕。原 nullable Result 的 blight=null 僅在該單值斷言轉回來源 undefined，快照的 own null 仍失敗，完整圖比較器未變。

已親讀並以 `python -B wf/tools/brief_lint.py wf/workflows/dispatch/handoffs/godot-ops-world-regression.md` 實得 exit0、strict 0。其餘 native gate 與來源 recorder 全部未跑；歷史 355／54 綠燈不屬於這批新增案例的證據。限定 diffcheck 實得 exit0；額外掃描本次 world GD、recorder、附件無行尾空白、單檔<1 MB、所有腳本<=300行。新檔實有3個（compile／audit／REPORT），另預留7個world trace共10個；靜態容量 gate 當次合計 209,204 bytes（27個world GD含新compile），raw7產物尚未加入。export已自然終局；上述GD已refreeze交父線排短驗，不持有任何自啟程序。

world-only 編譯入口是 SceneTree，保留全部 loaded script references、逐檔 can_instantiate，另跑 undefined/null／truthiness 的正反例（含 IEEE bits 負零）；不載 fullbase、不宣稱領域測試已跑。精確短入口：

```powershell
python -IB scripts/godot/headless.py --timeout 30 --script res://tests/godot/ops/world/compile.gd
```

source 錄製的精確入口（45 秒預算，由父線向 battle 排唯一時槽）：

```powershell
python -IB tests/godot/ops/oracle_runner.py foundation --script record-world.mjs --timeout 45
```

完整原生依賴父線 services 39 個排序變更 refreeze，以及七片 source 先完成。普通 runner 的入口為：

```powershell
python -IB scripts/godot/headless.py --timeout 120 -- res://tests/godot/ops/suite.gd --ops-domain=world --ops-world-case=encounter --ops-encounter-case=speed
```

`--ops-encounter-case` 可依原 10 案分 docked／patrol／wary／movement／speed／chase／prompt／ambush／replay／battle；actor 長案用 world-case=actor_long 搭 ops-actor-case=terrain／stuck／replay／cap。lords 用 world-case=lord_shift／lord_route／lord_check／presence；presence 可用 ops-world-presence 僅載 corebase。pressure、rep_gate、oracle 同名 world-case。每次都須確認該 run 回 true、actual/effective exit0、無 SCRIPT ERROR，不能把載入當斷言執行。

其他 world 原案例缺口仍在 [foundation coverage](../godot-ops-foundation/coverage.json) world 各列：blight／grid／market／move／places／rifts 原有缺口未因這輪靜態稽核消失。coverage 只更新 6 個已稽核 world 來源列的 evidence，每次 tabledb 即讀即寫；父線的 content／其他列未覆蓋。

父線接手後world-only testcompile已實跑46／0、actual/effective exit0、8.586秒、無SCRIPT ERROR（headless-20261208-140740-014471800.log/json）。26個腳本can_instantiate與20個undefined/null/truthiness反例通過，PID29012已唯讀確認離場；不代表34個世界玩法案例或七片oracle已跑，這些仍pending。
