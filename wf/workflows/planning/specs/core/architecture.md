# architecture — 模組邊界、事件日誌與重播、RNG、存檔、headless 測試、可視區介面

[core README](README.md)｜技術棧決策見 [decisions](../../../decisions.md)｜內容載入 [content-format](content-format.md)

2026-12-08 [遷移裁示](../godot-migration.md)：Godot 4.7／GDScript，純邏輯與 Control 畫面分離，Godot headless 測領域與真場景；Windows／Web 共用主入口。地圖 >120×120 用可視區渲染；解耦、資料驅動與既有玩法不變。下列 TS 型別片段僅描述資料形狀，原生 API 與相容細節以 [core 契約](../../../../../game/core/README.md) 為準。

## 模組與允許的依賴（只能往下）

| 模組 | 內容 | 可依賴 |
|---|---|---|
| `core` | 資料契約、RNG、事件、NumExpr | 無 |
| `content` | pack、schema、唯讀 ContentDB | core |
| `rules` | 命令結算、預覽與純查詢 | core, content |
| `ai` | Strategy／Agent／Policy、知識、估值 | core, rules 查詢 |
| `sim` | run_battle／session、重播、存檔、CLI | core, content, rules, ai |
| `ui` | ViewModel／controller、可視區、Control | core, sim／ops 正式入口 |

上述模組位於 `game/`；`platform` 隔離檔案／平台操作，`ops` 延續營運分層與出戰接縫。`rules` 內部再分檔對應各 spec 子檔；`BattleState` 是 Dictionary／Array／基本值純資料，複製使用已驗的 core clone API 保留別名與循環，**所有戰鬥改動只經 rules 函式**；AI 與 UI 讀唯讀視圖。明確 preload 與 headless 邊界檢查維持依賴方向，UI 不直接 import rules／ai。

## 狀態與事件

```ts
type BattleState = { round: number; order: Id[]; units: Record<Id, MechState>; persons: Record<Id, PersonState>;
  map: MapState; factions: Record<FactionSlot, FactionState>; knowledge: Record<FactionSlot, FactionKnowledge>;
  rng: RngState; pending: EffectInstance[]; log: EventLog };
type Event = { seq: number; round: number; turn?: Id; type: string; payload: Record<string, unknown> };
```

**每個狀態變化都對應一個事件**（`PoolChanged`、`LayerDamaged`、`LayerBroken`、`PartBroken`、`EffectApplied`、`EffectExpired`、`Moved`、`AbilityUsed`、`Hit`、`Miss`、`Conducted`、`MoraleChanged`、`ControlChanged`、`UnitDied`、`Retreated`、`Ejected`、`Captured`、`IntentDeclared`、`RoundStart/End`、`TurnStart/End`、`BattleStart/End`…）。事件是 UI 動畫、戰鬥文字、測試斷言的**唯一**資料來源；`payload` 只放 id 與數字，文字由 UI 用內容包的名稱組。

## 決定性與重播

- RNG：`core/rng` 固定 PCG32，狀態以原 16 位十六進位字串序列化；戰鬥與 AI 的隨機狀態沿用來源接縫，不改用 Godot 內建 RNG。營運另有獨立 war RNG。
- 排序、鍵迭代與抽樣順序逐處對齊原 code/tests；localeCompare 消費端用已驗的共用 collation，平手保留原穩定順序，不一律改成 Godot 字串排序。
- **重播**：`replay(scenario, content, seed, commands[]) → EventLog`；同輸入必得逐位元相同的日誌（測試斷言 `hash(log)`）。AI 的決策也是指令，重播時記錄的指令直接餵入、不重跑 AI；`sim` 另提供「重跑 AI 並比對」模式驗 AI 決定性。

## 存檔格式

```ts
type SaveFile = { version: 1; contentPacks: { id: Id; version: string; hash: string }[]; scenario: Id; seed: number;
  commands: Command[];                    // 真相：重播用
  snapshot?: BattleState;                 // 加速載入；載入時可選擇驗證 replay(commands) 等於 snapshot
  campaignBlob?: unknown };               // 營運層自己的資料，戰鬥引擎不解讀
```

內容包版本或 hash 不符時拒載（或以 snapshot 模式載入並警告）。存檔沒有任何 Control 或 UI 狀態。

## headless 測試策略

原生套件在 `tests/godot/`，以 [headless runner](../../../../../tests/godot/README.md) 執行；[testing](../../../testing.md) 管命令、排程與證據。只用已提交對照向量，不在預設測試中啟動 Node。

單元測試涵蓋層序列、NumExpr、池、效果、命中、修正與人物規則；情境黃金保留固定 seed／指令、完整事件與 hash；不變量檢查池範圍、broken 層、contrib、事件 seq 與重播。AI 與手動共用正式 session，完整對照命令、狀態、事件與雙 RNG，不只比較勝負。

UI 測試實例化真 Control 場景、發出訊號與 InputEvent，驗三頁導航、操作、生命週期與回營運結算；原 19 個瀏覽器案例逐一映射。Web 特有 URL／PWA／執行緒另以實際 headless 瀏覽器驗證。MCP／CLI 使用真程序邊界。人工美觀與觸控手感未驗不得冒稱通過。

戰鬥 CLI、measure／probe 與重播的精確參數見 [sim 說明](../../../../../game/sim/README.md)；原生工具見 [tools](../../../../../game/tools/README.md)。測項存在不等於本次通過，未驗／逾時依領域明列。

## ui-adapter 的介面契約

```ts
interface ViewModel {
  viewport: { x: number; y: number; w: number; h: number };       // 格座標；>120×120 只渲染這個矩形＋1 格邊
  cell(x, y): { terrain: TerrainView; unit?: UnitView; intents?: IntentView[]; highlight?: string };
  dirty(): Set<CellKey>;                                           // 自上次 render 起變過的格（由事件推導）
  unit(id): UnitView;                                              // 部位×層的 hp 條、池、效果 badge、控制模式——全部來自 FactionKnowledge（玩家視角）
  text(evt: Event): string;                                        // 事件→戰鬥文字（內容包名稱 + 模板）
  commands(unitId): CommandOption[];                              // 合法指令清單（用 previewCommand 預估）
}
```

呈現保留使用者指定的**按鈕、列表、面板、tooltip 與快捷鍵**，不做文字指令列或 MUD。keymap 是資料，CommandOption 帶鍵位、成本、射程、不可用原因與 disabled；指令按移動／能力／回合／系統分組。2026-12-08 改用 Godot Control 場景；GridView 只畫可視區與髒格，縮放／拖曳改 viewport，不為全圖每格建立節點。營運 WorldViewModel 另實作同一 grid 介面，戰鬥與營運 VM 不互相依賴。

`game/sim/session.gd` 是戰鬥 UI 的唯一玩法入口，UI adapter 只包裝 session；畫面將按鈕、格子與鍵盤轉為 action，不直接寫狀態。正式背景 AI 在私有資料副本規劃，主執行緒驗票、接收，再經原命令入口逐幀套用；切頁／取消須保留並收回自己的工作，不把 Thread join 放進仍執行中的畫面更新。同步 CLI API 保留。詳見 [session 與背景工作](../../../../../game/sim/README.md)。

## 替使用者做掉的決定

1. **指令序列是存檔真相、snapshot 只是快取**：重播即驗證，也讓 bug 回報只需 seed＋指令。
2. **`payload` 只放 id 與數字、文字在 UI 組**：日誌小、可比對、可多語。
3. **RNG 選 PCG32**：小、快、可序列化、跨平台一致；不用平台未控種子的隨機來源。
4. **黃金日誌當 review 材料**：規則改動的影響用 diff 看，比讀程式快。
5. **ViewModel 以 dirty set 驅動局部重繪**：更大地圖靠可視區＋dirty 控制工作量；舊 DOM 的 120×120／65 ms 是歷史量測，不作 Godot 效能保證。
