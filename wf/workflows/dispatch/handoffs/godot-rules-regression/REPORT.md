# Godot 規則差分回歸

## 進度

接手時原 TypeScript 全線基準 361 案通過。規則逐案對照中，169／173 案已用現行 codec 錄製，60 案有 Godot 回放證據。第一批 43 案為 headless-20261208-114724-411656700.log，control 與 defense 共 17 案為 headless-20261208-120332-879251900.log。兩次有效退出均為 0。

本輪 Godot 產品程式先唯讀。來源、原黃金、共用 runner 與 codec 均保留。程式回放中發現的產品差異先報精確來源與首差，再依指派調整。

B 三片回放有效退出 0，329 passed / 0 failed，耗時 133.79 秒（headless-20261208-134641-496446000.log）。battlefield 14 案 193 次呼叫，conduct 3 案 22 次，contribs 8 案 80 次，均有完整 END。監督器、console、engine 與 conhost 的四個 PID 均查無殘留。目前 85 案通過回放，其中 84 案已涵蓋全部必要斷言，另 1 案待新版原生回呼補驗。

perf 來源錄製退出 0，原 4 案均通過，錄下 107 次呼叫、10,922 bytes（oracle-rules-20261208-135152.log）。監督器確認 143 檔總來源雜湊前後一致，原 Node PID 與其子程序已離場。全 173 案皆已錄製。

合併原生執行中 perf 4 案、107 次呼叫與原生專屬補驗皆通過，之後原生回呼補驗出現測試端錯誤而有效退出 1，284 passed / 2 failed，耗時 60.83 秒（headless-20261208-135825-600834000.log）。回放與 perf 補驗的完整 END 均早於首次指令碼錯誤，據此累計 89 案通過回放、88 案已具必要補驗。四個原程序 PID 均已離場。

修後單跑原生回呼補驗，有效退出 0，111 passed / 0 failed，耗時 37.75 秒（headless-20261208-140451-836098000.log）。完整標記為 `RULES_SOURCE_CALLBACKS END failed=0`，四個程序 PID 均已離場。覆蓋表現有 89 案全數具備適用補驗。

C 批有效退出 124，耗時 240.36 秒（headless-20261208-140831-752904100.log）。逾時前 flow 4 案 46 次呼叫、hooks 4 案 19 次、injury 4 案 27 次、morale 5 案 41 次皆取得無失敗的完整 END。objectives 僅開始重建資料庫，從該片續跑。四個程序 PID 均已離場，累計 106 案完整通過。

單片續跑 objectives 有效退出 0，91 passed / 0 failed，8 案 78 次呼叫都有完整 END，耗時 158.76 秒（headless-20261208-142916-288179000.log）。此次確實讀到新位置的參考包，archive 的 canonical SHA-256 照常吻合。四個程序 PID 均已離場，累計 114 案完整通過。

E 批有效退出 0，267 passed / 0 failed，耗時 197.39 秒（headless-20261208-144757-975646000.log）。monster-def 6 案 23 次呼叫、regress 12 案 176 次、repel 4 案 15 次、tether 2 案 18 次均有完整 END。四個程序 PID 均已離場，累計 138 案完整通過。

D1 批有效退出 0，153 passed / 0 failed，耗時 104.87 秒（headless-20261208-152655-091929000.log）。part-hits 6 案 84 次呼叫、pools 6 案 49 次均有完整 END，pools 的回呼補驗亦已通過。四個程序 PID 均已離場，累計 150 案完整通過。

## 檔案

- [來源至原生覆蓋表](../godot-rules/coverage.json)
- [逐次呼叫回放](../../../../../tests/godot/rules/suite.gd)
- [原始 recorder](../../../../../tests/godot/rules/source-oracle.mjs)
- [效能回歸的原生補驗](../../../../../tests/godot/rules/perf_supplement.gd)

## 剩餘驗證與重現

原 B 批在逾時前無首差，未取得完整進度標記與終局。此次三片已取得完整證據，後續從剩餘來源繼續。回放按來源分片，已通過的完整分片用 END 案例數、呼叫數、失敗數與真退出結果保留，逾時後從下一個未完成分片續跑。

D1 批後尚有 23 案待原生驗證，分布於 D2（resistance 6 案、turn 5 案、will 4 案）與 effects 8 案。依使用者關機時程，領導於 15:39 指定停在已完成的必要驗證，不啟動這兩批或另加負載。以下保留重現命令。effects 重建 21 組完整底包，建議單獨給 360 秒上限。

```text
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/rules/suite.gd --rules-oracle=battlefield,conduct,contribs
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/rules/suite.gd --rules-oracle=flow,hooks,injury,morale,objectives
python -IB scripts/godot/headless.py --timeout 180 -- res://tests/godot/rules/suite.gd --rules-oracle=objectives
python -IB scripts/godot/headless.py --timeout 200 -- res://tests/godot/rules/suite.gd --rules-oracle=part-hits,pools
python -IB scripts/godot/headless.py --timeout 220 -- res://tests/godot/rules/suite.gd --rules-oracle=resistance,turn,will
python -IB scripts/godot/headless.py --timeout 210 -- res://tests/godot/rules/suite.gd --rules-oracle=monster-def,regress,repel,tether
python -IB scripts/godot/headless.py --timeout 360 -- res://tests/godot/rules/suite.gd --rules-oracle=effects
python -IB tests/godot/battle_baseline.py --timeout 180 --oracle tests/godot/rules/source-oracle.mjs --oracle-arg=src/rules/perf.test.ts
python -IB scripts/godot/headless.py --timeout 150 -- res://tests/godot/rules/suite.gd --rules-oracle=perf,native
python -IB scripts/godot/headless.py --timeout 120 -- res://tests/godot/rules/suite.gd --rules-oracle=native
```

perf 四案測資料行為，原始斷言無執行時間門檻。參照 Dijkstra 的逐邊計算保留在原測，回放逐配置檢查可達成本與鍵順序。原生補驗覆蓋修改複本、壓縮歷史的死亡去重及控制恢復、後續事件內容／序號、快照路徑和其他狀態繞過快取。合併入口共享通過檢校的原始 DB，回放、效能補驗與回呼補驗分別印出進度及斷言結果。

## 首差與補驗

本輪 B 與 perf 回放均無差異。hooks 快照與原雙執行緒探針的交接結果 45 passed / 0 failed，來源為 headless-20261208-133654。新回呼補驗首差為 hit 後的 `[1.0]` 和首回合 `[1.0, "a"]` 被 Godot Array 比對視為與來源整數不同，已改用現有 JavaScript Number 精確比較器。wait 可無既有 handler，補驗改以 Variant 保存並按來源測試以 unsupported 作恢復預設。變更僅在測試。

原負控制 `res://tests/godot/rules/oracle_negative.gd` 保留。交接證據為 headless-20261208-120700-976156200.log，故意錯置的回傳值在 `$.result` 報首差，有效退出 1。

原生參考包路徑依領導授權改為 `tests/godot/fixtures/scenarios/pack`，來源 recorder 仍讀原始路徑。回放載入複本後仍檢查原 archive 的 canonical SHA-256。

另發現氣場停止順序差異。原 `src/rules/turn.ts:38` 用 JavaScript 物件列舉，部署順序 `"10", "2"` 時會先移除 `"2"` 的效果。原生 `game/rules/turn_advance.gd:124` 曾以插入序移除，造成 `EffectExpired` 的 owner、UID 與序號次序不同。領導已改用既有 JavaScript 鍵列舉工具，依來源行為先形成單位快照。

新增案例從正式部署、效果套用與移除信號驗證事件前綴、owner、UID、RNG 及各次呼叫完整圖。原始錄製 1 案 4 次呼叫，退出 0，原 143 檔雜湊不變（oracle-rules-20261208-152513.log）。原生回放有效退出 0，11 passed / 0 failed，耗時 44.98 秒（headless-20261208-152532-271136500.log）。原 Node 與 Godot 程序均已離場。此新增案例獨立於原 173 案。

```text
python -IB tests/godot/battle_baseline.py --timeout 60 --oracle tests/godot/rules/source-oracle.mjs --oracle-arg=tests/godot/rules/aura-order.test.ts
python -IB scripts/godot/headless.py --timeout 100 -- res://tests/godot/rules/suite.gd --rules-oracle=aura-order
```

## 領地檢查

交接時 rules 專屬產品、測試、oracle 與交接附件共 86 檔，合計約 773 KB，不含 Godot 生成資源檔。最大單檔 89,629 bytes，最長程式 294 行。指定 brief strict、覆蓋表連結與局部 git diff 檢查均通過。所有本線測試程序已離場。
