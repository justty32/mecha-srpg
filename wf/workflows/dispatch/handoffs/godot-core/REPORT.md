# Godot 基本核心移植

## 做了什麼

移植 PCG32、ID、NumExpr、人物表觀年齡與戰鬥狀態複製。PCG32 將十六進位狀態拆成兩個 32 位元值，乘法以 16 位元分段保留進位。NumExpr 保留求值順序、條件短路、參照收集與驗證路徑。複製保留容器身分、循環、Infinity 與 undefined sentinel，日誌歷史可篩選並維持序號。另完整搬移 types-def.ts 的四個執行期常數。

原版會拒絕輸入的公開函式使用共用 Result。NumExpr 的 object_refs(roots) 產生單參數 Callable，回傳 Result。自訂 ctx.ref 也可直接回數字。巢狀拒絕傳遞同一訊息，可選診斷陣列接收一次。保留 hasTag、seqOffset 等既有鍵。

## 產出

game/core/ 交付 rng.gd、ids.gd、numexpr.gd、age.gd、clone_state.gd 與 definitions.gd。預期值產生器 tests/godot/oracles/basic.ts 呼叫原始 TypeScript，寫出 tests/godot/core/basic/vectors.json。同目錄三個測試模組由 suite.gd 統一執行。

PCG32 對應 src/core/rng.test.ts 的八個測試行為，並比對逐步 state、臨界 seed、拒絕採樣、混合抽樣與權重浮點捨入。NumExpr 對應 src/core/numexpr.test.ts，另測陣列參照、undefined、負零與 UTF-16 排序。年齡依 src/core/age.test.ts 與 content/base/rules/cockpit.json，另驗負半數及負日期。ID 對照 src/core/ids.ts 的格式、開放種類、已限定與未限定前綴及非法值。Clone 對照 src/core/clone-state.ts 與 src/rules/perf.test.ts 前兩案的狀態／日誌隔離及歷史篩選序號，另驗容器別名、循環、Infinity、undefined 與 __proto__ 自有鍵。

領導以 Node 24.16 產生 oracle，回傳 0。Godot 4.7.2 首跑抓到年齡負半數的負零未保留（2872 通過、1 失敗）。修正 age 的執行期負零並補 NumExpr 夾限的負零測試後，全套 2875 通過、0 失敗，記於 .godot-tools/foundation/headless-20261208-091009.log。

交接書 strict lint 與報告大清單檢查均為零違規。Godot 技能的 Python 路徑檢查回傳 0，29 個檔案無錯誤。其唯一警告是地基專案尚無啟動場景。使用獨立 Python 任意精度運算逐一比對 100,000 個 PCG32 limb 轉移與輸出旋轉，結果一致。

### 已讀

親讀交接書與開場檔（AGENTS、WORKFLOWS、INDEX、STRUCTURE、SESSION-LOG、WAIT_USER、頂層未辦郵件、SPEC、PROJECT）。WORKFLOWS 派發入口含 feature-dev、testing、refactor（及 moving-things）、analysis、investigation、patch、dev-env、planning、content（及 batch、polish、playtest）、inbox、resources、dispatch、team-model、common/gotchas、tidy、decisions、common/user。另讀 dispatch 的 CLAIMS、交接書及工具索引、common/README、common/user/working、common/conventions、common/code-map、common/data-files 與 dev-env/godot。兩份 Godot 遷移 plan/spec 逐份讀取，使用資料表工具查閱同名 JSON 的地基及核心條目、code map 核心列與 testing 驗證列。

親讀四份本機 Godot 技能（godot-gdscript、godot-gdscript-headless-testing、godot-nodes-scenes、godot-resources），以及上述原始 TS 模組與對應測試。另核 types-def.ts／types-state.ts 的執行期匯出和 eventlog.ts／Godot 版本的日誌接縫。

## 沒做到或證據不足

Node oracle 與 Godot 動態驗證由領導集中執行。基本核心套件比對當期資料形狀與行為，完整戰鬥命令、AI 與規則的跨層驗收屬後續遷移階段。Godot 容器採引用計數，測試驗證循環後會主動解除，以免測試保留自我引用。複製以 is_same 登記容器身分，避免把值相等的容器誤認成別名，容器數量增加時身分查找最壞為二次時間。

## 需要決定的事

本線無未決的 API 或設計問題。後續交接書應繼續點名 rg、git ls-files、brief_lint.py --strict、資料表工具、原生 collaboration 通道、Node oracle 與集中排程的 Godot headless runner。執行 Godot 時檢查測試結果、exit code 與 runtime error。
