# 任務：移植完整內容載入與 schema 驗證

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀 wf 全部工作流入口及適用的 feature-dev、refactor、testing、dispatch、resources、common/user、user/working、conventions、code-map、data-files；四份 .agents/skills 下 Godot SKILL.md；migration plan/spec 與同名 JSON（用 tabledb 選讀）。不可靠摘要。

## 背景與唯一目標

完整技術棧遷移的第一階段：忠實保留現有 TypeScript code/tests 行為，建立無 Node 執行期依賴的原生 GDScript 地基。

## 範圍（排除法寫死）

只做：game/content/、game/platform/content_files.gd；tests/godot/content/；tests/godot/oracles/content.ts；本線 handoff/REPORT。
不做：所有未列路徑，原 src/content/schemas/test/e2e 與既有 JSON、README/AGENTS/code-map、.gitignore/.codex/.mcp、工具線 mcp-native.py/README、遊戲 UI/rules/AI/ops。
件數 gate：最多 27 件新增檔；容量 gate：最多 800 KB；超過先停下回報。單檔永遠小於 1,000,000 bytes，程式盡量不超過 300 行。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg`、`git ls-files` | 真實來源與測試盤點 |
| `python -B wf/tools/brief_lint.py --strict` | 交接書驗證 |
| `wf/tools/tabledb.py` | 大於 1 KB 清單讀寫 |
| `node --test`、`Godot_v4.7.2-stable_win64_console.exe --headless` | 僅由領導集中執行驗證 |
| 原生 collaboration 工具 | 進度、等待與終局回報 |

## 資源與禁區

**可寫程式碼線**：只寫上述領地。子代理上限 0 個。不得 commit/stage/push、建分支、rebase/reset、刪既有檔、網路、裝依賴、改全域設定或 repo 外寫入。不碰鍵盤、滑鼠、螢幕、不開 GUI。保留他人改動與程序。Node/npm/Godot 同時僅一負載，由 godot-foundation 排程；cache/user/TMP 都在 repo .godot-tools/。工具或環境阻塞先回報，自寫腳本錯誤自行修復。

## 工作

親讀 src/content 全碼測試及 schemas；完整移植 ContentDB、pack 拓樸/覆蓋、schema validator、registry、loader 引用/語意驗證與 lint。檔案 I/O 僅 content_files adapter，完整 content/base 讀入（world 留原 loader 跳過語義，ops 後階段）。寫 Node oracle 生成器與 suite，含真實全包 counts/ids/hash、正反例。不跑 Node/Godot，領導集中執行。

共同接縫：純函式 static snake_case，明確 preload，不用 class_name 全域註冊。成功值保留原資料形狀；原 throw 的 public API 回傳 Result Dictionary {ok:true,value} 或 {ok:false,error:String}，另可追加 errors:Array；只有原查無值允許 null，不使用 assert/push_error；唯一 helper 為 game/core/result.gd。Content loader 維持 {db,errors,warnings}。ContentDB 避免 Object.get 衝突使用 get_def/require_def。undefined 由 canonical 線提供 UndefinedValue RefCounted sentinel，其判斷 API 另告知 core 線。測試檔 expose static func run(t) -> bool，末行 return true；t.eq(actual,expected,label)、t.ok(value,label)。領導提供 tests/godot/test_support.gd 與統一 runner；測試路徑可動態 load 執行，供單套件選擇。oracle TS 只在遷移驗證用，資料寫到各自 tests/godot 範圍，不改原黃金。

## 交付

REPORT 直接寫到 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-content/REPORT.md`；WSL 對應 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-content/REPORT.md`。
產物落在 `C:/code/mine/mecha-srpg/` 下上述明列領地。REPORT 四段：做了什麼、產出、沒做到或證據不足、需要決定的事；另含已讀清單與以後交接書該點名的工具。清單超過 1 KB 抽成同目錄 wf-table JSON。

## 驗收（固定 4 條）

1. 原 content 測試行為完整對應。
2. 完整 content/base oracle counts/ids/hash一致。
3. schema/ref/override/immutability 正反例齊。
4. REPORT 明列來源、已讀清單、對外 API 與不足。

## 失敗與回報

跑成但不符先修自身實作，不能改原黃金；無法修復則 FAILED 並附真實證據，不回滾他人。環境無證據則 BLOCKED 保留現狀，卡住 10 分鐘前回報。原生工具回傳進度及 DONE/BLOCKED/FAILED 五行摘要與 REPORT 路徑；等待用 collaboration 工具，不能結束回合當等待。
