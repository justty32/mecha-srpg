# testing — 跑測試 / 驗證

[WORKFLOWS](../WORKFLOWS.md)｜[INDEX](../INDEX.md)

遊戲以 Godot headless 驗證；純邏輯、真實 Control 場景與輸入路由分層檢查。原生實作已落地，但完整遷移的對照與發行 gate 尚未全部完成，不能把歷史 Node 綠燈或部分 suite 當作本次全套通過。

**何時用**：修改後驗證、使用者要求跑測試、重構前建立基準。
**何時不用**：缺環境／不知入口 → [dev-env](dev-env.md)；失敗需定位 → [investigation](investigation.md)。

## Done when

- [驗證表](testing-checks.json) 中本次適用的檢查實際與有效退出碼皆為 0，必要原始斷言均已覆蓋。
- 完整替換還須滿足 [遷移契約](planning/specs/godot-migration.md)；未跑、逾時、環境未驗及已知失敗逐項明列。
- 需要實機、目視或手感的項目記到 [WAIT_USER](../WAIT_USER.md)，不擅稱通過；UI 追加美化依使用者裁示延後，不阻塞技術遷移。

## 驗證入口

2026-12-08 本輪依使用者限時裁示只跑變更必要的檢查，不為補歷史數量重跑全套或新增稽核。未完成的原測例與整合門檻繼續明列，不能因此宣稱整體遷移已通過；完整套件另由 root 明確排程。

[testing-checks.json](testing-checks.json) 保留 12 類驗證與原生入口。欄位為 `驗證`、`指令`、`誰跑`；命令存在不等於已驗通過，當輪證據看各 owner 報告及 [session 狀態](../SESSION-LOG.md)。

共用 runner：`python -IB scripts/godot/headless.py`；領域 suite 作使用者參數，例如 `python -IB scripts/godot/headless.py -- res://tests/godot/rules/suite.gd`。自有 SceneTree runner 使用 `--script`，例如 `python -IB scripts/godot/headless.py --script res://tests/godot/ui/app_suite.gd`。詳見 [原生測試入口](../../tests/godot/README.md)；不得把所有腳本都當成同一種 runner。

所有負載序列、低優先權、worker pool 2，先由本輪排程 owner 分配；不搶既有 Node／Godot 程序。輸出、暫存、user data 均在 repo。Godot 出現 `SCRIPT ERROR`／`ERROR` 或缺少必要結果標記，即使引擎回 0 也不能算成功；逾時要保留實際退出、有效退出與未完成案例。

共用本機入口為 `python -IB scripts/godot/export/ci.py --godot EXE --project PATH --import-only`；`--test-only` 預設 `--profile release`，執行 13 項必要階段；明確排程完整嚴格回歸才加 `--profile full`（66 項，保留原完整門檻）。兩者不下載或匯出，分別要求唯一 `NATIVE_IMPORT_RESULT`／`NATIVE_TESTS_RESULT` JSON 的 `ok:true` 及實際退出 0，marker 另帶 `profile`／`stageCount`；階段唯一來源見 [原生階段表](../../scripts/godot/export/native-stages.json)。

## 測試分類

- `fast`：受影響領域的原生單元／來源邊界檢查，小改只跑必要範圍。
- `contract`：跨元件 CLI／process、MCP、存檔／重播與真場景輸入路由。
- `full`：完整適用 suite、原測例映射與發行驗證；整合者收件後執行，不讓每條線重跑。
- `external`：實機、目視、帳號或外部服務；不能由 headless 證明的交給使用者。

改 `game/ui/` 須驗真正場景與訊號／輸入，不只測 controller。原 19 個 Playwright 案例的行為須逐一映射至原生案例；瀏覽器特有 URL、PWA 與 Web threads 另驗實際 headless Web。Windows 最終啟動須真 controller／session 與背景 AI 完成並接收；三幀無錯只算基本啟動。發行命令與界線在 [release](../../scripts/godot/export/README.md)。

## 行為與黃金

遷移不改玩法：對照完整狀態、事件、RNG、資料鍵缺省及容器引用關係，差異先定位，不能重錄 expected 掩蓋。原生已提交向量可離線執行；Node 只供選用的歷史來源重現，不在原生預設測試／CI 依賴鏈內。舊 `src/`、`test/` 等資料清理前，原生仍用的 fixture 必須複製核 SHA 並改引用。

改勢力營運或世界內容的行為時，仍須在同一 commit 重錄黃金並解釋原因（[既有裁決](decisions/2026-11-05-golden-a3407d97.md)）；純遷移應保留原 hash，不以此規矩合理化差異。來源全套歷史數量不作本次驗收數；舊命令保存在 [遷移對照紀錄](../../tests/godot/migration/godot-cutover/legacy-checks.json)，不是現行執行要求。

## 綠燈不等於有檢查

新增或修改 validator 時，先證明合法輸入回 0、應擋輸入回非 0；缺少正反證據的綠燈不算有效檢查。搬檔後確認檢查器仍涵蓋目標，不能因路徑消失而恆真通過（[搬移規範](refactor/moving-things.md)）。數字、字型 shaping 與邊界檢查可 headless 驗，不能據此宣稱畫風、截斷或觸控手感已經人眼驗過。

## 交接

- 綠燈後回 [feature-dev](feature-dev/README.md) 完成 code map、文件與提交。
- 全庫 `bash wf/tools/wf-lint.sh --strict .` 由 root 最後整合執行一次；子線只做自己範圍的局部檢查。
- 同一紅燈再次出現 → [gotchas](common/gotchas.md)。
