# GDScript 地基階段

## 做了什麼

本階段由 basic core、canonical/eventlog、content 三條 Sol 實作線分工，領導集中建立 project.godot、Result 契約、headless runner 與原 TypeScript 基準。所有 Node/Godot 依序執行；只用指定 Windows console Godot 的 headless 模式。沒有 rules/AI/ops/UI 遊戲實作，不能視為全遷移完成。

## 產出

純 GDScript 在 game/core、game/content、game/platform。介面與資料接縫在 game/core/README.md 和 data-contract.md；測試重現入口在 tests/godot/README.md。三條子線 REPORT 分別在同層 godot-core、godot-canonical、godot-content 目錄。個人已讀與選讀來源在 [read-evidence.json](read-evidence.json)。

原 core/content 七個檔案基準共 62 tests、62 pass、0 fail，WSL Node 24.19.0 原碼執行 exit 0，耗時 620320.96152 ms。來源 HEAD 為 953960941cb45f4fa00a11e2b5ce305f3f05c7f1；2239 個來源檔案與 SHA256 保存在 [來源清單](../../../../../tests/godot/source-manifest.json)，aggregate 為 a30e7c747fe18d70cd7374126954ae4155d8e6e8aaa91e0dad745e2c676128f8。後來的準備提交 20d9ba2 不包含這些原碼修改。

三個 oracle 以既有 Windows Node 24.16.0 依序產生，子程序均 exit 0；原資料與黃金不改。內容 oracle 實際執行原 33 案並擷取 265 組參數／結果，首次完整掃 base，後續每案複製同一來源快照以避免 WSL 重複讀檔。來源 aggregate 與基準相同。content oracle 的 Python wrapper 曾因 cp950 無法列印符號在子程序成功後失敗，已改 UTF-8 stdout；沒有因此重錄已有效的 oracle。

最終 `python -IB scripts/godot/headless.py` 三套件合跑 exit 0，5377 項檢查通過、0 失敗，沒有 SCRIPT ERROR 或 Unicode 警告；紀錄在 .godot-tools/foundation/headless-20261208-091403.log。此前 basic 2872/1 的負零與 content 1225/4 的 StringName 鍵／5e-324 下界均修正後納入此次驗證，未放寬期望值。

完整 base 共 2217 份 JSON、1437 筆定義；全部 16 kind 的 counts/ids 與逐類 hash 相同。四大區 FNV 為 packs 62ad54c6d727afe3、registries 2987b9e71b41a226、rules 11fa0fa723d0421a、defs 1ea669808fa8b650。world 檔仍完整讀入，核心 loader 按原語義略過營運分類。

runner 正控制 2/0 exit 0、故意失敗控制 1/1 exit 1；user data 實際在 C:/code/mine/mecha-srpg/.godot-tools/foundation/Godot/app_userdata/Mecha SRPG。獨立 JSON 邊界 15/0，另有刻意探測孤立代理碼元替換的 6/0 診斷，後者記錄 headless-20261208-091134.log 並明示 LIMITATION，不混入正常整合的相容聲明。

主線另獨立重跑同一入口，headless-20261208-091600.log 再次 5377/0、exit 0，且 user data 仍在 repo。提交前逐檔重算原來源 SHA256，2239 檔零差異；git diff 對原 src/core、src/content、schemas、content/base 為空。新交付共 59 檔、1,289,227 bytes（文件收尾前盤點），最大單檔 vectors.json 為 609,094 bytes，所有程式均不超過 300 行。

收尾局部 strict wf-lint 對 game/core、tests/godot、四條線報告、SESSION、code-map 與 migration spec 均 exit 0，全部違規欄位為零（SESSION 的全連結導航清單只提示，不是違規）。四份 brief strict 與本線 wf-table 連結檢查為零。code-map JSON 新增 godot-foundation 列，原 TS 九列維持；SESSION 保持完整替換目標 open，下一階段列 rules／AI／sim。

提交範圍共 63 檔（59 新檔與 4 份文檔增量），約 1.34 MB，低於 80 檔／2 MB。完整 index 有 4540 筆、最大 blob 827460 bytes，所有 tracked 工作檔均小於 1000000 bytes。主線於獨立驗收後明確授權本線單次本地提交，身分固定 justty32／justty32@gmail.com，不 push；CLAIMS 的其他既有改動不納入。

## 沒做到或證據不足

首次原基準程序使用 WSL login shell 包裝，180 秒 timeout，沒有完整輸出，不當成有效基準；後續直接執行的 62/62 才是證據。完成的 WSL 基準採 nice 10；主線指出既有規矩為 nice 19 後，後續 runner 已調整為 19，沒有改動正在執行的程序。Windows Node 用 Idle priority、Godot 用 BelowNormal，worker pool 限兩條。

Godot String 無法保留孤立 UTF-16 代理碼元，原始探測證據保留；JSON adapter 已在原生解析前拒絕孤立 escape 並接受合法成對 escape。Python 掃描 base/schema 共 2218 份 JSON 的鍵和值，實際來源不含孤立代理碼元。後續存檔匯入須沿用已明示的文字域決策；非法 UTF-8 原始位元組的解碼尚未與原 loader 對照，未證明存在差異，不另宣稱更嚴拒絕是必要功能。

canonical 子線曾誤啟重複全庫 lint，經通知停止自有 handle43165；清理前有獨立 PID/PGID 證據，但工具領導 lint 在相近時間中止，原因未證明。該次不列驗收；後續由工具領導唯一重跑並取得 strict exit 0。本線沒有 stage/commit/push，沒有替其他程序收線。

不執行根目錄 editor import：本階段沒有 class_name 或匯入資產，explicit preload 可直接編譯執行；避免往未授權 art 等路徑產生 .import sidecar。後續場景/資產階段仍需 headless import 與完整建置 gate。沒有 GUI 視覺證據。

## 需要決定的事

暫無使用者待決事項。四項固定驗收已具備證據，回報主線等待獨立覆核，不自行開下一階段。原 TS 會 throw 的 API 統一 Result，不將錯誤變成 null；只有原查無結果保留 null。尚未完成的 rules/AI/ops/session/存檔/百科/UI/匯出/CI 不由本地基套件冒稱涵蓋。

## 以後交接書該點名的工具

brief_lint、tabledb、source_baseline.py 與 headless.py，並指定單一排程者和 repo-local runtime。大型來源包在 Windows 掛載 WSL 有 I/O 成本，應保留逐步 log，不能以逾時輸出冒充基準完成。
