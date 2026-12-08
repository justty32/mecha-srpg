# 任務：完成原生Godot介面與統一視覺

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀wf路由、feature-dev/testing/dev-env/dispatch/resources/team-model/common規矩、Godot GDScript與nodes-scenes技能、遷移spec/plan。每位子agent同樣親讀，不依賴本摘要。

## 背景與唯一目標

把原src/ui-adapter的戰鬥、營運、百科與shell移為可操作的Godot Control介面；使用者另明確要求畫面更好看。保留玩法及操作能力，視覺重新設計；不是只搭空主選單。尚未完整驗證的底層由battle/ops修，UI不複製規則。

使用者最新 steering（由root轉達）：**UI美化可以晚一點，先做遷移**。立即停止新增裝飾/動畫/配色精修，已落地樣式與字型保留；優先原功能/31來源與19e2e對映、存讀/切頁/出戰只結算一次/快捷鍵/共享collation/真app可啟。中文字形與AI非阻塞仍是功能必要；額外美術觀感與細節美化延後，不阻遷移gate。

## 範圍

可寫 `game/ui/`、`scenes/`、`assets/ui/`、`tests/godot/ui/`、`tests/godot/oracles/ui/`、`tests/godot/ui_baseline.py`、本交接附件及godot-ui-*子線交接。`project.godot`僅本線可接主場景、視窗/stretch/input/theme，既有renderer與thread限制保留。不寫game/core/content/platform/rules/ai/sim/ops，不改src/test/e2e/content/schemas與既有黃金，不做CI/匯出/刪舊入口。共享runner與CLAIMS由battle統一寫，先送其需要的變更。

root於本輪專授新增八個掃描保護檔：`node_modules/.gdignore`、`src/.gdignore`、`test/.gdignore`、`e2e/.gdignore`、`wf/.gdignore`、`art/.gdignore`、`dist/.gdignore`、`scripts/.gdignore`。只新增此檔，不修改原資料或根.gitignore；node_modules/dist為既有ignored生成樹，僅本機保護，不force追蹤生成目錄。content/schemas/game/scenes/assets/tests保留。根editor import仍需battle排程、明確timeout與觀測，只准headless，不開UI視窗；未因加保護檔就授權自行跑import。

件數 gate：超過220新檔先回報；容量 gate：超過8MB先回報。單檔小於1,000,000bytes，程式按責任拆至300行內；大型覆蓋清單用tabledb管理JSON。字型不可藉拆二進位繞過單檔限制；使用合法可分塊字型需另提實際方案。

root後續已向使用者告知必要字型下載並專授官方Noto Sans TC 400：只可下載`.godot-tools/portable-font-css-modern.txt`列出的108個`https://fonts.gstatic.com/s/notosanstc/v40/` WOFF2實質Unicode分片，以及`https://raw.githubusercontent.com/google/fonts/main/ofl/notosanstc/OFL.txt`至assets/ui/fonts；不得安裝套件、取得其他網路或切割二進位。串流每片嚴格<1,000,000bytes，HTTP並行<=3；CSS/OFL來源與SHA256/Unicode ranges manifest保留，長表用tabledb。此專授將總領地gate提高至360檔/12MB，每檔上限不變。共用theme改可攜FontFile/fallback並關system fallback，實際2910 glyph/shape仍battle排程驗證。

root再專授官方JP單字凪微子集：`https://fonts.googleapis.com/css2?family=Noto+Sans+JP:wght@400&text=%E5%87%AA`、該CSS實際唯一回傳的`https://fonts.gstatic.com/l/font?kit=-F6jfjtqLzI2JPCgQBnw7HFyzSD-AsregP8VFBEj757A1VG4Eg&skey=72472b0eb8793570&v=v57`及JP OFL。單檔cap100KB，按Content-Type與magic命名，CSS不重取；source/OFL/SHA同樣保留，不改人物內容。此權限不擴及其他字型或網路。

## 視覺方向與接縫

風格是清楚、精緻的機甲戰術終端。深藍灰背景、稍亮的面板，青色用於選取/可操作、琥珀色用於目標/待處理；警告才用紅色。避免整頁發光、密集斜線或裝飾壓過文字。統一間距、圓角、邊框、按鈕狀態與焦點，圖示搭配短文字，不只靠顏色分敵我。

桌面主布局以1280×800規劃：頂列章節/日期/資源，左列上下文導航，中央地圖或主要工作區，右列選中對象/操作詳情，下方可收合事件流。960寬改用可切換側欄；窄螢幕以抽屜/分頁呈現，保留可用的主要操作。正文以18px起、次要文字至少14px，標題26–32px；長中文可換行，數字對齊，工具提示不作唯一資訊來源。

戰場凸顯地形差異、單位輪廓/陣營標記、選中/可達/路徑/目標預覽與部位狀態。營運以目前事件、艦隊整備與下一步決策為主。百科有可搜尋分類、閱讀寬度限制、關係導覽與年表，不能把原JSON直接列出充當頁面。可用Godot繪圖與小型SVG，保持向量素材簡潔；先用本機已有合法素材，不下載或複製系統字型入repo。

所有操作由session/controller送命令；VM維持純資料，畫面不改核心狀態。實際Button與InputEvent訊號路由必須可headless驗證。ops新顯式state cache ownership要在controller換狀態/關閉時按所有權釋放，保留仍供外部/undo引用的狀態；和ops領導對接，不能自行猜快取可丟。切頁不重建戰役，出戰返回只回寫一次。

## 必用工具

| 工具 | 用途 |
|---|---|
| `python -B wf/tools/brief_lint.py` | 子線派發前strict |
| `python -B wf/tools/tabledb.py` | 原案例與原生測項對應 |
| `python -IB scripts/godot/headless.py` | 經battle排程的唯一headless驗證 |

## 資源與禁區

**可跑 godot headless 線**：每次重負載先向godot-battle排程；全隊一個Node/npm/Godot workload、低priority、暫存/cache/userdata限repo。只能指定Windows console --headless；根editor import前須先與root確認排除node_modules/art/wf等非遊戲樹的具體方案。禁止GUI/鍵鼠/螢幕/截圖、上網、安裝、刪檔、commit/push、repo外寫入；不動其他使用者程序或跨線檔案。全庫wf-lint由root最後一次。子代理上限3個，但只有root釋出全隊slot後可開；領導先盤點設計與切線，普通工Sol、簡單工Sol。尚無slot時不另起外部agent。

## 工作與交付

先讀原UI與測試、建立明確覆蓋清單和小型theme/場景契約，再按battle UI、ops UI、wiki拆領地。領導持有shell/theme/shared grid與整合，不把共享檔重疊派出。將原19個e2e案例和31個UI測試檔逐一確認實際數量並對映，不把來源摘要的數字當驗證。

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ui/REPORT.md`（WSL同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ui/REPORT.md`），含做了什麼、產出、未完成/證據不足、需要決定的事、以後應點名工具。把視覺未經人工觀看明列，不聲稱headless已證明美觀。

## 驗收（固定5條）

1. 原UI有效案例與e2e逐項對映、原基準exit和既存紅燈清楚，未改舊測試。
2. 真場景headless涵蓋三頁導航、戰鬥指令/預覽/取消/部位/觀戰/skip、營運出戰回寫一次、百科可見性與搜尋。
3. 共用theme與三種寬度layout有實際節點/尺寸/焦點/長中文測項，大地圖僅處理可視區，沒有全圖Control洪水。
4. 原存檔限制/匯入匯出/切頁保留狀態、狀態快取生命週期與無Node遊戲依賴有證據；缺底層則精確回報其owner。
5. 主場景與README/API/覆蓋表/REPORT齊、檔案容量合規，測試自有程序全退出；視覺人工驗收狀態誠實標示。

## root 追加授權：developer editor plugin

2026-12-08 root授runtime tools線prepare本機Godot MCP editor插件，要求project.godot領地主人合入[editor_plugins] enabled=PackedStringArray("res://addons/godot_mcp/plugin.cfg")。UI owner已在144443-081299400自然terminal後實作，先通知battle再ACK完成；不新增runtime autoload，正常editor/import inert，只有--mcp-server opt-in，由runtime owner負責真root只讀驗證。此為原project UI設定範圍外的明確追加專授。

## root 追加釐清：authored / generated 檔數

root明定360檔限authored；Godot正常import產生的.uid/.import另列，不算implementation檔數gate。12MB仍核合計，每個tracked檔仍須<1,000,000bytes，generated分類不能放手寫程式/向量，不刪metadata。當次game/ui+scenes+assets/ui+tests/godot/ui靜查242 authored＋214 generated（109.import/105.uid）＝456總檔、3,189,355bytes、最大134,479bytes，符合此口徑；其餘明授wf/輔助路徑仍須一併核最終total。

## 使用者最新收束裁示（優先於原全量測試條件）

使用者要求只必要測試、不要浪費token、17:00關機；root裁16:25產品freeze、16:35重負載結束。停止追全122原case/19e2e與新audit/framework/美化；保留既有未驗範圍，不冒完整等價。必要Web query/hash/history已60/0，最後真UIops頁驗採begin後直接呈現pendingChoice、至多一真選擇與dispose，維持120秒；不為測試先消耗全部opening/重做後端存讀。既有完整runner保留原模式。最終成品/安全stage/commit統一root，UI精確檔清單stage-files.json authored/generated分列，ignored生成樹marker不force。

最終窄修專授：root批准pendingChoice的出戰編成按鈕沿原snapshot.ts198–200『先回應事件』優先disabled輸出，避當前不可用Formation/sortie預覽；沒有改規則。最後basic120仍未完成真頁add/ready（161525-083757600 effective124），不追加、不加時，明列UIops初始頁未驗風險後freeze。
