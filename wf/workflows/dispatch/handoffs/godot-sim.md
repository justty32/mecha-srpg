# 任務：完整移植 godot-sim 的原生戰鬥行為

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親自通讀 wf 路由、feature-dev/refactor/testing/dev-env/dispatch/resources/team-model 與 common 規矩；再讀 `.agents/skills/godot-gdscript/SKILL.md`、`.agents/skills/godot-gdscript-headless-testing/SKILL.md`、game/core/README.md 與 data-contract.md、遷移spec/plan、[接縫](godot-battle/contract.md)。JSON資料用 tabledb 選讀。

## 背景與唯一目標

把本領地原 TS 行為完整轉為純 GDScript，與原有效測試對照，不把stub、demo或部分綠燈當完成。src/sim/全部10模組原生化，session/save/replay/run/exits/measure/probe/CLI，六黃金及逐步狀態事件對照。

## 範圍

只寫 game/sim/、tests/godot/sim/、tests/godot/oracles/sim/ 與自身 `wf/workflows/dispatch/handoffs/godot-sim/` 報告附件。root於12/08額外專授game/content/json_number_rounding.gd（必要可另拆同前綴小檔）、tests/godot/content/number_parsing*.gd及tests/godot/oracles/content/number_parsing.ts，修一般decimal解析1ulp；領導獨佔json_numbers.gd接線。不做：領地以外任何修改；原 src/content/schemas/test/e2e 全唯讀。共享runner、CLAIMS、SESSION、code-map、計畫及其他core/content/platform不寫；缺介面先回報具體路徑。

root於12/08追加 `game/core/number_text.gd`、`tests/godot/core/number_text.gd` 與既有 `tests/godot/oracles/sim/number_text.ts` Node 向量的單一 owner 授權，供 sim 和 ops 保留字串轉 IEEE binary64 的 JS Number 行為。sim 主 CLI 保留原本數字選項語法與安全整數門檻。共用 API、文件、CLAIMS 與 ops 呼叫端由領導協調。原 JSON 數字校正入口與獨立位元驗證保留。
件數 gate：超過 100 個新檔停下回報；容量 gate：產物超過 5 MB 停下回報。每檔小於1,000,000bytes，程式按職責拆成不超過300行；oracle大資料語意分片。REPORT附件共不超過1MB。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg` | 靜態盤點來源、出口與呼叫點 |
| `python -B wf/tools/tabledb.py` | 選讀或維護wf-table覆蓋映射 |
| `python -IB scripts/godot/headless.py` | 將具體suite指令送領導序列執行，不自行啟動 |
| `git diff --check` | 本領地靜態差異檢查 |

## 資源與禁區

**可寫程式碼線**：只寫上述領地；模型 gpt-6.2-sol，原生 collaboration 工具回報。子代理上限 0 個；所有Node/npm/Godot測試由領導唯一排程，請求需具體命令/預算。禁止自行全庫wf-lint、Ctrl+C、按程序名稱kill或群殺。全庫wf-lint由root最終一次。原生Node24僅oracle/舊基準，不能橋接遊戲。
不碰鍵鼠螢幕、不GUI、不上網、不裝依賴、不寫repo外、不刪任何既有檔、不commit/push、不建分支、不動index/.gitignore/外部設定。暫存與cache只用repo `.godot-tools/`。不跑根editor import。必須顯式檢查core Result，不能假成功；不可改平衡/id/舊黃金。

## 工作

先讀全來源與原測試，建立覆蓋映射。按接縫實作純邏輯，完成本領地每項原行為；同步提出測試請求，由領導給真實輸出後修錯。跨線API只經領導凍結。最後寫REPORT；等待以collaboration工具，不以結束回合冒充等待。

數字接縫凍結為json_number_rounding.correct(text:String, approximate:float)->core Result(float)，輸入已通過JSON數字文法。以精確十進位/相鄰midpoint校正、有界ULP步進及可證的有界fallback，不改JsNumber算法。補原580 binary64往返、roll、±0/subnormal/normal/maxfinite/overflow、長mantissa、ties-to-even、數字樣貌字串保留；expected記Node IEEE bits，不能由被測JSON parser產生。

## 交付

REPORT 是交付物，直接寫檔到 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-sim/REPORT.md`。同一實體 WSL 絕對路徑為 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-sim/REPORT.md`。四段：做了什麼／產出／沒做到或證據不足／需要決定；末尾工具建議。回覆五行摘要加路徑。覆蓋表用wf-table/1 JSON，不能整份倒context。

## 驗收（固定 5 條）

1. 本領地全部生產模組的GDScript檔存在，原測試行為到新案例的覆蓋表填滿；未覆蓋明列。
2. 領導執行本領地headless suite實際exit0，無SCRIPT ERROR；正反測試均命中。
3. 原TS oracle逐步完整狀態/事件/RNG或對應純函式結果一致，首差可定位；不只比winner/hash。
4. query/preview/legal不改輸入或RNG，存讀重播及全部policy/規則相關邊界依領地測試可觀察。
5. REPORT存在、git diff --check通過、每檔大小與程式行數符合gate、無自有殘留程序。

## 失敗與回報

自己程式錯誤自行修；外部工具阻塞或範圍不足回報BLOCKED，保持現狀，不重設別人的修改、不拿舊log代替證據。原基準紅燈記錄，不刪案例。超過10分鐘無法推進先回報。完成用DONE與證據；部分成果不宣稱完整。
