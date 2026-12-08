# Godot GDScript 遷移執行計畫

[planning](../../planning.md)｜[遷移契約](../specs/godot-migration.md)

狀態：2026-12-08 工具準備20d9ba2與地基3b07a37a已提交（當時原基準62/62、Godot5377/0）。戰鬥／營運／UI／工具已落地並持續對照；Windows首次入口與兩平台匯出/PCK核對已過，完整產品驗收尚未完成。任一階段都不能代替全目標。

## 步驟 / 驗證

### 0．工具與基準

工具線交付 repo-local skill、指定 Godot console 的 headless runner、MCP 協定 smoke 及限制；確認未改 repo 外設定、兩個 exe 不追蹤、tracked 單檔 ≤1 MB。Git 提交僅用 justty32；主線已由 WSL 查到該帳號設定，提交時仍再核 author/committer。

固定移植起點：記 HEAD、產品路徑的實際工作樹雜湊、內容與測試清單，保留既有 dirty。目前 SESSION-LOG 記有 controller fixture 與 MCP timeout 舊紅燈，不能照歷史 1012 pass 說本次基準綠。由領導序列重跑既定必要基準並分類成現存問題／移植回歸；先修與移植接縫直接相關的基準問題，其他明列，不削測試。

### 1．決定性地基與內容

建立根 `project.godot`、`game/core/`、`game/content/`、`game/platform/` 及 `tests/godot/` runner，保留既有 JSON。先證明 PCG32 已知向量、範圍拒絕、clone／存讀續跑、canonical JSON/FNV、數值表示、id 覆蓋、NumExpr、事件 seq、深複製不串改。內容 loader 需通過真實全包與刻意破壞的引用／schema 反例；content hash 與舊 loader 對照，不能只讀一個 sample。

這階段凍結 `BattleState/Command/BattleResult` 的資料形狀與 content API；未凍結前不並行改 rules、AI 或 UI 接縫。首先提交一組可獨立 headless 執行的純 GDScript 測試，不把 Godot 主畫面 skeleton 當移植成果。

### 2．戰鬥規則、AI、session

將 `src/rules/` 各模組按原依賴譯成 `game/rules/`，全部規則同一負責線避免 flow/command/state 交叉寫入。先固定指令序列對照每步狀態與事件，再接 `game/ai/`，最後用 `game/sim/` 統一人工／AI／觀戰。保留層序、抵抗性、部位傷、護盾招架、效果、人物控制、物件互動、五級移動、分陣營出口、撤退 AND 與搜索記憶。

驗收：既有 6 組黃金場景、rules 單元／回歸、AI policies 與 search/intent 反例、正式混合兵種及可玩戰場、save/replay、同 seed AI 命令與事件相等。取完整首差，禁止以只比 winner 或抽掉 RNG/事件欄位取代等價證據。

### 3．完整營運

按資料表的領地切 `game/ops/`；先 state/content/world/crew/contracts/war，接 time 的八段日循環，再 sortie/sim/text。逐領域保留 fixture 和行為，再串完整開局→接約→航行→出戰→回寫→繼續營運。戰果回寫、存檔和重播集中單線整合，尤其 snapshotHash、named、自動出戰與互動出戰的對等限制。

驗收：原本營運測試涵蓋的經濟帳本、船務、修理科研、招募養成、獸類拘束、裂縫天象、NPC行動者、戰爭外交研發、契約與參戰、長期不變量；所有 6 組 `test/campaigns/*hash.json` 與 fixture campaign-hash 比對。先短固定序列定位，再跑既有完整長期 suite；不並行重負載。

### 4．原生 UI 與百科

2026-12-08 使用者先追加畫面美觀需求，後明確調整為「UI美化可以晚一點，先做遷移」。保留已建立的共用樣式與字型，停止追加裝飾；先收完整操作、存讀、原生工具與發行。三頁與主場景已落地，依UI交接書（git 5fca534e：`wf/workflows/dispatch/handoffs/godot-ui.md`）驗證正式場景；AI 非阻塞規劃屬可操作功能，仍須完成。重負載由battle序列排程，禁GUI不變；人工美觀評閱不是本次遷移完成門檻。

資料層具備可用 session/controller 後，並行戰鬥 UI、營運 UI、百科；共用 shell/grid/input/theme 只歸 UI 整合者。UI 邏輯保留 VM 純函式；Godot 場景以訊號送 action，headless 測試實例化真正場景並觸發 Button/InputEvent 路由，驗輸出狀態與生命週期。不是只呼叫 controller 的替身測試。

原 19 個 Playwright 案例逐一映射到 Godot headless 場景／輸入案例；URL hash/history 的平台特有行為改成同等導航狀態，若保持 Web 匯出則補 URL 相容 adapter。必須涵蓋切頁保留戰役、三頁快捷鍵、選部位、busy／skip、確認／取消、地圖縮放與拖曳界限、戰鬥返回只結算一次、百科 hidden 資料無法搜尋到。視覺感受另記未驗，不能推翻僅 headless 限制。

### 5．遊戲工具、發行與退役

把遊戲 MCP/CLI、probe、fuzz、campaign health、內容驗證／世界圖生成轉成 Godot headless 指令入口；wf Python/shell 管理工具繼續獨立。上游 Godot MCP Native 外掛只管開發工具，不取代 battle_*／campaign_* 遊玩協定。

保留既有 Web 發行能力作預設相容目標，同時提供原生 Windows 啟動；若使用者另定桌面唯一才變更。先檢查本機 Godot export templates，缺少時提出具體所需版本與大小再作必要下載；不因缺模板宣稱 build 成功。改 CI 從 Vite build 為 Godot headless 驗證／匯出，保留既有發布授權邊界；上傳／推送是否觸發部署由主線控管。

早前Windows/Web真 `RELEASE_READY` 通過：正式quarry seed1背景job/accept一命令且hash相同；Web COI/SAB、8workers成立，外層148.969秒、job84.200秒低於內AI120。最後刷新Windows強READY再過；最新Web匯出/PCK核對過，但CDP握手逾時未進App，最新Web READY未驗，不套用舊包綠燈。所有自有程序已回收，完整驗收仍未完成。

fuzz已驗zero與2000ms初始化硬deadline，以及seed2218/random/jobs1真trial終局0、6步/BattleEnd/findings空；未驗場中中止或同seed來源等價。root核准caller＋Python supervisor＋最多2 workers共用2CPU/低優先權/repo環境；deadline含初始化，所有自有程序join/wait清退。

最後在無 Node 遊戲依賴環境執行完整主入口與套件，確認沒有 `.ts` load/exec、node child process 或舊 localhost 請求。更新 README/PROJECT/SPEC、architecture/constraints、code-map、testing/dev-env、WORKFLOWS 導航；列舊 src/test/e2e/Vite/package 與美術工具的逐項保留／退役處置，取得刪除授權後再清理。新完成證據寫到報告與提交；舊黃金不得盲目重錄。

## 並行路徑與接縫

派線路徑、前提、驗收已抽到 [godot-migration.json](godot-migration.json)（11 列）。欄位為 `id`、`write_scope`、`dependency`、`contract`、`gate`、`status`。此表只建議領地；啟動前須交接書與CLAIMS授權，共享檔單一owner。phase 2及營運曾各開三線。

同時建議 3–4 條靜態實作線、1 個測試程序；Godot/node 重負載序列執行且低優先權。每線做對應單元，領導收件才跑跨模組與完整 suite。未完成依賴時可寫受凍結型別約束的程式，但不得以 stub 通過當真實整合驗收。

## 完成判定與未決事項

12/08 使用者裁示：只做必要測試、17:00關機；16:25產品freeze、16:35重負載結束，留root收尾。停止補全舊案例、新audit與效能擴測；必要首驗、修後及成品驗證不代完整行為等價，未驗明列。

12領域完整功能依契約，累積assert不代覆蓋。舊檔刪除清單由root收口；使用者實際瀏覽器存檔需自行匯出文字。玩法、美術與手機手感保持未驗，追加美化延後。

收線 git 5fca534e：營運basic 55/0（前置71.8秒／首畫面0.529秒／真choiceButton0.666秒）；完整opening/e2e未驗。Windows/Web同成品READY綠，最後UI兩行未重export。續作見 [backlog](../engine-backlog.md) 98–107／[精確對照](../../../../tests/godot/migration/README.md)。交接書歷史留git；舊TS未刪。
