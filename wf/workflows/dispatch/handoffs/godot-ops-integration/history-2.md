# 原報告歷史 2

此附件逐字保存分拆前報告；目前狀態以 [REPORT](REPORT.md) 為準。

交接執行路由已併入現有資料檔，沒有新增檔案：[coverage.json](coverage.json) 每案的 validation 記精確 native 命令／前置／建議 timeout，共 31 路由；[api.json](api.json) 的 run_campaign 列另有 validation_routes，列 owner／text／time source／sortie source／affected parse 的完整命令、已跑與未跑、100 檔 gate、UI 邊界。七個 golden 與 E5／長 replay 的旗標皆在原案例列。長測試仍有原只讀 custom callbacks 採 auto-retain，須先逐 closure 稽核後再 opt-in runner，不能為省記憶體默清未知 callback 的 root。

父線後續更新：正式owner在修回fixture job/repair後已235／0（125928-141316400）；其後新增builtin probe、golden手動owner及health原負例仍待重驗，不用舊7／1代表最新狀態。root已批准本線110非UID／6MB、全ops350非UID／650實體／20MB；UID單列，全部實體bytes照算。

未採用的早期generic generate.mjs、test_harness.mjs、replay.gd及其uid均已逐檔確認未tracked，依root批准精確搬到repo內ignored `.godot-tools/superseded/ops-integration/`，不是刪除。原路徑、目的與前後相同SHA記於 `relocations-20261208-135701.json`；保留可還原內容與歷史audit。本輪沒有原src／既有tracked檔移動。

正式來源錄製必須明確指定：`oracle_runner.py integration --script time_source.mjs --timeout 60`、`--script sortie_source.mjs --timeout 60`、`--script text/source_oracle.mjs --timeout 30`，均v2；sim沿原goldens與真native案例，不走generic。缺--script的integration現在在啟Node前usage拒絕，實測Python／外層exit2。文字source先前已產四片，其餘錄製／原生對照狀態仍以api與coverage表為準。
