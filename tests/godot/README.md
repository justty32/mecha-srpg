# Godot 原生驗證

在 repo 根執行 `python -IB scripts/godot/headless.py`，預設跑 core 與 content。Windows console Godot 全程 headless，user data、暫存、log 與逐次退出證據都在 `.godot-tools/foundation`。每次僅一個測試工作負載；長套件依既有自然案例旗標分片，完成段落不因後段逾時重跑。

共用 runner 載入提供 `run(t)` 的 suite，例如：

```powershell
python -IB scripts/godot/headless.py --timeout 60 -- res://tests/godot/core/collation/suite.gd
```

自行繼承 SceneTree 的 runner 必須指定 `--script`，例如：

```powershell
python -IB scripts/godot/headless.py --timeout 60 --script res://tests/godot/ui/async_runner.gd
```

`--` 後是傳給 Godot 測試的參數；不能把 SceneTree runner 當作共用 suite。各領域的案例旗標與 API 見 [rules](../../game/rules/README.md)、[AI](../../game/ai/README.md)、[sim](../../game/sim/README.md)、[ops](../../game/ops/README.md)、[UI](../../game/ui/README.md)。底層資料語義見 [core](../../game/core/README.md)。完整覆蓋狀態保存在各遷移交接，入口存在不代表整套已綠。

正反控制使用 `python -IB scripts/godot/headless.py -- --self-test` 與 `-- --self-test-fail`；後者預期退出 1。監督器同時記錄 engine exit、effective exit、timeout、實際參數與 log。輸出先去除 ANSI 顏色；即使引擎退出 0，SCRIPT ERROR／ERROR、明確 ObjectDB／resources 未釋放警告或缺 RESULT 仍判失敗，一般 warning 保留。純 Python 正反檢查為 `python -IB tests/godot/test_headless_output.py`。ANSI／獨立 leak warning 閘門是本輪後補；此前的「無 leak」依逐份原 log 人工核讀，不冒稱舊 runner 已自動擋住。逾時只回收自有程序樹。

專案已有正式主場景、字型與資源。首次取得完整專案或新增需匯入資產時，使用 `python -IB scripts/godot/export.py --import-only`，全程 headless；已配置 `.gdignore` 排除非遊戲目錄。一般純 GDScript suite 不需每次重做根 import。匯出與成品驗證另由 export wrapper 執行，不能以 editor 內成功代替成品成功。

原生測試讀取已保存向量與 [原生 fixture](fixtures/README.md)，不需要 Node 執行遊戲邏輯。`source_baseline.py`、`battle_baseline.py` 及各 oracle producer 只在遷移時重現舊 TS 來源；需既有 Node 24、單一低優先權負載與 repo 內暫存，保留來源 SHA、實際 exit、原失敗與未完成案例。原黃金不得改寫。
