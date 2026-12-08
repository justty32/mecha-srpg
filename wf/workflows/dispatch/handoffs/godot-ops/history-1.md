# 原報告歷史 1

此附件逐字保存分拆前報告；目前狀態以 [REPORT](REPORT.md) 為準。

# Godot 營運遷移：進行中

## 做了什麼

領導與三條工人線均要求親讀適用wf規矩及Godot技能。依state/content/world、crew/contracts/war、time/sortie/sim/text分路徑；三份交接書與領導交接strict檢查均為0違規。共享CLAIMS/SESSION/runner交由godot-battle，所有Node/Godot透過其單一排程。

原59個測試檔逐一列於 [覆蓋表](coverage.json)，已全部連到三線具體native測試/逐案例表，native覆蓋仍pending，基準結果另欄記錄，不把靜態程式當驗收完成。三線各維護精確Result/nullable/CmdResult API表；原資料鍵與事件名保留，函式與檔名改snake_case。

## 產出

`tests/godot/ops/source_baseline.py`保存來源指紋與基準。來源含src/ops、test/campaigns、content/base/world，共961檔，初始SHA-256為`67aaf1e511553d26276bb0e1c767f3f25456cb2aad818b0a9248784ccba4b0d5`。原src及content未改。

第一次啟動後，戰鬥領導通知原load/worldgen測試有硬編碼`/tmp`寫入；已驗明自身Python15032→Node23000樹並只停止該樹，工具handle60748收回exit1。只完成actor-check/cond六案，不能當整組基準成功。原始證據在`.godot-tools/ops/baseline-20261208-093240.json`及同名log；前後來源指紋相同。未到load/worldgen測試，唯讀檢查`C:\tmp`中兩種對應prefix的目錄為0，沒有對repo外做清理。

後續集中靜掃core/content/rules/ai/sim/ops及test/campaigns，37個寫檔/子程序命中已審查。只在ignored位置建立load/worldgen測試副本，重定位mkdtemp與import/fixture路徑，斷言不變；diff、source/copy雜湊及反向逐字還原相等證據均保存。GOLDEN_UPDATE從測試環境移除，避免重錄。副本世界圖CLI僅使用--check；生成寫入與rerecord不在此次入口。

新版基準逐檔使用`--test-isolation=none`，同時僅一個有效運算工作樹；兩個真CLI契約保留同步父等待子Node，已經根代理與唯一排程者確認。全部暫存與輸出在`.godot-tools/ops/`，低優先權執行。

修訂版首兩批已完成：索引0:6的content六檔51案、6:12的contracts/crew六檔38案，均exit0、無skip、前後source hash一致。證據分別為`.godot-tools/ops/baseline-20261208-094650.json`與`baseline-20261208-094950.json`及同名log，耗時52.69與68.87秒。

原基準第三批12:15已exit0（`baseline-20261208-123203.json/log`）：campaign三案含12月與336日續行、CLI一月一案、原黃金一案，共5pass無skip，三檔各269.55／15.53／22.08秒。來源前後hash一致；三個Node工作樹已核離場、時槽交還。累計15/59檔、94pass，尚餘44檔；與oracle/native驗證分開計數。

首次四域native短驗327pass/2fail、exit1；text的結構數字比較及缺mechs fixture已修，text/sortie重驗109pass/0fail、exit0。state/world-grid與outcome這些小案例尚非全域驗收。另發現文字格式的str(float)與JS String(Number)差異，已要求用共用JS相容序列化器並補精確字串對照，尚未驗收該修正。

## 沒做到或證據不足

三線runtime第一版已齊，包括checker/worldgen；仍以實際對照驗證為完成門檻。services probe正常exit0（11/0）及強制失敗exit1（11/1），證據為`.godot-tools/foundation/headless-20261208-095216.log`與`headless-20261208-095223.log`。

services完整原API oracle首輪180.532秒timeout，內層exit124、外層PowerShell exit1；空log且無完整oracle，不能算通過。證據`.godot-tools/ops/oracle-services-20261208-101542.json`。自身Node14088已停止並回收handle32590；後續補進度標記，以contracts兩檔60秒切片定位。

foundation原TS seed7初始狀態oracle已產生，命令`python -IB tests/godot/ops/oracle_runner.py foundation --script record-initial.mjs --timeout 30`，內層exit0、2.086秒，產物242078bytes。證據`.godot-tools/ops/oracle-foundation-20261208-102500.json`；原生全狀態與hash比較尚待執行。

全ops編譯第一次145pass/5fail、exit1，`check_context.reference`與Godot繼承方法衝突，已改名並等待重驗；證據`.godot-tools/foundation/headless-20261208-102646.log`。services縮小contracts兩檔後60.949秒仍timeout124（外層exit1），但日誌已有兩個TEST_END passed、第三案開始，不能推定import死鎖；證據`.godot-tools/ops/oracle-services-20261208-102733.json`。正在細分資料載入與API快照成本，原測試未修改。

修後首次30秒編譯時槽耗盡（exit124、尚未完成，無parseerror），保留script資源避免重複載入後，以60秒預算完成十域150腳本：150pass/0fail、effective exit0、無SCRIPT ERROR，證據`.godot-tools/foundation/headless-20261208-103436-126986700.log`及同名sidecar。這僅代表所有產品腳本可編譯，功能parity仍待後續測試。

完整content首次實跑93.652秒後exit1、59pass/1fail，正式base load成功，但新增checker測試`check_cases.gd`局部變數重名造成SCRIPT ERROR，未進worldgen/new_campaign。證據`.godot-tools/foundation/headless-20261208-103814-387698000.json/log`。已修並新增測試腳本專用compile入口；正式base load約85秒，後續以自然分組保存所有案例，逐段驗證，不把未跑部分列綠。

新測試compile入口首次即因`root/path`推導型別失敗而exit1，尚未進其他測試腳本（`.godot-tools/foundation/headless-20261208-105653-744978200.log`）；已交owner明示String型別，待短重驗。這與先前150產品腳本可編譯結果分開記錄。

共同oracle codec首次Node probe30秒timeout124且空log（`oracle-foundation-110002`）；當時混入完整base/new_campaign audit，現已拆成純codec預設正反例與獨立audit旗標，尚待重驗。原生clone觀察（`headless-20261208-105915-861538900.log`）證明duplicate(true)不保別名；exit0僅表示觀察完成，不能宣稱與structuredClone等價。root已授權battle處理共用clone_value接縫，消費者等待契約後逐用途替換。

純codec後續乾淨序列驗證成功：source exit0（`.godot-tools/ops/oracle-foundation-20261208-110230.json`，16負例及binary64/alias向量）；native31pass/0fail、effective exit0、無SCRIPT ERROR（`.godot-tools/foundation/headless-20261208-110238-734675500.log`）。兩個共同helper改由battle持有，固定state oracle會採此格式，wire save-string仍維持原JSON語義。

