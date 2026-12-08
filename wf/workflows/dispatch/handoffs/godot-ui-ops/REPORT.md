# Godot 營運 UI

## 做了什麼

以正式營運 API 實作 Controller、八分頁 VM、原生 Control 頁面及內嵌戰鬥接縫。房間、命名事件、時間、契約談判與出戰、名冊、逐層修理重建、科研、帳本、市場、曆日、世界圖及 JSON 存讀均已接正式命令或查詢。頁面使用共享 widgets/theme/grid，列表按 id 增量更新；世界只建立可視資料，不建立每格 Control。

## 產出

入口為 [page.tscn](../../../../../scenes/ops/page.tscn)，API 與生命週期見 [README](../../../../../game/ui/ops/README.md)。逐案例清單已抽到 [coverage.json](coverage.json)（48 列；原 ops 43 個有效單元/DOM 案例與5個營運 e2e 案例），目前42 pending、4 partial、2 unit-pass，沒有把單元通過當完整營運綠燈。自有 SceneTree runner 為 [run.gd](../../../../../tests/godot/ui/ops/run.gd)，另有 [ownership.gd](../../../../../tests/godot/ui/ops/ownership.gd) 的身份/釋放反例。

最新 native gate：35 pass / 1 fail，24.53 秒，Godot PID 20064 已退出，effective exit 1、非 timeout。全部領地腳本與自有測試腳本可 instantiate，原生 Rows/Overlay 歷史收合、焦點 fallback、命名 Enter/trim/caret、鍵表衝突正反例與區域四連通 anchor 已通過。正式 base loader errors 空；正式開局回傳 `{"ok":false,"error":"empty named lord tide candidates","stage":"begin_campaign"}`，已交 godot-ops owner，未繞過正式開局。紀錄 `.godot-tools/foundation/headless-20261208-130508-397164700.log` 與同名 `.json`。首輪11/1、47.17秒僅漏印錯誤，最新紀錄已揭露首差。

另已寫好 [campaign_run.gd](../../../../../tests/godot/ui/ops/campaign_run.gd) 與 [campaign_cases.gd](../../../../../tests/godot/ui/ops/campaign_cases.gd)：真場景序章/接約/航行按鈕、正式互動與 auto 戰果全狀態 hash、回寫一次與正式 replay；尚未授權執行，不能當完成證據。

## 未完成／證據不足

正式 base seed3 開局因命名王大潮候選為空而拒絕，底層 owner 已以 raw JSON 診斷27/14真實重現 int dom 在 float Array membership 為 false，並已正式修正、54/0 exit0（131823-991734400），northward候選恢復[280,490]；fullbase seed3/UI 尚未重驗。UI全場景、1280/960/360 layout、完整出戰回寫/重播及所有權反例尚未執行到。後續程式已通過 parse/instantiate，但不是全部行為都驗收。原 source 個案之快取效能與完整原生歷史焦點/拖曳對照仍 pending。沒有 GUI、截圖或人工觀感/字形驗收，不能聲稱好看或字體完整。 export import 自然終局（engine/effective exit0、61.39s）後已修兩個靜態邊界：world/travel 的 cell 等值改 cell_key；retain current 遇 Clone 拒絕回同 identity 時不重新標 owned（_replace 與 keep_before），並補未知 callback/同identity保留反例，尚未重跑。freeze 期間未動產品/測試。

## 需要決定

無需新玩法決定。父 godot-ui 已明確承接本線修後 run.gd120、所有權/view、campaign_run 分段真e2e與首差產品修正；本子線依父指示有界交接釋席，不再啟負載。日期修正已由 ops owner 54/0 驗過，父可排重驗。精確命令、API、缺口與SHA見 [NEXT](NEXT.md)／[產品SHA](product-sha.json)。父線統合 code-map、31檔/19案總表與共享圖層/主殼 gate。本線不改底層、共享runner或黃金。

以後應點名工具：`rg` 查來源，`python -B wf/tools/tabledb.py` 維護對應，經 battle 排程的 `python -IB scripts/godot/headless.py` 跑有界自有 SceneTree runner；禁止以程序 exit 0 取代 SCRIPT ERROR 與實際 RESULT 判斷。
