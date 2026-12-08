# 戰鬥資料接縫

本契約將 TypeScript 型別映射到 GDScript Dictionary，不建立不同的儲存格式。權威行為來源為 src/core/types-state.ts、types-def.ts、src/rules/state.ts 與 flow.ts。內容定義繼續由原 schemas 驗證；ID 都是字串、座標 Cell 是原有 x/y 物件，不能改成 Vector2 的序列化結果。

## BattleState

必備欄位為 round、order、units、persons、map、factions、knowledge、rng、pending、log。units/persons/factions/knowledge 是依 ID 或 faction slot 索引的 Dictionary；order 與 pending 是有序 Array。rng 是 state/inc 字串。log 包含 events，只有預測省略歷史時才需要 seqOffset。rt 可在舊狀態省略，新戰鬥由後續 rules 層建立完整 runtime。

PoolState 保留 cur/max/regen/band；max 可以是 Infinity，canonical JSON 則拒絕非有限數字，存檔 codec 須在後續階段明確處理。PersonState 保留 id/def/attrsBase/contribs/pools/effects/morale/will/xp/level，以及原可選 abilities/driveHours/maxDrivenGrade/seat。MechState 保留 id/frame/owner/pos/parts/pools/contribs/effects/seats/controlMode/cooldowns/sustained/core；moveSpent/motion/defense/aiBattles/crew/facing 維持原可選狀態。

PartState 包含 layers/broken/components；LayerState 包含 hp/broken 與可選 maxHp。components/seats 的空槽是 null。EffectInstance 保留 uid/effect/source/scope/owner/remaining/magnitude/stacks/contribIds 與可選 params；remaining=null 代表永久或來源存續，不能改成 0。

MapState 保留 def/width/height/terrain/featureHp 及可選 objects/salvage/debrisAmmo。terrain 為 row-major Array。FactionKnowledge 保留 visible/lastSeen/revealed；visible 是排序 ID Array，未偵察層 hp=null。RulesRuntime 的所有既有可選欄位與帳簿形狀依 src/core/types-state.ts；本階段 clone 不做過濾或重建，因此不遺失未來與舊存檔欄位。

## Command

每個 Command 保留 kind/actor。move 帶 path: Cell[]；useAbility 帶 ability 與可選 target（unit/cell/part 均可選）。throwDebris 與 engagePresence 帶 target ID；interact 帶 object 字串。wait/end/eject/retreat 無額外必要欄位。大小寫 useAbility、throwDebris、engagePresence 是資料協定，不改成 snake_case。

rules 入口 try_command(ctx, command)，ctx={db,s}；成功命令回 {ok:true,events}，拒絕回 {ok:false,rejection:{code,detail?}}。preview_command 回 {result,state}，只能修改 clone，原狀態、RNG 與歷史皆不得改。介面已落地，完整逐步行為驗證仍進行中；實際入口見 [rules](../rules/README.md) 與 [sim](../sim/README.md)。

## BattleResult 與事件

BattleResult 保留 winner（slot 或 null）、reason、rounds、units、persons、loot、log，events 可選。units 的每筆是 id/status/state 與可選 monster；status 只使用原 alive/dead/retreated/derelict-recovered/derelict-lost/captured。persons 每筆為 id/status/state/xpGained。loot 每筆為 fromUnit/components/materials 與可選 owner/collected；log 為 events 數量與 hash 字串。戰鬥未結束時 result() 回 null，不能造一份空戰果。

事件保留 seq/round/type/payload，turn 可選。payload 只允許 null、bool、有限 number、string，或只含 string/有限 number 的扁平 Array。事件名稱開放自訂；內建名稱由 events.gd 提供。clone 保留一般狀態的別名、循環與特殊數值，事件 payload 的陣列獨立複製；canonical 拒絕循環，兩者職責不同。

## 字串匯入邊界

所有原生字串採Godot可表示的Unicode scalar，排除孤立UTF-16代理碼元與U+0000。存檔匯入須透過platform.content_files.parse_json，合法JSON含NUL時明確回Unsupported Unicode，不能成功但換字；字面反斜線u0000不受影響。一般JSON.stringify請用core/js_json.gd的Result API，不用canonical排序取代原插入順序。

JSON 數字的十進位文字由 json_number_rounding 校正為最近的 binary64、平手取偶數，包含 subnormal、負零與溢位；數字樣貌的字串與鍵不改。測試快照以獨立 binary64 位元保存非整數與不安全整數，避免用被測解析器同時建造期望。

## 內容資料複製

ContentDB.create_content_db 回 Result：整組 packs/registries/rules/defs 複製一次後深凍結，保留別名並與來源分離；循環及領域外物件明確拒絕。Registry.merge_registry 也回 Result，每個 entry 各自複製，失敗保留先前成功前綴。Loader 內部複製失敗回 db:null；既有 schema/內容驗證錯誤仍保留原本可產生部分 DB 的行為，消費者仍須依公開驗證門檻判斷可否使用。
