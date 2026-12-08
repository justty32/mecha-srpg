# Godot 營運遷移：必要整合通過，全量回歸未驗

## 做了什麼

十域產品第一版已移植為純 GDScript，尚未提交。四個工作線的寫權已回到營運領導；所有 Node／Godot 工作由 battle 唯一排程。程式與資料分檔，原始 TS／content／tests 保留唯讀。

使用者最新裁示只做必要測試、17:00關機。今天停止追完整146服務案例、44檔原基準、896日等長覆蓋。最後代表性gate已通過：真base建局／正式命令與記錄／動態戰鬥一回合／回寫去重／JSON檔存讀完整state與hash，明列scripted end-turn而非完整AI。產品已freeze，不再自行啟動負載。

代表gate首輪headless-20261208-154335-360317000 actual/effective1、86.453秒、2／1並有SCRIPT ERROR：正式opening command的invariants.gd把合法Dictionary shell.holder直接與字串比較。已依原TS typeof語義補String guard，未改規則；失敗連鎖由短測安全取值照實計敗。自有1980／9576／31288全離場，修後仍由battle授同240秒必要重驗；不把首輪的建局成功當整合成功。

修後同命令 `python -IB scripts/godot/headless.py --timeout 240 --script res://tests/godot/ops/sim/short_roundtrip.gd` 實際終局17／0、engine/effective0、153.569秒，無SCRIPT ERROR／ERROR／leak；headless-20261208-154609-507753500.log/json。真戰鬥1回合hash為aa53f246c417753c，正式Campaign runner記錄結果、重複結果不改state hash；repo-local短存檔經Save.load重建，完整state／RNG／events／alias及hash一致，沒有重跑戰鬥。wrapper11876／console24824／engine40408全離場，CPU槽明確歸還。

最新功能證據：39 處來源排序消費 2528／0（134325）；calendar／lane／health 數值 membership 54／0（131823）；修訂正式 owner 277／0（143235），包含內建 probe、golden driver 與原 235 項整合。世界腳本 46／0 和 metadata 25 檢查僅代表解析／工具，不能當完整玩法。

## 沒做到或證據不足

凍結後MCP必要basic暴露文字入口 templates.gd:52 將Dictionary與空字串比較，headless-20261208-155328-630460700 effective124，非綠燈。已按原TS嚴格型別比較補String guard，同event_log的Named.index補原typeof number分流；未擴其他玩法。此精修交既定MCP／UIops必要gate共同驗證，尚未取得修後動態結果；不套用先前shortflow的17／0。

原基準目前 15／59 檔、94 案；尚餘 44 檔、15 自然批，見 [續跑序列](baseline-sequence.json)。services 九來源146案僅3案有完整分片證據；world34案、time八每日階段、sortie完整AI／全部回寫分支、八campaign與七原golden仍待全量功能驗收。短真戰鬥回寫／去重／存讀已證，不代全部分支。896日長戰役的owner門檻已過，長案未跑。UI cockpit兩個VM函式共三個原斷言由UI線另交證據。新foreign-emit／GridMap測試adapter已寫未驗，未納今天產品功能通過宣稱。

上述未驗範圍留待後續，不是今天繼續排隊的清單。原始基準、oracle 原斷言、native 計數分開記錄，不以短代表性gate聲稱完整遷移回歸通過。

services 首個來源 contracts/contracts 三案錄製成功，27 筆／1,135,525 bytes，沒有放寬容量；原生首次 180 秒逾時（effective124），續片49／1僅 settleContract 洩漏 true 回值。已修原 void→Result(null)，必要十筆69／0／108.414秒：合併各自然切片，27共同圖與直接原斷言完成，不虛構單一全量RESULT。其餘143原案仍待來源／原生，精確紅綠歷史見 [services 報告](../godot-ops-services/REPORT.md)。

[來源基準抵用盤點](source-baseline-reuse-audit.json) 已審16次oracle evidence：目前唯一完整原檔成功為contracts/contracts，但它已在原15檔基準內，因此新增可抵用0檔，44檔未跑不變。手寫向量／metadata／初始化／排序輸出不能代原檔全assert；未來war三來源實錄成功後可再逐檔審查，未預先算綠。

原生 test fixture 已原樣複製 25 檔、16102 bytes，來源／目的 SHA 相等，見 [複製證據](fixture-relocations.json)。正式 CI 使用 tests/godot/ops/fixtures/manifest.json 核對新資料，不讀舊 src 或交接報告；純測試資料不打包。舊來源未刪。

## 需要決定的事

無使用者決策阻塞。未 commit／push，未做 GUI 驗證。具體入口與未驗項見 [CI manifest](ci-native-manifest.json)、[coverage](coverage.json)、[UI 接縫](ui-handoff.md)。所有歷史紅燈、timeout、已跑命令與限制完整保留於下列附件。

歷史附件：[歷史 1](history-1.md)、[歷史 2](history-2.md)、[歷史 3](history-3.md)。各份低於 8192 bytes，分拆前內容依序完整保留。

切換入口資料盤點：原 campaign／五 ops golden／grid actor 共 13 份 JSON 已逐一確認與正式 goldens.json 對應子樹完全相同；[來源 SHA 與 JSON pointer 證據](golden-provenance.json)。這證明資料已保存，不代表七項原生 golden 已執行；舊 tracked 來源仍保留。
