"""Precise source-case navigation; runtime CASE_RESULT remains the evidence gate."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / "wf/tools"))
from tabledb import load
from tabledb_table import Table

old = load(str(ROOT / "wf/workflows/dispatch/handoffs/godot-ui-battle/coverage.json"))
files = sorted({row["source"] for row in old.rows})
table = Table(str(Path(__file__).with_name("coverage.json")),
              ["id", "source", "line", "case", "original_assertions", "native_tests", "completeness", "status", "evidence", "gap", "platform"],
              meta={"contract": "wf-table/1", "source": "REPORT.md", "extracted": "2026-12-08"})
links = {
    "controller：只靠 dispatch 玩到結局或三十輪": "full_loop.gd: controller/full-dispatch-to-outcome-or-round30",
    "controller：任務只讀目前觀戰視角，無己方目標顯示保底擊退且禁撤不提示撤離過關": "mission_privacy.gd: controller/mission-viewer-slot-fallback",
    "護送跨owner：任務出口與目標撤離能力分開，已撤離仍完成，未知不洩漏": "mission_privacy.gd: viewmodel/cross-owner-escort-privacy",
    "回饋 1：stepAi 與 advanceAi 同 seed 同指令逐筆一致": "raw_equivalence.gd: feedback/1-step-versus-auto-full-seed",
    "回饋 6：攻擊線與命中部位傷害／未命中浮字": "feedback.gd: feedback/6-hit-miss-attack-floats",
    "回饋 2：autoAdvance false 保留 AI busy，逐步推進至玩家": "feedback.gd: feedback/2-manual-busy-settle",
    "回饋 3：step 先聚焦進 viewport，第二次才執行 AI": "feedback.gd: feedback/3-focus-before-execute",
    "回饋 4：skip 與 busy cancel 清除 busy／fx 並增加 epoch": "feedback.gd: feedback/4-skip-cancel-confirm-epoch",
    "回饋 5：移動合成單一路徑與單行記錄，記錄可聚焦": "feedback.gd: feedback/5-move-path-log-focus",
    "回饋 7：指令成功保留選取與下一步待機選單": "feedback.gd: feedback/7-move-followup",
    "回饋 8：idle 可達格高亮且直接移動": "feedback.gd: feedback/8-move-followup",
    "回饋 9：移動與能力用盡時自動待機並提示": "feedback.gd: feedback/9-move-followup",
    "回饋 10：結束回合先確認台數，其他操作清除，確認後本輪我方全待機": "feedback.gd: feedback/10-confirm-round-count-and-clear",
    "回饋 11：固定指令恆在；敵方回合原因與結束回合仍可用": "feedback.gd: feedback/11-fixed-command-busy-reasons",
    "回饋 14：新快捷鍵、加號與層種類中文名": "descriptions.gd: feedback/14-keys-and-layer-label",
    "controller：能力目標模式點合法目標產生命中或未命中文字": "parts.gd: controller/target-click-ordinary-shot",
    "controller：普通與部位命中率沿原預覽，防護遵循已知快照": "parts.gd: controller/part-preview-and-known-protection",
    "回饋 13：瞄準部位與 part 目標可選取，取消回 target，數字鍵送出部位": "parts.gd: feedback/13-part-mode-unit | parts.gd: feedback/13-part-mode-part",
    "B01：成本依 owner 使用宣告池名，特殊池仍顯示中文": "descriptions.gd: viewmodel/declared-pool-names",
    "B02：五種移動與機體類別用中文，地形成本是靜態宣告": "descriptions.gd: viewmodel/movement-class-terrain-note",
    "B03：能力說明包含傷害、效果、產出、冷卻與五種形狀半徑": "descriptions.gd: viewmodel/ability-shape-and-effects",
    "viewmodel：未見敵軍不出現在格子": "information.gd: viewmodel/unseen-cell",
    "viewmodel：敵方未偵察層 hp 為 null，已偵察值使用知識": "information.gd: viewmodel/unknown-layers",
    "回饋 12：可見敵方即時 hp，離開視野保留快照與殘影": "information.gd: feedback/12-visible-stale",
    "敵格結構只沿最後所見，不讀敵方現時傷害或血池": "information.gd: viewmodel/enemy-structure-privacy",
    "B04：我方已裝部件與中文功能可見，敵方不洩漏配裝": "information.gd: viewmodel/component-privacy",
    "格旗結構完整度排除甲盾，無結構或未知結構回null": "information.gd: viewmodel/structural-ratio",
    "viewmodel：公知出口預先標記，撤離按鈕與正式規則的指定格及邊界一致": "exits.gd: viewmodel/public-exits-and-command",
    "目標出口：reachExit／escort 交叉明列出口與禁撤，對照正式輪末 objectiveDone": "exits.gd: viewmodel/objective-exit-matrix",
    "陣營出口：玩家標記不隨選中敵人，空slot不回退，禁撤仍保留目標出口": "exits.gd: viewmodel/faction-exits",
    "boundary 自測：rules／ai 的 import、import type、export from 會被擋，sim 放行": "boundary.gd: boundary/negative-positive",
    "boundary：src/ui-adapter/**/*.ts 不 import src/rules、src/ai": "boundary.gd: boundary/all-native-ui",
    "controller：移動模式高亮可達格，點格移動": "commands.gd: controller/move",
    "controller：拒絕指令顯示原因並保留模式": "commands.gd: controller/rejection-retains-mode",
    "controller：E 與 endTurn 結果相同": "commands.gd: controller/e-key-equals-action",
    "controller：不可撤離情境標題明示正面交戰，一般情境保留原名": "commands.gd: controller/scenario-title",
    "controller：任務依runtime列出真目標、陣營後果與數值，未知敵人不洩名": "commands.gd: controller/runtime-mission-private-target",
    "controller：空目標沿用各陣營預設殲滅，撤離文字依實際出口與時限": "commands.gd: controller/empty-objective-fallback",
    "controller：游標移出視窗自動捲動並標全重畫": "viewport.gd: controller/cursor-scroll-160",
    "viewmodel：viewport 夾在一般與 160×160 地圖內": "viewport.gd: viewmodel/viewport-clamp | viewport.gd: viewmodel/viewport-160",
    "viewmodel：cell 地形取自內容包": "viewport.gd: viewmodel/terrain-content",
    "viewmodel：移動 dirty 包含起訖格且讀取後清空": "viewport.gd: viewmodel/move-dirty-start-end",
    "最近6筆去重移首；最愛8筆滿額不擅自取代，取消釘選不改最近": "preferences.gd: preferences/limits-and-order",
    "持久化隔離scope，重新掛載保留；只寫版本與id陣列": "preferences.gd: preferences/scope-persistence",
    "storage讀寫及property getter拋錯仍能操作並通知；state不可外改": "preferences.gd: preferences/storage-failure-snapshot",
    "空字串、損毀來源與錯誤版本在record後修復；惡意id與危險操作不進偏好": "preferences.gd: preferences/invalid-data-and-dangerous-ids",
    "戰鬥allowlist核對action、end仍走endTurn；busy/confirm/選部位不能啟用": "preferences.gd: shortcuts/action-allowlist-and-blockers",
    "text：指定十三種事件各產生中文": "text.gd: text/events-and-neutral-retreat",
    "BattleEnd：reason或detail擊退補中性撤離說明，平局與非擊退不變": "text.gd: text/events-and-neutral-retreat",
    "目標姓名：己方具名駕駛保留、可見與公知敵機只露機型、未知敵機遮名且不建 unit 快照": "ecology.gd: viewmodel/mission-pilot-disclosure",
    "目標姓名：可見與公知怪獸保留個體名及稱號，非公知未知怪獸遮名": "ecology.gd: viewmodel/mission-monster-disclosure",
    "B05：可見怪獸用個體名與稱號，未見敵軍仍隱藏": "ecology.gd: viewmodel/named-monster-visibility",
    "B06：四怪獸家族與三生態說明只在可見時公開": "ecology.gd: viewmodel/family-and-behavior-visibility",
    "controller：一般攻擊可點地物，回收拒絕保留狀態": "battlefield.gd: controller/feature-attack-and-rejected-recovery",
    "controller：物件收益與地物HP可查看，遠距回收清楚禁用": "battlefield.gd: controller/object-yield-and-range",
    "controller：補給滿池拒絕不扣AP，成功回收後格標記及按鈕消失": "battlefield.gd: controller/resupply-state-and-disappearance",
    "回收戰場支援彈正常選能力再點牆一次即扣AP並拆牆，無第二確認": "battlefield.gd: controller/official-support-fire-one-click",
    "session：建立後輪到玩家或已分勝負": "session_full.gd: session-full/default-human-or-outcome",
    "session：玩家結束回合後 AI 跑到玩家": "session_full.gd: session-full/auto-advance-after-end",
    "session：非玩家回合拒絕 submit": "session_full.gd: session-full/nonhuman-submit-rejected",
    "session：spectate 全 AI 經 controller 的 step／skip 打完，hash 與指令等於 runBattle": "session_replay.gd: session-full/spectate-step-skip-replay",
    "controllerForScenario：spectate 選項建出全 AI controller，step 後有輸出": "session_replay.gd: session-full/controller-for-scenario-spectate",
}
for source in files:
    text = (ROOT / source).read_text(encoding="utf-8")
    found = list(re.finditer(r"\b(?:test|formalTest)\(\s*([\"'`])(.+?)\1", text))
    for number, match in enumerate(found):
        name = match.group(2)
        if source.endswith("lords.test.ts") and not name.startswith("UI：presence"):
            continue
        line_start = text.rfind("\n", 0, match.start()) + 1
        indent = re.match(r"[ \t]*", text[line_start:]).group()
        line_end = text.find("\n", match.end())
        if "});" in text[match.end():line_end]:
            end = line_end
        else:
            closing = re.search(r"\n" + re.escape(indent) + r"}\);", text[match.end():])
            end = match.end() + closing.end() if closing else (found[number + 1].start() if number + 1 < len(found) else len(text))
        block = text[match.end():end]
        assertions = [line.strip() for line in block.splitlines() if re.search(r"\b(?:assert|expect)\b", line) and not line.lstrip().startswith("//")]
        variants = [name.replace("${input}", value) for value in ("mouse", "touch")] if "${input}" in name else [name]
        for variant in variants:
            native = links.get(variant, "")
            category = "GDScript load/preload replaces ESM import syntax; same forbidden dependency boundary" if source.endswith("boundary.test.ts") else ""
            if "storage讀寫" in name:
                category = "Godot I/O reports null/false through adapter rather than JavaScript throwing property getters; tests injected failed writer and notification/snapshot invariants"
            elif "message" in block or "timeout" in block:
                category = "Native UI message/timeout uses empty String for TS null; equivalent absence is asserted explicitly"
            if source.endswith("text.test.ts"):
                category = "Text helper returns String; actual formal Presentation separately verifies original seq/round metadata"
            status = "written-not-run" if native else "pending"
            completeness = "source-assertions" if native else "pending"
            evidence = ""
            if source.endswith("keymap.test.ts"):
                native = "tests/godot/ui/battle/key_spec.gd"
                status = "previous-evidence"
                completeness = "source-assertions"
                evidence = "headless-20261208-125118-024399500: key_spec passed; full runner effective1 elsewhere"
            gap = "Original source assertions still require case-specific native proof" if not native else "Runtime evidence pending; do not promote from compilation"
            if source.endswith("session.test.ts") and native.startswith("session.gd:"):
                completeness = "small-probe-only"
                status = "written-small-probe"
                gap = "8x8/2-round sim is only a functional first-difference probe. Original normal tests require untouched full scenario setup; spectate case separately requires original full setup with 3 rounds, same-seed commands/hash and batch.command identity. No full-source equivalence claim."
            suffix = "-mouse" if len(variants) > 1 and "mouse" in variant else ("-touch" if len(variants) > 1 else "")
            table.add({"id": f"{Path(source).parent.name}/{Path(source).stem}:{number + 1}{suffix}", "source": source,
                       "line": text[:match.start()].count("\n") + 1, "case": variant,
                       "original_assertions": assertions, "native_tests": native, "completeness": completeness, "status": status,
                       "evidence": evidence, "gap": gap,
                       "platform": category})
table.save()
print("rows", len(table.rows), "e2e", len(table.find(source="e2e/battle.spec.ts")))
