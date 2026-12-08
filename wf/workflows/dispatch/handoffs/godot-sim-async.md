# 任務：原生戰鬥 AI 背景計畫與主執行緒提交

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，重新親讀 wf 路由及 common/user、conventions、code-map、feature-dev、refactor、testing、dev-env、dispatch、resources、team-model；再讀 `.agents/skills/godot-gdscript/SKILL.md`、`.agents/skills/godot-gdscript-headless-testing/SKILL.md`、game/core/README.md 與 data-contract.md、game/sim/README.md、原 session.ts 與現有 session.gd。資料表用 tabledb 選讀。

## 背景與唯一目標

正式 AI 全66步已完整逐state/event/RNG終局通過，但單actor計畫可耗1–15秒，UI不能在主執行緒同步執行整段。root明確授權復用原sim工一席，保留已驗的 plan→pending→execute 邏輯，把原生UI需要的背景計畫接縫完成。同步step_ai及其他API保持原行為，不另寫戰鬥演算法。

## 範圍

只寫 `game/sim/session.gd`、新增 `game/sim/session_plan*.gd` 與 `game/sim/session_job*.gd`、`tests/godot/sim/async/`、game/sim/README.md 的本接縫段、以及自身 `wf/workflows/dispatch/handoffs/godot-sim-async/` 報告附件。需要其他檔案先報具體路徑，由領導裁領地。

不做：game/sim其他檔（尤其run/save/scenario）、game/ai、core、UI、共享runner、CLAIMS、SESSION、code-map的修改；原src/content/schemas/test/e2e唯讀。領導正在驗save/trace與改AI排序，不碰本線session領地。不要恢復舊godot-sim全部寫權。

件數gate：新增最多20檔；容量gate：1MB；任一超出先報領導。單檔小於1,000,000bytes，程式依職責不超過300行。REPORT附件總量小於1MB。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg` | 讀原生session與原AI/策略記憶、公開呼叫點 |
| `python -B wf/tools/tabledb.py` | 選讀來源映射與驗證資料 |
| `python -B wf/tools/brief_lint.py` | 只對本線交接局部strict |
| `python -IB scripts/godot/headless.py` | 提交具體命令給領導序列執行，不自行啟動 |
| `git diff --check` | 本領地差異檢查 |

## 工作與契約

先提出具體公開API、ticket形狀、錯誤/關閉/取消ownership給領導與UI父線，確認單一接縫後落地。可用start_ai_plan→job、job.is_done/collect、accept_ai_plan作命名起點，但最後API必明列且一次凍結。

背景worker只用私有state、AI memory/RNG、DB/query/cache；不得呼Control、observer或改真session state。主執行緒驗actor/round/logseq/RNG及session ticket後才提交新AI記憶和pending；原step_ai仍逐指令套真state、發真events，供UI每frame回放。錯誤、舊ticket、重複accept、已有pending、人類回合與結束狀態都需明確處理。預覽/合法查詢不得變state/RNG。

原AI strategy為RefCounted，不能將Callable/自訂strategy直接跨thread或用clone_value吞掉。只支援正式內建路徑時須明確拒絕async不支援的custom物件，同步API仍保留。單次提交必保原策略、記憶與RNG恰好前進一次。若main準備clone成本會堵UI，先量實際成本與安全ownership，不靠未同步共享Dictionary偷快。

close/cancel後仍有owner保有job到自然結束並安全join；collect只在done後join，禁止主執行緒blocking wait忙等、丟棄live Thread或按名稱kill。UI skip只加速pending回放，不轉回同步AI while。worker出口清自身thread objective cache，不能清主執行緒cache。所有已起thread包含錯誤路徑都join。

可設計明確command-boundary合作取消，但不把它宣稱成原fuzz worker.terminate硬deadline；run_battle接線與嚴格max-ms另由領導/runtime協調，本線不改run.gd。

## 資源與禁區

**可寫程式碼線**：復用原 `/root/godot_battle/sim`（Sol），原生collaboration回報，子代理上限0。所有Node/npm/Godot負載由battle領導唯一排程；目前全機CPU爭用，先短必要gate/靜態，長測待排。只headless、低priority、最多2threads、輸出/AppData/cache留repo `.godot-tools/`。

禁止自行全庫wf-lint、GUI/鍵鼠/截圖、網路、依賴安裝、repo外寫入、刪既有檔、commit/push、改index或外部設定。沒有授槽不啟測試；工具yield/session不代表程序已退出。不得中止別人的程序。

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-sim-async/REPORT.md`，四段為做了什麼／產出／沒做到或證據不足／需要決定，附精確API/驗證命令與首差。對應WSL同實體路徑 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-sim-async/REPORT.md`。已完成專屬寫入可交lead續跑長驗收，但不能宣稱未跑者全綠。

## 驗收（固定5條）

1. 同一setup/seed下同步及背景session逐command、完整state/event/RNG、終局與hash等價，不只比較winner；至少人工/AI混合與純AI兩種路徑。
2. 真worker計畫時headless SceneTree heartbeat與無關輸入仍可前進；純資料準備與collect成本分開記錄，不能假sleep取代真AI計畫。
3. ticket過期/重複accept、worker失敗、cancel/close與多job隔離皆有正反測試；無未join thread/資源洩漏，自有thread cache有界。
4. 原同步session/API語義保持，query/preview/legal與真state/RNG在計畫期間不變；原來已通過的來源期望不改。
5. API/README/REPORT/精確指令齊，局部diff-check綠，件數/容量/行數符合gate，無自有殘留程序。

## 失敗與回報

先回規矩親讀與最小API方案，不讓UI先猜介面。每里程碑短訊息；缺跨領域API先報，不自行擴範圍。所有測試需領導排程，無法完驗就保pending與真首差，勿刪原斷言或改平衡。
