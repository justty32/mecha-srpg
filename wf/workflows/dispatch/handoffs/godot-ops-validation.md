# 任務：移植世界內容檢查器與地圖生成器

先讀：C:/code/mine/mecha-srpg/AGENTS.md，親讀開場、WORKFLOWS及feature-dev/testing/dispatch/resources、common/user/working/conventions/code-map/data-files、dev-env/godot與四項Godot skills；再讀game/core API、營運地基API表與遷移契約，不靠上層摘要。

## 背景與唯一目標

本交接書保留供追溯，未另行派工。foundation已在原領地完成checker/worldgen第一版及測試，後續驗收仍由該線負責。若未來轉派，必須等godot-ops領導確認現有foundation停寫指定範圍、更新CLAIMS並正式啟動後，才可寫產品。目標為保留原世界內容檢查與生成結果，讓遊戲工具不再依賴TS。

## 範圍（排除法寫死）

只做game/ops/content/check.gd、check_*.gd、worldgen.gd、worldgen_*.gd；tests/godot/ops/content/check/、worldgen/；tests/godot/oracles/ops/validation/；本線handoff附件。原始來源src/ops/content/check.ts（335行）與worldgen.ts（273行）唯讀；來源測試load.test.ts、actor-check.test.ts、encounter-check.test.ts、worldgen.test.ts的檢查器行為都須覆蓋。

不做同目錄其他content loader/WorldDB/cond/start/instantiate/opseffect、state/world/crew/war/time/sim/sortie/UI、共享runner和wf活狀態。新CLI在本領地內提供SceneTree入口，由後期工具線接總入口。件數gate：40檔；容量gate：4MB；單檔小於1,000,000bytes，程式約300行以上按職責拆。任一超過先報需求。

## 依賴與接縫

check_world(db,world)維持原errors/warnings排序；omen_errors(world)維持原字串陣列。依賴現有core ids/numexpr、ops state events/ledger/omens、content worlddb/load/cond/instantiate、world grid/lords。這些由foundation提供，精確Result或原值形狀以其api表及實作為準；需求直接傳foundation，不可自行改對方函式。

worldgen的encode_row/decode_row/footprint_of/generate_map/generate_file/check_world/main需全數移植；生成器的簡單RNG不是遊戲PCG，照原source保留。RLE、glyph、雜訊、footprint與region規則都保留。檔案I/O限工具adapter函式；產出只寫repo內指定out，正式content原檔唯讀。回傳錯誤採core Result；CLI顯式exit非零，避免Godot錯誤仍exit0。

## 必用工具

| 工具 | 用在哪一步 |
|---|---|
| rg | 原API/驗證/寫入路徑盤點 |
| python -B wf/tools/tabledb.py | 精確讀API表與維護測試映射 |
| python -B wf/tools/brief_lint.py | 交接書strict檢查 |
| scripts/godot/headless.py | 排程後執行原生驗證 |
| git diff --check | 交付空白檢查 |

## 資源與禁區

可跑 godot headless 線，普通工Sol，原生工具回傳，子代理上限0。所有Node/npm/Godot經godot-ops向godot-battle申請單一時槽；先靜態實作，不得自行跑。原59檔baseline已由父線統一負責，不重跑。低優先權、repo內暫存/cache/userdata/log，不root editor import。

不碰鍵鼠螢幕、不開GUI、不上網、不安裝、不寫repo外、不刪檔、不commit/push、不改全域設定、不改他人路徑、不跑全庫wf-lint、不Ctrl+C/PGID群殺。暫存fixture拆分保留，不清理未授權檔。

## 交付

REPORT寫至 C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops-validation/REPORT.md（WSL /mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops-validation/REPORT.md），四段做了什麼／產出／證據不足／需要決定，附工具、實際exit與測試覆蓋表。

## 驗收（固定4條）

1. 原checker所有公開API與驗證規則有對映，完整base世界errors/warnings與舊loader/checker相等。
2. 原actor/encounter/load壞輸入與修回案例有native對照，error訊息與排序差異逐條解釋，無漏掉驗證的假綠。
3. longland/lunar同config+seed生成資料與現有content逐位元相等，RLE反例及真CLI壞圖非零/修回零，輸出只在repo內。
4. REPORT與映射表完整、實際headless exit0且無SCRIPT ERROR、本線各檔小於1MB、無殘留程序。

## 回報

依賴缺口先通知領導並做獨立部分；不得stub算完成。遇既有失敗保留基準並分類，不能重錄原黃金或修改source讓它過。原生工具持續回報，最終附REPORT路徑。
