# 任務：接上營運原有 localeCompare

先讀：C:/code/mine/mecha-srpg/AGENTS.md、wf/WORKFLOWS.md 與開場 SESSION/WAIT/inbox、common/user/working/conventions/code-map/data-files、dev-env/testing/resources/dispatch/team-model及適用下層；親讀 godot-gdscript/headless-testing 技能、game/core/data-contract.md 與 migration spec/plan。若本 session 已親讀則確認新訊息與本 brief，不以領導摘要代替未讀規矩。

## 背景與唯一目標

原 src/ops 有39處 localeCompare，必須精確接到已建立的共用 collation，不能沿用碼點序或把所有 sort() 換掉。來源盤點為 wf/workflows/dispatch/handoffs/godot-collation/calls.json；用 tabledb 取 ops 子集。先靜態核原 comparator 的數字主鍵、字串次鍵、同值穩定順序，等 godot_collation 正式放行 API 後才改產品。先直接與該 owner 協調，不自行建立比較器。

## 範圍

授權 game/ops 中來源39處 localeCompare對應的 comparator 與必要純排序helper、tests/godot/ops/collation/、本線 handoff附件。以下檔案由父線獨佔，只提交具體callsite/建議改法供父線套用：state/clock.gd、state/omens.gd、world/move_daily.gd、world/encounter_choice.gd、sim/health.gd、sim/policy_units.gd。不做：其他行為、src/content/schemas/test/e2e、core、共享runner、SESSION/CLAIMS/code-map；UI兩處交UI owner。件數 gate：10新檔；容量 gate：1 MB。每檔<1,000,000bytes，程式<=300行；不降低完整功能以過gate。

## 必用工具

| 工具 | 用途 |
|---|---|
| rg | 原始callsite與對應實作 |
| python -B wf/tools/tabledb.py | 逐點映射 |
| python -B wf/tools/brief_lint.py | 本brief strict檢查 |
| git diff --check | 限定範圍空白 |

可跑 godot headless 線，但所有Node/npm/Godot只能向父線申請，再由godot_battle唯一排程。先做好靜態工作，不為等待slot占席；需要短驗時給精確命令與預算。

## 資源與禁區

可跑 godot headless 線，唯一排程由godot_battle發放。共用stable_sort(items,less)由collation owner實作，凍結後消費，不各自造穩定排序器。

全程繁中、只改repo、無網路/GUI/安裝/刪檔/commit/push。所有暫存/log/cache/userdata僅.gitignored .godot-tools/；禁止repo外鎖及Ctrl+C/群殺。子代理上限0，不全庫wf-lint。import/export窗口全GD/resources freeze，遵守父線通知；首個只讀盤點可立即做。

共用 API 為 res://game/core/collation/collation.gd 的 default_compare(a,b) 與 en_numeric_compare(a,b)，回-1/0/1；正式放行以godot_collation訊息為準。預設locale來源目前Windows Node24 zh-TW，numeric只套text/names原en numeric位點。不得改原裸.sort()之UTF16排序。Godot sort_custom不保stable，真正comparator=0時保來源原index；不得擅自另加ID tie-break改原順序。需要共用stable sort helper先向父線提具體路徑，由父線協調單一owner。

## 交付

REPORT直接寫檔至 C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops-collation/REPORT.md（同實體 /mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ops-collation/REPORT.md）；逐39點映射/改動/未改原因/測試狀態走wf-table/1 JSON。原生agent訊息回進度；未完成不可宣DONE。任務完成或只剩排程時精確handoff給父線並釋放席位。

## 驗收（固定4條）

1. 來源39個comparator逐項映射，保原數字主鍵與stable tie，不機械改裸sort。
2. 共用helper取得正式放行，消費點測試有實際headless退出碼；未跑明說。
3. REPORT分清共享helper證據與消費點證據，留全部未完成與限制。
4. 限定git diff --check與檔案gate通過，無自有殘留程序，不commit/push。
