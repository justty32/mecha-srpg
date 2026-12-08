# 營運服務：交接後續驗，未完成

crew／contracts／war 第一版及 39 處 localeCompare 消費已接回父線；worker 釋席不是驗收完成。[接手表](handoff.json) 保留精確命令與待辦。

依使用者最新必要測試／17:00關機裁示，今天停止八個剩餘來源與完整146覆蓋；foreign emit adapter短probe及war stage2接縫也取消排程，保已寫未驗狀態。69／0歷史是在新增context adapter之前取得，不宣稱新adapter已驗；其屬測試工具，不是遊戲產品路徑。

原生 native-only 148／0 已驗（122140），後續 joint args/value graph、獨立 before 解碼與 oracle-owned cache 釋放反例待驗。39 排序來源 156 向量成功，真消費 2528／0；其後 Files parser 接線與 force-failure 仍待短驗。

最重要缺口為九個原來源共 146 案完整 oracle：crew 33、contracts 5、war 108。來源已拆成每次一個自然檔，可累積成功 part；metadata 25 正反已驗，但不代表 gameplay 通過。contracts/contracts 三案例已錄製，27 筆依自然切片跑完，一處回傳值紅燈已修且受影響十筆69／0；正式 CI 仍必須完整來源，不接受 partial／native-only 代替。

來源捕捉保 own Undefined、IEEE bits 與 joint call-output alias；資料分片每檔小於 1 MB，來源／shard SHA 和完整案例數均核對。所有失敗 timeout、原 API 接縫及已完成向量證據原文保留附件，不能刪除紅燈歷史。cockpit 兩個 UI VM 函式共三個原斷言由 UI 線另交原生證據。

歷史附件：[歷史 1](history-1.md)、[歷史 2](history-2.md)。各份低於 8192 bytes，分拆前內容依序完整保留。

contracts/contracts 首次可續分片來源三案全部 pass／無 skip，69.040 秒，但發布 actual exit2：885 去重 records／32 產物預計 12,889,826 bytes，services 總 13,407,763 bytes 超過 6 MB gate，沒有寫入 fixture。證據 oracle-services-20261208-142435.json/log；Node31540 已離場。這不是 native parity 成功，也不是原玩法斷言失敗。

依 root 核准改為自然域公開 API、完整 newCampaign constructor，以及明列的原測直接跨域 API；[九來源範圍與原呼叫行號](capture-scope-audit.json)。constructor 保完整 before/after/return 同圖，抑制重複內部 accessor；跨域根呼叫保留內部自然域原斷言接點。不放寬 6 MB／20 MB 容量。原本未錄的 contracts actionsDaily2／ledger 現也納入原生全圖對照；未支援 callback 明確拒絕，不能默默忽略。

新scope後 contracts/contracts 已實錄 actual exit0、21.325 秒（oracle-services-20261208-144305），三原案全 pass／無 skip，27 records／4 shards 共 1,135,525 bytes，最大433226 bytes、最大展開7313988 bytes。局部1,689,665 bytes／97非UID，全ops552實體／311非UID／4,262,269 bytes；原source SHA不變，Node27316已離場。成功part保存可續，完整146覆蓋仍false；下一為contracts partial native真回放，尚未通過。

後續war GridMap原API需要窄schema接縫：保留Uint8Array／Uint16Array／Set來源標記，對接既有GD Array／有序int-key Dictionary，保每格、範圍、順序與跨field/return身份；schema之外及不同view共用buffer明確拒絕。source grid_probe.mjs與native world/grid_adapter_probe.gd已備必要正反，尚未跑。共享pure-data codec和game/grid產品未更動；不能以contracts不涉GridMap的成功代此驗收。

首次 partial native 在 180.398 秒逾時：effective 124、engine 1、缺 RESULT，沒有 SCRIPT ERROR 或 FAIL；證據 headless-20261208-150144-669020400.log/json。records 1..19 均有 DONE／new_failures=0；第 20 筆第三案 newCampaign 尚未 DONE，不能稱整套通過。wrapper39876／console39672／engine32192 已離場。自然續跑選擇 contracts/contracts:2，只驗原 records20..27，保留原 shard count 與完整 before/after/return 圖；新增 read/decode/factory/invoke/compare 計時定位，不延長原 180 秒上限。回放主體已實際拆成 replay_area.gd，仍待此必要續驗。

第三案續片已終局 actual/effective1、123.494秒、49／1，所有 records20..27 均 DONE；證據 headless-20261208-152030-845063400.log/json，wrapper36808／console18548／engine1516 已離場。唯一差異 record25 settleContract 回傳 bool／null：TS void 在 fixture 為 returnKind=void 與 {$undefined:true}，既定公開 Result 接縫應為 null；產品卻洩漏 apply_ops_effects 的 true。已修為傳遞原 error、成功 Result(null)，未改 expected 或狀態 own Undefined。其他 26 筆共同圖無差仍不冒完整原 assert。

逐原 block 補 snapshot 獨立 mutation、pendingContracts 清空、接受／重複取消、精確 1／2 頭數及重複結算不變。下一僅原 shard records2/4/5/8/9/13/23/24/25/26 共十筆，完整資料與 shard metadata 不縮減，不重建 constructor；新增窄 record 選擇會核全部指定筆實際執行。120 秒必要回歸待排，不以本輪寫好當已過。

上述十筆必要回歸實際完成：69／0、actual/effective0、108.414秒，十筆全部 DONE0差，無 SCRIPT ERROR／ERROR／leak；headless-20261208-152924-374486300.log/json。wrapper24696／console19540／engine40040已離場。合併150144的1..19、152030的20..27與本輪受影響25修正，27 calls共同圖及新增直接原斷言均有證據；保留原124及修前49／1，不虛構單一全量RESULT。此僅3／146原案例；下一contracts/board二案來源與原生仍未跑。

board 原第二案會把 cloned state 與綁原 state 的 ctx.emit 一起傳入；root已批准窄 createOpsCtx owner adapter。source以WeakMap記錄原callback→state，不替換callback；foreign emitState保完整同圖或既有引用。native測試registry保存owner與虛擬/@emitState路徑，不向產品OpsCtx加欄位，每筆釋放。舊同owner格式維持兼容；未知callback拒絕，捕捉失敗強制exit2避免被原assert.throws吞掉後發布。context_probe來源／原生的同owner、foreign、owner已在args、return alias與故意綁錯root反例已備，待30＋30序列。war.test.ts:94 的明確stage2 wrapper仍待獨立已知parent接縫，不能再靠文字regex猜arg0。
