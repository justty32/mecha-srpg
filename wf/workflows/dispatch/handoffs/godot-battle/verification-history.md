# 戰鬥遷移前段驗證紀錄

以下保留當時的執行條件與未完成狀態；目前結論以 [REPORT](REPORT.md) 為準，舊 timeout 與失敗不改寫成成功。

## 產出與已驗證據

新增tests/godot/battle_baseline.py，單一低priority工作樹執行58個原測試檔。source manifest含143份戰鬥來源與fixture，起點3b07a37a，SHA256為7507248025cfa1bdd6f05870c01c7bbef2325e0d1d1179d48a6a79982034ed2a。CLI/probe兩檔原本硬寫/tmp，repo-local副本只換暫存前綴，保存原文/副本hash與diff，逆還原逐字相同；不修改原檔或斷言。probe jobs2使用同一Node的worker_threads，最多2worker且低priority，無第二個獨立測試負載。

root授權game/platform/content_files.gd抽出parse_json(source)，read_json共用同一strict文法、binary64與Unicode解析。tests/godot/content/file_boundaries.gd增加記憶體解析正反例；命令 `python -IB scripts/godot/headless.py -- res://tests/godot/content/file_boundaries.gd` 實際exit0，32 passed／0 failed，無SCRIPT ERROR；log在repo .godot-tools/foundation/headless-20261208-093336.log。

共用game/core/js_json.gd已提供純資料JSON.stringify Result，30個原生Node向量逐字等價；另保留NUL原期望為碼點描述並驗明確拒絕。Godot String.chr(0)/JSON把U+0000換U+FFFD，UTF8轉換截斷，因此parse_json在解析前回Unsupported Unicode，字面反斜線不受影響。來源3657份JSON/TS字面與原core/test構造字元檢索0命中；舊存檔若含NUL明確拒絕。優化掃描後共用helper＋file-boundary＋NUL碼點探針headless113/0 exit0，log102140；不是31向量全等價。

共同runner增加can_instantiate與run入口檢查，故意壞語法套件實際exit1；battle_compile.gd每次現掃rules/AI/sim生產檔，最近90/0 exit0，log101007。此為編譯證據，不能代替戰鬥行為驗證。

headless.py在每個唯一命名log旁寫JSON sidecar，記command/PID/elapsed/engine_exit/effective_exit/timed_out，無環境快照。以--self-test、--self-test-fail與repo-local timeout_probe（5秒）依序實證0/0、1/1、1/124，三個PID已退出；證據log102903-326422200、102905-535100300、102909-762077400。Windows外殼可能都顯示exit1，驗收應讀sidecar有效退出碼，不能把timeout當一般斷言失敗。

canonical_json單次呼叫數字memo保留原算法、排序與錯誤。48項/3種數值微基準1719→413微秒，同SHA；完整既有canonical向量加bench1260/0（105257）。base統計29577數值、非整數1202次/57種，資料見tests/godot/core/canonical/number-profile.json。先前整包指紋296秒牆鐘不能歸因數字轉換，該推論已撤回；後次實測1.433秒且base讀取也由35.227變4.883秒，存在環境時程差異。355.624秒的舊run實參timeout180但未觸發，原因未能追溯；後次真Godot子程序在牆鐘16.4秒時CPU8.969秒，未把這些牆鐘變化冒充memo的收益。

共同測試值codec source正反與原生31/0（110230/110238）保留own undefined、非有限值、負零與alias，拒絕不支援值並經Files parser核subnormal bits。正在重產battle oracle，先前六golden與AI880/0只保留其當時wire投影證據，不能當更嚴格own-key完整狀態已過。

clone_value(value)->Result提供純資料圖alias/cycle/Undefined/非有限與負零保留。duplicate_deep探針已證會丟alias、cycle觸發Max recursion，不採用。先驗證再沿原_clone的版本於5499容器state耗5.780秒；授權淺層純量特徵分桶、桶內is_same後，同程序舊7.942→新1.252秒，5498唯一容器/1306桶/最大1394。全部地基basic、原17正反與相等不同容器反例、代表state共2902/0（111050）；原clone_battle_state歷史payload複製語義不變。仍有約1.25秒成本，各消費者逐原structuredClone用途改接Result，不機械替換淺拷貝。

110002 codec source還live時，本線誤啟下一Godot probe，約3秒重疊；Godot因fixture未完成立即exit1，該輪不計產品驗證。Node隨後timeout124自然收尾。已改為必先確認session_id/cell_id終局及自有工作樹離場，才發下一槽；110230/110238兩次重新序列驗證通過。純codec probe也已與完整營運初始state audit拆開，未刪後者驗證需求。

## 沒做到或證據不足

共同測試codec已升v2，非整數及不安全整數直接記binary64位元，避免expected與被測JSON parser同錯；來源16負例與native49/0實際exit0（113327、113337）。此前strict v1六golden116/0（111440）確認每步state/event/RNG，但v2全量重錄與回歸仍進行中。

AI真trace揭露roll 60.711465240456164在Godot JSON/String.to_float低1 ULP；一般產品JSON入口已改精確十進位midpoint校正，4步相鄰檢查後最多63步二分fallback。獨立Node文字/位元向量、580既有roundtrip、原roll反例與file boundary合計673/0，exit0（113054）。涵蓋負零、subnormal、正常邊界、maxfinite/overflow、長mantissa、ties-to-even及數字樣貌字串；完整base hashes仍待新ContentDB工廠整合回歸。

ContentDB/Registry改用共用clone_value並傳遞Result，保留跨表alias、每entry獨立clone及成功前綴，拒絕循環/Callable；loader內部失敗無DB、原schema錯誤仍可部分DB。專用34/0實際exit0（113712），已接主content套件；完整原內容套件尚待執行。

完整圖比較再補雙向容器身份映射，避免codec雖保alias但consumer只比值。AI v2七短套885/13（114524）揭露12個錄製器分別複製result/state而斷開事件共享的假差、1個負零字面fixture問題，已交owner修正且待重錄回歸；沒有放寬期望。sim真trace-ai180秒timeout124（113958），內容載入成功、已進戰鬥，沒有終局行為證據；新增每步command/delta/diff與RNG進度後才重驗。

上述AI錄製器已改同一次structuredClone({cmd,result,state})，修後七短套896/0實際exit0（115118）。rules format4/v2第一批6來源檔43案例444呼叫，native完整output/args/state圖比較609/0（114724）。後續批次與AI真integration/effects/formal仍未完成，詳細對映以各線coverage表為準。

sim來源新增306個rawstate快照的全值/identity與delta重建稽核，全部alias為0（114915）；正式終局1260events的測試圖重建11/0（115020），182delta共0.094秒、clone0.183秒、圖比較0.250秒。trace300秒診斷終局timeout124（115147），至少50/66步state/events/RNG及identity一致、舊roll差消失；累計command224.85秒、delta0.033秒、diff2.433秒，仍不能算整案完成。按原斷言自然拆session/run/save案例並保留全部驗證，進一步用測試adapter量preview成本再評估產品優化。

排序能力探針（114524）讀取Node zh-TW原向量：Godot ClassDB沒有公開collator，TranslationServer僅compare_locales；naturalcasecmp_to/naturalnocasecmp_to與486向量分別有206/198位置不同，合成與分解é也未視為等價，不能用來取代localeCompare。先前實際ASCII域專用排序證據與完整Unicode缺口分開記錄，原WSL/瀏覽器host locale亦不能假定同Windows Node。

58檔原基準已終局exit0：361 passed、0 failed/cancelled/skipped，534.8秒，六黃金通過，前後來源hash一致。持久來源證據在tests/godot/battle-source-manifest.json。新rules/AI/sim尚未做完整原生整合驗收。六黃金逐步狀態、全部舊單元映射、AI/manual/session/save/replay與特殊值需等工人產物及實際exit。原生UI、營運、工具CI、匯出及舊入口退役不是本phase2完成證據；完整替換目標仍open。

