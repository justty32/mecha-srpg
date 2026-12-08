# SESSION-LOG — 進度（只列 open）

[INDEX](INDEX.md)｜等使用者的另記 [WAIT_USER](WAIT_USER.md)

**寫入時機**：
1. **開始**多步驟工作前先寫一行 open（不是做完才寫）；硬中斷時本檔才有「進行中」。
2. **每次 commit 後**更新或刪除該行。
3. 條目格式：`- [工作流] 一句 open 狀態 → 下一步 / 連結`；完成即刪，歷史交給 git log，決策落到 [workflows/decisions.md](workflows/decisions.md)。

> 上限 4096 bytes：超過代表有做完的項沒刪，先刪再說，不拆檔（照 [STRUCTURE](STRUCTURE.md)）。收工狀態只寫這裡一行和 commit，不另寫收工流水。

## 下次接續（open）

- [feature-dev] 11/25 AI撤退AND／分陣營出口／無情報搜索已整合，使用者已授權提交推送；typecheck/check/build、AI127案、34場比較及3情境決定性通過。非AI148檔完成128檔（首輪884pass/4fail/1cancelled），20檔未完；encounter與DOM修正重跑綠，controller兩項舊fixture未修，MCP正式60秒逾時仍非綠。已停自身runner並回收所有工人，產品61檔與最終63檔快照核對一致 → 下次修controller並補20檔及MCP預算檢討，見 [本輪報告](org/round-2026-11-25.md) 與 [證據](org/evidence-2026-11-25/README.md)。
- [testing] 測試刪減第二階段約 79 案，含補 cards-new 刪後四項覆蓋、審 playtest-1105 新測試 → [test-prune-1105](notes/investigations/test-prune-1105/README.md)
- [testing] 測試刪減第三階段（黃金縮減）：a3407d97 已追認，現可做 → [鑑定](notes/investigations/golden-a3407d97/README.md)、[裁決](workflows/decisions/2026-11-05-golden-a3407d97.md)
- [feature-dev] Fable 三題實作（SIZE、LINK-01、LINK-02 E1→E3′），連同把 10/29 的 specs／plans 併進 core → [裁決](workflows/decisions/2026-11-05-fable-three.md)、[specs](workflows/planning/specs/core/README.md)
- [refactor] F 類程式碼拆檔：18 檔超過 300 行 → [STRUCTURE](STRUCTURE.md)
- [balance] 數值（經濟變緊、命中變異）待使用者試玩後再定 → [WAIT_USER](WAIT_USER.md)
- [testing] 契約回歸、戰鬥目標與出口複驗：11/24 三項修正完成，完整 UI 208案與build通過；已分離觀戰準備預算，修改後完整e2e 19案全過；FSM astra新局實玩已收件回收，覆蓋與限制已記，15:40補驗三項已收件回收，十分鐘實機單見 org/manual-playtest-2026-11-24.md；待使用者整合確認 → [本輪狀態](org/round-2026-11-24.md)

- [feature-dev] 12/08 Godot 準備20d9ba2、地基3b07a37a已提交，遷移實作checkpoint a458ed11已提交、wf-lint strict全綠，完整驗收仍open。戰鬥三工已交接lead續驗；原58檔361案綠，rules173/173已錄製、150完整原生驗證（C原124保留，objectives與E單片0補足）。共用數字/core4958/0、literal41/0；content原124已接263:265及footer739/0補足265列。全AI66步終局489/0，新跨物件圖驗證待回歸；ops原15/59檔94案、UI字型381/0，營運頁最後basic120首次refresh未完成，已停止重跑；工具／匯出必要驗證與全量案例分列；共用Unicode排序2059/0、AI消費384/0；原save逐字重建及完整重播40/0；早前Windows/Web真背景AI READY綠；最新Windows強READY再過，最新Web匯出/PCK過但CDP握手逾時，最新包READY未驗。使用者指定先完整遷移、UI追加美化延後；非阻塞AI全內容兩路201/0、負向28/0及42/0；原66步新聯合圖、真Page背景AI與取消關閉17/0、MCP loopback共享session綠；全量原案例覆蓋仍待收 → [戰鬥報告](workflows/dispatch/handoffs/godot-battle/REPORT.md)／[遷移計畫](workflows/planning/plans/godot-migration.md)。
