# Godot MCP Native

Windows 本機開發使用根目錄的 `Godot_v4.7.2-stable_win64_console.exe` 與 Python。從 repo 根目錄執行：

```powershell
python -IB scripts/godot/mcp-native.py prepare
python -IB scripts/godot/mcp-native.py smoke
python -IB scripts/godot/mcp-native.py serve
```

`prepare` 只使用已快取的`.godot-tools/mcp-source/upstream.zip`，強制驗證固定SHA-256，再把完整MIT addon安裝到選定project；不自動下載。缺cache時先告知項目、來源與用途，依當次已授範圍取得；本工具不自動下載。預設project仍為隔離`.godot-tools/mcp-project/`。預設`smoke`會啟headless editor、寫入隔離專案的`mcp-smoke-*`測試檔並驗證，之後Godot自行退出；日誌、編輯器設定與userdata均在`.godot-tools/runtime/`。`serve`前景常駐，Ctrl+C只回收本次自有程序樹。啟動皆無視窗、低priority、最多2個CPU及30 FPS。

MCP 用戶端使用 Streamable HTTP，URL 為 `http://127.0.0.1:16505/mcp`。啟動 `serve` 後再載入用戶端設定。啟動器以 Windows 的 loopback 埠獨佔檢查避免與既有服務衝突。此服務給可信任的本機用戶端使用。

完整 addon 已安裝。headless 開發模式登錄 23 項原生工具。

- 專案與場景用 `get_project_info`、`list_project_scenes`、`get_current_scene`、`get_scene_tree`、`create_scene`、`open_scene`、`save_scene`。`open_scene` 的 `allow_ui_focus=true` 允許切換 headless editor 裡的作用中場景。
- 節點用 `list_nodes`、`get_node_properties`、`create_node`、`rename_node`、`move_node`、`duplicate_node`、`update_node_property`。
- GDScript 用 `list_project_scripts`、`create_script`、`read_script`、`modify_script`、`analyze_script`、`attach_script`。
- 資源用 `list_project_resources`、`get_resource_dependencies`、`create_resource`。`create_resource` 可指定類型和屬性並寫出完整資源檔，已有同名檔時會覆寫，編輯同名檔前先核對原資料。

本地修補將HTTP綁定`127.0.0.1`，只提供`/mcp`並拒絕`Origin`。addon只有明確`--mcp-server`才初始化及驗repo-local `user://`，普通editor/import維持inert；不掛runtime probe或建立editor面板，exit僅清自己的metadata與工具。明確檔案參數限`res://`，拒跳轉、連結元件及addon自身路徑；另移除上游create_scene self-owner。入口見[mcp-native.py](mcp-native.py)，adapter/provision/smoke按責任位於[mcp_native](mcp_native/)。本輪根project只讀smoke已實跑：initialize/list23、精確root project_path、列scene/scripts與讀遊戲腳本通過，PID4524自然exit0且listener釋放；證據`.godot-tools/runtime/mcp-console-1796714357236100100.json`。普通editor/export相容沿用無opt-in的export成功證據；沒有以prepare或sandbox冒根project成功。

請使用可信任的本機用戶端、場景、GDScript 與資源。Godot 可以載入及執行資產內的程式碼，這套接入層沒有作業系統沙箱。開視窗、桌面輸入、螢幕擷取、程序啟動和執行任意編輯器腳本的原生工具留在 addon 來源中。

真專案使用`prepare --project .`安裝addon，由project owner將`res://addons/godot_mcp/plugin.cfg`加入`project.godot`的`[editor_plugins] enabled`，再`serve --project .`。prepare保留已有project.godot。`smoke --project . --read-only`只驗initialize/list、實際project_path、列場景/腳本及讀取遊戲腳本，不建立煙測資源；自訂project的smoke一律只讀。預設sandbox smoke與root只讀smoke為不同證據。

遊玩MCP另用[game-mcp.py](game-mcp.py)，參見[遊玩API](../../game/mcp/README.md)。正式headless CLI用[game-tools.py](game-tools.py)：`python -IB scripts/godot/game-tools.py -- check-content content/base`；支援`--godot`、`--project`、`--timeout`與`--quiet`，validator資料根放verb後。stdout保原工具資料，actual exit/timeout/engine錯誤決定成功，證據與診斷走stderr；不用測試專用RESULT gate。完整verbs與仍待驗項見[tools README](../../game/tools/README.md)。

來源固定在 `eef4807190e7765e69d59c9e707d0ba170f6770d`。 [Godot-MCP-Native 原始碼](https://github.com/yurineko73/Godot-MCP-Native/tree/eef4807190e7765e69d59c9e707d0ba170f6770d)

cache SHA-256：`bf896c7c76445314b9baf8d91150f416aedf85cd7df134c3ca8dd0e6931b99b2`；保留上游MIT LICENSE。根addon由此固定來源及明確adapter重建。

上游原文逐byte保留於reference：[README](../../reference/godot-mcp-native/README.md)、[中文README](../../reference/godot-mcp-native/README.zh.md)、[MIT LICENSE](../../reference/godot-mcp-native/LICENSE)，來源仍為上述固定revision／archive SHA；addon內原文也保留本地。reference副本未拆寫，屬外部vendor文件。

平台驗證：game-mcp、mcp-native及fuzz的Python程序／Win32 Job gate目前限Windows實證。game-tools具有`--godot`及POSIX affinity／kill分支，可選repo內Linux binary，但Linux／WSL尚未實跑，fuzz supervision仍需Win32 Job。Linux pure-GDScript CI只能代表其實跑的GD項目，不能取代真stdio／loopback／Windows argv／Job deadline驗證；未支援或未驗項必須保留此狀態。必要入口與目前證據見[runtime gates](../../wf/workflows/dispatch/handoffs/godot-runtime-tools/runtime-gates.json)。
