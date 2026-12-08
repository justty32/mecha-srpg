# Godot 工具準備驗收

## 做了什麼

親讀頂層路由、wf 結構與本線工作流入口、common/user 分冊、程式碼／資料規範、資源／testing／dispatch／team-model／inbox 規則。以兩位 sol 原生子線分別審查四個技能來源與 Godot-MCP-Native；兩條子線均已終局，沒有本線 Godot 或 Node 常駐程序。原有四封 inbox 信只讀與摘要，未搬移或刪除。

## 產出與證據

四項 `.agents/skills` 技能已安裝並保留 Apache 2.0 LICENSE/NOTICE，上游固定版本與選型見 [來源](../../../../../.agents/skills/GODOT-SOURCES.md)，各自 quick_validate 回傳 0。由 skill-installer 的已審查安裝流程處理，沒有安裝 GdUnit4 或 npm 套件。當前可讀技能檔，之後回合刷新自動技能發現。

完整 MIT Godot-MCP-Native addon 固定於 `eef4807190e7765e69d59c9e707d0ba170f6770d`，隔離安裝於忽略的 `.godot-tools/mcp-project`，原生 addon 99 檔 937,045 bytes。可重現入口為 [mcp-native.py](../../../../../scripts/godot/mcp-native.py)，[使用方式](../../../../../scripts/godot/README.md) 支援日後 repo 內正式專案 `--project`。repo 的 `.codex/config.toml` 與 `.mcp.json` 已加入 loopback HTTP endpoint，原有 TypeScript 遊戲 MCP 設定逐欄核對保留。設定通過 TOML／JSON 解析及 URL 一致性檢查，Python 入口通過 AST 語法檢查。主線獨立smoke之後，兩個Godot啟動點追加Windows CREATE_NO_WINDOW與BELOW_NORMAL_PRIORITY_CLASS；僅靜態檢查，不再重跑動態測試。

MCP 工人實測與主線獨立重跑皆通過：真實 headless editor initialize／initialized／23 tools list；GDScript 建立、修改與讀回 42；Curve 資源建立與相依查詢；場景建開、ProbeChild 節點新增、存檔與檔案內容核對。Origin 回403，越界 path 回 isError。主線獨立重跑 Godot PID26940 正常 exit0；不重跑完整遊戲測試。詳細來源與本地修補見 [MCP REPORT](../godot-mcp-1208/REPORT.md)。

`.agents/skills`、`scripts/godot`、`wf/workflows/dev-env` 三個本輪目錄的嚴格 wf-lint 回傳0，broken/residue/oversize/biglist/querycmd/local 全為0。三份工具線交接書 brief_lint 0；git diff --check 0。遷移 spec/plan 兩份JSON以 tabledb check 核對均回空陣列。本輪 CLAIMS 表曾因多線列出長路徑超過1KB，已保留領地語義並精簡，單檔 find_big_lists 現為0。

Git Windows 原設定為 guanyu.lu；WSL 已核得 justty32／justty32@gmail.com。主線另授權準備階段一次本地整合提交，提交程序明確設定 author／committer 環境變數與 git -c 身分，不修改全域、不 push。開場 tracked overlaps.json 為1,476,362 bytes，已按原語義拆成索引與七份分片；主線另驗深相等與有序 token 相等，藍圖指定測試12/12。Godot exe、匯入快取與工具暫存已加.gitignore。提交前必核全index與tracked工作檔均小於1,000,000 bytes，具體結果留本線raw/commit-gate.json。

整合提交只含已驗工具／技能／設定、遷移規劃、重疊分片及文件修復，共57條明確路徑。SESSION／CLAIMS保留foundation活狀態並排除本次提交；foundation新產品、runner及未完稿brief均未納入。既有wf/org/round-2026-11-24.md修改及其他舊untracked亦保留。

## 未做到或證據不足

工具準備不等於遊戲遷移完成。本輪 --project 接入未以正式產品場景驗證；獨立 HTTP client 成功不等於目前聊天工具清單已掛載。使用MCP前先執行serve，再由client載入repo設定。原生工具處理可信任本機資產，不是任意GDScript的安全沙箱。

初次全庫lint發現歷史報告3斷鏈、AI契約超標、兩份既有untracked清單，以及本輪CLAIMS容量。上述問題已在授權範圍內修復，細節見 [文件修復](../wf-lint-repair/REPORT.md)。兩份舊untracked文件與抽出JSON維持未追蹤，不納入此次提交。

修復後第一次整合驗證遭中止，原始returncode=15且沒有TOTAL，證據保留raw/wf-lint-final.log與.exit；不當成通過，也未據此stage。主線確認舊檢查樹終止後，明確授權唯一重跑。最終raw/wf-lint-retry.log/.exit記錄原始exit0，TOTAL broken=0 residue=0 oversize=0 biglist=0 querycmd=0 local=0，brief_lint為0違規／24檔；4個導航清單與5個舊STALE項均只是警告。

## 需要決定

無工具安裝決策待使用者；主線收件後可繼續已規劃的完整Godot遷移。本輪handoff與REPORT保留，未獲刪除授權。未動其他repo、全域設定或其他repo的程序。

以後交接書該點名的工具：Windows console Godot --headless、Python -IB mcp-native.py、quick_validate、brief_lint、tabledb check、wf-lint、git diff --check與提交前index大小檢查。
