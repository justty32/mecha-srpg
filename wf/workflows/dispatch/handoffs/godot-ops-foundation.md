# 任務：移植營運 state/content/world 為純 GDScript

先讀：C:/code/mine/mecha-srpg/AGENTS.md，親自讀開場SESSION/WAIT與inbox、WORKFLOWS路由及feature-dev/refactor/testing、common/user與user/working/conventions/code-map/data-files、dev-env/godot、resources、dispatch/team-model；再讀4項 .agents/skills/godot-* /SKILL.md、game/core/README.md與data-contract.md、Godot遷移spec/plan。不得只靠摘要。

## 背景與唯一目標

使用者要求完整技術棧替換，保留現有玩法/內容。基準是 src/ops/state/content/world 的原始程式與測試，地基提交 3b07a37a。WorldDB、Clock/Ledger/Loc、世界圖/移動/霧/裂縫/天象/污染/actor/lord、市場補給與campaign開局。worldgen生成結果也須一致。

## 範圍（排除法寫死）

只做 game/ops/state/、game/ops/content/、game/ops/world/，以及 tests/godot/ops/ 下 state/、content/、world/、tests/godot/oracles/ops/foundation/ 與本線 handoff 附件。2026-12-08 父線轉授共同測試 codec：tests/godot/oracles/value_codec.mjs 與 tests/godot/value_codec.gd 由本線實作、battle 後續持有；早期未引用 codec 草稿經父線轉授 battle 授權，僅在未追蹤、全庫無引用、絕對路徑限 repo 三項證據皆成立後可逐檔非遞迴移除。原 src/content/schemas/test/e2e 唯讀。
不做 game/core、game/content、game/rules、game/ai、game/sim、共享runner、source_baseline.py、CLAIMS/SESSION/code-map；需改請報路徑。沒列的一律不寫。件數 gate：100 新檔；容量 gate：6 MB；接近時報需求，不砍功能。每檔小於 1,000,000 bytes，程式約300行超標按職責拆。

## 必用工具

| 工具 | 用在哪一步 |
|---|---|
| rg | API依賴與原測試清單 |
| python -B wf/tools/tabledb.py | 精確讀wf資料表 |
| python -B wf/tools/brief_lint.py | 交接書strict檢查 |
| scripts/godot/headless.py | 領導排程後才可跑headless |
| git diff --check | 範圍空白檢查 |

## 資源與禁區

可跑 godot headless 線。角色普通工 gpt-6.1-sol，原生agent啟動及工具回報；子代理上限0，測試請求交 /root/godot_ops，再由 /root/godot_battle 唯一排程，未取得時槽不得跑任何Node/npm/Godot。用既有Windows console exe與native Node24，低優先權、單程序；全部暫存/cache/log/userdata在repo內 .godot-tools/。不寫repo外鎖。不root editor import；用明確preload避開class cache。
不碰鍵鼠螢幕、不截圖、不開GUI、不上網、不安裝、不改repo外、不刪檔、不改全域設定/.gitignore、不commit/push、不建branch/rebase/reset，不Ctrl+C或PGID終止其他工作。僅確認自己的PID樹才可timeout清理。禁止全庫wf-lint，由父線最後整合單跑。

## 工作

先盤點公開API及來源測試，與另兩線凍結接縫後移植；函式/檔名snake_case，JSON鍵/資料/事件名維持camelCase原樣。Dictionary新增鍵用["key"]避免StringName。所有源throw的公開API使用core Result，成功value/失敗error；原CmdResult保留ok/error形狀。不得默默吃錯或null fallback。WorldDB跟ContentDB的get_def/require_def/all API對齊，錯誤一路傳回。ctx為Dictionary，emit為Callable，用call。唯讀資料不污染，原循環依賴用精確runtime load切斷preload環。

原有每個有效測試行為須對應native案例或oracle，勿僅smoke。fixture/oracle按領域分片。先靜態做完可獨立部分再請時槽；需要其他線API直接傳訊並通知父線。Godot runner用現有test_support，所有test回true且顯式計失敗；不能裸assert。大測試禁止照抄false-positive。

## 交付

REPORT直接寫檔至 C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops-foundation/REPORT.md（WSL同路徑 /mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops-foundation/REPORT.md）。寫做了什麼／產出／沒做到或證據不足／需要決定，附以後交接書該點名的工具。回覆五行摘要與REPORT路徑。測試映射清單超1KB用wf-table/1 JSON，透過tabledb維護。

## 驗收（固定4條）

1. 所有本線來源公開行為實作存在，API與原資料形狀/成功失敗語義逐項映射，無TS runtime。
2. 原單元與回歸測試對應native案例，來源oracle/完整內容或固定seed短流程逐欄相等，實際headless exit0且無SCRIPT ERROR。
3. 拒絕與查詢不改狀態/RNG，錯誤正反例明確，跨模組真整合納入父線驗收，不能stub算通過。
4. REPORT含命令/實際exit/數量/限制，git diff --check通過，本線所有檔小於1MB，無殘留程序。

## 失敗與回報

實作失敗自行修正且保留原source；環境阻礙回報父線、保留證據、不假綠。超gate先報，父線可擴gate。原生agent用工具報PROGRESS及最終DONE/BLOCKED/FAILED，不寄外部信、不自行結束等待。遇依賴等待先做可獨立部分。
