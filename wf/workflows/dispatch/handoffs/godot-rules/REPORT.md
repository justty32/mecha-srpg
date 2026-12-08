# Godot 規則移植

## 做了什麼

將 `src/rules/` 的 24 個生產模組移植到純 GDScript。戰局資料維持原鍵與順序，包含分陣營出口、在場單位、攻防、傷勢、資源池、承擔、士氣、控制權、地物與戰果。命令拒絕、運算失敗與成功資料沿用戰鬥接縫。效果與訊號以原排序處理，跨模組回路在執行期接線。

## 產出

- [規則入口與驗證說明](../../../../../game/rules/README.md)
- [Godot 規則套件](../../../../../tests/godot/rules/suite.gd)
- [原測案記錄器](../../../../../tests/godot/rules/source-oracle.mjs)
- [原生補驗](../../../../../tests/godot/rules/native_edges.gd)
- [內容庫快取生命週期探針](../../../../../tests/godot/rules/cache_lifetime.gd)
- [原測案逐案覆蓋](coverage.json)

逐次記錄呼叫的輸入、完整輸出狀態、事件、RNG、回傳值和 active 登記模組。數值以 binary64 保存，底包定義的 canonical SHA-256 必須與 Godot 實際載入一致，原測案建立的資料庫增刪改會在測試時重建。

戰鬥腳本編譯探針完成 120 passed / 0 failed，其中包含本線生產及測試腳本。首次黃金整合找到舊物種可省略 `moveBudget`，已修正合成 frame 的選填欄位處理。六場舊黃金重驗完成 103 passed / 0 failed，對照逐步指令、完整狀態、事件、RNG 與舊 hash（headless-20261208-103039-412184900.log）。

## 沒做到或證據不足

舊版記錄格式的 State 分片完成 71 passed / 0 failed，完整底包 SHA-256 與定義索引順序驗證通過（headless-20261208-104127-075974400.log）。六分片的首輪回放找到兩項 fixture 自訂查詢的記錄落差（headless-20261208-105345-186616000.log）。新版記錄器逐呼叫保留自訂 get/require、同一資料庫常數變動、own undefined 與資料別名。

最新版已記錄 11 檔、85 案、922 次呼叫。第一批六片與原生測試同次執行完成 609 passed / 0 failed（headless-20261208-114724-411656700.log）。control 與 defense 後續完成 207 passed / 0 failed（headless-20261208-120332-879251900.log），共 60 案有通過證據。battlefield、conduct、contribs 在初跑的程序逾時前未報首差，仍待完整通過紀錄。其餘分片待錄製與回放。

負控制刻意修改回傳值，於 `$.result` 報告首差並退出 1（headless-20261208-120700-976156200.log）。弱鍵生命週期探針完成 195 passed / 0 failed（headless-20261208-120707-688636000.log）。64 個 DB 在引用釋放前各自拿到正確 frame 與 part 身分，釋放後所有 WeakRef 均清空。

最新產品已凍結。兩個真正工作執行緒的模組冷載、重入隔離、錯誤清理探針，連同弱資料庫生命週期與編譯探針，實測 217 passed / 0 failed（headless-20261208-122354-936099800.log）。完整 jobs1/jobs2 的逐事件和 hash 對照由 sim 線續驗。

我誤啟本輪保留給 root 的全庫 `wf-lint --strict .`。領導核對命令與工作目錄後定向停止該程序樹，handle 40947 實際退出 1，沒有存活程序。該次中斷輸出未用於驗收。本線改按 brief 僅跑指定文件的 strict lint，結果退出 0。

## 需要決定

目前無需調整範圍。原測案的自訂回呼、引用身分與快照別名由原生檢查直接驗證。

### 工具建議

以原測檔對應的單一 oracle 分片追查首差。遇到同一案例牽涉多條規則時先看回傳錯誤，再比對完整狀態、事件與 RNG。

### 剩餘序列驗證

先補已有分片 `battlefield,conduct,contribs` 的終局。其餘由戰鬥領導依下列命令生成；C、D、E 可以單檔續錄。套件印出每片的案數、呼叫數與失敗數，逾時後優先補未出現完整 END 的分片。全部記錄完成後應覆蓋 27 檔、173 案。

```text
node tests/godot/rules/source-oracle.mjs --batch src/rules/flow.test.ts src/rules/hooks.test.ts src/rules/injury.test.ts src/rules/morale.test.ts src/rules/objectives.test.ts
node tests/godot/rules/source-oracle.mjs --batch src/rules/part-hits.test.ts src/rules/pools.test.ts src/rules/resistance.test.ts src/rules/turn.test.ts src/rules/will.test.ts
node tests/godot/rules/source-oracle.mjs --batch test/rules/monster-def.test.ts test/rules/regress.test.ts test/rules/repel.test.ts test/rules/tether.test.ts
node tests/godot/rules/source-oracle.mjs --batch src/rules/effects.test.ts
node tests/godot/rules/source-oracle.mjs --batch src/rules/perf.test.ts
```

```text
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/rules/suite.gd --rules-oracle=battlefield,conduct,contribs
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/rules/suite.gd --rules-oracle=flow,hooks,injury,morale,objectives
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/rules/suite.gd --rules-oracle=part-hits,pools,resistance,turn,will
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/rules/suite.gd --rules-oracle=monster-def,regress,repel,tether
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/rules/suite.gd --rules-oracle=effects
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/rules/suite.gd --rules-oracle=perf
```

將最新原生結果用重複的 `--verified-log` 參數送給 `tests/godot/rules/update_coverage.py`。加入完整結果前使用 `--plan`；全數記錄後移除此旗標，檢查逐案映射與 evidence 欄。完整長套驗證仍待完成。


