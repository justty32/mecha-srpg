# 原報告歷史 2

此附件逐字保存分拆前報告；目前狀態以 [REPORT](REPORT.md) 為準。

98／0 後另依來源 property evaluation 順序調整 startOperation 的三次 clone／phase／path 呼叫、onMuster 的 blight／pay 順序與 playerEngages 的 clone／place 順序，成功路徑結果不變。新增 failure_order_cases 使用真 WorldDB 同時建立不支援 clone 值與壞 footprint，驗證首錯、修掉首錯後暴露次錯，以及兩次失敗各自保留已配置 id 的 prefix。此產品／測試變更與 no-war assertion 的 fixture 條件修正仍待重驗。

後補 workqueue 僅保留 raw hours 的 Variant 及 Number.isFinite 型別語義，不強化內容驗證；九組真 WorldDB 正反共 27 斷言涵蓋 bool／null／string 與正常 numeric，拒絕時完整 state／RNG／id／log 不變。recruit 非 numeric Candidate 的 JS+ 邊界仍明列待處理，未粗改 fee／wage 各自驗證。

sim owner 已確認凍結的共用 `game/core/number_text.gd.number` 可用，rnd_events 已接此 API。`model_parameter_source.mjs` 從原 rnd.ts 精確擷取 private 函式、執行十四組 radix／Unicode／invalid／clamp 向量，產生 v2 快照。交接後父線依唯一時槽序列實跑 source exit0（`oracle-services-20261208-122058.json`，14筆／3787bytes），隨後 native-only 148／0、effective exit0、無 SCRIPT ERROR（`headless-20261208-122140-727120300.log/json`）。新增 property 順序、workqueue 有限數字及 NumberText 案例均在這次小驗證內；Node4896／Godot3936 工作樹已離場，時槽交還。

`python -B wf/tools/brief_lint.py wf/workflows/dispatch/handoffs/godot-ops-services.md --strict`：exit 0，0 違規。授權領地 `git diff --check`：exit 0。全庫 wf-lint 留父線單跑。

## 沒做到或證據不足

完整 oracle 首跑 180 秒及 contracts 兩檔診斷 60 秒皆回內層 124／外層 1，沒有可用完整 manifest。後者確定前兩案通過、第三案開始，沒有證據支持死鎖；來源 fixture 每次重讀／驗證全包，已加 API／DB／blob 分段計時，下一診斷限 contracts 單檔 3 案。證據 `.godot-tools/ops/oracle-services-20261208-101542.json` 與 `oracle-services-20261208-102733.json`。

完整 146 案 source parity 尚待排程；contracts 單檔三案 120 秒診斷在交接時尚未啟動。尚未宣稱通過完整營運、跨模組或長期 hash，也沒有把少量 probe 或 API 存在檢查算成功能完成。父線其後補 source-specific 累積：每次限單一自然來源檔、trace檔名帶來源、每來源 metadata 索引、共用內容定址DB，重新合併時核來源hash、完整案數與每片長度/SHA。九檔才coverageComplete，native缺檔門檻不放寬；獨立25個metadata／全ops檔案gate正反檢查已由父線實跑actual exit0（oracle-services-20261208-140803，0.424秒），尚未有實際完整oracle產物。精確接手狀態見handoff表。

UI 交接必留：原檔 `src/ops/crew/cockpit-growth.test.ts`，完整案例名稱「編隊 AI 空座自駕傳入 crew 並成 scripted；有人時仍由 human 驅動，後天能力進入戰鬥」。其 `src/ui-adapter/ops/vm/formation.ts` 的 `controlMode`／`draftError` 兩個 VM 斷言不在本線或營運整合線的授權領地；sortieBattleSetup 的 crew／scripted／abilities 部分已交整合線，但兩個 VM 函式仍須 UI 線明確移植與驗證。此缺口同列 coverage，不得在 ops 收線時刪掉。

## 需要決定

當前無玩法決策。root已批准150個非UID檔／6MB局部gate，全ops350非UID／650實體／20MB；若 oracle 實測觸及新gate，須由父線擴 gate 後再寫，不刪行為或欄位。

以後交接書應繼續點名 rg、tabledb、brief_lint、headless.py、git diff --check，並指名原測試 oracle 的 generation／replay、Result／CmdResult／undefined 接縫、唯一時槽與容量預檢。此 REPORT 隨實測結果更新，尚未終局。

交接時所有產品、native 測試與 source 生成器已凍結，無本線存活程序。最後 scoped diff-check 與 handoff brief_lint strict 均 exit 0；本線 80 檔約 475 KB、最大約 55 KB，無超 1 MB、超 300 行腳本或行尾空白。靜態 preload 圖 96 nodes，missing 0／cycle 0；API 149 列、coverage 146 列、handoff 9 列。上述靜態檢查未取代新增 native 148 預期斷言或完整 source parity 的實跑。

本次25檢查使用ignored假metadata，不執行玩法，不能算146原案parity；source tree PID13824已核清。正式source recorder採call-output-graph schema2，一次capture參數與return並對照跨回傳別名；原生consumer與新15個graph／cache反例尚待跑。全ops本次寫前gate實得513實體／275非UID／3,085,208bytes。
