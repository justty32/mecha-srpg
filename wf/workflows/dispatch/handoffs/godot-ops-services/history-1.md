# 原報告歷史 1

此附件逐字保存分拆前報告；目前狀態以 [REPORT](REPORT.md) 為準。

# godot-ops-services — 轉交父線續驗，未完成驗收

父線已明確要求本線完成專屬靜態修正及完整交接後釋放 agent slot，後續唯一排程、source 首差及重驗由父線承接。[handoff.json](handoff.json) 是接手入口，包含精確命令、fixture 前置、未實跑變更與分批方案。這是工作轉交，不是宣稱完成 146 案 parity。

## 做了什麼

親讀交接書、開場 SESSION／WAIT／inbox、wf 開發／重構／測試／資源／派工與使用者規矩、四項 Godot skills、core API 與遷移 spec／plan。所有工作留在授權領地，沒有子代理、commit、push、網路、GUI 或 root import。

crew、contracts、war 第一輪靜態移植已完成，共 50 個產品 GDScript；以原來源逐 API 保留數值、排序、抽樣、事件及資料鍵。工作佇列、拘束、作戰、參戰按職責拆檔，單檔最多約 202 行。公開 API 與回值契約在 [api.json](api.json)（149 列，含四項原 export const）。nullable、原值、CmdResult 與 core Result 分開；所有 Result 依賴先檢查成功，失敗短路。

WorldDB 與 ContentDB 使用 get_def／require_def／all；ctx 為 Dictionary，emit 透過 Callable.call。反向 content／world／war 呼叫用精確 runtime load 避免 preload 環。march path、模型戰力及勢力別名沿用快取語義，快取透過 WeakRef 區分 WorldDB。

原 11 處 structuredClone 已逐點改為共用 core.clone_value 並檢查 Result，保留別名、循環及 undefined；原淺複製維持原語義。negotiate／resolve_engage 因此升為 core Result，產品呼叫端、API 表與 native 測試已同步並廣播兩線。oracle WorldDB 改 factory，資料庫與圖解碼失敗逐層傳回；這批變更尚待動態驗證。

## 產出與驗證

三個領域測試入口為 `tests/godot/ops/{crew,contracts,war}/suite.gd`，使用既有 test_support，測試最後回 true。額外 native 案例涵蓋拒絕不改狀態、require 錯誤正反、URI 編碼與 malformed 拒絕、戰力加權整備、終態優先序及頭數去重。8 個按職責拆分的 source_assertions 腳本補原數值、事件、去重、純度、全狀態決定性及抽樣統計斷言；[coverage.json](coverage.json) 列出原 146 個展開案例，所有動態狀態仍明列 pending。

原測試 oracle 生成器位於 `tests/godot/oracles/ops/services/`，僅在 Node 的記憶體載入 hook 包裝原服務 API，不改 source；保存完整前後參數、RNG、事件、回值、資料庫快照與跨參數別名。own-key undefined 與負零使用明確 marker；只有明列 nullable／void 邊界映射 native null。DB／ctx／Callable 單獨重建；唯一既有 stage2 emit adapter 仍呼叫真事件模組。未知自訂 ctx／function／Symbol／BigInt 明確拒絕，不靜默省略。native 直接比較 reference 圖與實際容器身份，含遺失別名、錯誤合併、循環、整數精確性及正負零反例；尚待 headless 驗證。

生成器以 32 records 或 8 MB 展開資料分片，立即壓縮釋放；最大允許展開分片 16 MB。寫入前檢查全線 100 檔／6 MB 與單檔 1 MB。容量 gate 的合法邊界及四種超標輸入有同次執行自驗證；原測試失敗不產完整 manifest。

replay 檢查每片存在、metadata、實讀 record 數與領域累計數，缺片或截短即計失敗。容器身份比較依賴 core.clone_state 的 internal helper `_identity_bucket` 作非遞迴 signature 分桶，再以 is_same 判斷；此為加速策略，沒有嚴格 O(n) 保證，core 改動時須一同檢查。

快照外層已接共享 ops-oracle-value/2 codec：record、DB blob 與 manifest 的非 safe integer finite 數值以 IEEE bits 傳送，expected 不依賴產品 decimal parser。trace envelope 明定 record-root，每筆獨立解碼 reference，DB／manifest 各自完整 root；另有跨 record 身份、fraction 與 malformed reference native 案例。ContentDB 也改為 create_content_db factory 並傳播 failure。這是測試快照契約；產品 JSON save／parse 行為仍由共享 core 線獨立驗證，沒有用 bits 規避其驗收。本線接法尚待動態驗證。

after args 與 return value 分開 capture，無法自動驗證跨兩個 root 的回傳身份。原 offerContract 使用模式另有明確 native 斷言：is_same 回傳值與 s.contracts[id]，透過回傳值改 advance 驗證寫入狀態後還原；沒有宣稱所有 API 的跨 root 身份皆由快照自動覆蓋。

父線排程代跑的小型探針：`python -IB scripts/godot/headless.py --script res://tests/godot/ops/contracts/probe.gd`，exit 0，11 passed／0 failed；刻意失敗參數 `--force-failure`，exit 1，11 passed／1 failed。log 為 `.godot-tools/foundation/headless-20261208-095216.log` 與 `headless-20261208-095223.log`。這是 runner 與純模組證據，不是完整服務驗收。

父線全營運產品載入檢查為 150 passed／0 failed、exit 0，無 SCRIPT ERROR；涵蓋本線 50 個產品腳本。證據 `.godot-tools/foundation/headless-20261208-103436-126986700.log`。後補的 source_assertions 測試腳本另由本線 runner 載入驗證，不把此產品 compile 證據當行為 parity。

新版 native-only 首跑 exit 1、62 passed／3 failed，含 adapter `_get` 撞 Godot 內建方法造成的連鎖解析錯誤，以及負零字面值被折疊的兩個反例。證據 `.godot-tools/foundation/headless-20261208-112131-292349000.log`。已更名 adapter 成員，負零改以 IEEE 位元建立且先驗 sign bit，comparator 不放寬；修正尚待重驗。

修正與 v2 接縫重驗：`python -IB scripts/godot/headless.py --script res://tests/godot/ops/crew/runner.gd --timeout 30 -- --native-only`，exit 0，98 passed／0 failed、無 SCRIPT ERROR。helper 證據耗時 2.874 秒，父線排程外層為 3.748 秒。證據 `.godot-tools/foundation/headless-20261208-114445-261988400.log`／同名 json。包含八個 source assertion 腳本載入與三域 native cases；不代表已執行其 146 個來源案例。上述首輪解析／負零問題已由本次驗證修復。

private capture 已先驗 Reflect.ownKeys／data descriptor／plain prototype／dense array，拒絕 getter、隱藏或 Symbol 欄位及陣列額外屬性；不在 capture 前讀 getter。generator 啟動先跑兩正九負 guard 自驗，再載入原 source tests。此新 guard 尚待 source 診斷實際驗證。

