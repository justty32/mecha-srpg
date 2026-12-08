# 原報告歷史 2

此附件逐字保存分拆前報告；目前狀態以 [REPORT](REPORT.md) 為準。

brief_lint --strict已0違規，範圍git diff --check已0。所有暫存、log、userdata留repo `.godot-tools/`，未GUI／網路／安裝／全庫lint／commit。兩個本輪舊codec草稿經父線轉授battle限定授權清除：git ls-files無列、全庫rg -uuu精確路徑exit1無命中、Resolve-Path限repo後，逐檔Remove-Item -LiteralPath非遞迴刪除；正式共同兩檔仍存在。

後續交接須點名rg、tabledb.py、brief_lint.py、headless.py、oracle_runner.py及git diff --check。SceneTree測試編譯入口必須用headless.py --script；RefCounted領域suite沿共用runner位置參數。所有動態排程仍只交父線／battle，無本線殘留程序。

測試解凍窗口已修clock比較；state/content/world所有測試duplicate(true)皆0，來源before／fixture深複製改共用core clone Result並顯式檢失敗。world economy另加真Singapore arrears3 embargo→cmd_pay_debt→arrears2解除跨線案例（未動態跑），不代替services的港費／通牒／扣船斷言。產品保持凍結。

root採明確ownership釋放：actors.forget_state_cache(state,world)為raw {depth,route}移除數，只刪指定world中is_same指定state的depth/route項，不LRU、不改day/count/stale或CampaignState欄位。caller必須確認該state不再使用才release；釋放後重訪可能重算，是新生命期契約，不能稱WeakMap完整等價。cache_cases讀已錄14source向量，比完整rows graph；另驗A清除/B保留、跨world隔離、舊closure、24個owner暫態釋放後項數有界、own undefined目標跨日消費。產品與新probe尚待重新compile/native。

finite cast靜查在 [finite-audit.json](finite-audit.json)：公開grid callback／mover mp、fog radius／Infinity days有真guard缺口；resupply/market_trade價格及instantiate最後池欄位已有上游數值不變量，不能盲改。callback raw null作blocked的既定nullable接縫與source explicit null拒絕需先釐清，不把合法blocked callback一律誤拒。此稽核排在新cache短驗凍結後，尚未動產品。

純小finite來源recorder已備 `record-finite.mjs`（未執行），保57個query的原throw文字／name、input own-key/type與before/after graph：callback null對undefined、mover missing/非法mp、air原型別拒絕、road字串/boolean/array JS除法、reveal radius/days拒絕不改state與合法大integer/額外alias。寫前1 MB gate；全部本線86檔約780 KB，未超6 MB／100檔。產品/cache GD維持凍結。

## 最後有限窗口與移交

finite／safeInteger專屬改動已完成後凍結，尚未取得這輪source/native綠燈。entry_cost只在原road除法做JS ToNumber：字串交共用NumberText.number、boolean固定0/1、Array.toString文字後同共用入口；非road保原型別。callback raw null非法，Result.success(null)或raw Undefined明確表示來源undefined／blocked，兩個既有native測試callback與獨立Dijkstra adapter已遷移。mover.mp與reveal radius有numeric guard，reveal days保Number.isInteger語義並拒Infinity，不誤用safe範圍限縮合法2^53 days。

真正Number.isSafeInteger入口改共用NumberText.is_safe_integer：state ids／event cell／clock、grid尺寸／RLE count／footprint、check_context safe分支（涵蓋worldgen/checker）、lord window。Number.isInteger檢查未泛改。parseCellKey與RLE count的原字串Number轉換亦用共同NumberText，不自造第二parser。resupply／market_price後段與instantiate池欄位的上游數值不變量保留。

57向量recorder為record-finite.mjs，native consumer為world/finite_cases.gd；目前finite.json不存在，務必先source錄製再跑native。consumer比較每個query前後map／mover／state及own-key、數字、完整雙向graph，另驗safeInteger綁定及三種callback邊界。已修source recorder中air undefined應blocked、road undefined才非法的靜態期望。初始initial-7.json目前仍v1，重錄必保sourceHash `23a553c174177fb12e4dc8020c995f0812d71e54b4ad2fa9aa05323ed32ae5d8`與canonicalHash `27a1c0793460437a`不變。

worldgen／checker／world七域source與native、完整initial、coverage剩餘原例全部交父線續接；不得把目前355/0當這些驗收完成。正式runner ownership清理由integration主責。WorldDB／Start入口與forget_state_cache責任已直接通知godot_ui。
