# Noto Sans TC 可攜字型

使用Google Fonts官方Noto Sans TC 400的完整108個Unicode WOFF2分片，另以官方Noto Sans JP 400單字微子集補正式人物名字「凪」（1,036bytes）。沒有自行切割字型二進位，也沒有安裝套件或複製Windows字型。共109字型檔、2,298,892 bytes，最大分片45,692 bytes，每檔均小於1,000,000 bytes。

授權為[SIL Open Font License 1.1](OFL.txt)，[JP授權](OFL-JP.txt)另保留，原授權不變。官方CSS保留於[source.css](source.css)及[source-jp.css](source-jp.css)，每片的來源URL、Unicode範圍、容量與SHA256已抽到[manifest.json](manifest.json)（109列）；metadata另含CSS與OFL核驗值。

共用fonts.gd以FontFile讀取原始WOFF2、FontVariation顯式設定wght400，並組成顯式fallback，關閉所有system fallback。這使Windows與Web使用同一組資產；實際Web匯出與人工字型觀感仍須獨立驗收，不能由Windows headless代替。

下載只在root已向使用者告知並專授的官方fonts.gstatic.com/notosanstc/v40與google/fonts OFL範圍內進行，最多3個HTTP並行、逐檔串流容量護欄。下載工具會拒絕覆寫；它不是遊戲執行期的一部分。
