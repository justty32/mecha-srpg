# 原生介面

三頁以持久的Control與純資料controller組合；shell切換visible，不重建戰役，隱藏頁停processing/input。正文18px、頁標28px，使用bundled官方OFL字型並關閉system fallback；人工觀感未驗。使用者裁示先遷移功能，美化延後。

## 頁面接縫

頁面根為Control；`configure(context: Dictionary)`須在加入樹之前呼叫。context含正式db/world與選用seed/spectate。`refresh()`更新資料，`handle_key(event: InputEventKey) -> bool`回報是否消費。頁面宣告`route_requested(route: Dictionary)`，只要求shell導向，不自行重建其他頁。

每頁controller持有狀態並送核心命令；view只呈現與送action。shared/grid.gd接收純資料cells，每格至少x/y，可含terrain、unit、highlight、selected；grid自行裁切可視區，發出cell_pressed與cell_hovered。地圖資料與規則查詢仍由各頁controller提供。

百科外連僅由使用者點擊發`route_requested({page: "external", url})`，shell檢查http(s)後交平台開啟；保留當前頁/狀態。headless一律注入recording `external_opener`，不開瀏覽器或網路；非http(s)與換行URI拒絕。

操作、響應式節點與訊號使用headless真場景驗證；美觀、字形及實體觸控仍需人工驗收。

## 共用元件

grid是單個Control：`set_map(Vector2i, Array)`只換顯示資料，`visible_rect()`取得需查詢的格範圍。`viewport_changed(Rect2i)`只在範圍實際變更時發出，避免refresh遞迴。`cell_pressed/hovered(Vector2i)`送絕對格座標；`pan_to`裁切邊界，`zoom_step`保留錨格，`fit_map`自動貼合，`cancel_drag`供頁面取消操作。觸控多指、失焦與隱藏會取消手勢。

preferences是純資料store，以`Preferences.new(scope, reader, writer)`注入讀寫Callable；snapshot回獨立副本，record保留最近6筆、toggle_pin保留最多8筆。只接受安全操作id，別把核心命令或目標寫進偏好。storage.gd只提供普通JSON偏好讀寫與last_error，戰鬥/戰役存檔必須使用各正式codec。

正式theme使用assets/ui/fonts的109個官方OFL字型檔（完整TC分片加正式人名凪的JP微子集），FontFile與FontVariation顯式wght400、關閉所有system fallback。先前Windows SystemFont的2910字證據僅為診斷，不作Web驗收；最新font_probe另驗實際CJK與全部可視非空白字符、真shaping和bundled RIDs。實際Web匯出與人工觀感仍須獨立驗收。

## 背景AI與發行診斷

玩家戰場Page使用async_flow啟動原生session job、每frame輪詢完成、主thread接受與逐command回放；worker不觸Control。切頁取消自己的job並交shared/job_reaper持有至安全join；關閉應走shell.request_close，等待reaper清空才quit。純adapter保留原autoAdvance預設true與整單位回合step_ai；Page明確false並採boundedReplay，不能改成同步AI fallback。

只有Windows userargs `--release-smoke` 或Web URL `?release-smoke=1` 啟動正式quarry-duel觀戰診斷。`RELEASE_READY` JSON證明controller/session建立、真背景job完成accept與至少一command回放，包含前後hash和timings；`RELEASE_FAILURE`明列stage/error。正常入口不自動測試或退出。此診斷與新增raw adapter相容性仍須各自實際gate，不能以export或engine啟動代替功能驗收。
