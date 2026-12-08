# AI 原交接調查與命令紀錄

此為原工人收線時的調查與待排命令，保留原證據；最新狀態以 [REPORT](REPORT.md) 的父線更新為準。

## 當時需要決定

本線使用既有序列執行授權。應領導要求唯讀盤點 ContentDB 與 registry 的深複製接縫，共 16 個 ContentDB 建構呼叫及一個 registry merge 呼叫；呼叫點與接縫記在 [ContentDB 與 registry 稽核](content-clone-audit.json)。已回報 ContentDB 工廠一次複製合併資料、保留別名並顯式拒絕原 deepFreeze 無法處理的循環，loader 與 probe worker 對接 Result 的方案。完整 Unicode 排序尚需凍結原 ICU/CLDR 資料並確認純 GDScript 可移植方式；不縮限既有輸入。正式規則出現首差時由持有該領域的線修正並跑同一 oracle。

工具建議：由領導用既有 Python headless runner 帶 suite 路徑，分別執行純 AI 與正式規則；用 oracle 的首差資料路徑追查，不以單一勝負或雜湊判定。

ContentDB 工廠及 registry 已落地。短測實跑 34 通過、0 失敗（headless-20261208-113712-206685100.log），原 16 處建構呼叫已全部遷移。共用 codec v1 的三份來源 oracle 已實際重錄，正式整合有 11 回合，效果估值有 26 案例。共用 codec v2 再以二進位表示非安全整數範圍的有限小數，三份 AI v2 來源實際 exit 0：短套 fixture 合計 407,914 bytes（115105），正式整合 11 回合、91,192 bytes（115111），效果 26 案例、253,653 bytes（114515）。七個原生短套件以 v2 資料和雙向容器身分比對實跑 896 通過、0 失敗（headless-20261208-115118-707374900.log）。短套來源把命令、回覆與狀態一次複製，保留回覆事件與戰鬥日誌的共同引用。正式整合以來源事件的引用身分取得日誌索引，逐步比對相同引用關係。正式整合差量的每個原狀態已經過無別名前提檢查。原生比較器分別暫存實際與期望容器的身分對應，會在首差路徑回報多出的別名、消失的別名或連到不同節點。

本機 Windows ICU 為 72.1。Godot 4.7.2 主程式內含 ICU major 78 的文字斷詞資料，可找到繁中斷詞資源，未找到 Node ICU 78.3 所含的中文 collation 與 UCA 資源。Godot 內的 ICU 函式名稱本身無法證明 GDScript 暴露對應 API。原生能力探針實跑未找到公開 collation 類別，TranslationServer 只有比較 locale 名稱的 compare_locales。區分與忽略大小寫的 natural 比較方法在同一 486 筆 Node 向量分別有 206 和 198 個位置不同，兩法都把 u2 排在 u10 前，也都判預組 é 與分解 e＋重音不等（headless-20261208-114524-744620300.log）。若公開 API 無法重現語義，需另行決定可攜參考 locale 並取得對應版本的排序資料及授權，再驗證排序權重、正規化、特殊字元序列與相等值的穩定性。

公開目標資料的原 WeakMap 以 view 身分與 slot 管理，無論傳入哪個查詢物件皆使用同一份 memo。原生移植保留這些查詢行為，依執行緒分隔快取，不保留查詢物件或 DB。正式流程只在能證明快照不外流的作用域結束時顯式釋放。自訂呼叫方可持有快照，須在使用結束後於同一執行緒呼叫 release_objective_snapshot。Godot Dictionary 缺少弱引用，無法在 raw 呼叫方丟掉最後一個引用時自動回收。新版 suite、objective_edges 與共用 codec 精確界線合跑實際 exit 0，451 通過、0 失敗（headless-20261208-122315-485579500.log）。覆蓋同 view 跨 query、跨 45 個其他 view 後仍命中、不同 slot、錯誤不快取、45 個私有快照釋放與自訂回呼保留。jobs 1／2 整合待排。

[ContentDB 分段量測](../../../../../tests/godot/content/content_clone_bench.gd)已備妥，等待序列執行。測試量完整內容載入、循環檢查、複製驗證、複製、凍結和工廠總時間。

## 交接命令

三份 v2 來源由領導照序執行，來源 TS 檔保持原狀。生成器均已實跑。

```powershell
node tests/godot/oracles/ai/generate.ts
node tests/godot/oracles/ai/generate_integration.ts
node tests/godot/oracles/ai/generate_effects.ts
```

七個原生短套件的 896 通過在切換每執行緒快取之前。切換後已重跑主套、目標與共用 codec 界線。

```powershell
python -IB scripts/godot/headless.py --timeout 75 -- res://tests/godot/ai/suite.gd res://tests/godot/ai/coordination_spec.gd res://tests/godot/ai/intent_edges.gd res://tests/godot/ai/objective_edges.gd res://tests/godot/ai/tactical_edges.gd res://tests/godot/ai/regression_cases.gd res://tests/godot/ai/edge_assertions.gd
python -IB scripts/godot/headless.py --timeout 75 -- res://tests/godot/ai/suite.gd res://tests/godot/ai/objective_edges.gd res://tests/godot/core/literals/codec_bounds.gd
```

其餘原生驗收由領導續排。依實際速度調整 timeout，正式戰鬥各案例分開起跑，可沿用已完成的子案例結果。

```powershell
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/ai/integration_spec.gd res://tests/godot/ai/effects_spec.gd
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/ai/formal_cases.gd --ai-formal-case=roles
python -IB scripts/godot/headless.py --timeout 240 -- res://tests/godot/sim/suite.gd tools-probe
python -IB scripts/godot/headless.py --timeout 60 -- res://tests/godot/content/content_clone_bench.gd
```

正式套件另有 profile、round20、round60 選項。Unicode 排序能力證據可由相同 runner 單獨執行 res://tests/godot/ai/collation_probe.gd。
