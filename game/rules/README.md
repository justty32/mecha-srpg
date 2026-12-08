# 戰鬥規則

其他遊戲模組以 `preload("res://game/rules/index.gd")` 使用規則層。入口接受 `{db, s}`，函式名稱使用 snake_case，戰鬥資料保留 camelCase。建立、開局、提交與預覽分別從 `create_battle`、`start_battle`、`try_command` 和 `preview_command` 進入。查詢可由 `current_actor`、`abilities_of`、`check_ability`、`movement_budget`、`reachable`、`part_hit_info`、`inspect_defense` 或 `battle_result` 等入口呼叫。

`create_battle` 和 `start_battle` 成功時回 core Result。查詢成功時回傳原值，沒有行動者、戰果或可用對象時回 `null`。`try_command` 成功攜帶 `events`，命令拒絕攜帶 `rejection`。運算與資料失敗為 `{ok: false, error}`，呼叫端以 `State.failed` 或等價判斷停止。戰場拾取沿用原先在複製狀態上預演的政策，失效效果在真實扣費之前回 `bad-target / invalid-object-effect`。

規則入口首次涉及作用器時依序登記動詞、命令及信號。信號依 order 與 key 執行，相同 key 覆蓋。鉤子派送以 pending 標記延後安裝，新效果在最外層派送結束後依加入順序處理。單向依賴用明確 preload，會回到呼叫端的依賴透過執行期 load，避免解析循環。預覽在複製戰鬥狀態上執行，包含事件與 RNG。查詢使用的怪物合成資料快取以 ContentDB 弱引用隔離。

平行工作開始前由呼叫端在主執行緒初始化預設 hooks。回合與結算的同步重入狀態依呼叫執行緒隔離，完成時回收。模組和怪獸顯示資料在鎖外載入或建構，快取在發布時保留第一個已發布值。

背景 session 透過 [hooks](hooks.gd) 的 `capture_native_snapshot()` 取得 core Result；只有目前動詞／命令／信號三表與正式註冊完成時的原生表一致才成功。worker 以 `install_native_snapshot(payload)` 安裝自己的容器，結束時必須 `clear_thread_snapshot()`；重複安裝與自訂回呼表明確拒絕。全域註冊仍立即作用於原同步呼叫，但不修改已安裝的 worker 表。`has_native_registry()` 供 async 提交及回放前確認主線仍使用原生規則，不複製表。短鎖只保護取值／發布，實際回呼始終在鎖外執行。

驗證套件為 [rules suite](../../tests/godot/rules/suite.gd)，原測案以 [source oracle](../../tests/godot/rules/source-oracle.mjs) 產生 gzip 分片。測試對照每個記錄呼叫的完整結果與狀態，差異會列出第一個欄位路徑。自訂信號的回呼順序、容器引用身分與錯誤短路另在 [native edges](../../tests/godot/rules/native_edges.gd) 驗證。

## 重現驗證

原始 oracle 由序列 Node 24 執行 `node tests/godot/rules/source-oracle.mjs` 產製。程式在記錄期間讀取原測檔並替規則呼叫加上追蹤，輸出足以獨立重演的測案狀態與定義。共用測試 codec 保留 own undefined、非有限數、負零與別名，並以 little-endian binary64 傳輸非安全整數範圍或含小數的有限值。壓縮 JSON 內的數字 token 僅有安全整數。Godot 套件只讀取已產製分片。可用 `--batch src/rules/aim.test.ts src/rules/attack.test.ts` 指定尚未完成的來源檔，該批次共用一份底包指紋。

- `python -IB scripts/godot/headless.py res://tests/godot/rules/suite.gd` 執行全套規則驗證。
- `python -IB scripts/godot/headless.py -- res://tests/godot/rules/suite.gd --rules-oracle=state,native` 執行指定分片與本機補驗。
- `python -IB scripts/godot/headless.py res://tests/godot/rules/oracle_negative.gd` 注入一項錯誤期望，預期退出 1 並印出首差。
