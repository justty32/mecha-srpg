# 戰鬥效能與完整 AI 軌跡歷史

這些是各次實際執行時的紀錄；包含工具誤啟及來源隔離差異，不代表目前所有效能門檻已通過。現況見 [REPORT](REPORT.md)。

同ctx性能仍未收斂。fresh-context profile結果只作局部觀察；另發現測試ProfileQuery subclass會走custom ownership，不能當正式cache生命週期證據。新增profile_project.py在repo .godot-tools建立隔離副本（2409檔5.31MB），只有adapter/clone/agent計時與release counter、trace取得counter四處副本變更，正式exact-native判定不改；snapshot逐檔hash確認原檔未改。待最短live trace實測才討論優化，計時preview與clone重疊不可相加。

隔離profile前31步已實際exit0、240/0（profile-project-1796704967982337700，124254），總牆鐘107.621秒，31/66逐步state/events/RNG匹配，來源hash前後不變；這是PARTIAL診斷，不是整場通過。正式query判定與每actor3–6次release都有實際執行；step31 enemy-0僅1.235秒，56次preview0.697秒、60次clone0.454秒，舊31..40區間慢點尚未定位到具體actor。前31command46.95秒、diff2.14秒；73.54秒時真引擎子PID24292累計CPU22.97秒、WS176.36MiB／峰178.45MiB。console PID8468自身只有6MiB，不拿wrapper的數字冒充引擎。維持不優化，下一診斷需涵蓋後續actor才有充分依據。

延40步隔離診斷也exit0、303/0（profile-project-1796705250578378900，124737），牆鐘117.403秒、command63.280秒／diff1.377秒，source unchanged。慢區是step34／37／40：actor分別15.446／9.916／6.692秒，preview575／546／369次；clone6.866／4.458／3.155秒，約actor44–47%，不能宣稱全部成本。79.418秒時CPU35.188秒、WS176.68MiB／峰178.11MiB。較舊前40步189秒差異未歸因；不憑牆鐘波動做產品優化，接著需正式完整trace終局與原效能斷言。

rules曾誤啟全庫wf-lint（handle40947），此輪不算最終wf證據。暫停重負載發槽，核明自有WSL root1701121 argv/cwd與當下子樹後，依root授權只停止這棵樹；remaining_live=[]、handle終局exit1。未碰使用者程序、未擴建鎖；最終wf-lint仍由root單次執行。

正式 root trace-ai 已到真正終局：66/66 步 state、events、RNG 與雙向 state identity 對照通過，BattleResult/hash 與 terminal 操作亦通過；489/0、actual/effective exit0（125255-741082400），牆鐘235.521秒。這次曾觀察其他 repo arena_cheater 的 headless 程序共用機器，不是本隊排程；完全未干預該程序，不拿本次牆鐘當受控單機效能門檻通過。自有引擎在106.997秒時CPU60.094秒、WS／峰值178.49MiB，BelowNormal。

