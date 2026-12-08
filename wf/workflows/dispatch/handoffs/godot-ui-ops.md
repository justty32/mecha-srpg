# 任務：完成Godot原生艦隊營運頁

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀其feature-dev/testing/dev-env/common/user/dispatch/resources/team-model規矩、`wf/workflows/dispatch/handoffs/godot-ui.md`、Godot gdscript/nodes-scenes skills及遷移spec/plan。不要依賴摘要。

## 背景與唯一目標

把原ops UI/controller移為完整可操作原生Control，保留玩法並依UI brief提升美觀。不以stub/smoke冒充整合。

## 範圍

只寫 `game/ui/ops/`、`scenes/ops/`、`tests/godot/ui/ops/`、`wf/workflows/dispatch/handoffs/godot-ui-ops/`。不做：領地外任何檔案、底層核心、src/test/e2e/content/schemas、舊黃金、共享shell/theme/grid/project/runner的修改。件數gate 70檔、容量gate 2MB，任一超過先回報；程式按責任<=300行，每檔<1,000,000bytes。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg` | 唯讀來源/測試盤點 |
| `python -B wf/tools/tabledb.py` | 大型覆蓋表讀寫 |
| `python -IB scripts/godot/headless.py` | battle排程後正式原生測試 |

## 資源與禁區

**可跑 godot headless 線**，每次Node/npm/Godot先向 `/root/godot_battle` 排程，全隊一次一負載、低priority、cache/temp/userdata限repo。指定Windows console --headless，根import先問root。不開GUI/鍵鼠/螢幕/截圖、網路、安裝、刪檔、commit/push、repo外寫入。禁止全庫wf-lint；子代理上限0，不另起外部線。底層缺陷回報owner，不複製規則。

## 工作

親讀src/ui-adapter/ops全部有效測試與源controller/VM/view，營運八分頁/房間/時間/命名事件/契約/市場/整備/人員/機體/編成/世界圖都能按正式命令操作。讀godot-ops/ui-handoff.md，正式load/start/apply_command/存檔接縫。自行持有state owner，公開舊state/undo/未知callback引用不能釋cache，不再引用後才forget_state_cache。出戰用正式session與battle/page，不模擬替身；返回只回寫一次，保RNG/effectCounter/完整log。存檔禁中途/自填名限制、JSON匯入匯出及切頁保狀態不得缺漏。

頁面根Control實作configure(context:Dictionary)入樹前呼叫、refresh()、handle_key(event:InputEventKey)->bool、route_requested(route:Dictionary)；固定scene `res://scenes/ops/page.tscn`。共用game/ui/shared/theme.gd、widgets.gd、grid.gd。shell只派當前頁輸入、切頁停不可見頁processing；不可全域攔鍵。controller用RefCounted純資料、view不直改核心。API額外需要先訊息領導，不改shared。

保留focus/scroll/游標，不因refresh重建整頁。1280中央主區右詳情，960切側欄、窄屏分頁/抽屜；深藍灰/青/琥珀，正文18/輔助14/標題28，長中文換行、44px按鈕。不要直接把JSON印頁面。字形fallback人工未驗明列。

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ui-ops/REPORT.md`（同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ui-ops/REPORT.md`），四段做了什麼/產出/未完成證據不足/需要決定，末尾點名以後工具。回覆摘要與路徑。

## 驗收（固定4條）

1. 原ops有效測試逐項映射，實際源案例及e2e操作能力保留，缺口明列不假綠。
2. 正式底層命令與查詢串接，成功/拒絕/預覽不變性、生命周期與存讀限制有對照證據。
3. 真scene Button/InputEvent路由、1280/960/窄屏尺寸/焦點/長中文及保留scroll可測，無全圖Control洪水。
4. README/API/REPORT與測項齊，沒有TS/Node執行期依賴、容量合規、自己程序全退出，人工觀感未驗明列。
