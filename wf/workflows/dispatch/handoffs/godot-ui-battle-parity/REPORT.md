# 戰鬥 UI 收尾交接

使用者最新目標已停止追全 122／19 逐測，16:25 產品 freeze、17:00 關機。本線立即停止新增斷言、audit、framework；沒有 live，不再啟任何負載。以下只記實際證據，不代表整套遷移完成。

目前 122 個原來源案例中，15 個有完整原生來源證據：舊 keymap 6 個，加上經父獨立逐 setup／旗標／斷言／矩陣分支審核後的 information/exits 9 個。其餘 53 written-not-run、54 pending。新增 render_controls 六個呈現測項尚未映射原表、未 parse／執行，不能增計已移植或已綠案例。

## 已完成證據

正式九案修後命令為 `python -IB scripts/godot/headless.py --timeout 120 --script res://tests/godot/ui/battle/parity/runner.gd information exits`。本輪 handle60325，wrapper21512 → console34860 → engine38592；38.742975 秒，actual/effective exit 0，非 timeout，9 CASE_BEGIN／END 全齊、348 assertions／0，沒有 SCRIPT ERROR、leak、resource warning、output_failures。log 為 `.godot-tools/foundation/headless-20261208-153309-459426900.log`；全部 PID 與子樹已查空，scheduler 收回槽，沒有續跑 commands。

九案包括未見敵格、未知層／revealed、visible→stale、敵結構最後所見、component privacy、structural ratio，以及公知出口／objective matrix／faction exits。這是正式 setup 及原來源斷言證據，不是 DOM／e2e 通過。各 CASE assertions 為 2／21／21／5／33／4／48／124／45；其餘是 fixture/base guard。

父另外親跑原 viewmodel＋feedback 兩完整來源檔，共 37／0；不是本線執行。此前來源基準只有 preferences／shortcuts／grid／input／integration／map-drag 六檔18／0，不宣稱原全部基準已綠，也沒有跑舊 Playwright。

[coverage.json](coverage.json)保逐案原斷言、映射與狀態；[runs.json](runs.json)保七輪真執行與 wrapper exit；[fixture-audit.json](fixture-audit.json)保九案 source/setup delta、current SHA、父獨立 review 欄。父已核：八個原 VM fixture 明 true autoAdvance，feedback12 原 closeController false；40×25 viewport、fresh 隔離、selected snapshot 適配、UnknownLayers 每 mode 從 super.unit 重建，以及 lastSeen 順序。額外 fixture guard 與原斷言有標籤區分。

## 保留的首差與限制

歷史小圖 information/exits 首輪207／6，父修 units／mission／details 後213／0，都保留為8×8／2round補充證據，未冒正式原 setup。正式 setup 首輪 log152329-416009600，38.994秒，engine0/effective1；只6個CASE_END，RESULT294／0伴information.gd:76 ghost.unit缺失SCRIPT ERROR及25 ObjectDB／12 resources洩漏，整輪沒有推綠。

父依原 TS 逐 x/y 比較，修正 map_view 的 ghost／object.at 整 Dictionary 比較語義差。正式 JSON 座標與小圖整數座標揭露差異；本線加非null必須存在的顯式紅 guard，使缺殘影仍能正常 end／close、續後案例。修後九案348／0已形成完整閉環。歷史資料沒有刪除。

names60 的10個 unit_name 邊界斷言＋base共11／0只是補強 probe，不增原案例數。父單檔授權的 text.gd 修正為空 id 回「單位」、非空 monster name／epithet立即回個體名、空名稱回 fallback；已通知 runtime owner，API 簽名不變。

## 已落但未驗

session_full／session_replay／raw_equivalence／full_loop 保原 setup，分別覆前三 raw session、三輪全 AI逐命令/hash與 batch command identity、原八次 end 等價、原三十輪 dispatch；都沒有跑。feedback／parts／descriptions／battlefield／mission_privacy／commands 等具體原斷言也有已寫映射，但不能當綠；每組仍需親核 fixture，不可因通用 fixture 沿用而誤認等價。真 Page scene／grid／settings 還有未驗與平台對應工作。

父已落 page_refresh.apply(page,snapshot) 純呈現接縫及可選 Page.action_sink，正常 run 仍取真 controller snapshot、後置戰果／AI排程；目前尚未 compile／動態驗證。本線 presentation_fixture 逐欄移植原 dom/fixtures.ts，native_fields僅補缺省必需欄；render_controls 用真 Page＋真 session 初始化，再 apply 原呈現 fixture，無假 controller/session。這六個呈現測項與 runner 分派也是未 parse／未跑，沒有任何通過宣稱。它們可能抓到原功能仍缺的 tooltip reason、士氣、log tone、outcome隱藏、help.keyHints、part-picker文案；靜態疑點不是已證失敗。

DOM／Canvas平台裁示由父持有：真Control驗文字／tooltip／disabled／順序，grid驗semantic cells＋draw資料，ARIA用真原生accessibility或focus/key行為；metadata只定位不能假綠，士氣、operator池收合、help.keyHints功能不可略。未因截止再鋪開 DOM20。

## 收尾邊界

沒有 GUI／鍵鼠自動化／截圖／網路／安裝／刪檔／commit／push／子工。沒有改 shared、shell、sim、rules 或其他 owner 產品。最新產品修正由父持有；本線止於 tests/oracles/wf，及早先 text.gd 單檔授權。所有 Godot 已自然 terminal 且 collect，沒有 live。最後後續只由父按新目標決定；本線不再排測、不再擴框架。

[pending-plan.json](pending-plan.json)是 freeze 時 pending77 的分類快照，非最新覆蓋數。[NEXT.md](NEXT.md)記目前停止狀態，取代舊排程建議。
