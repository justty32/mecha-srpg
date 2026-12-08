# 任務：整合完整原生 GDScript 營運系統

先讀：C:/code/mine/mecha-srpg/AGENTS.md，親讀其開場、WORKFLOWS 與適用 feature-dev/refactor/testing/dispatch/resources/team-model、common/user/working/conventions/code-map/data-files、dev-env/godot；再讀四項 Godot skills、core API 與遷移契約。所有子線也必須親讀。

## 背景與唯一目標

將 src/ops 全部行為移植為純 GDScript，保留內容、指令、每日八階段、出戰回寫與重播。來源 152 個 TS（含57個測試），約8939行非測試；另有2個 campaign test files。以原始碼與測試為真相，不以少數 smoke 宣稱等價。

## 範圍（排除法寫死）

只做 game/ops/、tests/godot/ops/、tests/godot/oracles/ops/ 與本線及三條子線 handoffs。共享 runner、CLAIMS、SESSION、code-map、遷移狀態由 godot-battle 統一整合，改動需求透過訊息提出。

不做原 src/content/schemas/test/e2e 的修改、core/content/rules/AI/sim/UI 產品路徑、全域設定與 repo 外檔案。件數 gate：350非UID檔、650實體檔（root於本session批准）；容量 gate：20MB；單檔小於1,000,000bytes，超過按職責拆。必要Godot.uid單獨列數，全部實體容量仍計入。接近 gate 先提擴充需求，不能裁掉功能。

## 必用工具

| 工具 | 用途 |
|---|---|
| rg | 來源、依賴、寫檔與子程序盤點 |
| python -B wf/tools/tabledb.py | 資料表精確讀寫 |
| python -B wf/tools/brief_lint.py | 三份子線交接 strict gate |
| scripts/godot/headless.py | 唯一排程下的 headless 驗證 |
| tests/godot/ops/source_baseline.py | 原59檔基準與來源前後指紋 |
| git diff --check | 審核本線變更 |

## 資源與禁區

可跑 godot headless 線；子代理上限3（普通工 gpt-6.1-sol），原生工具啟動與回報。所有 Node/npm/Godot 向 godot-battle 申請唯一時槽，不同時執行。兩個既有 CLI 測試允許同步父等待子 Node，作單一有效運算工作樹；不得額外背景運算。低優先權，所有暫存/log/cache/userdata在 .godot-tools/。

不操作鍵鼠螢幕、不開GUI、不做root editor import、不上網、不安裝、不寫repo外鎖、不刪檔、不commit/push、不改他人內容、不Ctrl+C或PGID群殺；僅驗明自身PID樹才能timeout停止。全庫wf-lint只由根/戰鬥領導最後單跑，子線禁止執行。

## 工作

由 foundation 處理 state/content/world，services 處理 crew/contracts/war，integration 處理 time/sortie/sim/text。三線以明列路徑隔離，API表先交換；源資料鍵維持原名，函式與檔名改snake_case。原throw邊界傳core Result並逐層短路，CmdResult保留原形。

領導負責原始基準、跨線API審核、測試排程、證據查核與交付。先完整盤點測試副作用，必要只重定位repo-local測試副本的暫存/import路徑，保留diff、可逆性與來源指紋；不削斷言。

## 交付

REPORT：C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops/REPORT.md；WSL同路徑 /mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops/REPORT.md。報告分做了什麼／產出／沒做到或證據不足／需要決定，註明工具。主線確認後才可提交，author/committer均justty32；提交前全tracked/index查單檔大小。

## 驗收（固定5條）

1. 原59個ops/campaign測試基準記實際exit、逐檔結果與來源前後指紋；舊失敗與移植回歸分開。
2. 全部來源行為都有native單元/回歸映射，固定seed全日、多日state/event/hash與六個campaign黃金及fixture比對一致。
3. 命令拒絕與查詢不改狀態/RNG，存讀與已記錄戰果重播等價，重播不呼叫戰鬥runner。
4. 真實開局→接約→航行→出戰→回寫→繼續營運以headless跑通，無TS runtime。
5. API、來源映射、命令、實際exit、限制與大小證據完整，無殘留本線程序；整合文件由共享擁有者對齊。

## 回報

持續以原生工具向根代理報進度與資源需求；等待工人不能結束回合。環境阻塞保留實際證據，實作失敗修正後再驗，不覆寫原黃金掩蓋差異。
