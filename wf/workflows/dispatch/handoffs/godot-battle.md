# 任務：整合原生Godot戰鬥第二階段

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀wf路由、feature-dev/refactor/testing/dev-env/dispatch/resources/team-model/common規矩、Godot兩技能與遷移spec/plan。

## 背景與唯一目標

接續3b07a37a，把rules、AI、sim完整行為移植為原生GDScript；本線只負責phase2整合與全隊重負載序列排程，完整遊戲替換仍由root管理。

## 範圍

只做game/rules、game/ai、game/sim的三子線管理、對應tests/oracles及runner與battle_baseline.py、自己的交接附件、共享CLAIMS/SESSION/code-map/遷移狀態整合。root另授權game/platform/content_files.gd抽parse_json、core/js_json與canonical_json局部memo、clone_state純資料clone_value、相應core/content測試與headless.py證據sidecar。共同測試值codec落tests/godot/oracles/value_codec.mjs、tests/godot/value_codec.gd，ops-foundation實作已交回本線，不作產品序列化器。
追加專授：game/core/js_value.gd 的 SameValueZero/includes 與集中 core 測試、獨立 Node 向量及 API 文件由本線獨占，ops 消費者由 ops owner 修改。
追加專授：共用NumberText由sim單一owner實作，本線管API/docs；本線修core三處已證實的maxsafe浮點字面，並在tests/godot/core/literals/與tests/godot/oracles/core/作有界源碼浮點字面bits對照，只修確證差異。
不做：src/content/schemas/test/e2e任何修改，不改平衡/id/原黃金、不寫game/ops（由ops領導負責）、不做UI/CI/發行。件數 gate：超過260新檔先回報root；容量 gate：超過11MB先回報。每檔小於1,000,000bytes，程式按責任不超過300行。

## 必用工具

| 工具 | 用途 |
|---|---|
| `python -B wf/tools/brief_lint.py` | 派線前strict |
| `python -B wf/tools/tabledb.py` | 覆蓋表與狀態 |
| `python -IB scripts/godot/headless.py` | 唯一序列headless排程 |
| `python -IB tests/godot/battle_baseline.py` | 原TS基準、來源雜湊與repo-local副本 |

## 資源與禁區

**可跑 godot headless 線**：所有Godot只用Windows console --headless；常規測試不根editor import，root後續已專授export線經本線排程作有界headless根import／export。全隊一個Node/npm/Godot workload、低priority；暫存/AppData/cache都repo-local。不建repo外lock，不碰使用者服務。禁止GUI/鍵鼠/螢幕、上網、安裝、刪檔、commit/push。任何停止只針對持有的自有PID樹，不Ctrl+C/群殺。全庫wf-lint最後由root一次。子代理上限3個，普通工作Sol；本線不再派額外子線。

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-battle/REPORT.md`（WSL同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-battle/REPORT.md`），包含五項驗收證據與未完成限制。API見[接縫](godot-battle/contract.md)。

## 驗收（固定5條）

1. 原rules/AI/sim必要基準有實際exit與source manifest，舊紅燈明列不刪案例。
2. 完整舊測試→新測項覆蓋表與六黃金逐狀態事件對照綠。
3. query/preview/legal不改狀態不耗RNG，save/load/replay續跑等價含特殊值。
4. 全AI及手動session headless可完成，原內容不變且無TS/Node執行依賴。
5. API/code-map/REPORT/驗證指令齊，每檔小於1MB，無自有殘留程序。
