# 任務：移植遊戲MCP與剩餘headless工具

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀wf路由的feature-dev/testing/dev-env/dispatch/resources/team-model/common規矩、遷移spec/plan與Godot GDScript/headless-testing技能。子工同樣親讀。

## 背景與唯一目標

完成原遊戲MCP與fuzz/content量測工具的原生GDScript替換。已備Godot MCP Native是開發外掛，不能拿它替代battle/campaign遊玩協定。根本遊戲邏輯仍由battle/ops線維護，不建立Node runtime橋接。

## 範圍

可寫 `game/mcp/`、`game/tools/`、`tests/godot/mcp/`、`tests/godot/tools/`、`tests/godot/oracles/mcp/`、`tests/godot/oracles/tools/`、`tests/godot/tools_baseline.py`、`scripts/godot/game-mcp.py`、本線及godot-runtime-tools-*交接附件。原src/mcp、test/fuzz、scripts/content與其測試只讀。game/sim CLI/probe和game/ops/sim CLI/health已由各owner移植，你只整合入口，問題回原owner，不重複移植。wf管理工具維持原Python/shell，不改遊戲內容或goldens。

不做：既有game/core/content/platform/rules/ai/sim/ops/ui、project.godot、共享runner、.mcp.json/.codex設定、CI或頂層文件的修改；需接線提供明確patch需求給root/owner。件數gate 140檔，容量gate 6MB，任一超過先回報。單檔<1,000,000bytes、程式按責任<=300行，大表用tabledb。

## 接縫與行為

保持原MCP協定版本、JSON-RPC error/id/notification/batch、tools/list/schema/call與工具資料形狀；stdout只協定，診斷走stderr，不能把Godot啟動banner混進回應。server自己維持battle/campaign sessions，正式命令走共用session/API；預覽和查詢不耗RNG。關閉session/錯誤時按原owner契約釋放快取，不能丟外部仍持有的state。

原socket CLI屬平台傳輸層，可改為文件清楚的repo-local/loopback替代，但要保留serve/list/call能力、無外網bind，錯誤與exit非零可測。優先直接GDScript實作，Python只允程序/stdio傳輸包裝，不搬玩法到Python。先盤點Godot stdin/EOF與Windows行為再定接線，不用不明外部服務。

原ui_screenshot依賴Chromium/Vite，不能照搬；本session禁止截圖/GUI，不可呼叫原工具做基準或聲稱驗過圖片。先報原工具契約與Godot headless限制、可行保留方式給root裁示；不可偷換空白PNG或把資料報表冒稱畫面。其他MCP與工具可先完成，不因這個平台差異停工。

## 必用工具

| 工具 | 用途 |
|---|---|
| `python -B wf/tools/brief_lint.py` | 子線brief strict |
| `python -B wf/tools/tabledb.py` | 覆蓋清單與交接表 |
| `python -IB scripts/godot/headless.py` | 向battle排程的原生測試 |

## 資源與禁區

**可跑 godot headless 線**：所有Node/npm/Godot負載先向godot-battle排程，全隊一個、低priority、threads上限2、cache/temp/userdata限repo。只用指定Windows console --headless；不根editor import。不開GUI/鍵鼠/螢幕/截圖、網路、安裝、刪檔、commit/push或repo外修改。不執行原ui.test或會呼叫截圖的來源suite；安全純邏輯source案例可序列跑，排除清單須明列。全庫wf-lint由root最後做。子代理上限2，只有root額外釋slot才可開，否則先自己做有界實作；不另啟外部agent。

## 工作與交付

先列原測試到新測項、實際工具與入口清單及已由別線接管的部分，按MCP protocol/sessions與fuzz/content工具分責。用真正stdio子程序驗init/list/call/invalid/EOF，不能只測handler。fuzz保原決定性、seed重現與不變量，產物限制repo內。REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-runtime-tools/REPORT.md`（同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-runtime-tools/REPORT.md`），含做了什麼/產出/未完成或證據不足/需要決定/以後工具。

## 驗收（固定5條）

1. 原有效案例與新測項完整映射、來源基準真exit，截圖禁測與既存紅燈如實列出。
2. MCP真正程序協定無stdout污染、錯誤/schema/notification/batch/EOF符合來源，無殘留程序。
3. battle/campaign/互動出戰/批次工具走原生正式API，存讀重播與hash對照、查詢純度及session回收有證據。
4. fuzz及剩餘content工具可用、seed重現與正反不變量有效，已有sim/ops CLI不重複移植。
5. README/API/REPORT/接線需求齊、檔案容量合規，沒有Node/TS遊戲執行依賴；任何未支援平台差異明列不假稱完成。
