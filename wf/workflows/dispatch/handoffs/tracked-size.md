# 任務：縮減遮擋資料檔

先讀：`C:/code/mine/mecha-srpg/AGENTS.md` 及 wf 工作流的 refactor、testing、resources、dispatch、common/user 與其適用子頁。

## 背景與唯一目標

使既有遮擋資料檔符合 Godot 工具準備的 tracked 單檔大小門檻。

## 範圍

只做：`art/mech-blueprint/data/overlaps.json`、同名資料夾、`overlap-data.ts`、`build-viewer.ts`、`blueprint.test.ts`、美術 README、common code map、本交接書和 REPORT/raw。
不做：其他路徑、遮擋規則生成邏輯、既有未提交改動。
件數 gate：最多 15 個檔。容量 gate：總產物不超過 2 MB，REPORT 小於 4 KB。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg`、`git grep` | 確認實際讀取點 |
| `python` | 核對資料順序、原始 token 與檔案大小 |
| `node` | 重產、比對與執行 blueprint 測試 |
| `git ls-files`、`git cat-file` | 核對 Git 追蹤檔與 index blob |
| `python wf/tools/brief_lint.py` | 用 strict 驗交接書 |

## 資源與禁區

可寫程式碼線，限上述明列路徑。僅在協調時間窗執行 WSL Node 指定測試與重產命令。不開 GUI、不碰鍵鼠螢幕，不執行 Godot、npm，不上網、不派子代理、不 stage、不 commit/push、不刪檔、不改 repo 外。

## 工作

按部位保存規則分片，原檔保留意圖、順序索引，統一讀取與重產。

## 交付

REPORT 寫到 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/tracked-size/REPORT.md`，對應 WSL 絕對路徑 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/tracked-size/REPORT.md`。原生 agent 用工具回報。

## 驗收（固定 3 條）

1. 原 JSON 重組後結構與有序資料 token 完全相同。
2. 讀取點已更新，針對 blueprint 的測試與重產驗證通過。
3. 追蹤工作檔與新增分片低於 1,000,000 bytes，REPORT 記錄 index 掃描，交接書 strict lint 回傳 0。
