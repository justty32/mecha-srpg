# Godot 切換文件與內容驗收編排

本線完成限時 followup：共用 CI 正式入口已與現有內容驗收 wrapper 對齊，新增一項直接呼叫真 CI 解析／結果路由的純 Python 契約測試通過。下列文件、盤點與短測試不代表整個遷移完成。未 commit、push、刪除原檔、啟動 Godot／Node 或跑全庫 wf-lint。

## 已讀清單與範圍

親讀 AGENTS、SESSION／WAIT_USER 與入口信件；wf 的 WORKFLOWS、refactor／moving-things、dispatch、testing、dev-env、common/user／working／conventions／data-files／code-map、resources、team-model、STRUCTURE、遷移 spec／plan。收到 root 擴授內容驗收後，另讀 content README／batch／playtest／acceptance-playtest、content_gate、content_accept_eval 與既有驗收鏈。

初始範圍依 [brief](../godot-cutover.md)；root 另授 `wf/tools/content_accept.sh`、三個同責任 Python 檔、四份活 content 工作流與 `dev-env/godot.md`。不跨寫 game／tests／scripts／CI／根設定；產品接縫由各 owner 修改，code-map／CLAIMS／SESSION／遷移 spec 與 plan 仍由 battle 持有。CLAUDE.md 原本就是 AGENTS 轉址，無須改寫。

## 做了什麼

README、PROJECT、AGENTS、SPEC、conventions、dev-env／testing 與 core 入口／architecture 已導向 Godot 4.7／GDScript、純領域與 Control 分離、headless 套件及 Windows／Web。保留既有玩法、歷史選型來源與 TS 資料型別示意，constraints 只改技術選型／呈現方式並把原文留在 note，新增本輪裁示來源。

測試表仍為 12 類，改指原生入口並標明未驗邊界；舊 12 列命令完整保存於 [legacy-checks.json](legacy-checks.json)，僅重定位相對連結。使用者既有美術／手機待評項未關閉。美化延後，不把人工美觀評閱當技術遷移門檻。

[retirement.json](retirement.json) 是逐檔 tracked 狀態、工作樹差異、bytes、SHA256、分類、目的地與證據；涵蓋 src/test/e2e、package／Vite 等頂層設定、scripts、獨立 art，並補 content/lore/check.ts 與活內容驗收入口。content JSON／schemas、game/scenes/assets/tests/godot 與使用者既有 dirty 不屬整棵刪除範圍。所有「可刪」都只是完整驗收與使用者批准後的候選，實際刪除數為零。

盤點促成 battle／ops 將 51 份原測試資料複製至原生 fixture，三份 keymap 與 probe baseline 已有原生目的地；本線逐檔重核 bytes／SHA。另 13 份營運 campaign／hash 在原生 oracle 的指定 JSON 子樹逐欄相等，沒有把語義相等冒稱 bytes 複製。搬移後動態 suite 仍歸 owner。

盤點也找出原生 CI 的 ops CLI 仍讀原 TS 做來源雜湊；ops 已將其改讀 `tests/godot/ops/fixtures/manifest.json`，歷史來源核對留 source-baseline。活內容驗收尚呼 npm／Node 與 lore TS checker，因此 root 擴授修正編排，lore validator 與正式 CLI launcher 交 runtime，完整本機 suite launcher 交 export。

## 原生內容驗收工具

`content_accept.sh` 保留相同 worktree／manifest／record 入口，轉接 `content_accept_native.py`；Windows 可直接用 Python。Linux／WSL 必須明給 repo 內 Linux Godot，拒絕把 Windows exe 與 WSL 路徑混用。既有 content_gate 與 content_accept_eval 的判定未修改。

新編排保留 checks、gate／新 warning／自動 world 檢查／golden／probe／playtest／readlist／verdict／record 語義；typecheck 名稱明列對應 GDScript import/parse。BASE 只由 Git archive 取 content／schemas，以同一原生 validator 比較 BASE 與 WT；拒絕路徑逃逸、連結及異內容快照覆寫。必要 release suite 在 WT 原生白名單快照執行，不把匯入產物寫回內容工作樹。每輪保存全部 log，不再刪綠燈輸出。

工具要求實際退出 0、無引擎錯誤、正確摘要／唯一結果 marker；少實作、少結果、BASE 失敗、空 probe 結果或黃金變動均不通過。正式 API 約定及末端設定候選、歷史來源再生方案與不刪原檔的乾淨驗證見 [transition.md](transition.md)。

## 驗證與限制

`python -IB wf/tools/test_content_accept_native.py` 已實際 exit 0，20 項短測試，最後一輪 0.513 秒。測項包含合法／非法編排、BASE 失敗、warning 根路徑、world 自動檢查與重用、probe 空結果／舊輸出、golden 改動、實際非零退出、ANSI 引擎錯誤、缺或重複 marker、repo 逃逸、tar traversal／symlink、白名單快照、test-only 前必要 import 與重用／失敗阻擋。這些是 Python 邊界與編排測試，沒有假裝啟動真 Godot。

brief strict 已 0 違規；變更範圍 diff whitespace 檢查通過。資料表、連結／錨點、容量與最終短測試的完整局部結果見 [verification.json](verification.json)。root 最後才跑全庫 wf-lint；本線不重跑已綠產品 suite。

新增單項 `AcceptTests.test_real_offline_cli_contract_matches_wrapper` 實際 exit 0，1 test／0.130 秒；沿用真 `ci.main` 的參數解析與 marker，僅替換 Runner，覆蓋 import／test 成功與 test 失敗，並禁止走下載函式。原 20 項與本次 1 項是分開執行，不稱本次全跑 21 項。現有 wrapper 已匹配正式 API，無須改動產品編排；不跑完整階段或建立新大型快照。其後 export 改為預設 release 13／可選 full 66，wrapper 沿用預設，不複製表。既有測試 mock 僅補 profile／stages 相容欄位；依 root 指示未重跑，所以前述 0.130 秒屬 profile 改版前證據。

尚待：check-lore 真 CLI、game-mcp `--project` 唯一內容 marker 與內容批次真鏈；正式 game-tools、MCP project 參數及共用 import／test API 均已落地，介面存在不等於動態綠燈。runtime 回報真根專案 developer MCP 只讀 gate 已通過（initialize／list 23／root project_path／讀遊戲腳本，exit 0 且 listener 釋放）；不代表 26 個玩法工具完整行為通過。根 `.mcp.json`／`.codex/config.toml` 已由 root 切換原生 gameplay MCP，JSON／TOML 語法綠；native HTTP 保留，Windows／Web 最終狀態由 export 報告。歷史再生 runner 與 810 列退休表保留待以後審，這次不再擴充或重產；不刪任何舊 TS／文件。

## 工具與後續

本線使用 rg／git ls-files、tabledb、brief_lint、局部 Python unittest／AST／連結檢查。本輪精確可審檔案與大小／SHA 在 [scope-files.json](scope-files.json)；新增修改僅短測試、testing 表／入口、Godot 開發文件與本交接資料。root 最後整合 lint／stage；若需真鏈，由排程 owner 安排必要檢查，不以未驗命令或累計斷言取代完整行為證據。
