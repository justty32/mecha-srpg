# Godot GDScript 完整遷移契約

[planning](../../planning.md)｜[執行計畫](../plans/godot-migration.md)｜[既有核心契約](core/README.md)

2026-12-08 使用者明確要求替換為 Godot GDScript，先準備 skill 與 MCP；此指示取代舊 TS＋Vite 選型，沒有要求重做玩法。本文是實作前契約，尚非完成證據。行為基準取目前 code/tests，內容與世界觀不改。

## 完整範圍

來源、規模、目標與驗收對應已抽到 [godot-migration.json](godot-migration.json)（12 列）。欄位為 `id`、`source`、`scope`、`target`、`verification`、`evidence`、`status`；表中逐域狀態依現有證據更新，完整替換尚未完成。

2026-12-08 動工前靜態盤點：`src/` 有 409 檔，其中 371 個 TS 檔約 39,856 行，129 個同目錄測試；`test/` 另有 41 個 TS 測試，`e2e/` 4 檔。上述 TS 非 `*.test.ts` 部分約 26,139 行，包含型別、fixture 與工具，並非純執行碼估時。`content/` 3,181 檔共 6,234,188 bytes。`git ls-files '*.gd' '*.tscn' 'project.godot' '*.godot'` 無輸出，當時 Godot exe 是工具，不能算遊戲移植。其後3b07a37a已落地game/core、game/content、game/platform與headless套件；目前rules／AI／sim及營運已落地並進行完整對照；三頁原生UI與主場景已建立，工具及匯出／CI線驗證中，尚無完整產品驗收。

## 方案 / 取捨

使用 Godot 4 與 GDScript，根目錄 `project.godot`；純遊戲程式位於 `game/`，場景位於 `scenes/`，原始 JSON 繼續由 `content/` 與 `schemas/` 提供，測試位於 `tests/godot/`。執行期不呼叫 Node、TypeScript、舊 Vite 伺服器或外部遊戲後端。MCP 開發外掛與遊戲自身的 headless 遊玩介面是兩件事，前者就緒不等於後者已移植。

領域邏輯用 `RefCounted`／純資料與明確參數；畫面用 Godot `Control` 場景。保留 core → content → rules → ai → sim 分層及營運的既有內部分工。UI 透過 session/controller 送指令，不直接修改戰鬥或戰役狀態；純邏輯不依賴 SceneTree、視窗、輸入裝置或檔案 I/O。載入與存檔的檔案操作集中在 adapter。狀態維持 Dictionary/Array/基本值，API 參數與回傳盡量明示型別；資料鍵、id、事件名及指令名保留原值，方法與檔名按 GDScript 慣例轉 snake_case。

不選嵌入 TS 引擎或 Node bridge：它不滿足技術棧替換。不先引入 ECS、全新物理／戰棋框架或 3D 重做：這些會混入行為改動。舊 TS 只在過渡期作參照與一次性期望值產生器，切換後不在遊戲、測試主入口或建置依賴鏈內。

## 先凍結的接縫

地基的 GDScript API 與錯誤傳遞契約見 [core API](../../../../game/core/README.md)，Dictionary 的 Command／BattleState／BattleResult 接縫見 [資料契約](../../../../game/core/data-contract.md)。原會 throw 的核心 API 使用 `{ok:true,value}`／`{ok:false,error}`，呼叫端必先判斷成功再取值；原查無結果仍可回 null。這不改後續 rules 的既有命令拒絕格式。字串鍵、binary64 數值、undefined 省略與有效 Unicode scalar 的邊界已明列，存檔匯入仍須獨立驗證。

`ContentDB` 保持 `get/require/all/ids/counts` 語義、pack 載入順序與後包覆蓋優先序；查詢資料不可由呼叫端污染。世界內容 loader 與百科 loader 分開，不能將只有戰鬥需要的 kind 當全部內容。

戰鬥 session 保留 `submit/step_ai/legal_actions/preview/outcome/result/hash/observe` 語義；預覽與合法動作查詢不得消耗 RNG、寫知識或改狀態。全部手動、AI、觀戰、MCP、戰役出戰用同一個 session 路徑。`Command`／`BattleResult`／事件 payload 的 JSON 形狀先維持，避免每條線自行改格式。

戰役保留 `apply_command/advance_days`、八段 tick 的中斷與 resume、獨立 war RNG、待選事件和遭遇阻塞；出戰 begin/finish/cancel 與結果去重保持。重播消費已記錄的戰果，不能重新模擬戰鬥。切頁不重開戰役；存檔中途限制沿用現行 controller，不能默默丟掉進度。

## 決定性與資料相容

PCG32 必須對上 `src/core/rng.test.ts` 的已知序列；`state/inc` 仍是 16 位十六進位字串。GDScript 的帶符號 int、右移、乘法溢位須以明確 unsigned limb 運算或已驗的位元實作重現 modulo 2^64，不可換成 Godot 內建 RNG。浮點計算用 64-bit float，排序 tie-break、容器遍歷順序與每次抽樣順序沿用原實作。

canonical JSON 與 FNV-1a64 必須對齊 UTF-8、鍵排序、數字格式、負零、空值、非有限數與省略欄位。不能直接假設 `JSON.stringify` 與 TS 的 canonical bytes 相同。比較先看解析後資料／第一個不同事件，再看 bytes/hash；hash 差異需定位原因，不能靠重錄黃金掩蓋。現行戰鬥 `$sim` 編碼與內容 hash、戰役 snapshotHash、RNG 狀態和命令紀錄保留可讀性。

存檔 adapter 在驗證時限定 repo 內測試目錄；正式使用存檔位置由啟動設定決定。既有瀏覽器 localStorage 不能由桌面 Godot 自動取得；提供 JSON 匯入／匯出入口後，先驗 fixture 互通。若實際舊存檔不符，明列版本與錯誤，不靜默開新局。

## 畫面與內容

2026-12-08 使用者追加「UI、畫面能好看一些」：保留玩法與操作能力，原生介面可重新設計。戰鬥、營運、百科共用深藍灰底、青／琥珀狀態色、清楚繁中文字階與一致theme；以真正Control場景呈現。執行領地與視覺驗收見UI交接書（git 5fca534e：`wf/workflows/dispatch/handoffs/godot-ui.md`），目前三頁原生場景已落地，正驗證正式controller與互動；字型109片、2917個CJK字與實際shaping已headless通過，仍不開GUI或宣稱視覺已驗。

同日使用者再指定「UI美化可以晚一點，先做遷移」：保留既有樣式與字型，暫停新增裝飾，先完成行為等價、可操作 UI、原生工具與 Windows／Web 發行；人工視覺評閱不阻塞遷移驗收。AI 規劃不能阻塞主執行緒輸入，仍屬必要功能。

戰鬥、營運、百科三頁都必須可操作；保留按鈕、面板、快捷鍵、選部位、預覽、確認／取消、觀戰、跳演出、縮放及地圖拖曳。戰場與世界圖共用可視區元件，但 ViewModel 各自持有資料；大地圖不能建立全圖全部 UI 節點。百科須保留搜尋、分類、卡片、引用／反向引用、年表與 hidden/rumor 規則。

JSON 內容只留一份權威來源；匯出需包含 base/lore 與規則資料，建立明確 manifest，避免依賴開發機目錄掃描結果或 Vite glob。內容驗證、世界圖生成、索引與平衡探針也納入遷移；既有 Python wf 管理工具可保留，遊戲工具若仍執行 TS 就尚未完成替換。`art/` 是未接入的獨立試作，保留來源與評閱狀態；若切換後仍宣稱它們是受支援工具，需同時移植其執行入口，否則明列為獨立歷史試作、不得進遊戲發行物。

## 驗證與終態

headless 套件包含 core 單元、規則情境、AI 決定性、完整營運、存讀重播、內容／schema 正反例、跨層邊界、真實場景訊號路由與 MCP 協定。既有有效測試每項要有移植案例或可審核的一對多對應，不能以少數 smoke 宣稱全部行為等價。檢查器要用合法與非法輸入證明兩面有效。

Windows console Godot 的每次執行必帶 `--headless`。同時最多一個遊戲重負載，按自身 process tree 控低優先權與執行緒，輸出／快取／user data 均在 repo。只測 headless，畫風、字體截斷與觸控手感未經使用者檢視不能說已通過。

完成必須同時具備：完整功能對應綠燈、乾淨啟動無 TS/Node 遊戲依賴、存檔與內容相容證據、Godot 建置／匯出與 CI 接線、文件／契約／code-map 更新，以及停止使用舊 Vite 主入口。正式退役舊檔前由主線按規矩取得明確刪除授權；保留待刪清單不能冒稱已完成退役。
