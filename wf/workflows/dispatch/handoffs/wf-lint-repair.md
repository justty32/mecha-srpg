# 任務：無損修復四份既有文件的嚴格 lint 問題

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`、`wf/WORKFLOWS.md`、common/user、data-files、STRUCTURE、tidy/refactor/dispatch/testing 與本線原始 lint 證據。已親讀，不靠上層摘要。

## 背景與唯一目標

完成必要 strict wf-lint 前置修復；保持歷史結論、規則與機械記錄完全不變。來源是 godot-tools-1208/raw 的 lint-source-classification.json 與 wf-lint.log。

## 範圍（排除法寫死）

只做：`wf/org/evidence-2026-11-24/round-history-before-close.md` 三個壞連結；`wf/workflows/planning/specs/core/ai.md` 超長分段至既有 ai 子目錄；`wf/org/evidence-2026-11-25/comparison-report.md` 與 `wf/org/validation-plan-2026-11-25.md` 的機械清單移同名 JSON；以及本 brief/REPORT/ignored raw 證據。可新增必要同名子文件及導航。

不做：遊戲設計與程式、Godot 遷移 plan/spec、其他 dirty、檢查器／免掃規則、CLAIMS、其他檔案。件數 gate：最多 12 產物；容量 gate：最多 200 KB；ignored raw 備份不計。任一觸發即回報。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg`、Git 唯讀查詢 | 精確定位與查歷史來源 |
| `wf/tools/tabledb.py` | 機械清單資料讀寫 |
| `wf/tools/brief_lint.py --strict` | 交接書驗證 |
| `wf/tools/check_anchors.py`、`wf/tools/find_big_lists.py` | 僅觸及文件的必要檢查 |

## 資源與禁區

**可寫程式碼線**：本線只寫上述文件和證據，不實作程式。無子agent，子代理上限 0 個。不網路、不 node/npm/Godot、不 GUI／鍵鼠／螢幕、不 stage/commit/push、不刪檔、不寫 repo 外。不跑全庫 lint；主線統一整合檢查。

## 工作

1. 記原始 bytes/hash，在本線 ignored raw 備份完整來源，確認未變再改。
2. 三連結依現存位置或 git 可查歷史修復；ai 段落逐段原文抽離並保留舊錨點；兩清單依原序與原值抽 JSON。
3. 驗重組相等、連結/錨點、大小/條列/brief/data，回報證據。

## 交付

REPORT 在 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/wf-lint-repair/REPORT.md`，WSL 同檔路徑 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/wf-lint-repair/REPORT.md`。原始 bytes 與重組驗證在其 ignored raw 子目錄。

## 驗收（固定 5 條）

1. brief strict lint 0 違規。
2. 三個原壞連結修復且來源可查，歷史其餘原文無差異。
3. ai 原規則段落逐字保持，重組等於原文，母檔和子檔低於 8192 bytes，舊錨點保留。
4. 兩份原機械清單重組逐字等於備份，順序/欄值不變，tabledb與biglist檢查通過。
5. 僅授權檔案有本線寫入、總件數/容量不超門檻；不宣稱全庫或產品驗證通過。

## 回報

無法無損處理就保持備份與現況、回報 BLOCKED，不猜歷史、不回滾他人改動。完成回原生主線 DONE 與 REPORT 路徑。
