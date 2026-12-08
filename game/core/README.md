# 原生地基 API

本層是純 GDScript，透過明確 preload 使用，不依賴 SceneTree、檔案系統、Node 或全域 class cache。函式名稱使用 snake_case，資料內原有 camelCase 鍵維持，以保持既有內容、事件與存檔相容。

## 錯誤傳遞

原 TypeScript 會丟例外的公開函式回傳 Result：成功為 `{"ok":true,"value":...}`，失敗為 `{"ok":false,"error":"..."}`。唯一建構工具是 [result.gd](result.gd)。呼叫端先檢查 `is_ok`，失敗立即往外傳遞，不得取不存在的 value、套預設值或繼續修改狀態。可選 errors 陣列供集中診斷，不能代替 ok 判斷。

原本代表查無結果的 parse_id、kind_of、get_def 與 apparent_age 保留 null。loader 的結果維持 db/errors/warnings，呼叫邊界只有 errors 為空才能使用 db。rules/session 對外的原命令拒絕形狀仍是 `{ok:false,rejection:{code,detail?}}`；core Result 是內部運算錯誤，不得冒充合法命令事件。

undefined 使用 [undefined.gd](undefined.gd) 的 value()/is_undefined()，與 null 不同；物件省略與陣列 null 的 canonical 編碼由 canonical_json 處理。RNG state/inc 維持 16 位小寫十六進位字串，抽樣函式原地推進傳入 Dictionary。

[clone_state.gd](clone_state.gd) 的 `clone_value(value)` 回 core Result，支援 null、bool、number（含非有限與負零）、String、Undefined、Array 與 String 鍵 Dictionary 的純資料圖；保留別名、循環並與來源分離。Callable、Resource、其他原生物件、PackedArray與非String鍵明確拒絕；不冒稱支援JS任意物件。`clone_battle_state` 保留原歷史事件/payload專用複製語義，兩個入口不互相替代。身份查找只按淺層純量特徵分桶，桶內仍逐一is_same，內容相等的不同容器不合併。

數字運算依原 JS Number 的 binary64 語義；不可因 GDScript 的 64 位整數仍可精確表示，便略過原本的浮點捨入。seqOffset 加減已覆蓋跨越 2^53 的案例。序列化資料的鍵必須是 String；新增鍵使用 `data["key"]`，避免 dot 賦值插入 StringName。

文字資料域為 Godot String 可表示的有效 Unicode scalar，排除 U+0000。Godot String 無法保留孤立 UTF-16 代理碼元，已用獨立診斷套件確認會替換成 U+FFFD；原有效 Unicode 的 UTF-16 鍵排序仍保持。JSON adapter 必須在解析前拒絕孤立代理碼元；後續存檔匯入也須使用同一個拒絕規則，不得靜默改字。診斷可用 `python -IB scripts/godot/headless.py res://tests/godot/core/canonical/surrogate_probe.gd` 重跑，該診斷預期會印出 Unicode replacement 訊息。

## 一般 JSON.stringify

[js_json.gd](js_json.gd) 提供 `stringify(value, indent_size=0)` 的 core Result；成功值是 String，只有根 undefined 成功值仍為 undefined sentinel，不能當成字串 null。純 Dictionary/Array/基本值保留合法 array-index 字串鍵升冪、其他鍵插入序；物件 undefined 省略、陣列 undefined 與非有限數字轉 null、負零轉 0；循環、非 String 鍵及 Godot 原生物件明確失敗。indent_size 夾在 0–10；不提供 JavaScript toJSON、replacer、函式或字串形式 space。canonical_json 的排序／非有限數拒絕契約不變。

平台 `content_files.parse_json(source)` 與 read_json 共用文法、binary64 與Unicode邊界。合法JSON的 `\u0000` 在Godot JSON及String.chr(0)會變成U+FFFD，UTF8轉換則截斷，故解析入口回 Unsupported Unicode，鍵與值均拒絕；字面反斜線序列仍接受。原content/schemas/test/src共3657份JSON/TS的NUL及跳脫字面掃描0命中，原core/test構造字元檢索亦0命中。舊存檔若含NUL即明確拒絕，不靜默修改。原生Node31向量保留原期望：30等價、1不可表示域明確拒絕，測試在tests/godot/core/js_json/；nul_probe.gd保留長度與碼點實測。

一般 JSON 數字由 `json_numbers.gd` 逐 token 交給 `json_number_rounding.gd` 校正為最近的 binary64，平手取偶數；不依賴 Godot JSON 的近似值作為最終結果。校正先作有界相鄰值檢查，必要時轉有界二分搜尋，並保留負零、subnormal 與溢位語義。測試期望另用 IEEE 位元記錄，避免期望與產品共用同一錯誤解析結果。

[number_text.gd](number_text.gd) 集中 JavaScript `Number(string)`：`number(source)` 回 float，非法語法回 NaN；另有已驗文法的 `decimal`、`radix_integer` 與 `is_safe_integer`。支援空白、正負十進位、Infinity、無符號二／八／十六進位及 ties-to-even；JSON 的嚴格文法仍由平台入口先驗，content rounding 只是共用實作的薄轉接。Godot 4.7.2 的源碼浮點字面 `9007199254740991.0` 也會低1 ULP，安全整數界線須用精確整數轉 float，不能直接抄該浮點字面。

ContentDB 以 `create_content_db(packs, registries, rules, defs)` 回傳 Result，先拒絕循環，再對整組資料複製一次並凍結，保留組內別名。Registry 每個 entry 各自複製，失敗保留已成功寫入的前綴。Loader 的內部複製失敗回 `db:null` 與 errors；原本驗證有 errors 時仍可產生部分 DB 的行為保留。

## 排序與集合相等

[collation/collation.gd](collation/collation.gd) 以固定 ICU 78.3／Unicode 17 資料作純 GDScript 比較：`default_compare` 凍結本機原 Node 的 zh-TW 基線，`zh_hant_compare` 與 `en_numeric_compare` 對應另外兩種來源用法；不再隨 Godot 宿主語系改變。`stable_sort(items, less)` 原地排序，以布林比較函式保留相等項目的輸入序。資料版本、授權與有界差分證據見 排序報告（git 5fca534e：`wf/workflows/dispatch/handoffs/godot-collation/REPORT.md`）；2059項通過不代表已窮舉所有Unicode字串。原WSL／瀏覽器未指定locale的歷史行為可能依宿主不同，不能反推為同一基線。

[js_value.gd](js_value.gd) 提供純資料的 `same_value_zero(a,b)` 與 `includes(values,value)`。數字不因 Godot int／float 分類而漏配，混合型別仍需可逆精確相等；NaN 匹配自身、正負零相等，bool／字串不轉型，Array／Dictionary／物件只比身份。Undefined sentinel 視為同一原始值。不要直接用 Godot Array.has 取代 JS includes：前者會漏掉 1 與 1.0，又會把內容相同的兩個不同容器判成相同。此 helper 不提供自訂物件轉型、StringName、Vector 等 Godot 專屬值的 JS 語義；各引用集合需由 owner 依原用途稽核，不機械替換所有字串集合。

## 戰鬥接縫

BattleState、Command 與 BattleResult 都是 Dictionary/Array/基本值。原欄位、可選欄位的省略及陣列順序不可更改；詳細資料形狀見 [data-contract.md](data-contract.md)。rules、AI 與戰鬥 session 已有原生實作，正逐案例驗證；遊戲主場景與完整產品驗收仍待後續階段。

測試與重現方式見 [tests/godot/README](../../tests/godot/README.md)。
