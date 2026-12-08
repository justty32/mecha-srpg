# Sim 移植早期驗證紀錄

以下保留移植當時的文字與紅燈；其中「待驗」是當時狀態，現況以 [REPORT](REPORT.md) 與 [verification](verification.json) 為準。

# Godot 戰鬥模擬移植

## 做了什麼

將 `src/sim` 原有十個模組移植到 `game/sim`。情境部署支援 mapDef、人物戰役狀態、地形 RLE、分陣營出口及目標展開。手動與 AI 使用同一個 session。AI 先在副本產生單位回合佇列，再在真狀態逐指令推進。批次執行保留腳本、AI 策略與 maxSteps 嘗試數量。版本 1 存檔保留特殊數值、字面 $sim 欄位、內容包雜湊與完整快照驗證。需複製純資料圖的入口統一檢查共用 clone_value Result，保留別名、缺鍵與特殊數值。平台原有十進位讀入會讓部分 binary64 相差一個 ULP。這條線補上精確中點校正，領導接進共用 JSON 讀入。

## 產出

- [原生 API 與 CLI](../../../../../game/sim/README.md) 說明狀態、Result、存檔、重播、量測及探針入口。
- [覆蓋映射](coverage.json) 收錄舊 sim 案例、輔助軌跡以及六組舊黃金對應，共 60 列。
- [序列驗證交接](verification.json) 收錄領導接手的測試命令、所需參照、已跑證據及待驗項目。`$simTraceBudget` 由領導依前綴診斷決定，維持各完整案例原步數。
- [原生 sim 套件](../../../../../tests/godot/sim/suite.gd) 含原六黃金、上限 20 輪的正式情境、短全 AI、混合人機、存讀與重播、地形／情境、CLI、探針和 20 seeds 不變量。每一步用差分復原完整原 TS 狀態，先比較命令、事件與 RNG，再比完整狀態及終局。
- 主線已實跑舊基準 58 檔 361/361 及六組原黃金。首批 Node 參照實際生成 17 檔，1,748,408 bytes。原黃金與正式 TS 來源維持原檔。領導獨立執行原生 golden 組，六案在舊資料投影的對照皆完成，103/0、有效 exit 0，日誌 `headless-20261208-103039-412184900.log`。精確版 oracle 已由領導重產，17 檔、1,748,864 bytes、exit 0，源檔未變，日誌 `oracle-sim-20261208-111213.log`。每一步原 TypeScript 資料都先用 delta 復原，再以深比對核對。精確版原生 golden 獨立通過 116/0、有效 exit 0，日誌 `headless-20261208-111440-184761700.log`。補充 oracle 首次 exit 0，保留原 20 seeds、1,309 個指令與雜湊，以及 CLI、measure、probe 與 rift 參照，日誌 `oracle-sim-20261208-111330.log`。六黃金共有 11 個外部指令、138 筆事件，正式情境有 182 個指令、1,260 筆事件，短全 AI 為 66／441，混合人機為 38／254。

## 沒做到或證據不足

領導對三域 production 與測試腳本執行載入檢查，120/0，日誌 `headless-20261208-103547-455461600.log`。首個原生行為嘗試因測試字串在 GDScript 編譯階段被拒而失敗，已轉成原始字串。共同 runner 再跑時，rules facade 載入相依模組失敗，報告 50/1 並帶 SCRIPT ERROR。切換共用 runner 後，腳本編譯通過並啟動原生黃金驗證。首批行為得到 77/2，依賴規則的怪獸 view 缺可選 moveBudget，造成 people-capture 的 wolf.parts.core 遺漏。規則修正後六黃金的舊資料投影已通過。之後改用共同 oracle codec 保存缺鍵、明列 undefined、負零與非有限數，並收緊首差比較器。六黃金的精確版已獨立通過。短全 AI 的第 11 步首差出現在 Miss 事件的 `payload.roll`。指令及 RNG 前後位置完全一致。原 TypeScript 和 Godot RNG 均為 `0000024b115b4e40`，Godot JSON 解析得 `ffff014b115b4e40`，少一 ULP，兩個原生診斷已復現。已補 `game/content/json_number_rounding.gd`，以確切十進位／相鄰中點選位元，候選超出四步時依單調上界執行有界二分，平手採偶數尾數。獨立 Node 參照使用原 580 binary64 向量與 36 筆一般／邊界字面。領導執行數字、最小 roll 與 JSON 邊界套件為 673/0、有合法極大指數的引擎 warning、無 SCRIPT ERROR，日誌 `headless-20261208-113054-918769700.log`。解析後 roll 已與 Node 和原生 RNG 位元一致。scenario、session、traces、tools 和 invariants 的完整結果等待序列驗收。

共用編碼第二版將非整數和不安全整數以 binary64 位元傳輸。領導重錄主參照 18 片、1,779,664 bytes，`oracle-sim-20261208-113741.log`，補充參照 `oracle-sim-20261208-113910.log`，兩次均 exit 0 且原來源未變。原生短全 AI 重驗進入案例後觸及 180 秒時限，exit 124，沒有完成或首差訊息，`headless-20261208-113958-432531900.log`。對照新增每十步與換輪的命令、RNG 和分段計時。來源端逐步稽核完整原狀態與復原狀態的容器引用關係，新一輪 306 份快照全數一致，來源圖的容器別名總數為零。該輪 18 片、1,780,442 bytes、exit 0 且來源未變，`oracle-sim-20261208-114915.log`。原生雙向身份配對及其反例通過 11/0、exit 0，`headless-20261208-115020-159460200.log`。正式終局圖含 182 步及 1,260 事件。讀入 680 ms、差分復原 94 ms、複製 183 ms、圖比對 250 ms。

