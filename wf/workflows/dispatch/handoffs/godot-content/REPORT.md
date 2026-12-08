# Godot 核心內容載入與驗證

## 做了什麼

以 `src/content/` 的八份 TS 原檔和唯一 schema 為依據，移植全部 16 種定義的載入、規則表及七種 registry。保留依賴拓樸、字典序、後包覆寫、同包 ID 補前綴、合併後驗證及來源位置。核心 DB 略過 `world/`，檔案 adapter 仍讀入該目錄，供後續營運層使用。語意 lint 保持獨立呼叫，保留原分級、規則 ID、訊息與數值上限。

舊載入器常數依後包覆蓋，列式規則表依載入順序追加，座艙表取最後一包。這是既有規格缺口的實際行為。schema 驗證延續舊程式支援的關鍵字及 spread/adjacency 語意檢查。

首次 Godot 比對得到 1225 通過、4 失敗。座艙表用字面 String 鍵修正 Godot 點號寫入引入的 StringName，JSON 讀取則在數值邊界補上 binary64 的次正規數和最小正常數鄰邊，修正原生 JSON 把 5e-324 讀成零造成的穿透衰退下限差異。解碼在精確的 2^-1074 單位比較十進位係數並以 ties-to-even 捨入。

## 產出

I/O 集中在 [content_files.gd](../../../../../game/platform/content_files.gd)。`read_pack_dir(root)` 回傳 `{root, files, errors}`，`read_schema_defs()` 回傳 `{defs, errors}`，`load_content_dirs(dirs)` 讀取並委派純載入器。它和 [loader.gd](../../../../../game/content/loader.gd) 的 `load_packs(packs, schema_defs)` 都回傳 `{db, errors, warnings}`，呼叫端在 `errors` 為空時才採用 DB。

[content_db.gd](../../../../../game/content/content_db.gd) 提供 `packs`、`registries`、`rules` 的唯讀資料，以及 `get_def`、`require_def`、`all`、`ids`、`counts`。`get_def` 查無回 null，`require_def(kind, id, errors=[])` 回共用 Result，資料在複製後遞迴凍結。`all` 和 `ids` 每次回新陣列。

[schema.gd](../../../../../game/content/schema.gd) 的 `validate_against(name, value, schema_defs)` 回傳欄位問題。[registry.gd](../../../../../game/content/registry.gd) 提供 `empty_registries`、`merge_registry`、`has_entry`、`attr_by_role`。[lint.gd](../../../../../game/content/lint.gd) 的 `lint_content(db, packs=[], schema_defs={}, errors=[], warnings=[])` 可只檢查 DB，或傳入 pack 和 schema 以復原診斷來源。

[Oracle](../../../../../tests/godot/oracles/content.ts) 直接執行原 content、schema、lint 測試，在模組匯入時攔截函式呼叫並記錄參數及結果。先以原 I/O 載入完整 base，採集時各例取獨立的深複製以免重複掃磁碟。完整 base 提供檔數、各類 counts/ids、含所有定義及規則的 canonical FNV-1a64 和診斷比對。變形的 base 只記錄與來源不同的檔案。補入依賴、覆蓋、壞檔路徑、registry 錯配、凍結與配裝案例。[Godot suite](../../../../../tests/godot/content/suite.gd) 讀取上述結果。

[已讀清單](reads.json) 收錄工作流入口、適用子規矩、技能及原始來源。交接書 strict lint 為 0 違規。Godot 路徑檢查掃過 29 檔，0 錯誤，唯一訊息是地基尚未設定主場景。另以 Perl 驗證 adapter 的正規表示式接受 2217 份實際 base JSON 與 schema，拒絕尾逗號反例。這是語法式的靜態交叉檢查，實際 Godot 解析由領導集中驗收。

原 TS 基準由領導執行，共 62 案通過。Windows Node oracle 執行原 content 三套 33 案全過，輸出 265 組案例與 2217 檔的 base 資料。DB 共 1437 筆，定義 hash 為 `1ea669808fa8b650`，規則表為 `11fa0fa723d0421a`。

[JSON 邊界套件](../../../../../tests/godot/content/file_boundaries.gd) 的獨立 Godot 驗證 15 通過、0 失敗。十進位案例涵蓋正負最小次正規數、四捨五入到零或最小次正規數、最小正常數及相鄰值。另以 Python 核對公式的 2000 個固定種子數值與 8 個精確中點。孤立高位或低位 UTF-16 代理碼元跳脫在原生解析之前拒絕，成對跳脫保留。以 Python 掃描現有 base 及 schema 的 2218 份 JSON 鍵和值，沒有孤立代理碼元跳脫。

領導集中執行最終 Godot 地基整合，exit 0、5377 項斷言通過、0 失敗，含全部 265 組內容 oracle 與 JSON 邊界案例。全包各類 counts、ids 以及定義、規則表、registry、pack 的雜湊均相符，輸出沒有 GDScript 錯誤或 Unicode 警告。本機驗收紀錄為 `.godot-tools/foundation/headless-20261208-091403.log`。

## 沒做到或證據不足

此線處理戰鬥核心內容，營運 world schema、百科、正式 CLI 呈現、匯出資源清單與實機輸入留給後續階段。原 `test/content/` 地圖玩法測試和索引工具屬後續規則／工具遷移。檔案開啟與 JSON 剖析錯誤由 Godot adapter 回報，訊息文字會依平台而異。檔案包含非法 UTF-8 原始位元組時的解碼結果未與原 Node loader 對照。

## 需要決定的事

目前無需使用者裁示。後續交接書請點名 `rg`、`git ls-files`、`brief_lint.py --strict`、資料表讀取工具、Node 24 的 `registerHooks` 和 Windows Godot console 的 `--headless`，並指名負責序列驗證的領導。
