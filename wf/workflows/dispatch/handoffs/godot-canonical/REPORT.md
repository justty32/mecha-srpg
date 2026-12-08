# canonical JSON 與事件日誌移植

## 做了什麼

以 `src/core/eventlog.ts`、`events.ts` 和 `eventlog.test.ts` 為準，移植戰鬥事件日誌與 canonical JSON。數字直接拆 binary64 位元，將相鄰浮點中點精確換為十進位，再找落在回轉區間內的最短表示。相鄰候選皆合法時選距離較近者，等距選偶數。格式保留 JavaScript 的負零、固定小數與指數切換規則。FNV-1a64 逐 UTF-8 位元組走兩個 32 位肢。物件鍵依 UTF-16 碼元排序，循環以容器身分辨識，共享子物件可重複編碼。

事件維持 `{seq, round, type, payload, turn?}`。允許自訂事件名，預測副本採 `seqOffset`，並以 binary64 相加以保留 JavaScript 的大序號捨入結果。在日誌追加前驗完 payload，複製字典與扁平陣列。原會拋出的 `canonical_json`、`append_event` 與 `hash_log` 使用 `Result`，成功帶 `value`，失敗帶 `error` 並可選擇收集到傳入的錯誤陣列。`undefined.gd` 提供 `value()` 與 `is_undefined(input)`，保留物件省略及陣列 null 語義。FNV 和事件查詢直接回傳值。

## 產出

實作集中於 `game/core/` 的 `canonical_json.gd`、`js_number.gd`、`eventlog.gd`、`events.gd` 及 `undefined.gd`。對照程式 `tests/godot/oracles/canonical.ts` 呼叫原 TypeScript，寫出本線的 `tests/godot/core/canonical/vectors.json`。原 eventlog 八個案例對應到 `suite.gd` 的事件日誌、canonical 和 oracle 三組檢查，另涵蓋偏移序號、自訂事件、非法 payload 形狀、混合容器循環、浮點位元邊界及 Unicode。

已讀清單見 [read-evidence.json](read-evidence.json)，共 63 列。涵蓋 WORKFLOWS 全部入口、適用子規矩、遷移契約與計畫、四份本機 Godot skill、基準程式與測試，以及同輪 basic 線的唯讀審查。表的 `group` 欄標示用途，其中 `selected` 表示依核心、foundation 或文件驗證條件選讀資料表，`path` 為相對來源位置。

## 沒做到或證據不足

交接書與本線報告目錄的 strict lint 均回傳 0 違規。Godot skill 的靜態專案檢查器回報 0 錯誤，另列根場景尚未設定與同期 basic 線當時未完成的載入路徑警告。Python 離線對照完成 100,000 組隨機 64 位樣本中的有限值，比對精確十進位值與回轉結果。

領導線完成 Node oracle 與 Windows Godot 4.7.2 canonical suite，結果 1,258 個斷言通過、0 失敗，含 580 組 binary64 的 canonical 與 FNV 對照、事件正反例及 `seqOffset` 捨入。證據位於 `.godot-tools/foundation/oracle-canonical-native.json` 與 `.godot-tools/foundation/headless-20261208-090751.log`。探測分離後，地基整合驗證以 exit 0 完成 5,377 個斷言、0 失敗，並通過完整內容 hash 對照，日誌 `.godot-tools/foundation/headless-20261208-091403.log` 無 SCRIPT ERROR 或 Unicode 診斷。

要重現孤立代理碼元限制可單獨指定 `res://tests/godot/core/canonical/surrogate_probe.gd`。獨立探測的日誌 `.godot-tools/foundation/headless-20261208-091134.log` 記錄 `String.chr(0xd800)` 和 `String.chr(0xdc00)` 的兩則 Unicode 替換診斷、LIMITATION 標記，以及 6 個斷言通過、0 失敗。

誤啟了已由工具領導排程的全庫 lint，已停止本線程序組並核對領導的 lint 和 Node 基準仍在執行。

## 需要決定的事

此處 API 依領導線凍結的 Result 契約，字串採 Godot String 的有效 Unicode 純量域。內容線在 JSON 讀入邊界拒絕孤立代理碼元並接受代理對。存檔讀入尚待移植，若未來需承接含孤立代理碼元的舊存檔，該邊界需要保留 UTF-16 碼元的表示。後續交接書應點名 `rg`、`git ls-files`、`brief_lint.py --strict`、`wf-lint.sh --strict`、Node oracle、指定 Windows console Godot 的 headless 路徑，以及由領導統一排程的責任。
