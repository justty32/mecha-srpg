# 原生地基 API

本層是純 GDScript，透過明確 preload 使用，不依賴 SceneTree、檔案系統、Node 或全域 class cache。函式名稱使用 snake_case，資料內原有 camelCase 鍵維持，以保持既有內容、事件與存檔相容。

## 錯誤傳遞

原 TypeScript 會丟例外的公開函式回傳 Result：成功為 `{"ok":true,"value":...}`，失敗為 `{"ok":false,"error":"..."}`。唯一建構工具是 [result.gd](result.gd)。呼叫端先檢查 `is_ok`，失敗立即往外傳遞，不得取不存在的 value、套預設值或繼續修改狀態。可選 errors 陣列供集中診斷，不能代替 ok 判斷。

原本代表查無結果的 parse_id、kind_of、get_def 與 apparent_age 保留 null。loader 的結果維持 db/errors/warnings，呼叫邊界只有 errors 為空才能使用 db。未來 rules/session 對外的原命令拒絕形狀仍是 `{ok:false,rejection:{code,detail?}}`；core Result 是內部運算錯誤，不得冒充合法命令事件。

undefined 使用 [undefined.gd](undefined.gd) 的 value()/is_undefined()，與 null 不同；物件省略與陣列 null 的 canonical 編碼由 canonical_json 處理。RNG state/inc 維持 16 位小寫十六進位字串，抽樣函式原地推進傳入 Dictionary。

數字運算依原 JS Number 的 binary64 語義；不可因 GDScript 的 64 位整數仍可精確表示，便略過原本的浮點捨入。seqOffset 加減已覆蓋跨越 2^53 的案例。序列化資料的鍵必須是 String；新增鍵使用 `data["key"]`，避免 dot 賦值插入 StringName。

文字資料域為有效 Unicode scalar。Godot String 無法保留孤立 UTF-16 代理碼元，已用獨立診斷套件確認會替換成 U+FFFD；原有效 Unicode 的 UTF-16 鍵排序仍保持。JSON adapter 必須在解析前拒絕孤立代理碼元；後續存檔匯入也須使用同一個拒絕規則，不得靜默改字。診斷可用 `python -IB scripts/godot/headless.py res://tests/godot/core/canonical/surrogate_probe.gd` 重跑，該診斷預期會印出 Unicode replacement 訊息。

## 下一階段接縫

BattleState、Command 與 BattleResult 都是 Dictionary/Array/基本值。原欄位、可選欄位的省略及陣列順序不可更改；詳細資料形狀見 [data-contract.md](data-contract.md)。本階段沒有 rules、AI、戰鬥 session 或遊戲主場景實作。

測試與重現方式見 [tests/godot/README](../../tests/godot/README.md)。
