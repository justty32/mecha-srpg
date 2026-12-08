# Godot release

Windows x86_64與threads Web共用正式主場景。Web使用Godot內建PWA隔離，不增加安裝提示；Emscripten固定pool8（main1＋Godot2＋AI最多2＋餘裕3），Godot worker上限2。執行期不需要Node；CI使用固定Godot 4.7.2官方Linux editor並核完整editor ZIP SHA256。現有Pages artifact與deploy actions保持原釘選，提交或推送由主線決定。

先執行 `python -IB scripts/godot/export/templates.py`，只取官方TPZ五個已授權成員（最初四個、另授threads Web模板），逐Range驗206、Content-Range、長度、ZIP header及CRC；輸出在ignored `.godot-tools/export-templates/`。`evidence.json`的`published_archive_sha256`是官方發布整包值，`local_sha256`是各抽出檔實際雜湊；沒有抓完整TPZ，不能宣稱驗過整包SHA。

內容或資源新增後執行 `python -IB scripts/godot/export/presets.py` 更新根preset。它以排序後明確清單包含正式game/scenes/assets資源、base/lore/schema JSON及字型授權，不包含舊TS、測試、開發工具或快取。原生boundary檢查為 `python -IB tests/godot/export/test_release.py`。

PCK檢查器修正後，可用 `python -IB scripts/godot/export.py --verify-only --target windows` 或 `--target web` 純Python重核既有包及授權附件，不必為checker重跑engine。格式4的錯版本、截斷、改payload及混入TS都有負例。

`python -IB scripts/godot/export/web_smoke.py --timeout 240` 必須另向battle排程，使用既有Chrome／Edge的全新repo profile與兩核心／低優先自有程序。外層240是已量測startup＋既有內AI120＋清理的監督預算，不改遊戲內AI上限。只在127.0.0.1裸server的`/mecha-srpg/`子路徑讀DOM/console/CDP，server不加COOP/COEP；必須由PWA完成隔離、啟動workers，且正式session與背景AI job完成並accept後輸出`RELEASE_READY`，不以overlay消失當功能綠。不開GUI、不截圖、不送輸入、不下載瀏覽器。

本機驗證先向battle排程單一負載，獲准後執行 `python -IB scripts/godot/export.py --import-only`。import成功且產品凍結後，分別排程 `python -IB scripts/godot/export.py --skip-import --target windows --no-smoke`、`python -IB scripts/godot/export.py --smoke-only --require-ready` 與 `python -IB scripts/godot/export.py --skip-import --target web`。每個Godot程序都有`--headless`與repo內user data；import/export各240秒上限，正式Windows入口ready gate120秒，低優先權。產物在 `.godot-tools/export-build/windows/` 與 `web/`，Windows從匯出目錄自動載PCK，不用官方release不支援的`--path`。單獨`--smoke-only`的60秒／三frame只驗基本啟動，不能代替真session／AI job完成並accept的`--require-ready`。

預設CI入口 `python3 -IB scripts/godot/export/ci.py` 只供Linux runner，保留釘版editor下載／核驗、import、測試、Web匯出流程。[native-stages.json](native-stages.json)是唯一可執行stage清單，目前共66個自然stage（含原59個嚴格回歸），CI與內容驗收共用；不另複製suite表。預設`--profile release`只選本輪已交付必要gate；`--profile full`保留完整回歸及缺fixture失敗，release成功不代表full通過。

本機內容驗收呼叫 `python -IB scripts/godot/export/ci.py --godot EXE --project PATH --import-only` 後，再用同參數 `--test-only`。兩種模式完全不下載、不匯出；project必須為repo內實體路徑，拒symlink／reparse跳出；engine只准指定Windows console或已固定SHA核驗的CI editor。user data、cache、log在該project的`.godot-tools/native-checks/<unique>`，可直接指向repo內隔離快照。marker含profile與stageCount。成功末行恰一個`NATIVE_IMPORT_RESULT {"ok":true,...}`或`NATIVE_TESTS_RESULT {"ok":true,...}`；任何stage非零、缺RESULT、ANSI engine error或資源leak均失敗，不能用partial選項變綠。

部分fixtures與完整長測仍由各owner驗證；CI stage上限不是實際預估，workflow目前120分鐘亦未保證能過。此工作沒有推送、觸發CI或部署；平台headless可啟動不取代人工畫面／手感與完整功能等價驗收。

release現含boundary、core固有向量、sim save、ops short roundtrip/includes/collation、UI async/routes、MCP protocol/compile及tools helper；full保原59另加這些入口。Windows stdio/loopback/launcher/owned-job及fuzz只保本地證據，未接Linux job，不算跨平台綠。未完成的services完整source fixture只在full嚴格驗，沒有partial skip。
