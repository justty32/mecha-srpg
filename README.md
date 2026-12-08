# mecha-srpg

2108 地月機甲戰爭題材的**文字回合制機甲 SRPG**（工作名《蝕潮獵團》）。目前正遷移至 **Godot 4.7／GDScript**，純遊戲邏輯與 Control 畫面分離，提供 Windows 與 Web 發行目標，使用 headless 驗證。背景與定位見 [PROJECT.md](PROJECT.md)。

## 30 秒導覽

<!-- wf-nav -->
- **讀 spec**：從 [specs/core/README.md](wf/workflows/planning/specs/core/README.md) 開始（模組圖與子檔導航），世界觀在 [specs/world/README.md](wf/workflows/planning/specs/world/README.md)；契約入口 [SPEC.md](SPEC.md)。
- **原生入口**：[project.godot](project.godot) 與 `scenes/`；程式碼 `game/{core,content,rules,ai,sim,ops,ui}/`、畫面資產 `assets/`、權威內容 `content/` 與 `schemas/`。
- **開發與驗證**：[環境](wf/workflows/dev-env.md)、[headless 測試](tests/godot/README.md)、[Windows／Web 匯出](scripts/godot/export/README.md)、[遊戲 MCP](game/mcp/README.md)。
- **遷移狀態**：[遷移契約](wf/workflows/planning/specs/godot-migration.md) 與 [執行計畫](wf/workflows/planning/plans/godot-migration.md)。原生實作已落地，完整行為對照、發行與舊入口退役仍在驗收；`src/`、`test/`、`e2e/` 與 Vite 設定暫留作唯讀來源，不再是新開發的主入口。
- **舊版**：舊版 Python 專案（含 11 章教學）2026-11-05 已從工作樹刪除，要看就到 git 歷史 `706da1e6` 的 `legacy/`。
- **工作流**：給 AI agent 的入口是 [AGENTS.md](AGENTS.md)；結構地圖 [wf/INDEX.md](wf/INDEX.md)、依意圖派發 [wf/WORKFLOWS.md](wf/WORKFLOWS.md)。
