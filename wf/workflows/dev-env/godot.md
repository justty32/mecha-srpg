# Godot 開發工具

[開發環境](../dev-env.md)

本機使用 repo 根的 `Godot_v4.7.2-stable_win64_console.exe`，所有命令加 `--headless`。引擎二進位、`.godot/` 匯入資料與 `.godot-tools/` 工具暫存不進版控。工具準備與完整遊戲遷移分開驗收；原生 gameplay MCP 已有真傳輸測試，Godot 編輯器 MCP 的真根專案只讀接入亦已通過，兩者不代表完整玩法行為已驗。

## Skills

已選用 `godot-gdscript`、`godot-gdscript-headless-testing`、`godot-nodes-scenes`、`godot-resources`。來源、固定版本、授權與本機適配見 [來源紀錄](../../../.agents/skills/GODOT-SOURCES.md)。在本次工作可直接讀各 `SKILL.md`；後續回合由 Codex 發現 repo 的 `.agents/skills`。

安裝內容採 Godot 4 typed GDScript、SceneTree 測試與場景／Resource 規範，沒有安裝 GdUnit4 或額外 npm 套件。既有 JSON 內容與遊戲行為仍以專案契約為準，不能把技能中的示例規則當成新遊戲設計。

## MCP Native

[上游 Godot-MCP-Native](https://github.com/yurineko73/Godot-MCP-Native/tree/eef4807190e7765e69d59c9e707d0ba170f6770d) 固定於 `eef4807190e7765e69d59c9e707d0ba170f6770d`。使用原生 addon 的 HTTP transport；真根專案已有 opt-in 啟動，一般 import/editor 維持 inert，啟動與本地適配由 [mcp-native.py](../../../scripts/godot/mcp-native.py) 重現。

在 PowerShell 的 repo 根執行：

```powershell
python -IB scripts/godot/mcp-native.py prepare --project .
python -IB scripts/godot/mcp-native.py smoke --project . --read-only
python -IB scripts/godot/mcp-native.py serve --project .
```

`prepare` 只使用本機快取並核固定 SHA-256，不自動下載；缺少快取先回報。根專案只讀 `smoke` 已驗 initialize／list 23、精確 root project_path、讀取遊戲腳本及 exit 0／listener 釋放；`serve` 是前景常駐入口。輸出、暫存與 Godot 使用者資料放在 `.godot-tools/runtime/`。同時只運行一支 Godot，保留使用者已啟動的服務。

專案 [Codex 設定](../../../.codex/config.toml) 與 [.mcp.json](../../../.mcp.json) 指向 `http://127.0.0.1:16505/mcp`。先啟動服務再由 MCP client 讀取設定；根 `.mcp.json` 與 `.codex/config.toml` 的遊戲 MCP 已切換 `python -IB scripts/godot/game-mcp.py`；Codex startup/tool timeout 為 60／180 秒，原 native HTTP 保留。獨立 HTTP client 冒煙成功，不表示目前聊天工具清單已重新載入；實際可用工具以 client 列舉結果為準。

原生工具涵蓋場景／節點建讀修改、GDScript 建讀修改與掛載，以及 Resource 建立與讀取。完整清單與限制見 [MCP 使用說明](../../../scripts/godot/README.md)。副本只監聽 loopback，停用瀏覽器來源請求、CLI 路由與面板安裝器；保留完整 addon。工具操作仍須符合本次任務授權，不能把接入層當成任意 GDScript 的安全沙箱。

根專案已有 `project.godot`；`prepare --project 路徑` 保留該檔，addon 啟用由 project owner 管理。未給 `--project` 仍預設隔離工具專案；自訂專案 smoke 一律只讀，兩種證據分開記錄。根專案本次證據為 `.godot-tools/runtime/mcp-console-1796714357236100100.json`，詳見 MCP 使用說明。

## 遊戲 MCP 與 CLI

[原生遊戲 MCP](../../../game/mcp/README.md) 使用 `python -IB scripts/godot/game-mcp.py`（stdio），loopback也由同入口管理。它維持battle／campaign sessions，與上面的場景／節點開發工具不同。協定與實際工具行為分開驗證；根設定已由 root 合入並通過 JSON／TOML 語法檢查；client 工具是否重載仍以列舉為準，完整 26 工具行為未全驗。

`game-mcp.py --project PATH` 已提供 repo 內專案選擇，runtime 隨選定專案；唯一內容 marker 的真 fixture gate 尚未跑。stdio 12 邊界與共享 battle loopback 已過，不代表 26 個玩法工具內容全通。正式 `check-lore` CLI 仍待動態驗證。

[正式CLI](../../../game/tools/README.md) 使用 `scripts/godot/game-tools.py` 管理repo-local環境、timeout、實際exit與引擎錯誤，保留原CLI stdout。測試用 `headless.py` 強制 RESULT，不能拿它直接跑沒有 RESULT 的遊戲CLI。

## 提交前

Git 身分使用 `justty32`／`justty32@gmail.com`（已從 WSL 設定核實）；可用單次 `git -c` 參數，避免改全域設定。檢查目前 tracked 工作樹與擬提交 Git index 的所有檔案均不超過 1,000,000 bytes。不得把根目錄 Godot exe、下載包或匯入快取加入 Git。

Codex 專案設定與技能發現路徑依 [MCP 官方說明](https://learn.chatgpt.com/docs/extend/mcp?surface=cli) 與 [Skills 官方說明](https://learn.chatgpt.com/docs/build-skills)。
