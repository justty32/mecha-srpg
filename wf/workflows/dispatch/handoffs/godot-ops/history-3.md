# 原報告歷史 3

此附件逐字保存分拆前報告；目前狀態以 [REPORT](REPORT.md) 為準。

修訂後原基準尚餘44檔，原生完整整合也尚未執行。完整日循環、七個campaign／grid／ops黃金入口、真出戰回寫與長重播仍待驗。新增lords前10案與actors原4案的完整斷言映射目前也僅靜態完成，不算native通過。沒有GUI或視覺驗證，沒有commit/push。

剩餘原基準已拆成[可續跑序列](baseline-sequence.json)：原規劃16個自然檔案批已完成首批，長health／war invariant／campaign golden各自獨立，不等native收線才執行。`baseline_status.py`只讀來源指紋、每檔實際exit與完整TAP摘要，不啟Node/Godot；它的五個正反檢查exit0，現重算15/59檔、94pass、零skip。每次唯一排程授槽前先查未跑index；timeout批次中已完成的綠檔也可保留，從尚未完成的檔界繼續，不重跑已綠項。oracle錄製數、native斷言數與這項原assert基準分開記錄。

發行 CI 的[原生驗證入口](ci-native-manifest.json)列出41個序列 stage，含一般七域、services三域正式oracle、owner、四種opt-in整合、八種campaign、七個原golden、九種sortie、raw JSON數值成員回歸、兩個content CLI子程序套件及39點排序消費驗證。一般domain成功不能代替opt-in來源覆蓋；未量測長套的timeout明列為規劃值，fixture缺失必須失敗，CI不重新錄製expected。UI來源斷言仍由UI套件負責。

UI正式seed3開局回報`empty named lord tide candidates`後，最小raw JSON診斷實跑27pass/14fail、actual/effective exit1、1.250秒、無SCRIPT ERROR（`headless-20261208-131219-920634900.log/json`）。確證Godot `1 in [1.0]`與反向皆false、同值不同Dictionary membership為true，與JS SameValueZero不符。真calendar浮點spring/neap導致phase/stage錯誤、northward候選0；health合法Number參數也被拒。原生NaN/±0與bool隔離觀察保留。共用`game/core/js_value.gd`由battle唯一owner以441來源pairs驗至897/0後，本線精確接clock/omens、lane出航日、encounter choice、health四類真入口；沒有全庫機械替換字串集合。`includes_probe.gd --verify-fix`已54pass/0fail、actual/effective exit0、7.916秒、無SCRIPT ERROR（`headless-20261208-131823-991734400.log/json`），PID31040離場；raw JSON四日期正確、northward候選[280,490]、health真main與lane真_lane皆通過。encounter speed int/float完整分支仍待fullbase小片；正式UI seed3仍須自身重驗。原診斷無flag保留Godot差異紅燈證據。

## 需要決定的事

原check-world CLI正式main已補，runtime dispatcher已接check-world/worldgen。`content_cli_regression.py`映射worldgen十四個正反子程序與grid checker壞圖／修正兩案，驗實際exit、SCRIPT ERROR、RESULT及原錯誤正規式，來源hash前後不變；Windows走既有headless監督器，portable CI可用`--godot`或`MECHA_GODOT_EXE`指定已安裝engine，temp/userdata全在repo-local。Python AST檢查exit0，完整CLI原正反案尚未驗，不能列通過。services replay的before快照改用第二次獨立解碼，避免Godot duplicate(true)拆掉原source aliases，新增六個身份／隔離反例未跑；檔案gate將Godot自動.uid與非UID實作分開計數，容量仍全算。

正式worldgen真base CLI隨後實跑actual/effective exit0、0 errors、2.061秒、無SCRIPT ERROR（`headless-20261208-133451-225595500.log/json`），PID17608核清並交還時槽；十四案完整子程序套件與portable分支仍未跑。39排序source首跑0.419秒exit1（`oracle-validation-20261208-133705.json`），原source第43映射跨行sort尚未被擷取器接受；沒有生成成功fixture，native排序尚未啟。此為錄製器錯誤，已交worker修並保留失敗證據。

目前無使用者決策阻塞。獨立check/worldgen接手brief保留供追溯；foundation已完成第一版，無需另開代理。

services工人已交接結束，全部路徑與後續驗證由營運領導承接，釋出團隊席位供原生UI。精確待辦見[services接手表](../godot-ops-services/handoff.json)：14筆model_parameter來源向量與native148/0均已實跑，但完整146案oracle仍未完成，交接不代表驗收。原生UI入口與session釋放責任另見[UI交接](ui-handoff.md)。

以後交接書應點名：來源測試必先全掃寫檔與子程序、測試副本可逆性、headless runner真exit、唯一Node/Godot排程及檔案大小檢查。

後續排序修後來源156向量已actual0（134310），native真消費2528／0、actual/effective0、無SCRIPT ERROR（134325-344298200）。相關原始失敗保留在排序REPORT，正常成功不替代尚未跑的force-failure退出反例。兩位復用工已FINAL釋席，world／排序的剩餘排程與首差由領導承接。

長戰役callback已按持有資料稽核：四處只保留數字／metrics或獨立固定戰果，顯式opt-in runner；原896日golden的手動command owner則在交接時釋放確實丟棄的input，保原命令／日數／期待hash。新增六次成功拒絕與raw retain全圖/hash/bounded對照，併owner gate待重驗。services oracle另於獨立record邊界close其專屬adapter快取，避免146案保留全部歷史root；六個外部World隔離／原值身份反例未跑。具體ownership紀錄保留於integration的cache-ownership資料表。

世界測試短入口實跑46／0、actual/effective0、8.586秒、無SCRIPT ERROR（140740-014471800），涵蓋26腳本與20語義反例；不是34個world完整案例。services分片metadata/globalgate純工具probe25正反actual0、0.424秒（oracle-services-20261208-140803），正式146案oracle仍待錄。兩個工作樹均核清並交還時槽。

收驗排序已收斂為真正玩法：先修訂ownership gate，再完整text/state/world每日玩法、services九自然來源146案錄製與回放，接sortie真戰鬥回寫/去重/存讀與sim policy/replay，最後完整campaign及七個舊golden。原基準仍44檔、15自然批；metadata25與world compile46只列工具/解析證據。world同一fixture可共用base載入跑多個自然case，actor長案保獨立；sortie九case及golden all既有入口也共用內容，不另造框架。

原生fixture去除src依賴：依root授權逐檔原樣複製25檔、16102bytes到`tests/godot/ops/fixtures/{grid40,worldgen}`，來源/目的SHA256全部相等；[逐檔證據](fixture-relocations.json)。三個GD與CLI regression消費端已改路徑，產品CLI沒有固定引用此測試資料，故不加入runtime export。舊tracked來源完整保留；新路徑併下一必要content/world回歸驗，不另跑全庫。全ops當下538實體/300非UID，仍在650/350核准範圍。
