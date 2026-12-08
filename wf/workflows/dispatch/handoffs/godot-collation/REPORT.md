# Godot 中文與 Unicode 排序

## 原始契約

原遊戲 `src/` 共有 64 處 `localeCompare`，遍及 33 個正式 TS 檔。58 處採宿主預設、5 處明定繁中、1 處明定英文數值排序。正式原始碼沒有直接呼叫 `Intl`。逐一列出檔案、行號、引數、locale 與輸入域，見 [呼叫盤點](calls.json)。e2e 的兩處重複戰鬥觀察視圖排序，src/mcp/sortie.test.ts 的兩處則協助測試選擇出戰單位與駕駛。另外，獨立美術工具以英文比較檔名，其第三方 Konva 使用文字分段 API。

原 Windows Node 24.16.0 使用 ICU 78.3、CLDR 48、Unicode 17，隱含 locale 為 zh-TW。繁中名稱、標籤、動態單位與存檔字串皆可含 Unicode。其他宿主未指定 locale 時由當地 ICU 選擇。Godot 的數值自然排序會把 u2 放在 u10 前，與普通預設比較相反，且把 é 與 e＋組合重音視為不同。實際非數值繁中案例為「中」排在 A 前，「上」排在「下」前，正式機體裡毛伊排在刑天前。原始輸入與既有 ASCII 證據見 [AI 領域稽核](../godot-ai/collation-input-domain.json)。

## 資料與方法

開發時從本機既有 Node 發行版取官方資料。ICU CmnD 索引裡的 ucadata.icu 位移 60,921,088、長 597,168 bytes。zh.res 的 collations/stroke/%%CollationBin 位移 61,919,056、長 228,146 bytes。zh_Hant.res 明定 stroke。抽取器核驗資料版本和 SHA-256，移除資料檔 header 後，使用 zlib 和 Godot PackedByteArray Resource 儲存。兩檔 265,908／82,108 bytes。生成方式為在 repo 根以 Python -IB 執行抽取器，帶原 Node 24.16.0 Windows x64 發行包中 node.exe 的完整路徑。[抽取器](../../../../../tests/godot/oracles/collation/extract_data.py) · [ICU 配發授權](../../../../../game/core/collation/LICENSE-ICU.txt)

GDScript 查 UTrie2、解多層 CE32 和 64-bit CE、套用 stroke 字系重排。實作參照官方資料格式與演算法，小型測試以相同 Node 的公開 localeCompare 產生期望值。遊戲輸入只由原始權重與字元上下文決定。[ICU collation](https://unicode-org.github.io/icu/userguide/collation/) · [固定版本的 CE 編碼](https://github.com/unicode-org/icu/blob/release-78.1/icu4c/source/i18n/collation.h) · [測試期望產生器](../../../../../tests/godot/oracles/collation/generate.mjs)

Unicode 17 的 NFC/NFD 由 ICU 編入 normalizer2.cpp，獨立資源表內的 nfkc.nrm 是相容分解，不可代用。以官方陣列大小及檔頭在同一個 node.exe 找到 indexes、trieIndex、trieData、extraData。四段長度 88、3,776、16,324、15,836 bytes。窄查九個字元，逐項解得 é、Å、Ǻ、Å、각、藏文 U+0F73、音符 U+1D15E 等分解值與兩個原樣組合記號。[ICU NFC 資料結構](https://github.com/unicode-org/icu/blob/release-78.1/icu4c/source/common/norm2_nfc_data.h)

正式資源清單是 `game/core/collation/root.tres`、`stroke.tres`、`nfc.tres`。第三檔 21,031 bytes，三者合計 369,047 bytes。Unicode-3.0 與隨 ICU 附帶的 notices 全文收於同目錄 LICENSE-ICU.txt，已通知發行線把授權附在 PCK 與發行目錄。三個資源都由 GDScript preload。抽取器與 Node 升版參考工具只供開發時重現；內容新增名稱時直接依既有正式 Unicode 資料排序。既有系統 ICU 72.1 與 Node 版本不同，瀏覽器的 Intl 只能供 Web 使用。此版在 Windows headless 使用原生資料解碼，共用程式可供 Web 匯出，匯出包內驗證歸發行線。

## API 與接線

`default_compare(a,b)` 對應原已驗 zh-TW，`zh_hant_compare(a,b)` 對應明定的繁中筆畫，`en_numeric_compare(a,b)` 對應英語與 numeric=true。三者接受兩個 Godot String，回傳 -1、0 或 1。`stable_sort(items,less)` 原地穩定排序 Array，回傳 void；傳入的 less(a,b) 只在 a 嚴格在 b 前時回傳 true，完整 comparator 判平手會保持原輸入順序。[共享比較器](../../../../../game/core/collation/collation.gd)

比較時做 canonical 分解、combining class 重排、逐層權重、收縮／擴張／前綴與可跳記號。英語數值使用 ICU decimal digit tag 與每段至多 254 位的原編碼。有限的 context 樹按官方表 offset 配置，Mutex 保護首次建構。每次比較的字串與權重陣列只留在呼叫內。

已對 AI、百科、營運、MCP／sim 及發行 owner 公布介面、原始呼叫位置與測試證據。原 TS 明定 localeCompare 的點改用對應比較器，普通 JS Array.sort 與 UTF-16 canonical key 維持各自語義。各 owner 負責產品接線與整合測試。共享 runner 與 core README 交 battle owner 更新。

## 驗證與邊界

原 Node 130600 產生首批 12 個正式機體名／28 對字串／穩定序。首次 native 探針遇到 Tree 名稱遮蔽，改名後 131039-339078400 實跑 17/0。第二批原 Node 131856 重現 346 對 Unicode 與數字邊例、298 筆穩定排序輸入、三模式，退出 0 且原 source 未變。131900 原生首差為三個索引陣列整數與 JSON binary64 型別有別，逐位數值和排序相同。測試改為先驗每個索引為範圍內整數，再以精確 binary64 數值比位置。比較器未因測試調整。[邊例來源](../../../../../tests/godot/oracles/collation/edge_cases.mjs)

最終 131941-831166500 共 **2,059 passed／0 failed**，引擎與 wrapper 皆退出 0，2.4105 秒，無 timeout 或腳本錯誤。這涵蓋原 AI 486 項順序、三模式正式名與同權重穩定位序、中文與字系重排、重音與 canonical equivalents、不相鄰 combining marks、泰文、補充平面、未指派字元、Unicode 數字、254 位分段及前導零。已驗向量沒有排序差異。比較器針對 Godot 可表示的 Unicode scalar 字串，其餘宿主預設 locale、U+0000 與孤立 UTF-16 surrogate 的邊界依原遷移契約。驗證涵蓋有界輸入，未窮舉所有字串。[原生測試](../../../../../tests/godot/core/collation/suite.gd)

精確重驗命令如下。已有固定向量時直接執行第三條。Node／Godot 採 battle 序列槽，從 Windows 專案根執行。

```powershell
python -IB tests/godot/battle_baseline.py --group ai --oracle tests/godot/oracles/collation/generate.mjs --timeout 30
python -IB tests/godot/battle_baseline.py --group ai --oracle tests/godot/oracles/collation/edge_cases.mjs --timeout 30
python -IB scripts/godot/headless.py --timeout 60 -- res://tests/godot/core/collation/suite.gd
```

本線四個交付目錄共 23 檔、合計少於 480,000 bytes。最大檔為 265,908 bytes，最長程式 121 行。盤點資料用 tabledb 查核，呼叫點用 rg 核對。所有本線程序均已退出，無新增工具鏈或執行期外部程序。其餘領域的接線與跨域驗收由對應 owner 續管。
