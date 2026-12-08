# Godot原生介面整合

使用者最新要求「UI美化可以晚一點，先做遷移」：已停止追加裝飾/動畫/配色精修，保留現有樣式字型；優先功能、來源對映、存讀/切頁/結算去重、快捷鍵、中文排序與真app。字形可用與AI非阻塞仍屬功能gate，人工視覺精修延後。

## 做了什麼

已親讀遷移契約、原生營運/戰鬥接縫與Godot GDScript/nodes-scenes技能，盤點原UI 31測試檔、四個e2e檔實際19案（含mouse/touch參數化與formalTest），另收錄lords中的有效UI presence案例。逐來源案例初始對照已抽到[coverage.json](coverage.json)（51列）；目前為partial/pending，尚非完整覆蓋證據。

建立共用theme/widgets、單Control可視區grid、持久三頁shell與main scene。切頁停隱藏頁processing；shell只路由當前頁快捷鍵，輸入框優先。grid不建立每格Control，支援mouse/touch拖曳、取消、縮放與邊界裁切。三份子線交接已strict0，root逐席釋出後wiki/battle/ops三位Sol工已分領地啟動。

## 產出

程式入口在[UI說明](../../../../../game/ui/README.md)，主場景[main](../../../../../scenes/main.tscn)。共用真Control headless套件為`tests/godot/ui/shared_suite.gd`。

首次headless由battle排程執行：18pass/1fail，唯一失敗是內建Open Sans SemiBold無常用繁中字形。保留紅燈斷言並修SystemFont後，第二次實際exit0、21pass/0fail（headless-20261208-122437-335209600）。最新共用層實際exit0、53pass/0fail、3.29秒（headless-20261208-123900-102473200）：Microsoft JhengHei實際2910個CJK字missing空，真shaping 12glyphs/zero_indices0，並含原偏好/zoom/安全拖曳與向量painter測項。來源TS/測試/內容未改，來源Node基準按自然檔分片；唯讀靜掃31測試value-import閉包225檔無寫檔/tmp/子程序/server/更新黃金命中，詳[source稽核](source-audit.json)。

root明確專授後新增node_modules/src/test/e2e/wf/art/dist/scripts八個.gdignore，只保護非遊戲樹掃描，不改原資料或根.gitignore，尚未執行根import。原三份鍵位JSON原樣遷到assets/ui供新原生頁使用，避免發行依賴res://src。

root告知使用者並專授後，下載官方Noto Sans TC 400完整108個Unicode WOFF2分片，2,297,856bytes、最大45,692bytes；OFL/CSS及tabledb SHA/範圍manifest齊，逐片magic/容量/SHA匹配，無安裝/無二進位切割。theme改可攜FontFile並關system fallback；初接入的font_data屬性誤寫已定位改為data，最新font_probe待排，不能沿用先前SystemFont的53/0當可攜字型驗收。

來源純DOM/VM首6檔本輪actual exit0、18pass/0fail、22.31秒，SHA未改，自有Node/Python全退出；log為`.godot-tools/ui-source/20261208-124518.log`。其餘25檔尚待序列續跑。

## 未完成或證據不足

正式三頁與完整原案例行為尚待子工實作/整合。main目前載不到頁面時顯示可重試錯誤，不代表可玩交付。source基準exit與既存controller fixture紅燈待實跑，不能沿用舊208pass或舊19e2e綠燈當本輪結果。Windows原Playwright cmd與browser cache均未發現；root裁示不下載已退役方向的browser，原e2e本輪未跑，19案仍完整做原生真scene/InputEvent對映。

沒有GUI或人工視覺驗收；版面美觀、字形截斷、實體觸控手感仍未驗。可攜字型已取得合法官方資產，但FontFile/glyph/shaping與實際Web匯出仍待驗，不把Windows SystemFont成功等同Web成功。

## 需要決定的事

三工繼續按有界來源案例與正式scene修驗；根import/匯出由root與battle排程，未擅自啟editor。字型來源與容量已符合root專授，仍須實際FontFile與Web匯出證據。

以後交接書應點名brief_lint、tabledb、headless.py與battle序列排程；明確限制GUI、網路、下載、共享檔領地與來源黃金不改。


## 2026-12-08 最新功能遷移狀態（優先於前述時序紀錄）

使用者裁示先完成遷移，美化延後；不追加裝飾、動畫或視覺精修。既有原生樣式保留。

可攜字型已完成109片（含凪微子集）、381/0無system fallback glyph/shaping/static400 gate。根import、Windows export及PCK資料/hash驗證已實際通過；這些不代替UI功能等價驗收。Windows舊3frame smoke已被更嚴格真功能診斷取代。

原生百科pure Markdown26/0、external18/0、cards76/0曾綠；後續index/cards/共用collation接線仍待重驗。戰鬥原案例實際122，子工正逐組補真斷言與操作對映，不能用早期121盤點收口。營運正式seed3前次失敗已由後端修復，UI run/campaign_run仍待重驗；crew空座/有人時formation controlMode與draftError兩原斷言仍由UI承接。

真UI async_flow、page_refresh、job_reaper、借用session ownership及shell安全關閉已落地，首個小正式closure Page整合gate尚待排。關閉/隱頁取消自己job並持有至安全join，不做同步AI fallback。CLI --release-smoke / Web ?release-smoke=1 限定診斷已落，正常入口不啟動；RELEASE_READY要求真controller/session、背景job完成接受及至少一replay command，含前後hash與完整timings。這些新接線尚未compile/實跑，不宣稱完成。

本次raw BattleSession契約補遷只改 game/ui/battle/session.gd、controller.gd、page.gd，沒有改game/sim/rules/ai。原據為src/ui-adapter/vm/session.ts:30/39（autoAdvance預設true及建構自推）、85–89（成功submit後自推）、94–126（stepAi按單位回合聚合actor/events及advanceAi）。原生adapter新增context.sim直接入口、advance_ai與step_once；Controller以boundedReplay選同步raw聚合或Page逐command回放。Page顯式autoAdvance=false/boundedReplay=true，避免玩家頁面觸發同步planner。三檔新版本尚待async_runner60與raw parity重驗；目前正在驗的Web PCK是解凍前快照，其結果不背書本輪三檔。

原information/exits九CASE首輪（143859-365275900）實際24.04s、actual/effective1，207pass/6fail，六CASE整綠、三CASE真原預期紅；無SCRIPT ERROR/leak/timeout，規則preview/objectives結果一致。父修game/ui/battle/units.gd配件完整id/slot/name/functions（能力、資源、調整資源、性能、防護層與原registry fallback），details.gd讓功能真正出現在原生部件詳情，mission.gd補回兩處原撤離限制文字。原斷言未放寬，三檔修後九CASE重驗待排；不能把首輪207assert當九CASE全綠。

同九CASE修後重驗（144443-081299400）26.88s actual/effective0，213assert/0FAIL、九個CASE_RESULT全零，無SCRIPT ERROR/leak/timeout，自有PID17872已離場。此九個來源資訊/出口case可記完整綠；不涵DOM/e2e、raw正式白手套三輪或其他來源case。修後來源fixtures/assert完全未變，保留首次紅燈證據。

root另授runtime MCP developer opt-in/inert與根editor插件，runtime owner用已cache SHA核zip prepare後，UI owner於上述自然term後新增project.godot editor_plugins.enabled指向res://addons/godot_mcp/plugin.cfg；沒有runtime autoload。此新增設定的正常import/opt-in smoke交runtime owner另排，尚未宣稱驗過。

容量專授口徑已由root明定：360限authored；正常Godot生成.uid/.import另列，12MB總量與單tracked檔<1MB不變，不能將手寫碼/向量歸generated。四主要UI樹目前242 authored+214 generated=456檔/3,189,355B，最大134,479B，未刪metadata；最終仍須加總wf/輔助授權路徑。允續原測項/必要修正。

重要校正：child後續親核viewmodel共用Fixture仍為8×8/2round變體。上述九CASE雖保原全部斷言、修前修後原生fixture未變，仍不能代表原完整scenario setup。213/0保留為小fixture原assert完整證據，九案source-complete標記降級，完整原case計數回舊keymap6/122。已要求default Fixture使用原完整scenario，只有來源本來closeSim/8×8者顯式縮圖，九組待正式setup重驗；commands6已改正式。不得刪歷史紅綠或以補強probe數冒原case全等價。

## 最新使用者收束裁示與必要功能結果

使用者要求只做必要測試、17:00關機；root裁16:25產品freeze/16:35重負載結束。已停止追完整122原案例與19e2e逐案鋪測，UI子工FINAL釋席，沒有另啟人手/測框架/美化。未驗的53已寫與54pending原case保留，不列通過。

兩原自然檔viewmodel23＋feedback14本輪Node baseline actual0 37/0（153143.log），source SHA不變；修後正式九案parent獨立審完整setup/assert/loop，153309-459426900 actual/effective0、348/0、九END全齊且無leak，這九才計完整來源證據，總15/122。歷史213/0只能縮小fixture下已移植部分assert，正式第一輪SCRIPTERROR/294/0亦保留，不追認。

root授原Web使用者契約已落routes.gd/url_codec.gd/web_navigation.gd與shell/wiki/Page薄接線：scenario/seed/size/spectate/anim，hash深入口、交叉連結與browser history；沒有mode玩法參數、沒有搬玩法JS。必要routes_runner首驗154204-142114000 actual/effective0、60/0、5.956秒engine；真Shell/wiki深entry懶載、query設定、真交叉Button與Back不重push均過。平台location IO注入用於headless，仍需最終成品刷新納入此新路由，不把既有release-smoke hook替代原使用者入口。

較早凍結PCK之Windows/Web真RELEASE_READY均已驗，同正式quarry seed1背景job完成accept/一命令與前後hash一致；新路由版最終PCK交export收束。原生普通頁pure apply/action_sink接縫已落但其完整DOM原呈現fixture未跑，不因它宣稱20原DOM案綠。必要真UIops run120待唯一排程，與ops backend短roundtrip分層。

stage-files.json為UI獨占dirty/authored與正常generated metadata精確清單，不含他人dirty；root明授project設定與8gdignore另列。ignored node_modules/dist marker保持local不force。必要UIops終局/最終UID後刷新清單，不改已驗產品除必要首差。

## 最終凍結狀態

UI產品已凍結，不再追加測試/功能/美化。最後窄修basic（161525-083757600）effective124/engine1、120.465s，PID10444及子樹查空；tick60827在root.add_child(真OpsPage)前，直到期限仍未page-added，無SCRIPT ERROR/FAIL。pendingChoice預覽短路依原snapshot.ts198–200保持相同disabled優先序與文字，但沒有證明它是唯一首載成本或已改善可用性。營運backend真17/0與營運UI首次掛頁未完成驗證須分開；不可將UI三頁全稱已驗可用。原完整run與薄basic兩模式保留，沒有刪原assert/擴120。

最後必要結果：Web query/hash/history 60/0；原生Page async生命週期17/0；原兩檔Node37/0；正式資訊/出口9案348/0；可攜字型381/0；較早PCK Windows/Web真job accept/command/hash相合。後續新路由與最終窄修PCK由export/root刷新核驗，不追認未跑原案例/DOM/e2e。未驗範圍與時間限制保留。

## 收線補充：營運首次掛頁已確認修通

root最後專授僅改Vm.button：pendingChoices非空且非choose先沿原snapshot.ts198–200回『先回應事件』disabled，保choice試跑/name-required與原disabled優先序，不改research呈現或規則。這避免首畫面41項research各做拒絕前後雙clone（約82次完整campaign圖拷貝）。

既有thin basic120實跑163858-854432600：55/0、engine/effective0、73.579s、非timeout，PID10436及子樹CIM查空，無SCRIPT ERROR/leak。載內容/真seed3建局後，掛真OpsPage前tick71810、掛後72339（529ms）；真Button單一choose前72438、後73104（666ms），後端Chosen事件確認，tick73135完成hide/dispose/owner釋放。測項還驗真pendingChoice、禁用頁籤、可用選擇按鈕及InputEvent映射，沒有先跑完opening或繞過正常Page。此前『首次頁未驗完成』風險由此窄範圍實證更新，但不宣稱整段營運旅程或性能達標。

剩餘仍未驗：122/19全量原案例、完整DOM呈現與人工觀感；本次最後窄修尚未重新產生/驗證獨立PCK。backend17/0、既有Windows/Web背景AI成品結果及路由60/0仍各按其原快照範圍記錄。產品/測試已freeze，不再追加或commit；後續durable整理與收線由root處理。
