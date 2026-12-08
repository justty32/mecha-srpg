# Godot MCP Native 交接

## 做了什麼

釘定上游 `eef4807190e7765e69d59c9e707d0ba170f6770d`。來源 ZIP 的 SHA-256 是 `bf896c7c76445314b9baf8d91150f416aedf85cd7df134c3ca8dd0e6931b99b2`。完整 addon 隨附 MIT LICENSE（Copyright © 2026 yurineko73），共 99 檔、937,045 bytes，最大檔 163,757 bytes。 [上游來源](https://github.com/yurineko73/Godot-MCP-Native/tree/eef4807190e7765e69d59c9e707d0ba170f6770d)

審查發現上游 HTTP 使用 `listen(_port)`，HTTP transport 也可路由 `/cli/v1`。上游編輯器工具有程序啟動和腳本執行功能，安裝器與 UI 有 `OS.shell_open` 等路徑。隔離副本只在 `127.0.0.1:16505/mcp` 服務 loopback HTTP，拒絕瀏覽器 Origin，略過 installer 所在面板與 runtime probe autoload。在完整 addon 上登錄 23 項原生開發工具，涵蓋場景、節點、GDScript 與資源，並檢查顯式檔案參數。程序啟動、擷取、桌面與任意編輯器腳本工具未登錄。這是信任本機用戶端與輸入資產的開發服務，沒有 OS 沙箱。實作與所有工具名稱見 [使用說明](../../../../../scripts/godot/README.md)。

## 產出

從 repo 根目錄執行 `python -IB scripts/godot/mcp-native.py prepare` 安裝隔離專案，再執行 `python -IB scripts/godot/mcp-native.py smoke`。Windows Godot 版本由引擎日誌確認為 `4.7.2.stable.official.ed1daf0bf`。最終 smoke 的 `initialize` 回 `godot-native-mcp 2.0.0`，協定 `2025-11-25`，`notifications/initialized` 回 HTTP 202，`tools/list` 核對 23 項。`get_project_info` 回 `Mecha SRPG MCP Tools`，路徑在 `.godot-tools/mcp-project/`。用戶端直接使用 Python 標準函式庫，請求送到真實 headless `EditorPlugin`。

`tools/call` 在隔離專案 `mcp-smoke-99346bce/` 以原生工具建立、更新、讀回 GDScript，確認 `const CHECK := 42`。建立曲線資源 `Curve` 並取得 0 筆相依，建立並開啟場景、新增 `ProbeChild`、存檔後直接讀 `.tscn` 確認子節點存在。帶 Origin 的請求回 HTTP 403，`res://../outside.gd` 回工具 `isError: true`。首輪煙測曾因 `list_project_scenes` 在上游為 supplementary 預設停用而正確回傳非零，調整登錄後通過。

最後一輪 Godot console PID 36676 exit 0，本線留下的 `16505` listener 為零。另見的 Godot 行程經核實屬 `arena_cheater`。引擎日誌與 Windows 目錄均核對到 `.godot-tools/runtime/Godot/` 的 editor 設定、快取和 `app_userdata/Mecha SRPG MCP Tools`。Godot 自建的忽略快取 `editor_doc_cache-4.7.res` 約 3.27 MB，屬執行快取。手寫檔、安裝檔均低於每檔 1 MB。`git diff --check` 及交接書 `brief_lint.py --strict` 回傳 0。

## 未做到或證據不足

驗證用專案是隔離目錄。`serve --project` 的正式遊戲接入待有 Godot 遊戲專案後可用，這輪未以產品場景實跑。23 個工具已驗列表，其中腳本、資源及場景／節點的上述操作已實際呼叫。獨立 Client 證實原生 HTTP 可用，目前這個會話的 MCP 掛載狀態需另外看用戶端工具清單。

## 需要決定

領導可將 `http://127.0.0.1:16505/mcp` 接為 repo-local Streamable HTTP。使用時先執行 `python -IB scripts/godot/mcp-native.py serve`。後續正式專案須將 addon 路徑加入 `project.godot` 的 `[editor_plugins]`，其步驟見使用說明。安裝檔與 cache 都在 `.godot-tools/` 的忽略路徑。

後續交接可點名 `rg`、`Get-FileHash`、`git diff --check`、`brief_lint.py --strict`、Windows console Godot `--headless --editor`、`python -IB scripts/godot/mcp-native.py smoke`、`Get-CimInstance Win32_Process` 及 `netstat -ano -p tcp`，以核實來源、測試程序、監聽範圍和離場。
