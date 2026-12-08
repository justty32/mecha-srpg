# Godot 戰鬥模擬移植

原生情境部署、統一手動／AI session、存讀重播、CLI 與探針已落地。完整遷移驗收仍在進行，未以短案例或斷言總數宣稱完成。

## 目前證據

六組原黃金已用新共同圖 codec 比對命令、事件、狀態、RNG 與跨欄位別名；原 TS／黃金未改。存檔字串曾在 frame/components 欄序首差，已修 scenario_spawn 插入順序。精準存讀／特殊數值／重播批次 40/0、actual/effective exit 0，日誌 `headless-20261208-135041-014615600.log`。較早首差與 timeout 均保留。

同步 AI 原 66 步在較早圖 consumer 版本完成 489/0（`headless-20261208-125255-741082400.log`）；新跨物件共同圖與 async 接縫後仍需完整重驗，不沿用舊綠。新 source oracle 已重錄，306 份狀態、AI 66 步、混合 38 步、正式 182 步及獨立 RunResult 保留引用圖。

背景規劃使用私有 state／DB／query／策略 RNG 和執行緒 registry，主執行緒核 ticket 後逐指令回放；同步 API 保留。原生 async tickets 28/0、recovery/registry 42/0；完整 base 的同步／背景小局逐步對照 201/0、actual/effective exit 0，日誌 `headless-20261208-140145-069284500.log`。首輪 access violation 與 fixture 修復歷史見 [async 交接](../godot-sim-async/REPORT.md)。這不替代原 TS 長軌跡或 Web 成品驗收。

JSON 精確十進位捨入、NumberText、安全整數與既有 core 回歸 4958/0。產品存檔與測試 oracle 均使用正式解析入口；codec 用獨立 IEEE bits 保護 expected。各修正與舊紅燈見歷史附件。

## 尚待完成

其他情境現有分支69/0（153433-849298100）乾淨退出，但父線親核原seams發現合併state/改setup及漏assert，包括q.hostileSlots、evaluateObjectives、BattleEnd payload、逐目標死亡、globals fallback與FeatureDamaged。此只記現有片段通過，不算原11case完整；需按原獨立setup/每個assert補齊，loadout也逐block復核。

12 個手動 session 的生命週期已通過 18/0、actual/effective exit 0（`headless-20261208-142654-302242800.log`）：包含 query、observer、ContentDB 的 WeakRef，解除訂閱及隨 scope 結束兩種釋放都通過。

原 20 seeds 的生成與重播各自 30 秒範圍、混合／正式完整 session、獨立 run、jobs 1／2 與失敗 join、工具 CLI/measure/probe、其餘情境與來源測項仍按自然分片驗收。受其他工作爭用的牆鐘 timeout 不當成產品效能結論，也不放寬原門檻。

## 導航

- [原生 API 與 CLI](../../../../../game/sim/README.md)
- [原案例覆蓋映射](coverage.json) 與 [序列驗證命令／現況](verification.json)
- [原生套件入口](../../../../../tests/godot/sim/suite.gd)
- [原樣 fixture 與逐檔 SHA](../../../../../tests/godot/fixtures/README.md)：26 檔已脫離舊 test 路徑；併下一必要分片驗證。
- [早期編譯、黃金與圖 codec 歷史](verification-history.md)
- [數值、工具與效能歷史](verification-history-tools.md)

無需使用者補充資料。所有後續驗證由 battle 領導單一排程，先報 state/event 首差與 RNG 位置，再討論修正。
