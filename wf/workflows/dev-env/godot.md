# Godot 開發工具

[開發環境](../dev-env.md)

本機使用 repo 根的 `Godot_v4.7.2-stable_win64_console.exe`，所有命令加 `--headless`。引擎二進位、`.godot/` 匯入資料與 `.godot-tools/` 工具暫存不進版控。工具準備與完整遊戲遷移分開驗收；目前 MCP 操作隔離工具專案。

## Skills

已選用 `godot-gdscript`、`godot-gdscript-headless-testing`、`godot-nodes-scenes`、`godot-resources`。來源、固定版本、授權與本機適配見 [來源紀錄](../../../.agents/skills/GODOT-SOURCES.md)。在本次工作可直接讀各 `SKILL.md`；後續回合由 Codex 發現 repo 的 `.agents/skills`。

安裝內容採 Godot 4 typed GDScript、SceneTree 測試與場景／Resource 規範，沒有安裝 GdUnit4 或額外 npm 套件。既有 JSON 內容與遊戲行為仍以專案契約為準，不能把技能中的示例規則當成新遊戲設計。

## MCP Native

[上游 Godot-MCP-Native](https://github.com/yurineko73/Godot-MCP-Native/tree/eef4807190e7765e69d59c9e707d0ba170f6770d) 固定於 `eef4807190e7765e69d59c9e707d0ba170f6770d`。使用原生 addon 的 HTTP transport；完整 addon 留在隔離工具專案，啟動與本地適配由 [mcp-native.py](../../../scripts/godot/mcp-native.py) 重現。

在 PowerShell 的 repo 根執行：

```powershell
python -IB scripts/godot/mcp-native.py prepare
python -IB scripts/godot/mcp-native.py smoke
python -IB scripts/godot/mcp-native.py serve
```

`prepare` 第一次需要從指定 GitHub commit 取得固定 SHA-256 的原始碼包；之後使用本機快取。`smoke` 驗初始化、工具列舉、工具呼叫與正常退出；`serve` 是前景常駐入口。輸出、暫存與 Godot 使用者資料放在 `.godot-tools/runtime/`。同時只運行一支 Godot，保留使用者已啟動的服務。

專案 [Codex 設定](../../../.codex/config.toml) 與 [.mcp.json](../../../.mcp.json) 指向 `http://127.0.0.1:16505/mcp`。先啟動服務再由 MCP client 讀取設定；`.mcp.json` 中原有 TypeScript 遊戲 MCP 仍保留。獨立 HTTP client 冒煙成功，不表示目前聊天工具清單已重新載入；實際可用工具以 client 列舉結果為準。

原生工具涵蓋場景／節點建讀修改、GDScript 建讀修改與掛載，以及 Resource 建立與讀取。完整清單與限制見 [MCP 使用說明](../../../scripts/godot/README.md)。副本只監聽 loopback，停用瀏覽器來源請求、CLI 路由與面板安裝器；保留完整 addon。工具操作仍須符合本次任務授權，不能把接入層當成任意 GDScript 的安全沙箱。

未來 repo 內正式 Godot 專案有 `project.godot` 後，可執行 `python -IB scripts/godot/mcp-native.py prepare --project 路徑` 安裝，再用同樣 `--project` 的 `serve` 啟動；請按 MCP 使用說明啟用 addon。`smoke` 固定使用隔離工具專案，避免冒煙案例改動正式遊戲。

## 提交前

Git 身分使用 `justty32`／`justty32@gmail.com`（已從 WSL 設定核實）；可用單次 `git -c` 參數，避免改全域設定。檢查目前 tracked 工作樹與擬提交 Git index 的所有檔案均不超過 1,000,000 bytes。不得把根目錄 Godot exe、下載包或匯入快取加入 Git。

Codex 專案設定與技能發現路徑依 [MCP 官方說明](https://learn.chatgpt.com/docs/extend/mcp?surface=cli) 與 [Skills 官方說明](https://learn.chatgpt.com/docs/build-skills)。
