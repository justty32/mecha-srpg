# 任務：完成Godot發行與CI接線

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀wf的feature-dev/testing/dev-env/dispatch/resources/team-model/common規矩、遷移spec/plan與Godot GDScript/headless-testing技能。每位子工也親讀。

## 背景與唯一目標

讓已移植遊戲能以Godot原生Windows及Web發行，替換Vite建置/CI。執行期不依賴Node/TS，保留Web目標；不得因只寫preset而宣稱匯出成功。UI與核心仍由其他線修驗，本線不重寫玩法。

## 範圍

可寫 `export_presets.cfg`、`.github/workflows/pages.yml`、`scripts/godot/export/`、`scripts/godot/export.py`、`tests/godot/export/`、`wf/workflows/dispatch/handoffs/godot-export/`、`.godot-tools/export-templates/`與`.godot-tools/export-build/`。只讀其他game/scenes/assets/content/schemas、原TS與舊套件；任何產品啟動接縫由原owner改。根project.godot屬UI，headless.py/runner屬battle，.gitignore與頂層文件屬root，給明確需求不越寫。

不做：舊檔刪除、安裝repo外套件、git commit/push、部署、修改遊戲內容或黃金。件數gate 45追蹤產物、容量gate 2MB（下載模板/發行物是明確ignored建置產物，不入git）；任一超過先回報。追蹤單檔<1,000,000bytes、程式按責任<=300行。既有dirty wf歷史材料不碰。

## 已查明與必要下載授權

本機指定Godot 4.7.2 console可用，使用者AppData export_templates沒有模板，本機不要安裝。root已少量官方查證並保存 `.godot-tools/export-release-metadata.json`（官方release資產大小/SHA256）與 `export-template-directory.json`（ZIP35筆central directory）。標準整包1,281,349,702bytes，禁止直接整包下載。

官方URL為 `https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz`。已實證絕對HTTP Range可用，suffix Range會501；檔尾64KiB存export-template-tail.bin，包含完整central directory。限用官方GitHub/release-assets來源，精確下載templates/web_nothreads_release.zip、windows_release_x86_64.exe、windows_release_x86_64_console.exe與version.txt，壓縮總量約48.2MB。root會在啟動本線前告知使用者項目/來源/用途；此brief授上述必要下載，其他網路下載先回報。

使用stdlib即可；每個range必核206/Content-Range/長度，200不能繼續讀整包。解析ZIP local header與central一致，解壓核uncompressed length/CRC32，路徑必固定在repo模板目錄內，保存來源/完整archive發布SHA256及各取出檔本地SHA256。不得稱只取部分已驗整包SHA256。無解壓zip-slip、無模板寫AppData。若需要debug或thread模板，先報具體檔/大小/原因，不自行全抓。

## 實作方向

Web預設單執行緒，適合既有靜態Pages環境；Windows x86_64 release保主場景。內容/schema以明確可重現manifest納入，scenes/assets完整，舊src/node_modules/art/wf/tests及工具快取不得進PCK。UI已獲8個.gdignore保護root掃描，根import仍只--headless --editor且先battle排程。模板使用repo內custom template路徑，設定不洩漏本機使用者絕對路徑。

CI移除npm/Vite建置，改為固定Godot版本、原生headless必要測試及Web匯出；保留既有pinned GitHub actions及Pages artifact/deploy結構，不實際push/觸發部署。CI可描述必要官方下載，但版本/資產來源須查證，不能猜腳本URL或hash。所有本地驗證userdata/cache/temp在repo，匯出exe也必--headless；Web若缺可用headless browser，先查本機既有工具，不能下載瀏覽器或開GUI，明列未驗限制。

## 必用工具

| 工具 | 用途 |
|---|---|
| `python -B wf/tools/brief_lint.py` | 局部交接strict |
| `python -B wf/tools/tabledb.py` | 發行清單/證據 |
| `python -IB scripts/godot/headless.py` | 向battle排程原生驗證 |
| Python標準庫HTTP/zip/hash | bounded模板取得與完整性 |

## 資源與禁區

**可跑 godot headless 線**：Godot/Node/npm每次先向godot-battle排程，全隊一個重負載、低priority、threads2；HTTP下載少量並行至多2。只准指定Windows console --headless，不開GUI/鍵鼠/螢幕/截圖；不碰repo外設定/套件/服務、不刪檔、不commit/push、不全庫wf-lint。官方API/docs只查本線必要事項，不廣泛搜尋。子代理上限0，暫只你一slot。

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-export/REPORT.md`（同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-export/REPORT.md`），四段做了什麼/產出/未完成證據不足/需要決定，附以後應點名工具。原始log與build限repo ignored目錄，追蹤文件只留可重現指令與摘要。

## 驗收（固定5條）

1. 四個必要模板來源/Range/CRC/SHA/版本證據清楚，無整包或repo外安裝，沒有模板進git。
2. Windows/Web實際release匯出exit0、產物存在；純preset不算，若底層失敗回owner並等修。
3. PCK/發行資源包含正式base/lore/schema/UI，排除舊TS/Node/工具及測試，Windows匯出主入口headless可啟動並正常退出。
4. CI已切原生Godot測試/匯出，不執行npm/Vite，版本/來源固定；未push/部署與Web實機未驗明列。
5. README/REPORT/接線需求齊、追蹤容量合規，正式發行資料不依賴本機絕對路徑，自己程序全退出。
