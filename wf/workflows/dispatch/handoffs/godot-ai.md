# 任務：完整移植 godot-ai 的原生戰鬥行為

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親自通讀 wf 路由、feature-dev/refactor/testing/dev-env/dispatch/resources/team-model 與 common 規矩；再讀 `.agents/skills/godot-gdscript/SKILL.md`、`.agents/skills/godot-gdscript-headless-testing/SKILL.md`、game/core/README.md 與 data-contract.md、遷移spec/plan、[接縫](godot-battle/contract.md)。JSON資料用 tabledb 選讀。

## 背景與唯一目標

把本領地原 TS 行為完整轉為純 GDScript，與原有效測試對照，不把stub、demo或部分綠燈當完成。src/ai/全部22模組、adapter、全部policies與test/ai/行為映射，保留撤退AND與無情報搜尋。

## 範圍

只寫 game/ai/、tests/godot/ai/、tests/godot/oracles/ai/ 與自身 `wf/workflows/dispatch/handoffs/godot-ai/` 報告附件。root另專授game/content/content_db.gd、registry.gd、loader.gd及一個循環檢查helper、tests/godot/content/content_clone_spec.gd，修structuredClone別名與Result factory；其他caller由各owner改。不做：共享runner、CLAIMS、SESSION、code-map、計畫及其他core/content/platform；原src/content/schemas/test/e2e全唯讀。
件數 gate：超過 65 個新檔停下回報；容量 gate：產物超過 2 MB 停下回報。每檔小於1,000,000bytes，程式按職責拆成不超過300行；oracle大資料語意分片。REPORT附件共不超過1MB。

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

額外factory契約為ContentDB.create_content_db(...)->core Result；combined一次clone_value後freeze，拒循環。Registry每entry獨立clone Result，保已成功前綴。loader只有新factory失敗映成db:null/errors，原驗證errors仍能產partial DB的行為不變；README/data-contract由領導唯一更新，不碰數字helper線。

先讀全來源與原測試，建立覆蓋映射。按接縫實作純邏輯，完成本領地每項原行為；同步提出測試請求，由領導給真實輸出後修錯。跨線API只經領導凍結。最後寫REPORT；等待以collaboration工具，不以結束回合冒充等待。

## 交付

REPORT 是交付物，直接寫檔到 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ai/REPORT.md`。同一實體 WSL 絕對路徑為 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ai/REPORT.md`。四段：做了什麼／產出／沒做到或證據不足／需要決定；末尾工具建議。回覆五行摘要加路徑。覆蓋表用wf-table/1 JSON，不能整份倒context。

## 驗收（固定 5 條）

1. 本領地全部生產模組的GDScript檔存在，原測試行為到新案例的覆蓋表填滿；未覆蓋明列。
2. 領導執行本領地headless suite實際exit0，無SCRIPT ERROR；正反測試均命中。
3. 原TS oracle逐步完整狀態/事件/RNG或對應純函式結果一致，首差可定位；不只比winner/hash。
4. query/preview/legal不改輸入或RNG，存讀重播及全部policy/規則相關邊界依領地測試可觀察。
5. REPORT存在、git diff --check通過、每檔大小與程式行數符合gate、無自有殘留程序。

## 失敗與回報

自己程式錯誤自行修；外部工具阻塞或範圍不足回報BLOCKED，保持現狀，不重設別人的修改、不拿舊log代替證據。原基準紅燈記錄，不刪案例。超過10分鐘無法推進先回報。完成用DONE與證據；部分成果不宣稱完整。
