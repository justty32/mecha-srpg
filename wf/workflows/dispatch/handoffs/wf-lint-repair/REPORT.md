# wf-lint 既有文件修復

狀態：DONE（本線局部驗收通過；全庫 strict lint 由主線整合驗收）。本線沒有執行 stage、commit、push、Node、Godot、網路或全庫 lint。

## 做了什麼

歷史報告只修三個相對連結，連結文字與結論均保留。實際目標是上層的 `review-2026-11-24.json`、`fix-2026-11-24-draft.md`，以及同目錄的 `e2e-budget-report.md`；三檔現存且可在 git 歷史查到，因此不需要改為歷史引用。反向替換三個網址可逐 bytes 還原原報告。

AI 契約將「意圖兩層：陣營意圖、個體本能、指揮者」整節原文抽至既有 ai 子目錄的 `intent-and-retreat.md`，母檔保留原標題與導航，沒有重複規則。母檔由 9,641 降至 7,270 bytes；子檔 2,642 bytes。移出段落與原文完全相等，去掉子檔導航前言後重組可逐 bytes 還原原檔；原有 10 個錨點全部保留。整合提交時另移除新子檔多餘的檔尾空白行，以通過 cached diff 空白檢查；契約文字不變，上述逐 bytes 證據對應整理檔尾之前的版本。

兩份原先未追蹤的文件先完整備份、記錄 SHA-256，再將 7 條比較結論及 6 條驗證順序以 tabledb 抽至各自同名 JSON。欄位 `order` 保留原序，`text` 保留原始條列標記及全部文字；依原換行重組後與備份逐 bytes 相等。沒有重新判定任何歷史狀態。

局部驗收：brief strict lint 為 0 違規；兩表 tabledb check 均為空結果；觸及文件沒有 ≥1,024 bytes 機械清單；本線文件連結與錨點可解析；AI 母子檔均小於 8,192 bytes。表列順序正向檢查通過，反轉記憶體副本會被原序比較拒絕。備份 SHA-256 全數吻合，兩份原 tracked 備份也與開始時 HEAD blob 相等。

## 產出

可列入主線提交候選的文件只有以下五份；本線未暫存：

- [歷史報告](../../../../org/evidence-2026-11-24/round-history-before-close.md)（原 tracked）。
- [AI 入口](../../../planning/specs/core/ai.md)（原 tracked）。
- [意圖與撤退契約](../../../planning/specs/core/ai/intent-and-retreat.md)（新子檔）。
- [本線 brief](../wf-lint-repair.md) 與本 REPORT。

以下四份仍為 untracked，本線不建議將使用者既有資料納入本次提交：

- 比較報告 `wf/org/evidence-2026-11-25/comparison-report.md` 與同名 `comparison-report.json`（本機未追蹤）。
- 驗證計畫 `wf/org/validation-plan-2026-11-25.md` 與同名 `validation-plan-2026-11-25.json`（本機未追蹤）。

原始 bytes、SHA-256 與追蹤狀態在本 REPORT 同目錄的 `raw/originals.json`；四份完整原文在同一 ignored raw 目錄。局部結果在 `raw/verification.json`。這些 raw 證據均為本機未追蹤且被忽略的檔案，不隨提交提供。共 9 份授權產物，總容量小於 40 KB；ignored raw 不計，未超過 12 件／200 KB gate。

## 沒做到或證據不足的

本線依分工不重跑數分鐘的全庫 lint，也不宣稱全庫綠燈。CLAIMS 由工具線處理；其他既有 dirty 與 Godot 遷移 plan/spec 均未修改。本線沒有執行遊戲驗證，因為修改僅為語意不變的文件結構修復。

## 需要決定的事

無需新增使用者決策。由主線執行必要的整合 strict lint 並決定提交時機；保留上述既有 untracked 文件與資料的未追蹤狀態。
