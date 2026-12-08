# 營運 UI 有界交接

父 `/root/godot_ui` 已於本輪承接後續產品修正、動態 gate 與48案判讀；本子線依父指示停止負載並釋席，不代表營運驗收完成。沒有 live 程序或未 collect 的 session。產品與測試快照 SHA 已抽到 [product-sha.json](product-sha.json)（52檔，含export import自動產生的25個uid sidecar）；之後修改請由父維護。

## 立即入口

先向 battle 排程，只跑以下一項，不能平行。底層日期 raw JSON membership 已由 ops owner 正式修正且54/0 exit0，候選恢復 `[280,490]`；原 `empty named lord tide candidates` 現可重驗，但尚無 fullbase seed3 新證據。

```powershell
python -IB scripts/godot/headless.py --timeout 120 --script res://tests/godot/ui/ops/run.gd
```

依 OPS_STAGE compile / view-units / content / campaign / scene 找首差；wrapper 會保存 log、PID、退出碼與 timeout。不可只看 engine exit0，需 RESULT 與無 SCRIPT ERROR。最新已跑結果35/1是修日期前的 Start 拒絕，不是場景驗收。

第二段請另向 battle 申請有界預算後執行，建議先240秒，依實際進度決定，不自動重試：

```powershell
python -IB scripts/godot/headless.py --timeout 240 --script res://tests/godot/ui/ops/campaign_run.gd
```

此段尚未跑。它用真 Button/Control、正式 begin/commands/session/replay，包含 auto 與互動全 campaign hash；失配會印 CAMPAIGN_FIRST_DIFF，禁止以改黃金或縮斷言消紅。到點就記停點、回 battle；不要在同一槽擅接下一項。

## API 與最新修正

完整 API 見 [README](../../../../../game/ui/ops/README.md)。固定頁 `scenes/ops/page.tscn`，入樹前 configure(context)，refresh/handle_key/route_requested，close/dispose 冪等。Controller.create / from_save 回 Result，state/snapshot 回深複本，UI action 由 dispatch 或 page.send；`_ctx`/`_execute` 是內部，不能當公開原狀態出口。

內嵌 battle 只吃正式外來 session，不覆寫 shell standalone battle。完成 signal 啟用返回，complete_battle 只重送原命令一次；結果含完整 events、營運 RNG/effectCounter，報告讀 before 後才釋 cache。未知 callback 預設 retain。

import自然終局 exit0（61.39s）後僅改兩個邊界，尚未動態重跑：world/travel 的 cell 等值全部改 Grid.cell_key；_replace 與 keep_before 的 same-identity 複製失敗不把 retain 提升 owned。ownership.gd 已補未知 callback 真工作 state/ctx、retain→default/keep_before Clone 拒絕與 close 保留反例。

## 真缺口

原48案目前42 pending、4 partial、2 unit-pass。純 Rows/Overlay/anchor/鍵衝突已過；正式 controller 開局後的快照、場景按鈕/InputEvent、1280/960/360、所有權反例、戰役出戰與存讀尚未執行到。不要把 script instantiate 或真測試程式存在當通過。

World小圖已實作、source位置點圖改正式格圖；原快取效能/全圖點擊/原生歷史焦點/鼠觸拖曳仍需逐案例判讀，部分倚賴父 shared grid gate。所有人眼觀感、字形及實體觸控仍未驗。沒有改底層/共享/shell/project/runner/src/test/content/黃金，沒有 commit/push/刪檔/網路/GUI。

以後點名 `rg`、tabledb 與經 battle 排程的 headless.py。父統合 code-map、總表與最終 wf-lint；此處不再另開子線或負載。
