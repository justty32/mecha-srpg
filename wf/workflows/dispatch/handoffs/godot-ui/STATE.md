# UI領導續接狀態

使用者最新優先序：先完整遷移，停止增加美化；既有theme/字型/向量圖保留。三位子工wiki/battle/ops均已FINAL，所有剩餘由父UI持有，不能宣稱三頁全驗收。沒有UI自有live程序。

目前整UI（game/ui、scenes、assets、project及tests/godot/ui GD/資源）因Windows export-only240保持freeze，export owner handle48094/PID8956；等其自然terminal訊息才恢復寫入。heavy排程唯一owner `/root/godot_battle`，每次Node/Godot先授槽，不自續；全部headless/低優先/暫存repo，禁止GUI/截圖/網路，只有root授權字型官方下載已完成。根import61.394秒、529 scripts/109 fonts成功，不等於產品功能綠。

## 已有實際證據

共用shared_suite舊SystemFont版53/0（123900-102473200）；可攜fonts最新381/0（130430-995417400），109個FontFile/FontVariation、所有system fallback關閉、2917CJK/3059可視字符、24真shaping glyph皆bundled RIDs、109原生static face weight400。官方TC108片+JP凪微子集合計2,298,892bytes，最大45,692，OFL/CSS/tabledb manifest齊。不要再用SystemFont替Web掩蓋問題，匯出PCK remap/raw資產仍export owner核。

原UI source首6/31檔本輪Node24.16 exit0 18/0、22.31秒，SHA未改，log `.godot-tools/ui-source/20261208-124518.log`；其餘25檔未跑。原Playwright無Windows launcher/cache，root拒為退役方向下載；原19e2e未跑，必做原生真scene/InputEvent映射。父coverage.json 51列=31 UI檔+19 e2e+lords外部UI案，子線逐案例表仍partial，不能重標全綠。

wiki主runner15882/0但當時shared font_data拼錯導致effective1（124631-936465800），非全部綠。父已補精確Markdown AST/inline、renderer共用AST、搜尋plainText cache；純原10案+64層guard26/0（132242-276757000）。最新中文sort已接core Collation stable_sort/default/zh_hant，但未跑其UI接線；Kinds資料由原TS提取至assets/ui/wiki-kinds.json。

battle首runner106/0但presence optional engaged錯effective1（125118-024399500），已修get(false)。父presence120（131433-522082400）timeout124停BEGIN content，尚未進presence，不能當修正通過/產品分支失敗；owned tree已清。根registry/observer循環已有close修正。原121案只有6鍵圖已完整證，其餘115partial。

ops第二run35/1（130508-397164700）確切Start.begin_campaign seed3 empty named lord tide candidates；底層日期/SameValueZero已修，owner54/0（131823-991734400），UI須重跑。ops工已補cell_key浮點整數等值與same-identity retained ownership不可恢復owned；48案42pending/4partial/2unit-pass。

## 接著做

UIops優先：`headless.py --timeout 120 --script res://tests/godot/ui/ops/run.gd`，然後同目錄campaign_run.gd真出戰/回寫一次/存讀。先向battle排槽；當前還有底層ops39排序gate，owner會通知。

wiki小片：external_runner.gd45、cards_runner.gd30，均在tests/godot/ui/wiki；新AST/renderer/collation後要以真fixture補驗。source原10 Markdown案已精確過，但其他表不能一併標綠。新Query/Index排序使用core/collation/collation.gd，owner已2059/0正式放行；還要補中文/同分/id/grade/facet/category/relations與穩定同日期UI反例。

app_suite.gd120：真main/nav Button/F1、戰鬥session與完整campaign state切頁保留、1280/960/360可見Button邊界，未跑。shell Bootstrap供正式db/world，ops內嵌BattlePage不覆蓋standalone battle。

非阻塞AI：root授sim工 `/root/godot_battle/sim` 核心API已固定，UI尚未接。session start_ai_plan()->Result(job)、accept_ai_plan(job)、has_pending_ai、cancel_ai_plan、close；job is_done/timings/discard()->bool。worker私有state/AI/RNG/DB/query/cache，不觸Control/observer/真state。父UI做main每frame pending回放、Busy/skip只排程不sync while、root SceneTree reaper持job直到discard true、WM close延後quit至drained。借用session只cancel UI job/解除observer，不close宿主；自建才close。先與sim owner核其registry thread隔離綠燈再實跑心跳/真InputEvent/安全close。保同步sim/controller給headless/自訂callback，不能全局硬改async或sync fallback。

最後來源25檔續分片、更新各coverage精確狀態、code-map/WAIT_USER資訊給battle/root、局部path/容量檢查；全庫wf-lint僅root最後跑。不要commit/push/刪檔，新增的8個.gdignore有root明確授權；node_modules/dist markers不force追蹤。

## 14:20 最新續接覆寫

上段「UI尚未接」已過時：async_flow/page_refresh/reaper/shellclose已落，真Page小正式closure10/0 actual/effective0（141500-667951900）證planning frame/Escape skip/accept/replay及借用宿主dispose；擴充真job隱頁取消/安全join/shutdown callback同runner60待再驗。raw session補context.sim/預設autoAdvance/單位回合aggregate後三檔尚未parse重驗。RELEASE_READY旗標helper已實作並解core hash Result為字串；Web已匯出正在獨立成品首驗，不背書解凍後raw三檔。所有負載仍須battle明授。

wiki external18/0（133743-820380500）、cards76/0（133800-048304100）曾綠，後續index/cards/collation變更另待重驗。battle實際122原案例而非121，parity工已復用持嚴格原斷言、names11/0，其餘自然組分片排隊。ops crew_formation.gd新增原cockpit-growth三個VM斷言接正式run，未跑。README已有穩定入口/診斷契約，cutover線已收到partial清單。

## 收束優先序

使用者最新只必要測試/17:00關機，root裁16:25產品freeze/16:35重負載離場。停止122/19逐測追全與新增audit/框架；child已FINAL。必要原Webquery/hash/history已落，routes_runner154204-142114000 60/0 effective0；全產品提前freeze供export，UIops run120唯一首次基本頁驗待授。最後精確stage-files表與最終成品由root/export處理；不commit/push。完整source15/122，未驗53written/54pending；來源viewmodel+feedback37/0，正式九348/0，早期小fixture213不得追認。

最終：產品freeze。最後basic161525-083757600 effective124（tick60827尚在真OpsPage首次add/ready），PID10444樹清，不再追加。root准pendingChoice preview短路保持原disabled輸出，未證首載可用性；UIops未完成頁驗是明確風險，backend17/0不代替。最終PCK與stage統一root/export。
