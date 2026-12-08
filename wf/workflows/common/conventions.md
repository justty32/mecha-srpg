# conventions — 程式碼慣例（碰原始碼的工作流共用）

[common/README](README.md)｜[INDEX](../../INDEX.md)

碰原始碼的工作流（feature-dev / refactor / investigation）共用這套規矩：**寫碼時要遵守什麼**。哪個檔負責什麼領域、測試在哪 → [code-map](code-map.md)；真相層優先序也在 [code-map](code-map.md)。結構整理原則 → [STRUCTURE](../../STRUCTURE.md)。

## 慣例

| 項目 | 規矩 |
|------|------|
| 語言與模組 | Godot 4.7 typed GDScript、明確 preload；純資料／RefCounted 邏輯不碰 SceneTree，Control 畫面在 game/ui |
| 模組邊界 | 依 spec 的 [architecture](../planning/specs/core/architecture.md)；新增模組先改 spec |
| 檔名 | GDScript 檔名、方法與變數用 snake_case；測試在 tests/godot；資料鍵、id、事件名維持既有值 |
| 識別字與註解 | 識別字英文；註解與文件繁中 |
| 相依 | 遊戲不依賴 Node／TS；安裝與下載依 [使用者邊界](user.md)，必要套件先告知來源與用途 |
| 數值與平衡 | 不寫死在程式碼，走 `content/` 的 JSON |
| breaking change | 改公開簽名前 grep 全引用一起改 |
| spec 缺口 | 註解標 `SPEC-GAP`、選最小解法、寫進 REPORT |

數值、排序、undefined、容器別名與錯誤回傳遵守 [core 契約](../../../game/core/README.md)，不直接用 Godot 預設行為替換來源語義。UI 只經 session/controller 送指令；檔案與平台操作集中 adapter。舊 TS 在遷移期間只作唯讀基準，不能成為新原生入口的執行依賴。
