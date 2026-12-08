extends RefCounted

const ContentDB = preload("res://game/content/content_db.gd")
const Registry = preload("res://game/content/registry.gd")
const Loader = preload("res://game/content/loader.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")

static func run(t: RefCounted) -> bool:
	if not _compound_clone(t):
		return false
	_registry_clone(t)
	_loader_failures(t)
	return true


static func _compound_clone(t: RefCounted) -> bool:
	var shared := {"points": [1, Undefined.value(), INF]}
	var separate := {"points": [1, Undefined.value(), INF]}
	var packs := [{"id": "base", "same": shared, "different": separate}]
	var rules := {"same": shared}
	var regs := Registry.empty_registries()
	regs.attrs["same"] = shared
	var defs := {"curve": {"base:curve/shared": shared}}
	var built := ContentDB.create_content_db(packs, regs, rules, defs)
	t.ok(Result.is_ok(built), "ContentDB 可建立純資料圖")
	if not Result.is_ok(built):
		t.eq(built.get("error"), "", "ContentDB factory 診斷")
		return false
	var db: ContentDB = built.value
	var copy: Dictionary = db.get_def("curve", "curve/shared")
	t.ok(is_same(copy, db.packs[0].same), "pack、definition 共用的引用保留")
	t.ok(is_same(copy, db.registries.attrs.same) and is_same(copy, db.rules.same), "registry 和 rules 共用的引用保留")
	t.ok(not is_same(db.packs[0].different, copy), "相等內容的獨立容器仍分開")
	t.ok(not is_same(copy, shared), "ContentDB 與來源分離")
	t.ok(copy.is_read_only() and copy.points.is_read_only() and db.packs.is_read_only(), "ContentDB 遞迴凍結")
	t.ok(not shared.is_read_only() and not shared.points.is_read_only(), "呼叫端容器保持可寫")
	shared.points[0] = 9
	t.eq(copy.points[0], 1, "來源後續修改不影響 DB")
	t.ok(Undefined.is_undefined(copy.points[1]), "保留 undefined")
	t.eq(copy.points[2], INF, "保留非有限值")
	var unsupported := ContentDB.create_content_db([], {}, {}, {"invalid": Callable()})
	t.ok(not Result.is_ok(unsupported) and unsupported.has("error"), "非純資料回明確 Result")
	var cycle: Array = []
	var parent := {"inside": cycle}
	cycle.append(parent)
	var rejected := ContentDB.create_content_db([], {}, {}, {"cycle": parent})
	t.eq(rejected, {"ok": false, "error": "ContentDB 定義不可包含循環"}, "DB 拒絕循環，避免深凍結失敗")
	t.ok(is_same(cycle[0], parent) and not cycle.is_read_only(), "拒絕循環不污染輸入")
	cycle.clear()
	return true


static func _registry_clone(t: RefCounted) -> void:
	var regs := Registry.empty_registries()
	var shared := {"nested": [7]}
	var first := {"id": "first", "l": shared, "r": shared}
	var cycle: Dictionary = {}
	cycle["self"] = cycle
	var second := {"id": "second", "l": shared, "cycle": cycle}
	var failed := Registry.merge_registry(regs, {"kind": "attrs", "entries": [
		first, second, {"id": "bad", "invalid": Callable()}, {"id": "after"},
	]})
	t.ok(not Result.is_ok(failed) and failed.has("error"), "registry 錯誤明確傳遞")
	t.eq(regs.attrs.keys(), ["first", "second"], "保留已完成前綴，不續寫後項")
	if regs.attrs.has("first") and regs.attrs.has("second"):
		t.ok(is_same(regs.attrs.first.l, regs.attrs.first.r), "同 entry 內保留別名")
		t.ok(not is_same(regs.attrs.first.l, regs.attrs.second.l), "個別 entry 獨立複製")
		t.ok(not is_same(regs.attrs.first.l, shared), "entry 副本不共享呼叫端")
		t.ok(is_same(regs.attrs.second.cycle, regs.attrs.second.cycle.self), "單獨 registry merge 保留環")
		regs.attrs.second.cycle.erase("self")
	cycle.erase("self")
	var success := Registry.merge_registry(regs, {"kind": "attrs", "entries": [{"id": "third"}]})
	t.eq(success, Result.success(null), "registry 成功包 null")
	t.ok(regs.attrs.has("third"), "正常 merge 寫入")


static func _loader_failures(t: RefCounted) -> void:
	var schema := {"pack": {"type": "object"}, "registry": {"type": "object"}, "curve": {"type": "object"}}
	var pack := {"root": "clone-probe", "files": {"pack.json": {"id": "base", "version": "1", "depends": []},
		"registries/attrs.json": {"kind": "attrs", "entries": [{"id": "invalid", "invalid": Callable()}]}}}
	var registry := Loader.load_packs([pack], schema)
	t.eq(registry.db, null, "registry clone 失敗不得產生 DB")
	t.eq(registry.errors.size(), 1, "registry clone 失敗保留一個診斷")
	if not registry.errors.is_empty():
		t.eq(registry.errors[0].file, "clone-probe/registries/attrs.json", "registry 診斷有來源檔")
		t.eq(registry.errors[0].path, "$.entries", "registry 診斷路徑")
	pack.files.erase("registries/attrs.json")
	pack.files["curves/invalid.json"] = {"id": "curve/invalid", "invalid": Callable()}
	var failed := Loader.load_packs([pack], schema)
	t.eq(failed.db, null, "factory clone 失敗不得產生 DB")
	t.eq(failed.errors.size(), 1, "factory clone 失敗保留診斷")
	if not failed.errors.is_empty():
		t.eq(failed.errors[0].file, "<content-db>", "factory 失敗來源")
		t.eq(failed.errors[0].path, "$", "factory 失敗路徑")
	schema.curve["required"] = ["name"]
	var partial := Loader.load_packs([pack], schema)
	t.ok(partial.db is ContentDB, "一般 schema 錯誤仍有 partial DB")
	t.eq(partial.errors.size(), 1, "保留原 schema 診斷")
	t.eq(partial.db.get_def("curve", "curve/invalid"), null, "partial DB 略過無效定義")
