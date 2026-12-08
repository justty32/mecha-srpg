# 原生百科工作證據

## 做了什麼

親讀交接、wf規矩與GDScript／nodes-scenes技能，將百科VM與DOM能力移到純GDScript與持久Control頁。正式base/lore走既有平台JSON讀取；公開索引先剝除hidden，搜尋、引用、反向引用、年表只接收公開資料。支援分類、面向、排序、全文搜尋、詳情、交叉引用、分組反向引用、年表及關係導覽；rumor標傳聞，possible事件不進年表。原樣assets/ui/wiki-keymap.json驅動提示與按鍵，保留Shift+B與問號。外連按父接縫只發安全http(s) route，不在wiki啟OS瀏覽器。

## 產出

game/ui/wiki/README.md為API與檔案責任；scenes/wiki/page.tscn為固定入口。主runner實例化真scene、Button／InputEvent路由，涵蓋公開索引正反例、1280/960/360、refresh焦點/游標/非零scroll與正式全包。details_suite另驗Markdown與core年齡；external_runner及cards_runner為小fixture補證據入口。coverage.json由tabledb建立，含直接百科8檔50案、route/shell邊界2檔9案、百科e2e1檔3案，共11檔62案；原brief的11不是直接百科測試檔數。

首輪battle代跑73通過／2失敗、exit1，問題為malformed null誤當hidden略過及測試dump未讀RichTextLabel，均已修。第二輪2026-12-08 12:46自然終局：15882斷言通過／0失敗，正式2932條目（base2217）、2932卡全數instantiate/free、issues0；包含每筆分類與引用target完整性、全部正式hidden真相反證。耗時27.961秒，Godot engine exit0，但wrapper實際exit1，唯一SCRIPT ERROR來自shared/fonts.gd:17對FontFile.font_data賦PackedByteArray；已回報父owner，本線未越界改shared。log/evidence為.godot-tools/foundation/headless-20261208-124631-936465800.log/json，PID25136自然結束、handle4015已回收。

靜態diff-check 0；有界wiki res路徑全存在。技能全根場景checker因無界掃描已停止自己唯一PID8616，無結果不當綠燈。全部產物低於60檔/2MB、每程式300行、單檔1MB gate；沒有TS/Node遊戲執行期依賴，未改舊測試、黃金、shared/shell/project/共享runner，未commit/push/下載/安裝/刪檔。

## 未完成或證據不足

第二輪斷言綠不代表整體綠：共享字型SCRIPT ERROR必須修後補驗。其後新增external route接縫，external_runner的http(s)/JavaScript/控制字/括號編碼、真頁360長中文所有可見Button界線，及cards_runner的逐欄值正例仍待battle短槽。coverage保留partial，未將15882斷言稱為62原案完全等價。

原AST／DOM資料形狀已改為Godot文件節點；完整64層病態、plainText搜尋摘要與原AST逐項尚無完整等價證據。Godot字串排序尚未證明等於TS zh-Hant localeCompare；英文fixture與grade排序有證據，中文ICU順序是明列缺口。URL hash/瀏覽器返回的原生等價與F1切頁保持戰鬥回合由父shell整合驗證。本線只證明wiki自身history、按鈕/鍵盤/route訊號。

沒有GUI、螢幕、鍵鼠或人工觀感驗收；美觀、字形截斷、實體觸控未驗。尚未修改父領地code-map/WAIT_USER等文件。

## 需要決定

無需使用者新增決策。父線須收件後完成共享字型、shell跨頁/外連整合、範圍外文件；中文collation與完整AST等價缺口不能被父coverage誤標完成。之後工具應點名rg、tabledb、經battle排程的headless.py --script、git diff --check與容量/行數核算，禁止用GUI補驗。

### 中文順序：已確認的產品缺口

原生目前未等價，沒有ICU中文比較器證據；英文fixture與15882斷言不能解除。index.ts189的分類group/kind/label zh-Hant排序，在index.gd94–96只有插入序；list.ts39–40的id locale與name/grade tie zh-Hant，在query.gd56–66只有碼點比較；list.ts60的面向label zh-Hant，在views.gd選項只有插入序；relations.ts16的勢力name zh-Hant，在query.gd關係只有entries插入序；search.ts34的同分name zh-Hant，在query.gd42是碼點比較。分類導航、列表、面向選項、搜尋同分、關係與相關反向引用分組都受影響，coverage已逐條增ordering_gap。本線未硬編oracle排序、未自下載或擴核心；待root指定的Unicode comparator owner提供通用契約後接線補證據。

父線2026-12-08要求即刻凍結釋席供Unicode comparator線，本線依指示停止。精確有界剩餘、source/native命令、API與最後證據見NEXT.md；全部產品/測項路徑、責任與SHA見inventory.json。cards/external短測由父接，不把待排測試當阻塞占席。wiki尚未全驗收，尤其中文順序、plainText與原AST/卡片精確呈現缺口仍真實存在。
