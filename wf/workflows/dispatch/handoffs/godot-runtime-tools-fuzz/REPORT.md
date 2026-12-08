# fuzz 原生硬 deadline（部分驗收）

原契約親讀 `test/fuzz/{cli,worker,drive,gen,invariants,fuzz.test}.ts`；共同 deadline 在任一 worker 啟動前設定，包含 engine／DB 初始化，timeout 可終止場內工作，僅保完整收到的 trial，contiguous 分工與 seed 排序維持。原 TS 未改。

已實作，驗證界線見下文：`fuzz_cli.gd` 先 parse 再啟 Python IPC supervisor，caller 不載 DB。Python monotonic deadline 在 spawn 前；最多 2 個 Godot worker，stdin gate 前不讀 DB、不衍生 process；owned Windows Job 配 KILL_ON_JOB_CLOSE、同 2 CPU affinity、低優先權後才 go。caller 為 immediate parent PID，Win32 SYNCHRONIZE handle 監看退出；異常離場關 job，清精確 Popen，不按程序名稱殺。所有 cleanup 操作獨立捕失敗，先 wait／reader join／pipe close／job close 再返回。

worker 使用正式 loader→snapshot_db→create_content_db，逐場傳 JSONL，退出僅清自身 AI cache。stderr SCRIPT ERROR／ERROR、非協定 stdout、缺失或錯 seed trial 均 fatal，不能冒充 source 逐 trial no-throw。正式 Result error finding 已保留，但引擎 runtime error 的 source 等價尚未完成。

scenario 已加入獨立 bounded 候選（活單位、射程方框、actorRole/person 求值），每 50 attempt 對照 full legal；比較維持原 source 單向 subset 契約，未要求 full 相等。正反例尚未跑。

## 實際證據

brief strict：`python -B wf/tools/brief_lint.py wf/workflows/dispatch/handoffs/godot-runtime-tools-fuzz.md --strict`，exit 0／0 違規。Python AST 與 Win32 helper import exit 0，未啟 Godot。

首 zero deadline gate 經 battle 授槽執行：`python -IB scripts/godot/headless.py --timeout 30 --script res://tests/godot/tools/fuzz_runtime_runner.gd -- --runs 2 --jobs 2 --max-ms 0`。caller PID 36044，engine exit 1／effective 1，8.915s、外 timeout false。新 GDScript parse 通過，但 supervisor import 因 `fuzz_runtime.py` 與 namespace 目錄同名衝突而失敗，沒有 worker 啟動；supervisor PID 此版未留下。log `.godot-tools/foundation/headless-20261208-144052-383422500.log` 與同名 JSON。終局 CIM Godot/python 空，slot 已交還。

修正後 helper 為 regular package `scripts/godot/fuzz_runtime/{__init__,windows}.py`，import exit 0；新增 trusted caller engine/project，resolve 限 repo，可支援 repo 內 snapshot 專案。尚待父審 freeze 與 battle zero 重授。

第二次 zero（battle 重授）caller PID 11756，actual／effective 1、3.129s、外 timeout false；log `.godot-tools/foundation/headless-20261208-144631-944091900.log`。package 已通，但 Windows OS.execute 的 JSON argv 引號丟失，supervisor JSON parse 失敗，無 worker。supervisor PID 舊版仍未置入失敗 reply；終局 CIM Godot/python 空，slot 歸還。

已修為 caller close 唯一 repo-local request 檔後只傳 path；保留 request 不刪。config 用 runs/seed/seeds/mode，worker 按 begin/end 逐場構造，避免大 runs 預先配置整張 tasks；共同 deadline 仍在首 spawn 前。Python request/engine/project canonical 限最近 .git ancestor 並拒 redirect，runtime/cwd 使用 caller project。所有 reply（含失敗）加 supervisorPid。Python AST／brief strict 再跑 exit 0。新版本尚未重跑；大輸入無界與 snapshot 實際負載尚未驗。

第三次 zero（battle 明授、父覆核 request-file 固定版本）**actual/effective 0/0**，caller PID **37640**、supervisor PID **18384**，3.559s、外 timeout false。正式 runtime `timedOut=true`、`completed=0`、`processes=[]`，證明 zero deadline 在第一個 worker 前生效。log `.godot-tools/foundation/headless-20261208-150735-641765800.log` 與同名 JSON；兩 PID／Godot CIM 空，slot 已交還。僅此 zero gate 綠，不能推出正 deadline／場內中斷或真 trial。之後依 battle 要求凍結 fuzz GD/tests 配合 Windows export refresh／strongREADY；2000ms init gate 已申列隊，未授未跑。

正 deadline 初始化 gate（battle 明授 `--runs 2 --jobs 2 --max-ms 2000`／外 backstop 30s）**actual/effective 0/0**，外 timeout false、5.038s，CLI elapsed 2349ms。caller **16060**、supervisor **16208**、workers **4276／37160**；產品 `timedOut=true`，兩 worker `actualExit=124`、`contentReady=false`、`active=null`、`done=false`，completed 0。log `.godot-tools/foundation/headless-20261208-151840-650971800.log` 與同名 JSON；四 PID／Godot CIM 空，精確 owned Job 已 kill/wait、slot 交還。此只證明初始化硬期限回收，不是場內中斷或真 trial 驗收。

此後經父同意修正原有 drive 兩個實缺，尚未真 trial：AI reconstruction 每 10 步透過 Rules preview 執行 preview-pure，保持 before/preview/after/execute/compare 順序；random／AI 的明確 error Result 經 `Checks.no_throw` 化逐 trial finding，而一般 command rejection 繼續原 legal-rejected／replay-hash 路徑。query legal/path_to 的明確 error 同樣歸原 no-throw phase；引擎 fatal 不在此等價宣稱。worker env 另補 MECHA_GODOT_RUNTIME 指向 caller project 的 fuzz runtime。上述不是前兩個綠 gate 的已測版本，須以接續真 trial gate 驗證。

新 graph 真 trial（battle 明授 seed2218/random/jobs1、outer180、無產品 max-ms）**actual/effective 0/0**，120.204s、外 timeout false。正式 API 完整生成／戰鬥／save/replay／不變量路徑完成 **1/1，6 steps、midSaveStep=0、findings=[]、hardRuns=0**，事件含 BattleEnd；modeMs 15032，CLI elapsed 113798ms。worker `contentReady=true`、`done=true`、`actualExit=0`，產品未 timeout。log `.godot-tools/foundation/headless-20261208-160521-605304200.log` 與同名 JSON。

此輪精確樹為外 headless Python **7664** → Godot console 等待 shim **25372** → actual caller **18492** → supervisor **1776** → worker **24756**。actual caller/supervisor/worker live 實測皆 BelowNormal、affinity mask 3（同 2 CPU）；console shim 不運算，先前拓撲概算的「caller Godot 1」未額外列 launcher shim，現在明列。終局五 PID CIM 空、全樹回收，slot 歸還。這是單一真流程通過，沒有同 seed source oracle，不能稱來源等價；AI/scenario/jobs2/場內硬 deadline 仍未驗。

## 尚未達成

真 source seed2218 generator／trial oracle、原全自測正反例、AI/scenario 真 trial、jobs1/2 同 seed 對照、硬場內 timeout 保 completed trial、assignment failure／caller death 精確全樹清理皆未驗。不可稱本線完成。無 Node runtime bridge、下載、GUI、刪檔、commit；共用 launcher/headless/runner/原 TS 未改。本輪手寫新增 8 檔（含本報告及尚未跑的 source oracle 產生器）約 30KB，另 Godot import 自動產生 3 個 UID、各 20 bytes；均低於件數／容量 gate。

使用者收斂後停止 source 六向量／全 streams／新增 assert 範圍。代表 true trial 終局後 battle 明令停止其他負載、產品凍結並收報告；本線已無任何 live process，不續 jobs2／場內 gate。brief strict 最後 exit 0／0 違規。

## 精確 stage 清單

本子工觸及的既有 3 檔、手寫新增 8 檔及自動 UID 3 檔如下；不含 repo-local `.godot-tools/` 執行證據／request。未執行 git add／commit。

```text
game/tools/fuzz_cli.gd
game/tools/fuzz_drive.gd
game/tools/fuzz_invariants.gd
game/tools/fuzz_legal.gd
game/tools/fuzz_legal.gd.uid
game/tools/fuzz_process.gd
game/tools/fuzz_process.gd.uid
scripts/godot/fuzz_runtime.py
scripts/godot/fuzz_runtime/__init__.py
scripts/godot/fuzz_runtime/windows.py
tests/godot/tools/fuzz_runtime_runner.gd
tests/godot/tools/fuzz_runtime_runner.gd.uid
tests/godot/tools/fuzz_source.ts
wf/workflows/dispatch/handoffs/godot-runtime-tools-fuzz/REPORT.md
```
