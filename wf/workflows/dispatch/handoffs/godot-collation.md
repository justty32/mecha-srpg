# 任務：解決原生Godot中文與Unicode排序相容

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀wf路由的investigation/feature-dev/testing/dev-env/dispatch/resources/team-model/common規矩、遷移spec/plan、Godot GDScript技能。不得只靠上層摘要。

## 背景與唯一目標

完整TS/Vite→Godot GDScript移植遇到真排序缺口：AI四處localeCompare不僅可能遇到Unicode unit ID，百科現有中文名稱也直接使用localeCompare(...,"zh-Hant")。不能以碼點序或Godot naturalcasecmp假冒等價。查清可行的原生方案、提出有證據的界線；可行且符合下列邊界時實作共享比較器，讓各owner接線。

## 範圍

可寫 `game/core/collation/`、`tests/godot/core/collation/`、`tests/godot/oracles/collation/`、本線交接附件。唯讀原src/game其他領域、現有測試/內容/資料；core README與runner由battle改，UI/AI/ops產品接線交原owner。不做：任何既有產品或source修改、刪檔、UI重做、全語言框架、Node/Python/PowerShell執行期橋接、擅改排序語義或加ASCII拒絕。件數gate 50檔，容量gate 8MB，單追蹤檔<1,000,000bytes、程式按責任<=300行；超過先回報。

## 已有證據與必要查核

原Windows Node24.16.0顯示ICU78.3/CLDR48/Unicode17，預設zh-TW；來源未明定locale的排序原本隨host，不能宣稱所有host舊Unicode行為都相同。原AI ASCII/current IDs486項及6穩定性向量已驗，任意Unicode尚未。Godot ClassDB未找到collator、TranslationServer.compare_locales不是字串collation；naturalcase/nocase已有大量不等價反例。原生binary似含ICU78但GDScript無已知公開collation API；本機系統ICU72不等同來源版本，不能偷偷替代。

入口證據：src/core/ids.ts內容parseId只收ASCII，但Id型別只是string；src/rules/state.ts UnitInit.id原樣存，flow只拒重複/出界/佔格；scenario slots不限制propertyNames，sim產slot-index，save讀字串不加ASCII。不可把內容ID的限制擴大到單位。

正式中文用例在src/ui-adapter/vm/wiki/{index,list,relations,search}.ts，明確zh-Hant；timeline有預設locale比較。src/ops/text/names.ts另有localeCompare("en",{numeric:true})，全repo還有預設locale ID/座標字串比較。開始先用rg完整盤點，分類實際語義與呼叫域，不只盯AI四處。與godot_ui確認wiki目前不等價的精確位置，與battle取得既有ASCII/helper/oracle，避免造重複較差版本。

## 方案限制與判斷

優先查本機Godot公開能力與可用資料，再評估純GDScript加正式Unicode/CLDR資料的最小可維護實作。若需要原生extension、新工具鏈、巨量資料或改契約，先以具體尺寸/依賴/平台/行為差異回報root，不直接實作或安裝。不能把目前名稱排序結果/測試oracle硬編進runtime，或只用單字rank卻宣稱一般collator（組合符、擴張/收縮、忽略字元與層級權重均要界定）。未知新內容必須有清楚行為，不能讓內容更新要重新借Node排序才可執行。

必要官方文件的小量查證可用web；下載程式/資料/套件須先報具體官方來源/用途/大小，由root依使用者偏好先告知。不要廣泛搜網/下載ICU整包，repo外檔只允窄範圍唯讀能力查核，不寫入、不啟動外部服務。若找不到完全等價的有界原生方法，給實際替代方案與反例，不能用口頭不可能當證據，也不能擅改測試綠燈。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg` | 全呼叫域與原始契約 |
| `python -B wf/tools/tabledb.py` | 大型盤點/證據表 |
| `python -IB scripts/godot/headless.py` | battle單一排程原生測試 |

## 資源與禁區

**可跑 godot headless 線**：所有Node/npm/Godot先向godot-battle排程，全隊一負載、低priority、threads2、repo-local temp/cache/userdata；不開GUI/鍵鼠/螢幕/截圖，不刪檔、不commit/push、不安裝、不寫repo外、不跑全庫wf-lint。最初只做有界調查/小向量，不直接展開全部Unicode重負載。子代理上限0，一席自行完成。

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-collation/REPORT.md`（同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-collation/REPORT.md`），含做了什麼/產出/未完成或證據不足/需要決定/以後應點名工具。早期方案先傳root，不等整個實作完才揭露代價。

## 驗收（固定4條）

1. 全部原localeCompare/Intl用法分域，來源locale/options/輸入合法範圍與實際已驗界線明確。
2. 至少一個原生可行方案有可重現證據；若須root選擇，附候選依賴/大小/平台與具體不等價反例，不擅自放寬。
3. 獲准的實作以原Node的成對比較與排序穩定性向量對照，含現有中文名、ASCII/數字、組合字與反例；測試不只讀自產資料。
4. API/REPORT/接線建議與未解邊界齊，無Node執行期橋接、容量合規、原source/測試未改、自己程序全退出。
