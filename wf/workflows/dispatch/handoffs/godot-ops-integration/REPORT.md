# 營運整合：交接後續驗，未完成

使用者最新要求只做必要測試、17:00關機；完整source／golden／896日今日不跑。父線僅執行short_roundtrip.gd代表性真流程（scripted end-turn一回合，非完整AI），結果見主線REPORT；不能代下列全量覆蓋。

代表流程修後17／0、engine/effective0、153.569秒（154609-507753500）：真建局、正式命令與記錄、一回合規則戰果回寫／去重、repo JSON存讀完整state/RNG/events/alias/hash一致且不重跑戰鬥。修前86.453秒2／1的shell.holder Dictionary/String比較SCRIPT ERROR保留（154335-360317000）；已補原typeof對應guard。產品已freeze，自有程序全離場。

time／sortie／sim／text 產品第一版已移植，父線接回寫權。來源 CmdResult、交易回滾與錯誤順序維持原契約。尚未 commit，不能列完整遷移完成。

text v2 source 已錄 77 parse／39 format／12 names／7 rooms 與四個 screens；完整 native 尚待。time 五向量與 sortie 28 向量來源仍待錄製。修訂 owner gate 已實跑 277／0、actual/effective exit0、37.273 秒（headless-20261208-143235-771608500），無 SCRIPT ERROR；內建 probe、golden 手動 owner 有界釋放與原 235 項整合皆通過。工作樹已核離場。

真正待驗範圍為八每日階段、拒絕原狀、出戰回寫與去重重播、save/load、policy、lords、八 campaign 與七原 golden。896 日 relic 保原日數／命令／hash，修訂 owner 前置已通過，但仍須跑長案；不減斷言以縮時。長 callback 已逐個稽核並明確 opt-in runner，未知 custom callback 保留引用責任。

未使用 generic prototype 四檔已依 root 授權搬到 ignored .godot-tools/superseded/ops-integration，內容與 SHA 保存。正式來源路由為 time_source.mjs、sortie_source.mjs、text/source_oracle.mjs；integration 缺 --script 明確 usage 拒絕。精確原命令、舊失敗與覆蓋缺口見附件及 [coverage](coverage.json)。

歷史附件：[歷史 1](history-1.md)、[歷史 2](history-2.md)。各份低於 8192 bytes，分拆前內容依序完整保留。
