# 任務：補齊戰鬥UI有效原斷言等價與真操作接縫

先讀：`C:/code/mine/mecha-srpg/AGENTS.md`，親讀wf feature-dev/testing/dev-env/common/user/dispatch/resources/team-model與Godot GDScript/nodes-scenes技能；再讀原`godot-ui.md`、`godot-ui-battle.md`、其REPORT/coverage及遷移spec。這是原Sol工的續派，不依舊摘要冒稱已知。

## 背景與唯一目標

原戰鬥UI121案中只有6鍵圖案有完整native證據，115案仍partial。使用者最新明確「先遷移，美化晚一點」，本線只補有效原斷言/真Godot Button/InputEvent/必要首差，讓對映成為可審核的實際證據。

## 範圍

只寫 `tests/godot/ui/battle/parity/`、`tests/godot/oracles/ui/battle-parity/`、`wf/workflows/dispatch/handoffs/godot-ui-battle-parity/`。只讀舊121列coverage，不直接改父/原線表；建自身逐案例證據表，由父核後合併。產品預設全部只讀，發現首差以精確檔名/行/原預期/native證據向父申請逐檔寫權；父正持有page/controller/session async接線、shared/root job reaper，絕不重疊改。

不做：美化/裝飾/新動畫/素材、核心game/sim/rules/ai/ops修改、舊src/test/e2e/content/schemas/黃金修改、共用runner/project/shared/父其他路徑。件數gate70檔、容量gate2MB；任一超過先回報。每程式<=300行、每檔<1,000,000bytes，不二進位切割。

## 必用工具

| 工具 | 用途 |
|---|---|
| `rg` | 原121案與正式native產品對照 |
| `python -B wf/tools/tabledb.py` | 115列逐案對映與證據 |
| `python -IB scripts/godot/headless.py` | battle逐項授槽後真native驗證 |

## 資源與禁區

**可跑 godot headless 線**。每次Node/npm/Godot先向 `/root/godot_battle` 申請精確命令/timeout，等授再跑、只該項、收terminal交還；全隊一重負載、低priority、cache/temp/userdata限repo。不准GUI/鍵鼠/螢幕/截圖/網路/下載/安裝/刪檔/commit/push/repo外寫，不另啟外部或子agent（上限0）。全庫wf-lint禁止，父/root最後統一。

不得再盲重跑全base開局；已有Loader可用時按自然案例組/純fixture分片。根editor import/匯出freeze通知有優先權，期間只可讀與寫wf附件。TS可作一次性新oracle生產者但仍逐項排Node槽；不進產品依賴、不覆寫舊黃金。假session/stub綠不算正式整合。

## 工作

親核115原案例實際斷言，分純資料/真controller/真scene/平台適配，不能只把所有列都指generic runner。每列指出具體native測項、哪些原斷言已覆蓋/有意平台適配/真正差異/未跑；修產品先父授單檔，缺底層交owner。邊界守門自測需非法會紅/合法會綠，屬測試證據，不造恆真檢查。

重點保原範圍：controller拒絕保持模式、敵我可見/unknown/stale/presence、部位/預覽不變性、confirm/cancel、物件/地物/收益/補給/出口矩陣、e2e11案含160大圖與mouse/touch、完整文字/快捷鍵/顯示設定/快捷列安全、觀戰commands/events/hash。相同底層規則已測可引用對等證據，UI操作接縫仍需真Button/InputEvent。worker Thread API由sim owner，父UI接非阻塞；純controller同步API保留，真page skip需await自然settle而非假設按下即整場同步完成。

## 交付

REPORT直接寫 `C:/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ui-battle-parity/REPORT.md`（同實體 `/mnt/c/code/mine/mecha-srpg/wf/workflows/dispatch/handoffs/godot-ui-battle-parity/REPORT.md`），含做了什麼/產出/證據不足/待決定與未完精確命令、以後工具。附有界NEXT與tabledb覆蓋表，無live程序。不能因一組smoke綠就宣稱115案全等價。

## 驗收（固定4條）

1. 115原案逐一對到具體斷言/案例，原有效能力沒有被刪或以寬泛smoke替代，平台差異與缺口明列。
2. 新native真session/controller/scene及Button/InputEvent按案例組有actual/effective exit證據，無SCRIPTERROR/leak假綠。
3. 必要產品首差先取父單檔授權，未碰父async/shared/project/核心/舊黃金；錯誤拒絕/預覽/取消/RNG與資訊遮罩正反例齊。
4. REPORT/NEXT/覆蓋表/檔案容量與行數合規、自有程序全收；未完成仍精確pending，不假稱全驗收。
