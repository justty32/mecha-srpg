# 單執行緒Web與AI工作接縫

原預設為`variant/thread_support=false`與官方`web_nothreads_release.zip`。下列靜態來源查證發現原生Thread接縫後，root已明確裁定改官方`web_release.zip`、`thread_support=true`、Godot內建PWA與`ensure_cross_origin_isolation_headers=true`，並授精準下載追加10.3MB模板。沒有自造COI框架；這份來源筆記本身不是Web瀏覽器實跑證據。

官方4.7.2的Web建置只在`env["threads"]`成立時加入Emscripten pthread編譯／連結選項與SharedArrayBuffer支援。見[platform/web/detect.py](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/web/detect.py#L249)。底層無threads分支的`Thread.start()`不執行callback，`is_started()`回false；見[core/os/thread.h](https://github.com/godotengine/godot/blob/4.7.2-stable/core/os/thread.h#L133)。

不能假設GDScript `Thread.start()`一定回`ERR_UNAVAILABLE`：4.7.2綁定先設running、呼叫底層start，再回OK；`is_alive()`查running。見[core/core_bind.cpp](https://github.com/godotengine/godot/blob/4.7.2-stable/core/core_bind.cpp#L1364)。Thread類仍正常註冊；見[register_core_types.cpp](https://github.com/godotengine/godot/blob/4.7.2-stable/core/register_core_types.cpp#L252)。

可靠能力旗標是`OS.has_feature("threads")`；`"nothreads"`為反向。它們直接檢查`THREADS_ENABLED`，且早於平台/custom feature回呼直接return。見[core/os/os.cpp](https://github.com/godotengine/godot/blob/4.7.2-stable/core/os/os.cpp#L586)。因此可在launch前明確拒絕不支援平台，防止掛起；拒絕本身仍沒有提供Web AI功能。

查證當時`game/sim/session_job.gd`只在start回值非OK時拒絕，成功後加入live表，完成判斷依賴`not is_alive()`。據上述來源推論，無threads模板可能成功回OK卻沒有工作回呼，令工作持續pending並佔住capacity；已交battle/sim修防掛邊界。本線不跨領地更動。

正式Web固定Emscripten預分配8、Godot pool2且project worker上限2：main預留1、Godot worker2、原生AI job最多2，另留3席給audio/render/載入臨時工作，不依hardwareConcurrency無界放大。正式屬性與死鎖限制見[EditorExportPlatformWeb](https://docs.godotengine.org/en/stable/classes/class_editorexportplatformweb.html#class-editorexportplatformweb-property-threads-emscripten-pool-size)。實際需在無外加COOP/COEP的loopback靜態server、全新headless Chrome profile驗PWA隔離、workers、真session與背景AI完成/accept，不能只以export或overlay消失宣稱功能相容。
