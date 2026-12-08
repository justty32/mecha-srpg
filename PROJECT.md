# PROJECT — 蝕潮獵團（工作名）：2108 地月機甲戰爭文字 SRPG

## 定位

2108 年地月背景的回合制機甲戰術 SRPG，介面以文字、按鈕、列表、面板、tooltip 與快捷鍵為主；Godot Control 呈現戰鬥、營運與百科，戰場保留真方格與可視區渲染。戰鬥走 Battle Brothers 式「機甲即裝備」：部位×層序列、多資源池、資料驅動的效果與能力；駕駛員與機魂共用人物骨架。設計契約見 [SPEC.md](SPEC.md) → [specs/core/README.md](wf/workflows/planning/specs/core/README.md)。

美術另有[原生SVG試作](art/README.md)，尚未接入遊戲。

## 技術棧

Godot 4.7／GDScript；領域邏輯使用純資料與 RefCounted，與 SceneTree／輸入／畫面分離。seed＋指令序列可在 Godot headless 跑局與重播；JSON 內容仍只有 `content/`、`schemas/` 一份權威來源。原生測試位於 `tests/godot/`，Windows 與 Web 共用主場景。2026-12-08 使用者要求替換技術棧，覆寫原 TypeScript＋Vite 選型；既有玩法不重做，詳見 [遷移契約](wf/workflows/planning/specs/godot-migration.md)。歷史理由仍保留於 [decisions](wf/workflows/decisions.md)。

## 團隊

頂層 gpt-6-astra 規劃與決策、領導 gpt-6.1-sol 帶線、普通工 gpt-6.1-sol 實作、簡單工作 gpt-6.1-terra，配置見 [team-model](wf/workflows/team-model.md)。

## 狀態

Godot 遷移仍在整合驗收；逐域進度以 [執行計畫](wf/workflows/planning/plans/godot-migration.md) 與 [session 狀態](wf/SESSION-LOG.md) 為準，不以主場景或單項 smoke 代表完整替換。UI 美化延後，先完成行為、操作、存讀與發行。舊 TS 來源暫留作遷移基準，尚未取得刪除批准。

歷史：2026-10-24 核心 spec v1 定案，從 `src/core`＋`src/content` 開始實作；舊 Python 專案於 2026-11-05 從工作樹刪除，見 git `706da1e6`。
