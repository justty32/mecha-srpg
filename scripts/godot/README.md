# Godot MCP Native

Windows 本機開發使用根目錄的 `Godot_v4.7.2-stable_win64_console.exe` 與 Python。從 repo 根目錄執行：

```powershell
python -IB scripts/godot/mcp-native.py prepare
python -IB scripts/godot/mcp-native.py smoke
python -IB scripts/godot/mcp-native.py serve
```

`prepare` 會向 GitHub 取得指定 commit 的來源壓縮檔，驗 SHA-256，並把完整 MIT addon 安裝到 `.godot-tools/mcp-project/addons/godot_mcp/`。已下載的壓縮檔會重用。`smoke` 會暫時啟動 headless editor、呼叫原生工具並驗證結果，之後 Godot 自行退出。煙測場景、資源和腳本留在隔離專案的 `mcp-smoke-*` 目錄，日誌、編輯器設定和 Godot 使用者資料都在 `.godot-tools/runtime/`。`serve` 在終端前景常駐，結束時按 Ctrl+C。兩種啟動均使用 Windows 無視窗與低於一般優先權，並限制 30 FPS。

MCP 用戶端使用 Streamable HTTP，URL 為 `http://127.0.0.1:16505/mcp`。啟動 `serve` 後再載入用戶端設定。啟動器以 Windows 的 loopback 埠獨佔檢查避免與既有服務衝突。此服務給可信任的本機用戶端使用。

完整 addon 已安裝。headless 開發模式登錄 23 項原生工具。

- 專案與場景用 `get_project_info`、`list_project_scenes`、`get_current_scene`、`get_scene_tree`、`create_scene`、`open_scene`、`save_scene`。`open_scene` 的 `allow_ui_focus=true` 允許切換 headless editor 裡的作用中場景。
- 節點用 `list_nodes`、`get_node_properties`、`create_node`、`rename_node`、`move_node`、`duplicate_node`、`update_node_property`。
- GDScript 用 `list_project_scripts`、`create_script`、`read_script`、`modify_script`、`analyze_script`、`attach_script`。
- 資源用 `list_project_resources`、`get_resource_dependencies`、`create_resource`。`create_resource` 可指定類型和屬性並寫出完整資源檔，已有同名檔時會覆寫，編輯同名檔前先核對原資料。

本地修補將 HTTP 綁定 `127.0.0.1`，只提供 `/mcp` 並拒絕帶 `Origin` 的請求。headless 啟動略過編輯器面板與自動掛載 runtime probe，並驗證 Godot `user://` 位置。工具提供的明確檔案參數使用 `res://`，支援既有子目錄，會拒絕目錄跳轉、連結元件與 addon 自身路徑。另移除上游 `create_scene` 把根節點設為自己 owner 的動作。修補實體位於 [mcp-native.py](mcp-native.py)。

請使用可信任的本機用戶端、場景、GDScript 與資源。Godot 可以載入及執行資產內的程式碼，這套接入層沒有作業系統沙箱。開視窗、桌面輸入、螢幕擷取、程序啟動和執行任意編輯器腳本的原生工具留在 addon 來源中。

正式 Godot 專案就位後，使用 `prepare --project <repo 內現有 Godot 專案路徑>` 安裝 addon，將 `res://addons/godot_mcp/plugin.cfg` 加入該專案 `project.godot` 中 `[editor_plugins]` 的 `enabled` 陣列，再用同一路徑執行 `serve --project <路徑>`。`prepare` 保留已有 `project.godot`，重建此工具管理的 addon 檔。煙測固定指向隔離專案。

來源固定在 `eef4807190e7765e69d59c9e707d0ba170f6770d`。 [Godot-MCP-Native 原始碼](https://github.com/yurineko73/Godot-MCP-Native/tree/eef4807190e7765e69d59c9e707d0ba170f6770d)
