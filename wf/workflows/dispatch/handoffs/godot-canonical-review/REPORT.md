# Godot canonical 地基審查

## 發現

1. **極大整數的事件序號與 TypeScript 分歧。** `src/core/eventlog.ts:27` 用 JS Number 計算序號，`game/core/eventlog.gd:35–39` 則在 offset 是 int 時執行整數加法。設日誌已有兩筆事件，`seqOffset=9007199254740991`。兩邊都能精確表示輸入，新增事件時 TypeScript 的 binary64 將數學結果 9007199254740993 捨入到偶數 9007199254740992，Godot 的 int 會保留 9007199254740993。這個反例在日誌物件與回傳事件的 `seq` 上可見。GDScript canonical 之後才轉 float，這筆輸入的兩個 canonical 字串因而相同。若採精確可表示的 offset 9223372036854774784 並已有 1024 筆事件，和正好是 2^63，超出 GDScript int 正值範圍，但 TypeScript Number 仍可表示。現有 `suite.gd:42–48` 只用 offset 10。應在序號相加時以 binary64 計算，或僅在精確可表示範圍使用整數快路徑。已通知實作線與主線。

## 審查邊界

其餘指定路徑未找到可由目前程式碼確證的語義反例。FNV 的高低 32 位中間值均低於 2^43，且與 TS 的模 2^64 乘法展開一致。負零走整數零編碼，非有限值先被拒絕。Undefined 的物件省略與陣列 null 在對應分支有明寫。UTF-16 的補充平面與 BMP 對照、合法共享容器、單體事件 payload 複製均已檢視。孤立代理碼元的實際可構造性由現有 suite 條件判定，本次未實跑。地基契約明載存檔 codec 在後續階段，本次未驗證存讀或完整遷移。

## 快照

審查前後下列 SHA-256 前 16 碼一致。

| 路徑 | SHA-256 前 16 碼 |
|---|---|
| `game/core/canonical_json.gd` | `B2A583883F09CA8E` |
| `game/core/js_number.gd` | `CD24C49021413C7B` |
| `game/core/eventlog.gd` | `84AB61270E702E65` |
| `game/core/undefined.gd` | `C6C65964AA527077` |
| `game/core/result.gd` | `96E6474D975AB376` |
| `tests/godot/core/canonical/suite.gd` | `1CBC908427140475` |
| `tests/godot/oracles/canonical.ts` | `8FCB805B7F7D4E02` |
| `src/core/eventlog.ts` | `A900D1C0F025C340` |
| `src/core/eventlog.test.ts` | `40851C48C93569D3` |
| `game/core/README.md` | `0CB8A617253A81EF` |
| `game/core/data-contract.md` | `576669001E7CC311` |

`brief_lint.py --strict` 回傳 0。本線僅靜態審查，未執行 Godot、Node 或全庫 lint。
