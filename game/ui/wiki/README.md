# 原生百科

入口為 `res://scenes/wiki/page.tscn`。根Control在入樹前接收 `configure(context)`；正式情況自行經平台adapter讀取base/lore原始JSON，測試可傳wiki_files。db/world/seed原樣存於context，不更動戰役。

`refresh()`同一view保持所有Control、搜尋節點、焦點、游標及捲動；`navigate(route_or_view, replace=false)`接受shell route或wiki view，內部history支援返回；`handle_key(InputEventKey)`只處理可見頁。route_requested僅向shell要求battle頁。無全域輸入註冊，無Node／TS遊戲執行期。

純資料index在建立搜尋、引用、反向引用及年表之前剝除lore hidden；base維持原內容。rumor及possible分別標示傳聞、可能發生；possible不進年表。可查詢分類、面向與排序，完整閱讀語意化欄位、交叉連結、分組反向引用、年表及勢力關係。

來源責任：index.gd建索引與平台讀取；visibility.gd公開視圖；query.gd純查詢；page.gd持久頁與輸入；keys.gd讀取assets原樣百科鍵位；views.gd列表/年表/關係；cards.gd詳情；markdown.gd安全RichText與Control文件呈現。按責任拆檔，無新增class_name或autoload。

驗證入口是tests/godot/ui/wiki/runner.gd；原案逐項與未證明部分見交接coverage與REPORT。headless不代表人工美觀、字形截斷或實體觸控已驗收。

