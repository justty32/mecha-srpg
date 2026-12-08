# Godot 技能準備

已在 `.agents/skills/` 安裝四個 Godot 4.7 技能，分別涵蓋 GDScript 靜態型別與編譯檢查、無 addon 的 SceneTree 測試及退出碼、場景與節點、Resource 資料及複製語義。[技能入口與來源](../../../../../.agents/skills/GODOT-SOURCES.md)

## 來源比較

**採用 awesome-gamedev-agent-skills。** 四項相互導引，並提供獨立的腳本編譯檢查與場景引用檢查。保留上游 Apache 2.0 授權及 NOTICE。其餘同庫技能按後續工作需求再選。[上游固定版本](https://github.com/gamedev-skills/awesome-gamedev-agent-skills/tree/38c4a0267b7fc7e454a53186992ba30d209f04ac)

**Game-Dev-Agentic-Skills。** 有回合系統與測試專章。回合樣例將 AP、ATB、Autoload 等設計當作套用選項，現有回合規格可直接作移植基準。測試專章以 GdUnit4 為主，與本輪選用的無 addon 測試重疊。根授權為 LGPL-3.0。[上游固定版本](https://github.com/thedivergentai/Game-Dev-Agentic-Skills/tree/db004d74c40686ca2f7a35fe067b119a9cda593e)

**vl4dt/godot-skills。** MIT。其 headless 技能包含命令列 import、查語法、冒煙測試，也將 GdUnit4 標為標準並收錄手機匯出與內購。GDScript/架構內容與已選方案重疊，另有即時編輯器橋接。[上游固定版本](https://github.com/vl4dt/godot-skills/tree/1ae280d35f2cc3931d4d8eb63f4bac82d6acf4a0)

**haxqer/godot-skill。** MIT。含無 addon 測試、專案靜態檢查與 headless 文字場景編輯。整套由約 83 KB 的單一入口統領多領域工具，場景測試帶截圖時會自動切到渲染模式。本輪選用的四項足以涵蓋型別移植與基礎測試。[上游固定版本](https://github.com/haxqer/godot-skill/tree/037c03e9858ae748bf66c010aeb9942dbe9b93d6)

## 產出與驗證

只下載選用來源的 11 個固定版本檔案至 ignored `.godot-tools/skills-source/`，合計 112,732 bytes。使用已審查的官方 skill-installer 本地驗證與複製函式，指定 repo 內的 `--dest`，保留原始快照。每個已裝目錄包含原授權及 NOTICE。四份入口加註 Windows console、`--headless` 與 repo 內資料邊界，並補全 Resource 技能引用相鄰場景檢查器的路徑。

`.agents/skills/` 有 18 檔、151,931 bytes，最大檔 55,388 bytes。以 Python 核對四個目錄名稱、原始快照位元組和記載的修改，7 組本地輔助檔／參考檔引用和來源導覽連結均存在。未安裝的技能名稱出現在議題分流與延伸閱讀，四項主要流程所需本地程式皆有隨附。官方 `quick_validate.py` 四項回傳 0，`brief_lint.py --strict` 回傳 0 違規，`git diff --check` 回傳 0。

## 驗證界線與後續

本線驗到安裝、授權、來源與靜態引用；輔助腳本未執行，整體 Godot headless 驗證與 `wf-lint` 由工具線整合。當前可按上列入口直接讀技能，下回合刷新技能清單。選用集合無待決策。

同類交接可指定 `git ls-remote` 固定版本、`curl.exe` 下載選取檔案、`rg` 盤點引用、`quick_validate.py` 檢查 frontmatter，以及 `git diff --check` 與 `brief_lint.py --strict`。
