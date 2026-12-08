# Godot AI 移植

## 做了什麼

將原 22 個 AI 生產模組移植至 `game/ai/`，保留七種 policy、陣營策略與個別代理、情報遮蔽、支援與部位估值、個體與整隊撤退、部署區搜索，以及 PCG32 串流 101。資料鍵沿用原形狀。規則 adapter 對查詢失敗逐層短路，保留命令拒絕，並將上游 `stop` 即時傳回。

## 產出

領導補充：正式Unicode單位ID入口與四處排序使用鏈列於[排序輸入域稽核](collation-input-domain.json)。直接UnitInit、未限propertyNames的scenario slot及舊save/replay都可傳Unicode單位ID；內容parseId的ASCII正則不是這些入口的限制。當時非ASCII回退不是完整等價；後續已由父線接共用ICU排序，未新增禁止輸入來掩蓋缺口。

[AI API](../../../../../game/ai/README.md)、[原生套件](../../../../../tests/godot/ai/suite.gd)、[逐指令正式規則對照](../../../../../tests/godot/ai/integration_spec.gd)、[正式效果估值對照](../../../../../tests/godot/ai/effects_spec.gd) 及 [來源覆蓋表](coverage.json)。覆蓋表記 22 個生產來源檔與 127 個原測案例。每個舊案例已有具名的新測或多案例等價對應，覆蓋表的 native-green 指連結的原生套件已實跑，仍待真規則驗證的列保留 mapped。

領導實跑首批 Node oracle 成功，產出五份共 386,753 bytes；含排序 metadata 的重產版 exit 0、405,333 bytes；七個原生短套件修後實際 exit 0、880 通過、0 失敗，無 SCRIPT ERROR（headless-20261208-104921-576390700.log）。其中 486 個排序輸入與六項相等穩定序和 Node 一致，並命中跨 2^53 的數值首差反例。後續發現舊 oracle 線路會省略 own undefined 或把陣列 undefined 寫成 null，已改用共用測試 codec 保留欄位存在性、非有限數、負零與容器引用；已使用共用 codec v2 重錄三份來源 oracle。使用共用 JS JSON 編碼候選排序鍵與守區進度，快照目標資料採執行緒隔離的身分快取，正式私有快照由使用範圍釋放。代理記憶、指令副本、情報、策略記憶及搜索深複製改走共用 clone_value，顯式傳遞 Result 並保留容器別名及循環。

## 沒做到或證據不足

正式規則逐步整合、效果估值及正式情境案例待領導排程。正式案例可按角色、設定、20 輪與 60 輪個別執行，各案例印起迄。880 項是先前線路的原生邊界證據，尚不能替代保真快照與正式規則驗收。舊黃金與原 TS 行為基準唯讀。

原 `localeCompare` 用於指揮者同級排序、狩獵目標與護送者等距排序、輪替後側友軍等距排序，四處均讀戰鬥單位 ID。UnitInit.id 可接受自訂 Unicode，scenario slot 也可衍生 Unicode id。靜態來源掃描涵蓋 98 份 scenario、833 個 slot 生成項、28 個 JSON 明列 unit id 與 146 個 TS 字面 unit id，去重 93 個且均為 ASCII。格式仍允許掃描域外的 Unicode id。本輪 Windows 原生 Node 24.16.0 使用 ICU 78.3、Unicode 17.0 與 CLDR 48.0，預設 locale 為 zh-TW，resolvedOptions 為 usage=sort、sensitivity=variant、ignorePunctuation=false、collation=default、numeric=false、caseFirst=false。產出 486 項順序向量，涵 95 個可印 ASCII 字元、多字串大小寫與數字、93 個現有 ID 及棄機步兵及召喚增援的衍生 ID，另有六項相等穩定性向量。舊版亦曾在 WSL 和瀏覽器執行，未指定 locale 的 localeCompare 由各宿主決定；本輪 Windows 基準不能推導其他宿主在 Unicode ID 上相同。此處保留原宿主差異；後續已固定本輪Windows參考locale並實作共用ICU資料演算法，見父線更新。


## 父線後續更新

共用純GD Collation三模式、正規化、穩定序與擴展Unicode向量2059/0（131941）；AI四個正式消費點接線後384/0（132217），不再用ASCII近似回退。詳見 [排序報告](../godot-collation/REPORT.md) 與 [AI API](../../../../../game/ai/README.md)。

背景session的七種原生policy配置快照、私有worker回呼重建與主線register交錯24/0（133434），custom/nested Callable與重複install拒絕，join後registry count0。完整async session由sim線另驗；AI effects/formal等尚未完成，不以這些短gate取代完整127案映射。

ContentDB caller現役稽核為25列 [audit](content-clone-audit.json)。一筆本輪未追蹤integration prototype已搬移ignored保留，完整原row另存 [歷史資料](content-clone-history.json)，其source_path只是歷史文字，不讓fresh clone依賴ignored檔。正式services row未改。

原工人調查、舊失敗與命令保留於 [驗證歷史](verification-history.md)，勿將當時planned/未解決狀態當目前結論。
