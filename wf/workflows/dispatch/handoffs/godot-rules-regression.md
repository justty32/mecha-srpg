# 任務：完整原生 rules 差分回歸

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`、wf/WORKFLOWS.md 與適用 common/user、conventions、code-map、testing、refactor、dev-env、resources、dispatch、team-model；親讀兩個已安裝 godot-gdscript 與 godot-gdscript-headless-testing SKILL.md。再讀 game/core/README.md、data-contract.md、game/rules/README.md、本輪 rules 原 REPORT/NEXT、遷移 spec/plan。資料表用 tabledb 選讀，不整份展開。

## 目標與現況

root 明確授權復用原 rules 工一席。保留所有原測項，完成173個原 rules 案對原生呼叫結果、state、events、RNG及身份圖的逐步對照。現169/173已錄製 current codec來源，僅perf4案未錄；native僅60/173已證實，不能把錄製等同移植驗收。舊黃金與src/test唯讀。

既有 native證據 .godot-tools/foundation/headless-20261208-114724-411656700.log（43案）與120332-879251900.log（17案）。最新169來源由父線update_coverage.py --plan加兩個verified-log更新；各新來源實際退出0/sourcehash未變。其餘真命令與當前狀態見父REPORT及現有coverage表。

## 範圍與互斥

件數gate：100檔；容量gate：4MB。不做：產品規則改動、其他領域修改、原TS或黃金重錄、共享runner與全庫lint。

獨佔 `tests/godot/rules/`、`tests/godot/oracles/rules/`、既有 godot-rules 交接附件內的 coverage/source-plan等驗證資料，及自身 `wf/workflows/dispatch/handoffs/godot-rules-regression/`。不要改既有父線REPORT或其他代理領地。game/rules全部先唯讀；任何產品首差回報精確path、原source行與原因，由父線授單檔後才改。

父線持有 game/rules/hooks.gd、hooks_snapshot.gd、game/ai及game/sim存讀；async工持session/plan/job，不能碰。共享value_codec、runner、CLAIMS/SESSION/code-map/plan都唯讀。父線新 tests/godot/rules/hooks_snapshot.gd 已45/0含舊threadcache，交接後由你持測試但不得放寬其斷言。

既有rules容量gate100檔/4MB；目前79檔643459bytes（不含Godot生成.uid/.import），仍以全部本線產品/測試/oracle合計監控。每檔<1,000,000bytes、程式≤300行；超限先報，不合併大檔避件數。

## 必用工具

| 工具 | 用途 |
|---|---|
| rg | 找原測項、API與首差 |
| python -B wf/tools/tabledb.py | 選讀／更新wf-table覆蓋資料 |
| python -B wf/tools/brief_lint.py | 只驗本交接strict |
| scripts/godot/headless.py | 提交精確命令給父線排程，不自行啟動 |
| tests/godot/battle_baseline.py | 原source oracle用既有nativeNode監督器，先申請槽 |
| git diff --check | 僅本領地差異檢查 |

## 驗證

按自然source檔／oracle分片驗，reference DB可在同程序復用；優先尚未native的battlefield/conduct/contribs等。逐片保BEGIN/END、實際exit、失敗path與RNG位置；timeout保完整片checkpoint，下一槽從未完邊界續，不重跑已綠長片。缺oracle明確失敗，不能跳過。

所有Node/npm/Godot仍由父線唯一發槽。當前CPU有其他repo負載，不碰他們；有界功能驗證可做，原硬效能門檻則保實際scope/條件，不拿爭用wall推產品慢或放寬expected。perf4先靜讀實際assert與寫入副作用，再提出最小錄製命令。

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-rules-regression/REPORT.md`（WSL同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-rules-regression/REPORT.md`），含source→native覆蓋、精確命令、首差與已授產品修正、pending與資源數。保留原失敗歷史。完成專屬修改可handoff父續排，未跑不宣綠。

## 資源與禁區

**可寫程式碼線**：復用 `/root/godot_battle/rules`（Sol），子代理上限0。只headless、低priority、最多2threads、暫存/AppData/cache全repo .godot-tools。無授槽不啟重負載；已yield/session仍live不能重啟或當交還。停止只由持有者核實自身PID樹。

禁止全庫wf-lint、GUI/鍵鼠/截圖、網路、安裝、repo外寫入、刪既有檔、commit/push、改index及外部設定。原src/content/schemas/test/e2e唯讀，不改平衡/id與原golden。

## 驗收（固定5條）

1. 173來源案例有真映射，原assert/來源hash保留；錄製與native驗證分開計。
2. 每個必要native差分完整state/event/RNG/return/身份圖通過，或具體列未完／首差，不能只比末態hash。
3. 原native supplements及shared codec負例保持，產品修正只能父線單檔授權後作。
4. 失敗與timeout真退出、自然片段續跑、無自有殘留程序，CPU/mem節制。
5. REPORT/coverage/精確重現齊，局部strict/diff-check與大小行數符合gate。
