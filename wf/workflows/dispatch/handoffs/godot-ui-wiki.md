# 任務：完成Godot原生百科頁

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀其feature-dev/testing/dev-env/common/user/dispatch/resources/team-model規矩、`wf/workflows/dispatch/handoffs/godot-ui.md`、Godot gdscript/nodes-scenes skills及遷移spec/plan。不要依賴摘要。

## 背景與唯一目標

原百科VM及DOM移成可搜尋、分類、關係、年表、詳情閱讀的原生Control。玩法內容與hidden/rumor契約不改，風格依UI brief；不是JSON瀏覽器。

## 範圍

只寫 `game/ui/wiki/`、`scenes/wiki/`、`tests/godot/ui/wiki/`、`wf/workflows/dispatch/handoffs/godot-ui-wiki/`。唯讀src/ui-adapter/vm/wiki、dom/wiki及其測試、content、game其他領域；不得改舊測試/黃金、共享shell/theme/grid/project或runner。請使用game/ui/shared/theme.gd及widgets.gd。件數gate 60檔、容量gate 2MB；任一超過先回報。每程式<=300行、每檔<1,000,000bytes。

不做：領地外任何檔案、戰鬥/營運規則、共享入口與舊測試修改。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg` | 實際來源/測試盤點 |
| `python -B wf/tools/tabledb.py` | 大型覆蓋表讀寫 |
| `python -IB scripts/godot/headless.py` | 向battle排程後原生測試 |

## 資源與禁區

**可跑 godot headless 線**，每次Node/npm/Godot先向 `/root/godot_battle` 排程，全隊同時一負載、低priority、cache/temp/userdata限repo。只准指定Windows console --headless；根import先問root。不開GUI/鍵鼠/螢幕/截圖、網路、安裝、刪檔、commit/push、repo外寫入。全庫wf-lint禁止、共享檔不改、不可啟動外部或原生子agent（上限0）。底層錯誤回報owner不複製規則。

## 工作

親讀全部百科有效測試並逐項覆蓋；正式base/lore全包建立public索引，hidden必在搜尋/引用前過濾，rumor標示。可用平台檔案讀取但不改權威JSON。解析失敗清楚呈現；headless可實例化真頁、Button/InputEvent路由。

頁面根Control實作`configure(context: Dictionary)`（入樹前，db/world/seed可用）、`refresh()`、`handle_key(event: InputEventKey)->bool`與`route_requested(route: Dictionary)`；scene固定`res://scenes/wiki/page.tscn`。shell持久page、只當前頁收鍵；你不註冊全域輸入。視覺用深藍灰/青/琥珀，18正文/14輔助/28標題，可換行、閱讀寬限制、窄屏可切分類。至少搜尋/分類/詳情/交叉連結/返回/年表/關係都可按。

refresh保留既有輸入框、游標、focus/scroll，不重建整頁；只局部動態內容更新。真scene測項需保留焦點/scroll證據。

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ui-wiki/REPORT.md`（同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ui-wiki/REPORT.md`），四段做了什麼/產出/未完成證據不足/需要決定，末尾點名以後工具。回覆摘要與路徑。沒有GUI人工驗收，必明列。

## 驗收（固定4條）

1. 原百科11測試檔實際核對並逐項映射，3個e2e行為保留，缺口明列不假綠。
2. 正式內容搜尋/分類/詳情/引用/反向引用/年表/關係與hidden/rumor有正反例證據。
3. 真scene按鈕與鍵盤可導航且1280/960/窄屏節點尺寸、長中文與焦點可測，人工觀感未驗明列。
4. README/API/REPORT與原生測項齊，沒有TS/Node執行期依賴、容量合規、自己程序全退出。

