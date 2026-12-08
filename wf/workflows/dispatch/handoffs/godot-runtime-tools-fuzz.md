# 任務：完成原生fuzz與硬deadline等價

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`與wf feature-dev/testing/dev-env/dispatch/resources/team-model/common路由、Godot移植spec/plan；`.agents/skills/godot-gdscript/SKILL.md`與`godot-gdscript-headless-testing/SKILL.md`。再讀本線REPORT、`game/sim/README.md`、`game/core/README.md`、battle contract與原`test/fuzz`全體契約，不能只靠此摘要。

## 範圍

獨占可寫：`game/tools/fuzz_*.gd`、`tests/godot/tools/fuzz_*`、`tests/godot/oracles/tools/fuzz-*`與本brief同名附件。另授`scripts/godot/fuzz_runtime.py`或`fuzz_runtime/`同責任helper；Python只做process/IPC/deadline/exit/cleanup，不搬遊戲邏輯。件數gate本子線新增最多20檔、容量gate1MB，且領導整線合計140檔/6MB；超任一先報。

不做／不可寫：共享`game/tools/headless.gd`、`tests/godot/tools/runner.gd`、`tests/godot/tools_baseline.py`、`scripts/godot/game-tools.py`、stats/statistics/lore/format_reports、核心sim/rules/AI/ops/UI、project/config或原TS/content/goldens。接線需求交領導。不得spawn或外部agent。

## 已知狀態與原意

現有generator/stress/invariants/driver/CLI/worker已首版；helper graph 15/0，非真trial/jobs2/source等價。`fuzz_stress.gd:25`已改明確Dictionary以通parse。原來源seed stream801生成／803stress、MAX_STEPS4000、contiguous seed分工、trial依seed排序、findings/groups/counts/coverage必保留，不複製玩法。

未解硬deadline：原`test/fuzz/cli.ts:45-71`在任何worker啟動前定全域started/deadline，每worker設`setTimeout`到共同deadline並`terminate()`，中斷場內工作；已收到的trial仍保留，timeout exit不當worker失敗，finally終止所有workers。`worker.ts`還有deadline場界檢查；只有場界取消並不等價。當前GDScript只場界檢查，必須實作可強制終止的獨立process ownership；明確回收所有PID/children/listeners、先join/wait再回傳或報錯，不能讓worker孤兒化。具體架構先回領導再落。

其他缺口：scenario目前採Session完整合法枚舉而非原bounded候選；需證明行為與legal-enum獨立反例。原no-throw是逐trial finding；GDScript內部runtime錯誤目前只由harness判非零，尚未逐trial對等。source seed2218 fixture與原自我測試、代表random/ai/scenario、jobs1/2真對照皆未跑。

正式worker契約：`probe_worker.snapshot_db(db)`回packs/registries/rules/defs；每worker獨立ContentDb.create_content_db成功才跑，失敗也須清自己AI threadcache後回。主線先Rules._hooks與AI策略初始化；所有已起thread必join才回第一個failure。worker只交統計/錯誤，不交snapshot/view；僅自己的worker exit可`Ai.clear_objective_snapshot_thread_cache()`，不得清主thread其他caller。既有Session內建decision有正式private owner release；custom query conservative retain。

## 資源與禁區

**可跑 godot headless 線**。

所有Godot/Node先向`/root/godot_battle`申請全隊唯一slot，未明授不得啟動；每次只跑所授自然gate、收terminal/actual/effective/PID樹離場後交還。低priority、CPU/worker上限2、AppData/temp/cache限repo。只headless；禁GUI/截圖/鍵鼠、外網下載安裝、repo外寫、刪檔、commit/push。原測試只讀；不可偷偷改golden或放寬封包/timeout/成功條件。全庫wf-lint留root，只跑本brief strict lint。單檔<1MB、程式每責任≤300行，大表tabledb；本線合計140檔/6MB上限，新增前向領導報估量。

## 必用工具

| 工具 | 用途 |
|---|---|
| `python -B wf/tools/brief_lint.py` | 本brief strict |
| `python -B wf/tools/tabledb.py` | 資料表讀寫 |
| `python -IB scripts/godot/headless.py` | battle授槽後測試 |

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-runtime-tools-fuzz/REPORT.md`（同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-runtime-tools-fuzz/REPORT.md`），保精確實際exit／PID／證據與未完成差異。多子process數量、共同初始化deadline及精確PID樹設計先回領導/root核，才可啟產品監督測試。整個fuzz算一件排程負載，總CPU限制2且全process低priority。

## 驗收（固定5條）

1. 原fuzz生成/stream與trial資料有真source baseline、代表seed決定性與正反invariants證據，原TS未改。
2. random/ai/scenario正式API可用，scenario候選/no-throw等差異已等價或明列尚未達成，不假稱完成。
3. jobs1/2同seed排序/統計結果一致，worker DB/cache隔離與失敗路徑全部join/wait有證據。
4. 有限max-ms能中斷場內工作並保留已完成trial，所有自有process/thread自然或強制離場；外層測試timeout不能冒充產品deadline。
5. README/REPORT或附件說明最終CLI/接線/已測與缺口；brief strict0、檔案容量合規，無Node runtime橋接。
