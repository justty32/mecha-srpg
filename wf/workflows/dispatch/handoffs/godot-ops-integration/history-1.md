# 原報告歷史 1

此附件逐字保存分拆前報告；目前狀態以 [REPORT](REPORT.md) 為準。

# 營運整合移植進度

## 做了什麼

親讀本線交接書、開場 SESSION／WAIT／inbox、指定 wf 規範、四項 Godot skills、核心與戰鬥接縫。time、sortie、sim、text 全部正式來源已有純 GDScript 第一版；依職責分檔，尚未提交。來源 CmdResult 保持 ok/error 外形，原 throw 的非命令 API 使用 Result；字典資料鍵維持 camelCase。

合法純 CampaignState 的 apply_command 對拒絕或依賴失敗保留完整交易回滾；run_sortie 失敗還原 RNG／effectCounter。重播只消費指令中記錄的戰果。format_command 使用共用 JsJson／JsNumber 並回 Result(String)，保留 JS 數字與 JSON 鍵序。

原始 structuredClone 已逐點接上共用 clone_value Result，保留合法純資料圖的 alias／cycle。非法含 Callable／原生物件的輸入會提前拒絕：state 是未修改的原 reference、events 為空、result 為 failure，不 dispatch；原 TS 在此會 throw，這項 Godot 邊界差異明列於 API。盤點見 [clone-audit.json](clone-audit.json)，原淺拷貝另保持原義。新增整屍雙選項別名 mutation 與非法輸入反例，尚待 native 驗證。

## 產出與證據

精確 API 在 [api.json](api.json)；原 25 個本線來源測試檔的 104 個 literal 案例、動態迴圈案例及跨線新增對映逐項列於 [coverage.json](coverage.json)，目前共 145 列，完整對照均未宣稱綠燈。四域 suite 已存在，time 含真 new_campaign → wait／choose／resume、拒絕與 runner 部分修改回滾；sim 已補政策來源十案、七組原 campaign golden（含兩個 test/campaigns 檔）、固定戰果存讀重播，以及具名領主四檢查點長重播入口。sortie 的 scenario／operation 全變體、retreat／apply／entry／intent／encounter 與六種人類敵方真戰鬥已有精確入口，尚未實跑。

首輪四域短驗 exit 1，327 pass／2 fail，含 SCRIPT ERROR；證據為 `.godot-tools/foundation/headless-20261208-094559.log`。兩項問題為測試以 int/float 深比較及不完整 grammar fixture；已修正並補正式 JS 數字字串、JSON 順序、循環反例，尚待排程重驗。

父線全 ops 產品曾通過 compile 150／0，證據 log 尾碼 `103436-126986700`。後續 affected compile 為 65／1（`111938-769750800`），唯一錯誤 policy_cases 的 class `.call` 已改明確 GDScript dispatch，尚待重驗。所有完整 graph fixture 已依來源 clone 語義接共用 clone_value，純 JSON tree／原 shallow 保留原義。

text 固定 source 已由父線實跑 exit 0，證據 `oracle-integration-20261208-114656.json`，耗時 5.367 秒，四產物 582,872 bytes。manifest complete／固定檔名／77 parse、39 format、12 names、7 rooms 與 codec v2 已靜查；保留 own undefined、alias 與 IEEE bits。graph comparator 採雙向 identity、一對多／多對一首差、精確 int／float 與零符號檢查，首差直接計敗。text 新版 NumberText、JSON／toFixed／safeInteger 邊界待 native，不能把 source 生成當原 node:test 基準通過。

新增正式 ownership 接線：runner 保守 auto／明確 runner／retain，raw command 僅 opt-in 清被丟棄 working，九個內建 policy probe 清暫態 output；replay 第 7 與 load 第 5 參數擴充 options，既有位置不變。最後 state、caller input、未知 callback 保存的 root 與同 world 其他 campaign 保留。CLI／無自訂 on_month 的 health 經 callback audit 明確持有並結束生命期。逐點見 [cache-ownership.json](cache-ownership.json)。

ownership 短 gate 使用正式 factory 建小 ContentDB／4×3 WorldDB，保留真兩個 caravan、完整 campaign、八階段日結；驗 raw 成功／拒絕、probe 六輪上界、runner 八日 retain 全 graph／事件／commands／summary／hash、四內建 auto、custom 保存 root、policy／day failure、replay／load／hash拒絕、同 world 隔離與 Start 私有 failure。入口為 `--ops-domain=sim --ops-cache-ownership`，父線排程 timeout 120 秒；完整路徑預估 40–90 秒、512 MB 內，記憶體尚未量測。測試沒有替換產品 owner 內部函式。

ownership 首跑已由父線實際執行：exit 1，7 pass／1 fail，39.06 秒、無 SCRIPT ERROR，證據 `headless-20261208-124135-089333900`。首差為第一個 raw wait 成功斷言；已靜查 fixture 漏了原日結無條件 require 的 job/repair，補正式 job 表並加小型 CmdResult／clock／pending 診斷，待同命令重驗。這不代表後續 owner／strict checker 案例已執行。

目前 44 個正式 GDScript、260,536 bytes；全部領地 89 檔／約 1.53 MB。time／sortie 固定 source 預計再寫 11 產物，正好 100 檔，新增檔必須先擴 gate；最大 fixture 525,525 bytes，無 GD／MJS 超 300 行。限定路徑 `git diff --check` 與本線交接書 `brief_lint --strict` 均 0。所有 Node／Godot 執行交父線由 battle 唯一排程，本線沒有啟動相關程序，未 commit。

## 沒做到或證據不足

目前尚未完成所有來源行為的 native／oracle 綠燈與完整跨域長期驗證，不算完成。text source 已生成但 native 尚未驗；time／sortie producer 與 consumer 已接正式共用 lossless codec v2，等待各 60 秒 Node 時槽，維持完整八階段／batch-single／全 state／events／RNG，sortie 28 向量分四 gzip。consumer 皆要求 complete、固定產物／向量數與 codec 版本，缺產物必失敗。舊 source test collector 留存但不啟用、不擴充；原框架基準仍由父線執行。WorldDB／ContentDB factories 與所有本線消費端已接 Result。

checker 已補 Number.isFinite／Number.isInteger 的原數字型別語義，ownership 短 gate 附 String／bool／null／undefined／Infinity／NaN 對十個欄位的拒絕反例。具名領主 E5 兩個 gate 核心案例亦已補入既有 lord_replay，入口 `--ops-lord-gate`，涵蓋 decline／remote accept、不傳送／presence 不入隊列／不可未迎戰捕捉、偽造／去重／城市不變／JSON rebuild／可玩開場空命令 save-load；尚待 parse 與 native。UI draftSortie／formationVM 本身由 UI 線對映。896 日、戰鬥與完整 campaign goldens 等長負載應在短 ownership／固定 parity 穩定後逐項排程，不可先宣稱等價。UI／session 未在本線領地，其 history／最後 state lifetime 交 root owner 採同一明確釋放規則。

## 需要決定

無新增設計決策；繼續依序補原生對照、排程驗證、修正首差，必要時以實測容量申請 gate。後續交接書應點名 `rg`、`tabledb.py`、`brief_lint.py`、`scripts/godot/headless.py`、原生 agent 訊息與 `git diff --check`，並保留單一排程限制。

