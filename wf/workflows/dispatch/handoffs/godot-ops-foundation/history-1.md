# 原報告歷史 1

此附件逐字保存分拆前報告；目前狀態以 [REPORT](REPORT.md) 為準。

# 營運地基地圖移植：驗證中

state／content／world 共56個產品GDScript已初譯，無TS runtime，尚未commit；不是完整地基驗收完成。公開接縫在 [api.json](api.json)，23個來源測試檔的具體對應與缺口在 [coverage.json](coverage.json)，38個來源structuredClone與5個淺複製的逐點審計在 [clone-audit.json](clone-audit.json)。完整接手路徑、依賴、未驗狀態與13項精確命令在 [handoff.json](handoff.json)，父線自本線釋位後接回全部寫入權。

## 產品與接縫

保留camelCase資料鍵、snake_case方法與檔名；原CmdResult不套value，原throw以core Result傳遞，nullable查詢另分。ctx.emit為Callable。開局／war／crew／time循環以精確runtime load切斷。每個程式檔未超過300行，所有本線單檔小於1 MB。

WorldDB.create_world_db(packs,tables)現回Result，先拒循環，再以共用clone複製整圖並freeze；new()只供空DB。get_def／require_def／all保留原查找、排序及不可變定義，all回傳陣列副本。ops loader維持raw {db,world,errors,warnings}；只在core.db==null停止，普通errors保留partial core DB並繼續world載入。非法非純或循環world定義會world=null並追加issue，不建立空fallback DB。這是GDScript非法graph拒絕邊界，合法JSON載入不改。

產品38個原structuredClone對應37個core clone_value呼叫（salvage兩互斥branch合一），保留alias與失敗傳遞；產品duplicate(true)已為0。ledger／capacity／attrs與footprint／path cell map的原shallow spread仍是淺複製。另恢復來源失敗前寫入順序：ledger先落帳再emit；blight rebuild先清空再逐筆寫入；rift phase、sealed pressure、ruin kind的先後；孤立patch事件保留literal own undefined而拒絕。

## 已有動態證據

所有Node/npm/Godot均由父線向battle取得唯一排程執行，本線未自行啟動。產品全ops compile曾150/0、effective exit0且無SCRIPT ERROR（`.godot-tools/foundation/headless-20261208-103436-126986700.log`，涵蓋56本線產品）。後續工廠／失敗順序與graph comparator的compile曾33/0（`115047-223280700`）；最近cache窗口compile為34/0、exit0、無SCRIPT ERROR（`headless121703-814760000`）。compile不代表領域行為驗收。

首輪state＋grid短驗可載入且未報本線失敗；合併四域327 pass／2 fail屬text（`headless-20261208-094559.log`）。首次完整content實跑93.65秒、59 pass／1 fail、exit1，真base load成功，checker測試list撞名SCRIPT ERROR（`headless-20261208-103814-387698000.log`）；已修place_list。尚未以此取得new_campaign／worldgen parity綠燈。

共同測試codec正式位於`tests/godot/oracles/value_codec.mjs`與`tests/godot/value_codec.gd`，本線受轉授實作後已交回battle持有。v1 probe曾31/0；目前v2以IEEE bits傳非safe-integer有限數字，own undefined／null／缺鍵、−0／nonfinite、alias與marker碰撞拒絕均保留。v2 source exit0、16負例（`oracle-foundation-113327`）；native49/0、exit0且無SCRIPT ERROR（`headless-113337-093681800`）。snapshot bits與產品Files.parse_json十進位exact bits分開測，包含subnormal、roll 60.711465240456164及unsafe integer；wire/save原JSON −0→0不變。

seed7初始來源oracle已嚴格v1錄製：242,227 bytes，canonical hash `27a1c0793460437a`，ownUndefined0／aliases1／negativeZero0／nonfinite0（`oracle-foundation-20261208-110923.json`，exit0）。唯一已定位alias為rifts/rift-11/at/cell與patches/patch-12/cells/0。native已加is_same、獨立clone後mutation同步與原資料隔離；v2重錄及完整native parity仍待排。舊plain JSON oracle是歷史來源證據，不能作完整graph證據。

record-cache來源小向量已exit0（`oracle-foundation-20261208-114350.json`），actor-cache.json 2,651 bytes，14觀察全部source assertions綠：11個cost、3個path，證實兩state交替、同day/count故意stale、跨日/count刷新、舊closure快照及path副本隔離。產品cache尚未改。

Compare已採單次比較上下文，以core identity bucket＋is_same雙向配對容器，拒絕alias拆散與不同容器錯合併，重訪相同pair即停止。Dictionary鍵必須是String，int/int精確、int/float反轉精確且限int64可轉範圍，±0分開、NaN採Object.is。Dictionary／Array alias正反例與cycle終止均包含在33/0及後續34/0中。

## 尚未完成

state/world首輪254/1（`115725-662247200`）只有clock Dictionary int1／float1.0假紅，已只改既定比較器。後續state/world/cache probe已355/0、exit0且無SCRIPT ERROR（`headless121713-297062700`），原14個cache來源向量、指定state隔離、24暫態釋放、WorldDB graph與25個失敗順序均跑到。此綠燈發生在最新finite窗口之前。該probe含WorldDB alias／freeze／cycle／Callable失敗、core工廠失敗與partial DB保留，以及failure_cases對部分寫入與原事件拒絕順序的明確斷言。故障注入僅驗原throw前順序，不代替真內容整合。

本輪新產品窗口已修checker錯誤順序為grid→lords→places，並加複合壞例；actor_goals固定literal的target保留own undefined，必要actor_plan consumer只將運算變數視為缺值，不抹原goal鍵。普通world與content測試deep clone已逐點改共用clone Result，已含於34/0編譯；完整world行為仍待跑。WorldDB metadata中的actor cache目前強持有歷史CampaignState，與TS WeakMap生命期不同；root已依record-cache證據採明確ownership釋放API；有界最近state或ctx生命期方案未採用。正式owner接線與新probe綠燈前，長campaign驗證仍暫不跑。

完整來源覆蓋仍有大量長期actor／encounter／market rep-gate／lords／CLI反例待補，詳coverage，不以suite存在冒稱全覆蓋。record-world七域recorder與codec consumer已備但尚未錄製；各檔寫前有1 MB gate。worldgen兩圖byte、checker正反例、真initial全欄與hash、跨線劇情／日結／出戰回寫仍待動態綠燈。

content可依initial／checker／worldgen群分段，預設仍全跑；checker可分validator／loader。快速validator fixture重用已驗core DB、複製world表並走production normalization；保留真loader排序／override／keymap，另有mutation全world與錯誤對照證據案例，不能互冒驗收。階段均有進度與耗時標記。

## 邊界與後續工具

