# wiki 有界續接

產品與測項已凍結；本線停止，不再啟負載。父UI接續，釋出slot供root的通用Unicode comparator線。

1. 向battle排 `python -IB scripts/godot/headless.py --timeout 45 --script res://tests/godot/ui/wiki/external_runner.gd`，再另排 `python -IB scripts/godot/headless.py --timeout 30 --script res://tests/godot/ui/wiki/cards_runner.gd`。兩者尚未實跑。external含safe URL訊號正反例、360長中文可見Button界線、shell重入保view、導航cancel debounce、年表時代/勢力links；cards含原cards語意欄值與未知欄展開。共享font_data錯已由父改成data，但本線未重驗此修正。禁止GUI/瀏覽器/網路；外連只用recording Callable。
2. root comparator提供通用API後，接index.ts189分類順序、list.ts39–40列表與60面向、relations.ts16勢力、search.ts34搜尋同分。native精確位置見REPORT及coverage.ordering_gap。現碼點/插入序是已確認缺口，不能硬編oracle已排結果，不能說已等價。
3. Markdown原10案逐項仍需補原生精準證據：目前RichText與Control可呈現既有主要結構，但沒有原AST逐項、64層病態、完整plainText等價。搜尋body目前直接取公開body字串，未用原plainText，屬實作差異。對照src/ui-adapter/vm/wiki/markdown.test.ts、views.test.ts第二案、markdown.ts與search.ts；不要把details_suite的部分例子叫全覆蓋。
4. 原cards仍有精確呈現差異需核：lore.test.ts第四案mercPolicy的4／5、5／5目前通用值僅顯示數字；未知欄收合區只在有未知欄時建立（原每卡皆有raw）。generic欄位卡保留資料，但原DOM的全部table/kv/AST形狀並未逐項鏡像。cards_runner只補語意，不等於所有原斷言已覆蓋。
5. 父app_suite接三頁真場景、F1往返戰鬥狀態與持久百科閱讀；source vm/route.test.ts、dom/shell.test.ts、e2e/wiki.spec.ts。wiki.navigate接受完整route或wiki view，完整route缺view時保持閱讀頁；外連route只emit給父，不改閱讀。父補code-map/WAIT_USER，人工觀感/字形截斷/觸控仍未驗。

最後實際：主runner15882/0斷言、正式2932entries/base2217/cards2932/issues0；wrapper exit1因當時shared/fonts.gd17，非timeout。證據.godot-tools/foundation/headless-20261208-124631-936465800.log/json，engine exit0、wrapper1、27.961秒、PID25136自然結束，handle4015回收。其後小修改只待上述受影響短測；無本線live。

檔案完整清單、責任、容量與SHA見inventory.json（tabledb）；API見game/ui/wiki/README.md。原案62列逐項mapping見coverage.json，狀態仍partial，禁止改成全綠。
