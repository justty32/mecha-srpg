# 任務：稽核並驗證營運世界原生回歸

先讀：C:/code/mine/mecha-srpg/AGENTS.md、wf開場SESSION/WAIT/inbox、WORKFLOWS與testing/feature-dev、common/user/working/conventions/code-map/data-files、dev-env/resources/dispatch/team-model及適用下層；親讀godot-gdscript/headless-testing技能與game/core/data-contract.md。本session已親讀者可沿用，但須讀新訊息與本brief，未讀者不得只靠摘要。

## 背景與唯一目標

原foundation交接後，父線補了world原測試逐項映射：actors四案35/35/14×2日與真200上限；lords前五E4/E2與五個presence戰鬥/save；encounter十案；pressure兩案與rep-gate六案。所有新增案例仍待動態驗證，不能把import無parse error當斷言已跑。此線專做原source對照稽核、修測試的型別/Result接縫與首差，必要產品缺陷交父線處理，不改期待值掩蓋產品錯。

## 範圍

可寫 tests/godot/ops/world/、tests/godot/oracles/ops/foundation/ 的world來源錄製與產物、wf/workflows/dispatch/handoffs/godot-ops-foundation/coverage.json對應world列及本線handoff附件。不做：任何game產品、state/content其他test、共同codec/runner/SESSION/CLAIMS/code-map、原src/content/schemas/test/e2e、其他線報告。件數 gate：10新檔；容量 gate：2 MB；既有world tests可修，單檔<1,000,000bytes、程式<=300行。父線總非UID300/物理650，超gate先報不砍測項。

## 必用工具

| 工具 | 用途 |
|---|---|
| rg | 原案例/公開API/斷言接縫 |
| python -B wf/tools/tabledb.py | coverage與稽核表 |
| python -B wf/tools/brief_lint.py | 本brief strict |
| git diff --check | 限定路徑空白檢查 |
| scripts/godot/headless.py | 唯一排程授權後才跑 |

## 資源與禁區

可跑 godot headless 線，但任何Node/npm/Godot先向父線申請，由godot_battle唯一排程；目前CPU滿載期間只準短必要gate，長套先拆自然來源案例、不縮日數。子代理上限0。繁中、只寫repo、無網路/GUI/鍵鼠/截圖/安裝/刪檔/commit/push；所有temp/log/cache/userdata在.gitignored .godot-tools/。禁止repo外鎖/全庫wf-lint/Ctrl+C/群殺。import/export明確窗口全部GD/resources freeze。先靜態工作，不為單純等待占席。

## 工作順序與接縫

先讀foundation coverage world列、原src/ops/world對應test與新增GD，逐案核完整斷言/fixture/JS原undefined語義。`encounter_cases`已掛world主suite，可--ops-world-case=encounter與--ops-encounter-case=docked|patrol|wary|movement|speed|chase|prompt|ambush|replay|battle分片。actor_long另有--ops-actor-case=terrain|stuck|replay|cap。lords分lord_shift/lord_route/lord_check/presence，presence可--ops-world-presence僅corebase。請保來源各案例日數與真battle資料，不造stub。

初始fixture仍v1，world7trace source未錄；不要動initial recorder或sharedcodec，父線另排。共同codec v2/精確numeric/alias comparator已有契約，資料讀Files.parse_json，別用寬鬆eq吞int64精度或別名。父線新speed案保int1與float1.0同完整結果/state，請保留。calendar/omens/lane/choice/health的SameValueZero產品修已54/0，fullbase真正開局待UI驗；39localeCompare正由services工修改產品，fullworld實跑須等其refreeze。任何產品首差給父線精確path/原契約/最小重現，不自行寫game。

## 交付

REPORT直接寫檔至 C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops-world-regression/REPORT.md（同實體 /mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops-world-regression/REPORT.md），含做了什麼/產出/未完成/需要決定/精確命令exit與證據，來源覆蓋/錄製向量/native斷言分開。需要多列稽核表用wf-table/1與tabledb，不整表塞md。完成或只剩排程時可精確handoff並釋席，未全部通過不得宣完整驗收。

## 驗收（固定4條）

1. 原world來源案例完整映射，不刪長日數/負例/真scenario，缺口逐列保留。
2. 測試使用真正產品API與合法fixture，不能更改oracle或期望來遮產品錯。
3. 已跑都有actual/effective exit與SCRIPT ERROR檢查，未跑明列，不把靜態視為綠燈。
4. REPORT與限定diffcheck/gate通過、無自有live程序，產品缺陷已精確交父線。
