# ops localeCompare 接線：消費點對照通過

已親讀新 brief、更新的 SESSION／WAIT／inbox 與兩項 Godot skills；沿用本 session 已讀的 wf／core／migration 規矩。原 src 與其他行為均未改，沒有 Node／Godot 自跑、GUI、網路或 commit。

[逐點映射](mapping.json) 包含原 39 點、來源比較器全文、native split 路徑、實際 helper、捕捉參數、locale 與 owner。38 點使用 default_compare，僅 text/names 原 en numeric 位點使用 en_numeric_compare。共 36 個實際比較器：35 個由本線接入 27 個原產品檔，#37 encounter_choice 由父線接入。actor topup／generate 兩個 allPlaces 重複 sort 委派給已排序的 all_places 出口；market 的兩個原分支共用同一 native 最低門檻比較器。

collation owner 正式放行 API：default_compare／en_numeric_compare 回 -1／0／1；stable_sort(items,less) 原地排序且 void，less false／false 時保留原輸入順序。共享 helper 的實測證據為 `headless-20261208-131941-831166500`，2059／0、actual／effective 0，涵蓋三模式、穩定序、346 邊對、298 字串與原 AI486。這是共享 helper 證據；父線後續消費點實測另為2528／0，兩者分開記錄。

產品的字串次鍵改用共用 helper，原 numeric 主鍵與升降序保留；numeric 比較採成對小於／大於分支，保留原 JS 差值為 NaN 時繼續下一鍵的行為。整個 comparator 相等時交給共享 stable_sort，不另加 ID 或 index tie-break。原本誤譯成 bare key sort 的帳號、actor 與 contributions 三點，以及 all_places 的 Map 插入順序已按來源修回；其他原裸 sort 不更換。

消費點向量生成器從每個原 localeCompare 所在行擷取完整 sort callback，以原 cellKey／chebyshev／distance 函式產生期望。39 點各有 mixed、reversed、相等鍵、numeric NaN 雙元素四組，共預期 156 組；包含 Unicode、預設非 numeric ID 與 en numeric ID。NaN 僅雙元素測 fallthrough，不主張 V8 對大型非傳遞比較器的特定排序演算法。市場 repGate 使用已解析的 numeric gate 輸入表，與 native 預先計算 gates 的比較器邊界一致；這是比較器 unit，完整交易仍由原營運 146 案驗收，不以此替代。

native suite 會載入全部 28 個 consumer 檔並持有 Script，呼叫產品實際使用的同一 `_collation_N` helper；使用共用 stable_sort 對照原 Node 索引序，檢查元素數據與身份。fixture 採共用 v2 codec，NAN 不經 JSON 的 null 正規化。父線已在唯一槽順序實跑source156向量與native2528／0；完整交易／命令流程仍另驗。

唯一排程命令由父線交 battle：先 `python -IB tests/godot/ops/oracle_runner.py validation --script record-ops-collation.mjs --timeout 30`；父線 validation 入口只 import 本線 generate.mjs，維持 repo 內 tmp／log／userdata 與低 priority／timeout PID 樹。再跑 `python -IB scripts/godot/headless.py --script res://tests/godot/ops/collation/runner.gd --timeout 90`。反向 runner 同命令加 `-- --force-failure` 應 exit 1。若 source 超容量，產檔前 assert 拒絕，回報父線，不能刪向量過 gate。

export 解凍後已把 suite 的 NaN 純度深比較切到既有 `tests/godot/ops/content/compare.gd.first_difference`，不經 canonical hash；另逐個元素 is_same 驗原身份。所有 GD／resources 現已再次凍結，交上述兩個短驗。共享 Compare 及 collation 均不由本線修改。支援字串域依原 core 契約為 Godot 可表示的 Unicode scalar，排除 U+0000 與孤立 UTF16 surrogate。

本線新檔 gate 為 10，總容量 1 MB，每檔小於 1 MB、腳本不超 300 行。最終限定 diff-check exit 0，brief_lint strict 0；27 個本線產品與 7 個新 artifact（含 export 自動 uid）共約 227 KB，最大約 21 KB，無超行或行尾空白。preload 圖 84 nodes、missing 0／cycle 0。後續生成466652bytes向量前，生成器已通過整個任務容量與件數gate。無本線殘留程序；父線獨佔的六檔只有讀取，#37 具體改法由父線完成。

首次 source30 已實跑 exit 1、0.419 秒，log `.godot-tools/ops/oracle-validation-20261208-133705.log`；#43 的 sort 起點在 localeCompare 前一行，原逐行擷取因此明確失敗且沒有寫出不完整向量。已改從精確來源行定位 locale，再在完整檔案向前找 sort 起點並配對括號，仍擷取原函式而非手抄期望；修後source actual0（oracle-validation-20261208-134310，1.378秒）；確認Node6760離場後，native actual/effective0、2528pass／0fail（headless-20261208-134325-344298200，8.297秒），無SCRIPT ERROR，Godot35780樹已核清、時槽交還。

父線已明確接手 source30／native90 排程及首差，要求本線在只剩排程時 final 釋席。所有產品、測試 GD 與修正後 source 生成器均已凍結；39點消費驗證與正常退出碼已通過；--force-failure負向退出碼尚未跑，不將這項單元驗證當完整營運驗收。原 services 的 146 案後續分批工具是父線新 scope，本次沒有回頭修改。
