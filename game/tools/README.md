# 原生內容量測工具（驗證中）

`headless.gd` 提供 `sweep` 與 `scenario-measure`，呼叫正式 `game/sim` API，保留逐seed勝負、事件、目標命中及hash輸出。`sweep`支援`--seeds`、`--content`；`scenario-measure`支援情境、seed位置參數及`--rounds`。`stats`提供原分組數值報告，`--json PATH`保存資料，`--json -`印JSON。

`check-content`沿用正式Loader/Lint，`check-world`／`worldgen`直接呼營運owner的正式main。`check-lore [LORE_DIR]`驗五類世界觀資料、可見度、body、年表與交叉引用，保留原count／WARN／ERROR／`errors=N warnings=N`輸出與exit（預設content/lore，尚待來源對照）。`fuzz`提供原三模式、固定seed、具名不變量與存讀／重播檢查；jobs限制最多2，每worker獨立DB與threadcache，join後才回報。場中硬deadline尚未等價，`--max-ms`目前只在場間檢查，不能宣稱等同來源強制終止worker。

`sim`／`campaign`／`health`只轉接原owner的正式CLI，不另寫遊戲邏輯；營運兩入口會尊重core Result內的實際exit。probe／measure仍使用原生 `game/sim/headless.gd` 的既有入口。

正式CLI薄launcher（尚待動態驗證）：`python -IB scripts/godot/game-tools.py -- scenario-measure scenario/skirmish-whitegloves --rounds 1 1`。它支援`--godot`、`--project`、`--timeout`、`--quiet`（放在`--`前）；project／執行檔及validator資料根限repo內，runtime/cache/log限選定project的`.godot-tools/cli`。內容驗收使用`-- check-content PACK_DIR`、`-- check-world PACK_DIR`、`-- check-lore LORE_DIR`；probe／measure會選原owner的sim入口。它保留CLI stdout，證據及診斷走stderr，以實際exit／timeout／engine錯誤判定，不要求測試專用RESULT。`scripts/godot/headless.py`仍只用於測試runner。本session所有Godot／Node負載先由battle排程。

既有 `game/sim/headless.gd` 的sim／measure／probe與 `game/ops/sim/cli.gd` 的campaign／health由原owner持有，不重複移植。本目錄新入口與fuzz仍待動態驗證和來源對照，見 REPORT（git 5fca534e：`wf/workflows/dispatch/handoffs/godot-runtime-tools/REPORT.md`）。
