# Godot 戰鬥第二階段整合（進行中）

## 做了什麼

12/08 15:39使用者改為只做必要測試並於17:00關機；本線停止補全舊cases、audit與perf。core/content/rules/AI/sim產品已freeze，原未驗與sim手寫assert缺口保留，不宣稱全部來源等價。16:25全產品freeze、16:35前結束heavy，留root整合提交。

接續3b07a37a，親讀wf規矩、地基接縫與Godot兩項技能，將rules、AI、sim切為三個不重疊的原生子線。三份brief與本線brief均strict 0；本線集中CLAIMS、SESSION與全隊Node/Godot時槽，完整wf-lint由root最後執行。API見[接縫](contract.md)。

靜態來源為rules 24生產檔2737行、AI 22檔2121行、sim 10檔1111行。保留原內容、測試與黃金；原測試逐案例映射與完整每步state/event/RNG對照由三子線交付，不能以assert總數代替。

## 前段證據

原來源基準、共用接縫、早期首差與資源事件移至 [前段驗證紀錄](verification-history.md)，保留全部原文與失敗歷史。

## 現況與驗證

早期12:39檢查點：三個phase2子線已交接，當時rules錄85／原173，其中60有native終局（609/0、control/defense207/0）。threads/cache217/0（122354）為真雙thread隔離；AI七短套896/0、cache／比較器451/0（122315）；integration+effects240秒仍timeout124（122500），沒有獨立RESULT，保留26向量與尾部回歸。後續rules完整數已增至下述150；AI長套仍待自然分片。

NumberText、產品JSON解析、sim數字探針、core basic/canonical/JS stringify最新共4958/0，實際exit0（121617）。確認Godot4.7.2把字面9007199254740991.0編成低1 ULP，改成float(9007199254740991)，safe_integer統一走共同guard。一次有界文字掃描排除字串/註解，涵蓋270個game GDScript、394次／36種小數或科學記號token；Node原生bits與動態GDScript編譯41/0（122956），沒有新增差異。未把後續新檔假稱已涵蓋，未全面改動數學常數。

完整content原300秒套件timeout124（120827），四大base hash、各kind/count/ID和普通正反例0..262已返回無FAIL，但當時263中斷。自然續跑263:265與footer實際exit0、739/0（123744-763083800）；263耗18.918秒、264耗24.919秒，immutable/file boundary/NumberParsing/ContentClone全部返回。兩份證據合計涵蓋265列和footer，不把原timeout寫成整套exit0。

同 context 的前綴診斷、原完整66步證據及資源觀察見 [效能歷史](performance-history.md)。完整66步舊consumer已綠；新跨物件圖仍須正式回歸。原20-seed生成／重播各30秒範圍不包含AI整場規劃，仍待原範圍實跑。

另補上跨物件身份盲點：原 consumer 分別比較 state、step、notification，不能證明它們之間共用同一個事件。新來源錄製一次複製聯合圖，golden 記事件在 log 的 identity 位置；來源重錄 actualexit0（oracle-sim-130145），18語意分片共1809030bytes。六 golden、AI66／mixed38／formal182 個 session、306 state 與兩獨立 RunResult 的來源圖稽核都通過；native 比較器六個正反例通過（130048），六個golden聯合consumer已在131237完整通過；AI／mixed／formal聯合consumer仍待正式回歸，不能沿用先前489/0為此新門檻背書。

新增 SameValueZero 接縫由原 Node 21值／441配對與原生897/0（131407／131411）驗證，mixed int/float可逆比較、NaN／正負零、物件身份與不轉型皆涵蓋。ops原raw calendar probe27/14證實Godot Array.has既漏數值同值、又合併內容相同物件，導致fullbase seed3無潮汐候選；產品修正由ops依共用helper接四入口。其他引用集合仍需各owner按原用途稽核。

新sim聯合圖批次280/2實際exit1（131237）：六golden各自完整END、動態情境／session edges／query purity都綠；唯一實質錯誤為save字串23023處components與frame欄位插入序，另1失敗為suite聚合回傳。已定位scenario_spawn先插frame、原TS先components，已按原順序修正scenario_spawn，精準135041-014615600實際/effective0、40/0、49.272秒：原存檔逐字重建、特殊值、完整state重播、snapshot及壞hash/command診斷全部END。

共用Unicode排序已2059/0（131941），AI四處正式消費短套件384/0（132217）；不再使用ASCII近似作完整契約。rules來源173/173已錄製並保原斷言/source hash；原生150/173完整驗證（E144757-975646000再24案267/0；D1 152655-091929000再12案153/0）。C240前17案0首差、後段timeout124保留；objectives單片142916-288179000再91/0／8案78calls完整END，新fixture實載和舊fingerprint不變。使用者最新指示先完整遷移、美化延後，已同步spec/plan；非阻塞AI及功能UI仍在驗收範圍。

非阻塞session接縫先完成隔離：AI七內建policy純設定快照由worker重建回呼，雙thread與主線register交錯24/0（133434）；rules原生三表per-thread快照、自訂拒絕、predicate與原threadcache45/0（133654）。所有回呼在鎖外執行，worker出口清表；其後原檔閉包負向28/0與42/0、fullbase純AI/混合完整差分201/0（140145）皆乾淨退出，真正planning期間心跳與Input通過；主start11–46ms部分跨幀。原AV/timeout留async報告，真Page小closure背景規劃/逐幀回放/skip/宿主分離/reaper10/0（141500）；原TS66步新聯合圖與Web成品另待驗。

12個手動session生命週期18/0（142654）與兩個真Thread的完整RunResult對serial／失敗全join16/0（144128）均actual/effective0，原log無SCRIPT ERROR或leak。AI/scenario/golden的26份舊資料原樣複製到tests/godot/fixtures，逐檔SHA與byte全等；objectives片實載新路徑並比原fingerprint通過。舊來源未改／刪。

headless.py後補ANSI正規化與明確ObjectDB/resources未釋放warning自動拒絕，純Python4組13向量通過；一般warning不拒。此前無leak證據來自逐log人工掃描，不冒稱舊runner已有這個自動gate。UI早期213/0僅小fixture部分assert，且visible/ghost.stale漏斷言，不能算原完整。補原setup/assert父審、原兩檔37/0後，正式9案先發現JSON float座標整Dictionary比較首錯，再修MapView逐x/y；153309-459426900正式9CASE_END、348/0、actual/effective0且output_failures[]。歷史紅燈保留，不倒填舊證據。

早前Windows真READY actual/effective0、26.658秒；Web同包148.969秒亦0，正式quarry seed1背景job/accept一命令，hash20c855a82fead34d→cab5088953a65ed6相同。Web COI/SAB與8workers成立，job84.200秒低於內AI120；證據browser-20261208-151331-420590600。最後刷新Windows強READY再過；最新Web匯出/PCK過，但Chrome在CDP握手逾時未進App，最新Web READY未驗。所有自有程序清退，舊包證據不套新包。

靜審另發現數字樣貌UnitInit ID的氣場移除事件順序：原Object.values以array-index先序，native原Dictionary.values用插入序。turn_advance改共用JsJson.object_keys後建立values快照；新增aura-order來源1案4calls與原生11/0實際/effective0（152532-271136500），完整event/state/RNG/identity通過。此新增案與原173案分開計數。

目前無需使用者決定。所有接縫變更由本線與root對齊；不commit、不push、不刪檔。全隊只有本線發放測試時槽，ops可在授權片段內執行後交還。任何timeout按持有的自有PID樹處理，不以觀察逾時當已停止。

必要工具補驗：MCP薄campaign於161234-551513100實際/effective0、11/0；fuzz代表seed2218/random/jobs1於160521-605304200實際/effective0、6步/BattleEnd且全樹清。這兩項不代表完整來源案例等價。

16:18全產品freeze。營運頁最後必要basic仍120秒逾時，首次render未完成；不追加，不宣稱完整遷移驗收綠。

## 以後交接書該點名的工具

既有headless.py要求RESULT marker；工人套件採RefCounted static run(t)->bool交給共同runner。原測試基準先靜掃硬編碼/tmp與寫入/CLI分支，不能只設TMPDIR便假設所有寫入已留repo內。
