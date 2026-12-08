# Godot原生戰鬥頁

## 做了什麼

依原controller、session、viewmodel、presentation、keymap、dom與戰鬥測試翻譯原生Control頁及RefCounted controller，直接接正式game/sim/session。支援手動／全AI、情境選擇與160大地圖、移動／合法目標／路徑、部位與命中／防護／破壞後果、確認取消、待機延後、結束回合確認、撤離棄機、地物攻擊／回收／投石／迎戰、情報遮罩、任務與出口、事件流、busy／step／skip、鏡頭與縮放、偏好快捷列。所有寫入經session命令，預覽不複製玩法規則。

外來session以configure(context.session)嵌入同一場，battle_finished僅發一次正式result，dispose冪等解除observer並清Callable循環；不代營運重複結算。refresh保留按鈕節點與焦點，1280側欄、960抽屜、360地圖／詳情切換；共用grid與向量演出overlay。

## 產出

[頁面API](../../../../../game/ui/battle/README.md)與固定scene已落地。自有headless runner包含正式controller、真Button與InputEvent、部位／preview不變性、觀戰命令與hash對run、presence原跨域案例，以及鍵圖合法／非法輸入。來源盤點已抽到[coverage.json](coverage.json)（121列、17個來源檔，已展開mouse／touch參數案）；欄位為source／line／case／native／status／gap，6個鍵圖原案有原生證據，其餘115列仍標partial-unverified，不能據此宣稱全量移植通過。

靜態git diff --check通過。自有領地目前28檔約168KB，低於70檔／2MB；所有程式保持300行內。無Node/TS遊戲執行期依賴、無GUI／鍵鼠／截圖／下載／安裝／刪檔／commit／push。owner代跑首輪30秒timeout124僅engine banner（headless-20261208-123910-388682900），不算parse通過。補dynamic-load定位後，本線獲sole120授權跑最新版：log `headless-20261208-125118-024399500`、PID1676、78.34秒、engine0但effective1，未timeout；106個斷言過／0FAIL但有SCRIPTERROR，因此仍紅。handle77691已自然終局，無本線live程序。

## 未完成或證據不足

目前尚無整套原生runner綠燈。產品／scene graph已全部載入；鍵圖正反例、移動、部位預覽不變性、近接觀戰commands/hash對正式run、adapter弱引用釋放、普通真page Button/InputEvent/焦點與三寬度分頁有實跑。presence測試第一個snapshot在commands.gd:69直接讀optional engaged觸發SCRIPTERROR，連帶presence案例未cleanup（23 ObjectDB／11 resources留用）；已修成get(false)，尚待重跑確認presence完整路由與無洩漏。不要把106／0當綠燈。

完整121來源案例尚未逐條重建原斷言，coverage刻意不假綠。完整正式八機觀戰、全部出口／跨owner／未知目標矩陣、地物收益與補給拒絕、完整文字一致性、動態自訂鍵圖、顯示設定重啟與快捷列真場景正反例仍缺完整證據。共享grid的mouse／touch邊界與縮放由父線驗證，本頁大地圖整合亦須核實。存檔／匯入匯出限制屬宿主營運整合，不能用此頁runner代替。

沒有人工觀看：美觀、繁中字形、長中文截斷、實體觸控手感均未驗；Windows SystemFont及Web字型限制由父報告統一說明。未更新領地外code-map／WAIT_USER／共享runner，由父整合。

## 需要決定

本線無新增使用者決策。root trace66已489／0終局；父後續要求battle產品／scene／tests即刻freeze，等export import-only自然終局才可再編輯，本線已明確確認。沒有本線live程序。下一步由父承接import後sole時段，以同runner的`presence`參數精準驗optional engaged修正、真page確認／取消／auto與cleanup，不需重跑原78秒近接觀戰；新text_spec（13事件＋擊退敘述）仍未實跑。父另整合三頁、導航／戰果只回寫一次與全庫文件閘門。

父已明確承接後續負載／首差／coverage判讀。本線保持產品與測試freeze並釋席。修正位置為`game/ui/battle/commands.gd`的presence分支（engaged及engageable均get(false)）；observer循環修正在`session.gd.close()`（呼叫解除後清兩個Callable及observers）。下個精準命令須等import自然終局並再向owner排程：

```powershell
python -IB scripts/godot/headless.py --timeout 120 --script res://tests/godot/ui/battle/runner.gd presence
```

完整本線runner移除末尾`presence`即可；它會額外跑近接contracts、text_spec及一般真page。完整121原案115列仍partial，整runner即使將來綠也不能直接改成全部等價。

後續工具應點名 `rg`、`wf/tools/tabledb.py`、`scripts/godot/headless.py --script res://tests/godot/ui/battle/runner.gd`（必經battle排程）、Godot scene path checker與`git diff --check`；維持自有領地與300行／70檔／2MB門檻。
