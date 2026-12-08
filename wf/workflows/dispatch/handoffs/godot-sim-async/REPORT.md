# 原生戰鬥背景規劃交接

## 做了什麼

把同步 session 的陣營準備與 AI 指令記錄抽為共用函式。背景工作以完整戰鬥副本、純資料策略記憶和獨立內容資料庫規劃。主執行緒驗證對應工作、單位、回合、事件位置、嘗試數和 RNG，通過後才接回規劃結果。UI 再逐幀交給原 `step_ai()` 執行真指令、發真事件。同步呼叫端可繼續直接使用原方法。

## 產出

[背景 API 和接手契約](../../../../../game/sim/README.md) 描述 `start_ai_plan()`、`accept_ai_plan(job)`、`has_pending_ai()`、`cancel_ai_plan(job=null)` 和 `close()`。工作提供 `is_done()`、`timings()` 和 `discard()`。工作退出後才能 join，退出前畫面切換的常駐管理者須保留工作，到 `discard()` 回傳 `true` 才可清除。整個應用程式退出要等工作收回。關閉保留戰況、戰果與雜湊可讀。取消在執行命令的邊界檢查，傳入舊工作時不會作廢後續票據。

[背景工作測試](../../../../../tests/godot/sim/async/runner.gd) 有兩組。`boundaries` 核對兩工作上限、完成前接收、過期與重複票據、自訂策略、取消、關閉和工人失敗。`parity` 比較純 AI 及混合人機的每步命令、完整狀態、事件、兩種 RNG、策略和終局，並檢查真規劃期間的 SceneTree heartbeat 和程式內輸入事件。執行由 battle 領導序列安排。

```powershell
python -IB scripts/godot/headless.py --script res://tests/godot/sim/async/runner.gd --timeout 30 -- compile
python -IB scripts/godot/headless.py --script res://tests/godot/sim/async/runner.gd --timeout 60 -- tickets
python -IB scripts/godot/headless.py --script res://tests/godot/sim/async/runner.gd --timeout 120 -- boundaries
python -IB scripts/godot/headless.py --script res://tests/godot/sim/async/runner.gd --timeout 180 -- parity
```

`boundaries` 依序執行 `tickets`、`recovery`、`registry`。這三個名稱也能單獨指定，斷言相同。為了分開驗證邊界與完整資料的工人成本，邊界套件以正式載入器載小戰場所需的原始內容檔及遞移引用。靜態盤點約 56 份、35.6 KB。可用 `--full-base` 跑同一組邊界斷言和原完整資料。`parity` 保留完整 base。runner 印出各階段的 tick、準備耗時和每個背景工作的開始及完成。

## 沒做到或證據不足

首輪本線邊界測試有效 exit 1，`headless-20261208-133827-206339300.log`。`weakref()` 的 Variant 型別推斷造成編譯錯誤，已改成明確宣告 `WeakRef`。第二輪執行到 62 通過／1 失敗，Godot 以 `0xC0000005` 異常退出，`headless-20261208-134030-550216300.log`。測試夾具誤用規則註冊的 null 回傳值復原 handler，並給測試策略的 score 少一個參數。兩處夾具已修、復原排在斷言前，異常退出仍須重驗確認。

第三輪邊界測試在 100 秒時限退出，有效 exit 124，`headless-20261208-134405-219987500.log`。只收到引擎 banner。加入進度後，獨立 `compile` 驗證 2/0、引擎與有效 exit 0、耗時 3.83 秒，`headless-20261208-135009-410329200.log`。完整內容的 `tickets` 已載入內容、建立三個 session 並啟動兩個工作，在首個工作完成標記前觸及 100 秒時限。有效 exit 124，日誌 `headless-20261208-135230-764908400.log`。兩次程序樹均已離場。

縮小內容的 `tickets` 以正式 Loader 通過 56 份原檔，實際 28/0、引擎與有效 exit 0、5.38 秒，`headless-20261208-135742-337039900.log`，無未 join 或洩漏訊息。兩次主執行緒 launch 約 4.28 與 5.56 ms，同步 `preview` 約 6.4 ms，`legal_actions` 約 400 ms，工作在主查詢完成前已退出。此結果證明票據與同步查詢保護，完整資料的準備成本和 heartbeat 待 parity 測試。

同一小內容的 `recovery registry` 執行 42/0、引擎與有效 exit 0、4.47 秒，`headless-20261208-140042-212421300.log`，程序樹已離場，無 SCRIPT ERROR、未 join 或洩漏訊息。涵蓋工人 Result 失敗、取消、關閉、舊票據、規則變更和恢復、自訂 AI 的同步路徑。主執行緒五次 launch 約 3.77 至 6.04 ms。此前 Windows 異常退出在這一輪未重現。

完整 base 的 `parity` 以 3×2 戰場驗兩局至終局，201/0、引擎與有效 exit 0、110.37 秒，`headless-20261208-140145-069284500.log`。純 AI 與混合人機均逐指令核對同步和背景的事件、完整狀態、戰鬥 RNG、AI RNG、戰略記憶和終局雜湊。實際規劃的起迄時間內觀察到 SceneTree 前進及無關輸入。程序樹已離場，無 SCRIPT ERROR、未 join 或洩漏訊息。

完整內容的六次主線 launch 為 10.93 至 45.53 ms，其中計入的快照準備為 8.49 至 32.17 ms。接收為 0.50 至 2.76 ms，join 為 0.36 至 2.29 ms。背景等待為 10.96 至 15.13 秒，實際策略規劃為 0.66 至 1.59 秒。其餘時間包含獨立內容庫準備與排程，尚未逐項歸因。部分主線啟動超過單個 60 Hz 幀，這批證據也未涵蓋大型戰場的快照成本。

領導執行 Windows 匯出，55.63 秒、有效 exit 0，包含 session、規劃與工作腳本。此結果早於規則 hook 接線，只涵蓋當時的產品打包。AI 原生策略私有快照獨立通過 24/0，`headless-20261208-133434-051359100.log`。規則 hook 私有快照及 cache 回歸獨立通過 45/0，`headless-20261208-133654-781104500.log`。主執行緒的快照準備、接收與工作收回耗時尚未量測。背景合作取消在命令邊界生效。

匯出線確認 Godot 4.7.2 的 `threads` feature 由編譯時執行緒支援直接決定。新版背景入口在沒有該能力時拒絕工作，早於任何快照、Thread 建構及容量登記。測試使用實際引擎 feature 選擇分支。Windows 有執行緒的測試不能證明無執行緒 Web 實機分支已通過。

## 需要決定

目前無須使用者補資料。UI 領導負責逐幀回放與應用程式退出整合，匯出線負責有執行緒的 Web 版實測。原六黃金及來源長軌跡的回歸由 battle 領導續驗。

對照 `SIM_ASYNC` 的主線準備、join 和實際規劃耗時。差異以首個狀態或事件路徑及 RNG 前後位置定位，再看 runner 的有效 exit 和未回收工作的訊息。
