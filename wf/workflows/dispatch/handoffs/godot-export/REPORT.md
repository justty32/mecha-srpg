# Godot發行與CI交接

## 做了什麼

前次Windows及Web成品均實際完成RELEASE_READY（歷史快照，不背書最新Web包）：base/quarry-duel、seed1、真Page/controller/session、背景AI完成accept並回放1個命令。兩平台beforeHash皆20c855a82fead34d、afterHash皆cab5088953a65ed6，三個成功布林皆true。無commit、push、部署、GUI、截圖或repo外安裝。

五個官方模板皆以已授權絕對HTTP Range取得，核206、Content-Range、ZIP header、CRC、長度及version，未抓整包；ignored evidence明標未驗整包digest。Web採官方threads模板／內建PWA，固定Emscripten8與Godot2；root批准最小custom shell補SW lifecycle等待、15秒有界及最多一次reload，保query與錯誤判準。

## 產出

[發行與離線API](../../../../../scripts/godot/export/README.md)、[唯一stage manifest](../../../../../scripts/godot/export/native-stages.json)。Windows最新export實際0／39.320秒，strongREADY實際0／26.658秒，worker8.974秒。Web最新export實際0／43.246秒；Chrome裸server子路徑真READY實際0／148.969秒，COI及SharedArrayBuffer皆true、8workers、SW activated/controller正確。worker84.200秒，DB67.917秒、planning16.112秒；未宣稱性能達標。外層240含啟動與清理，內AI120不變。

Web證據在ignored export-build/browser-20261208-151331-420590600/evidence.json，19個精確自有Chrome handles皆自然退出，server32796／Chrome24480及52304 listener離場。Windows證據windows-ready.json/log。早期observer、檔案暫鎖、stock PWA race及120秒未完成皆保紅證據，不追認pass。

兩包PCK均3864entries、2947正式資料、109字型/remaps，全檔MD5與正式來源核對；TS/Node/tests/tools/addons/godot_mcp未入包，ICU與兩份OFL附輸出根。初次import0／61.394秒，當時metadata638檔97058bytes（歷史數量，後續可增），未stage或刪除。普通export無--mcp-server及addon啟服務訊息；後續Windows紀錄MCP runtime環境presence false，不回推早期未記錄環境。

離線API先ci.py --godot EXE --project PATH --import-only，再同參數--test-only；無下載／匯出，repo內實體project、指定exe、project-local cache/log，單一NATIVE_IMPORT_RESULT／NATIVE_TESTS_RESULT JSON marker。實際非零、ANSI engine error、資源leak、缺RESULT皆fail。預設Linux CI保持固定SHA editor／import／native／Web。18個純Python正反tests全綠（8+7+3），真repo/exe靜態preflight讀59stage成功；未另跑engine或全套。preset已因新routes來源純Python重生，必要reproducibility test重驗8/8。

## 未完成／證據不足

59stage只有3boundary、6foundation/rules/AI/sim、41ops與9UI含async。尚未納runtime MCP/tools/fuzz、新UI route專項、原e2e映射runner；不代表全部原來源assert/setup已忠實遷移。後續精確入口須加同一manifest。

Linux pure GD與portable CLI已有接線，整體Linux CI未實跑。Windows-only launcher／owned-job程序樹測項仍待Windows gate/job接線，不以skip當跨平台綠。完整長suite與fixtures仍由owners驗；workflow120分鐘及stage上限不是實測預估。沒有人工視覺／手機輸入或部署驗證。

最終snapshot已刷新並包含ops tally.gd Result(null)、templates String guard、UI route與pendingChoice窄修。Windows最新READY成功；Web最新READY因CDP前置逾時未驗，不能沿用前包成功。成功只證上述正式流程，非全功能等價。

## 需要決定

無新授權需求。API交cutover短整合，本線FINAL釋席；依root約16:25 followup只作最終Win/Web必要刷新與精簡READY，不跑59全CI，heavy以16:35前結束為目標。所有engine/browser仍須battle明授槽。

root追加授權的profile收口已落地：唯一manifest現66stage，預設release選已交付有界gate、full保原59嚴格回歸另加新入口；marker含profile/stageCount。services manifest只有1個selectedSource，嚴格runner須crew4/contracts2/war3，因此保full不放寬oracle。release納core/sim save、ops short roundtrip（owner17/0，153.569秒）、MCP protocol/compile、tools helper、UI routes/async；Windows launcher/owned-job/fuzz仍另列平台限制。追加profile選擇及missing-fixture仍失敗純Pythontest，native4/4、release8/8綠；browser既7/7未因無關修改重跑。沒有跑66套或engine。

## 最終交件（16:25）

最終Windows export handle81086 actual/effective0，152.935秒；strongREADY41465 actual/effective0，66.905秒，before/after hash與前次一致，job28.570秒、command1且accepted。最終Web export72260 actual/effective0，126.145秒。兩包均3870entries／2947正式data／109fonts，全payload與來源核對綠，舊TS/Node/tests/tools/addon禁入。

最後Chrome92967在CDP WebSocket handshake recv逾時，18.686秒，尚未Page/App，states=[]；沒有取得COI/worker/READY值。最新Web包只可稱匯出／PCK已驗，功能READY未驗。舊Web148.969秒真READY保留為舊快照證據。依battle不重試；自有browser35800/server39816及50631 listener均離場，browser tree cleanup true，無本線live。證據browser-20261208-162444-91874000/evidence.json。

最終source metadata只讀清點：game385檔7595bytes、tests230檔4536bytes、assets109檔86630bytes、addons46檔2843bytes，總770檔101604bytes，最大1030bytes。這是全部metadata當下數量，非宣稱全由本線新增；未stage或刪除。UI營運首次頁basic最後124，未驗保紅；新路由60/0是owner source證據，不冒稱已測新包deepURL。

## 握手缺陷修後最終補驗（16:38）

root另授工具窄修與同成品唯一重驗。cdp.py握手原socket1秒timeout未retry，現暫時timeout等至原deadline，保HTTP/accept驗證，constructor失敗即關自有socket。真loopback延遲1.2秒後成功及0.25秒deadline失敗／peer EOF清理皆驗；受影響test_browser僅跑一次8/8。未改遊戲或重匯。

同最新Web包Chrome95192實際0／166.813秒，SUCCESS true；裸server無COOP/COEP、子路徑／完整query保留、COI與SAB true、SW activated/controller正確、8workers。RELEASE_READY sessionBuilt/jobCompleted/accepted皆true、command1、beforeHash20c855a82fead34d→afterHashcab5088953a65ed6；worker69.561秒，性能未宣稱達標。證據browser-20261208-163532-592289200/evidence.json。14自有Chrome handles皆自然退出，forcedfalse／treeKilledfalse；server24360、Chrome28328及51704 listener均離場，無本線live。這次確證取代前節『最新Web READY未驗』狀態，前輪紅證據保留。

新UI Vm.button研究預覽窄修在本次已匯出成品之後，未包含於此成品；其必要UI頁gate另由root安排，不以Web READY替代營運頁驗收。
