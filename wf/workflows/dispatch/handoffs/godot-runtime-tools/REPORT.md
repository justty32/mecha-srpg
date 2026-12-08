# 原生遊戲 MCP 與工具交接

產品已凍結，無本線存活程序。26個遊玩工具已接原生API；協定／stdio／loopback、battle代表子流程、薄campaign入口及真root開發MCP已有證據。不能宣稱全部原測等價或整條工具線完整驗收。使用者裁示只做必要測試，未驗項保留，不再追加負載。

## 已驗事實

協定runner為22/0，故意失敗反驗22/1且實際exit1。完整server compile修cycle後actual/effective0、無engine錯誤或洩漏，證據`headless-20261208-131054-193558600.json`。原26工具schema／說明由安全Node metadata程序錄製，未呼叫截圖，見[baseline](../../../../../tests/godot/oracles/mcp/baseline.json)。

真stdio保原1.2MB UTF-8、notification／batch／schema／EOF，追加空白與escape id、raw NUL、最後partial JSON EOF；actual/effective0、failures=[]、nativePID34392 exit0/waited、16.445秒。證據`.godot-tools/mcp/process-1796711891354446300.json`與同stamp native檔。真loopback共享battle session／observe ID與hash／文字CLI／invalid與unknown exit1／stop全過；servePID5976、nativePID37240皆exit0/waited，listener釋放，證據`loopback-1796710558665865000.json`。

薄campaign-smoke為RESULT11/0、actual/effective0、73.696秒，PID15288自然exit0/waited；new→view pendingChoice→advance正常停0天→save blob與hash型態→close全部完成，無SCRIPT ERROR／洩漏。證據`.godot-tools/foundation/headless-20261208-161234-551513100.json`及log。未重做完整opening、長auto或153秒backend roundtrip；campaign_load handler已寫但本線wire整合未取得完成證據。

battle新局／觀察與legal查詢純度／batch拒停／save-load hash／損壞hash拒絕／close，在首輪basic中跑至結束且無battle FAIL，之後進campaign。整個basic因campaign模板錯誤與180秒backstop失敗，故這是子流程觀測，不冒充獨立全綠suite。該模板Dictionary與String比較已由Ops owner精確修正，薄campaign重驗已過。

真root開發MCP（不是sandbox）read-only smoke為actual/effective0、30.425秒，PID4524 exit0/waited、無engine錯誤／洩漏；get_project_info精確為Mecha SRPG與C:/code/mine/mecha-srpg/。init2025-11-25、notification202、list23、origin403、列scene/scripts及讀game/mcp/server.gd全通，未寫煙測資源；終局後exclusive bind16505成功。證據`.godot-tools/runtime/mcp-console-1796714357236100100.json`及log。普通editor/export相容沿用export無opt-in成功證據；專用native_import_test保留但未執行。

tools helper graph為15/0、actual/effective0，證據`headless-20261208-142754-541584700.json`；包含統計、CLI flags與lore小型正反。其後lore嚴格JSON／JS equality／日期邊界增量尚未取得真CLI證據。

fuzz已取得zero、2000ms初始化硬終止與seed2218/random/jobs1真trial的actual/effective0。真trial為6steps、midSaveStep0、completed1/1、findings=[]／hardRuns0，worker24756 exit0/contentReady/done；caller18492、supervisor1776及console shim25372等自有樹全部離場，證據`headless-20261208-160521-605304200.json`。初始化硬終止兩worker4276/37160 actualExit124且未contentReady，不能當場內deadline。詳見[子線REPORT](../godot-runtime-tools-fuzz/REPORT.md)。

## 明確未驗／限制

`game-mcp.py --project`已實作canonical repo邊界、逐元件拒link、要求project.godot；battle/campaign同project、runtime及相對endpoint在選定project。獨立fixture已建立於`.godot-tools/mcp-project-fixture-1796716362085209300`，只改副本scenario名為`MCP-WT-2085209300`並存source SHA manifest；真marker程序測試未跑，不能宣稱WT辨識已驗。

`game-tools.py`正式launcher與check-lore路由已寫、Python AST通過；lore正式CLI、stats/sweep/scenario-measure真CLI與完整source對照未跑。core sim/probe及ops CLI/health由原owner持有，本線只接線，不重複玩法。

fuzz jobs2完整trial比較、場內硬deadline、AI/scenario與source等價未驗。明確Result error可映射no-throw finding；不可catch的engine故障仍為fatal，與原逐trial throw捕捉並非全部等價。沒有以初始化終止或一個非零exit冒充原語義。

安全原MCP34 source在120秒backstop回收，effective124、14案報成功、其餘未驗，沒有assert fail輸出；382個來源TS before/after digest不變。紀錄在`tests/godot/oracles/mcp/mcp-tests-baseline.json`。該版漏存Node PID是證據缺口；已taskkill自有樹並wait，終局唯讀CIM匹配src/mcp test argv無殘留，沒有按名稱kill。未追e2e或全source。來源對照表[coverage](coverage.json)不表示全綠。

ui_screenshot保留原名/schema及Callable provider接縫；headless無provider時明確isError。本次沒有圖片／GUI，原兩個成功PNG案environment-unverified，沒有假PNG或stub成功。

Python gameplay/developer MCP程序及fuzz Win32 Job gate目前Windows實證；game-tools有--godot及POSIX分支但Linux/WSL未實跑。Linux pureGD不能替代真stdio／loopback／Windows argv／Job驗證，未驗不能skip冒綠。

## 交付與stage

啟動與契約見[gameplay README](../../../../../game/mcp/README.md)、[API](../../../../../game/mcp/API.md)、[tools README](../../../../../game/tools/README.md)與[scripts README](../../../../../scripts/godot/README.md)。`.mcp.json`／`.codex`由root接；project插件啟用行由UI owner合入，無runtimeautoload。

精確自有路徑見[stage-files](stage-files.json)，vendor另見[vendor-stage-files](vendor-stage-files.json)，必要gate與未驗平台見[runtime-gates](runtime-gates.json)。上游兩README及LICENSE已逐byte存reference/godot-mcp-native，SHA確認；addon原文未刪，vendor-stage排除兩份addon README、納入reference三檔。pin與archive SHA留scripts README，MIT保留。vendor原addon99檔937356bytes、最大163757bytes；vendor/reference不混140自有檔gate。

歷史失敗保留：初compile Environment撞native class，engine1/effective124（125806-738187200）；次輪resource cycle洩漏effective1（130321-647353400），修後compile0。stdio首輪envelope失敗，舊失敗檔被後續成功覆寫，未冒稱仍有原檔。tools首輪Variant推導錯effective1（142630-325909900），修後15/0。basic180與完整campaign120分別effective124（155328-630460700、160158-191846200），只以後續薄campaign11/0覆其已驗切片，不抹掉未完成範圍。
