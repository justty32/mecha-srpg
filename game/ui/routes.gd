extends RefCounted

const Codec = preload("res://game/ui/url_codec.gd")
const Numbers = preload("res://game/core/number_text.gd")

static func home() -> Dictionary:
	return {"page": "wiki", "view": {"v": "home"}}

static func params(source: String, strict: bool = true) -> Dictionary:
	var values: Dictionary = {}
	for pair: String in source.trim_prefix("?").split("&"):
		if pair.is_empty(): continue
		var equal: int = pair.find("=")
		var key: Dictionary = Codec.decode_component(pair if equal < 0 else pair.left(equal), true, strict)
		var value: Dictionary = Codec.decode_component("" if equal < 0 else pair.substr(equal + 1), true, strict)
		if not key.ok or not value.ok: return {"ok": false}
		if not values.has(key.value): values[key.value] = value.value
	return {"ok": true, "value": values}

static func parse_hash(hash: String) -> Dictionary:
	var raw: String = hash.trim_prefix("#")
	var split: int = raw.find("?")
	var path: String = raw if split < 0 else raw.left(split)
	if path == "/ops": return {"page": "ops"}
	if not path.begins_with("/wiki"): return {"page": "battle"}
	var parsed: Dictionary = params("" if split < 0 else raw.substr(split + 1))
	if not parsed.ok: return home()
	var query: Dictionary = parsed.value
	var parts: PackedStringArray = path.split("/")
	if parts.size() == 4 and not parts[3].is_empty():
		var key: Dictionary = Codec.decode_component(parts[3])
		if not key.ok: return home()
		if parts[2] == "e": return {"page": "wiki", "view": {"v": "entry", "key": key.value}}
		if parts[2] == "c":
			var list: Dictionary = {"category": key.value}
			if query.get("sort") in ["name", "grade", "id"]: list["sort"] = query.sort
			if query.has("desc"): list["desc"] = query.desc == "1"
			var filters: Dictionary = query.duplicate()
			filters.erase("sort")
			filters.erase("desc")
			if not filters.is_empty(): list["filters"] = filters
			return {"page": "wiki", "view": {"v": "cat", "query": list}}
	if path == "/wiki/s": return {"page": "wiki", "view": {"v": "search", "q": query.get("q", "")}}
	if path == "/wiki/timeline":
		var timeline: Dictionary = {}
		for field: String in ["faction", "era", "tag"]:
			if query.has(field): timeline[field] = query[field]
		return {"page": "wiki", "view": {"v": "timeline", "query": timeline}}
	if path == "/wiki/relations": return {"page": "wiki", "view": {"v": "relations"}}
	return home()

static func query_string(pairs: Array) -> String:
	var encoded: PackedStringArray = []
	for pair: Array in pairs: encoded.append(Codec.encode_component(str(pair[0])) + "=" + Codec.encode_component(str(pair[1])))
	return "" if encoded.is_empty() else "?" + "&".join(encoded)

static func wiki_href(view: Dictionary) -> String:
	match view.v:
		"entry": return "#/wiki/e/" + Codec.encode_component(view.key)
		"search": return "#/wiki/s" + query_string([["q", view.q]])
		"relations": return "#/wiki/relations"
		"timeline":
			var pairs: Array = []
			for field: String in view.query: pairs.append([field, view.query[field]])
			return "#/wiki/timeline" + query_string(pairs)
		"cat":
			var query: Dictionary = view.query
			var pairs: Array = []
			if query.has("sort"): pairs.append(["sort", query.sort])
			if query.has("desc"): pairs.append(["desc", "1" if query.desc else "0"])
			for field: String in query.get("filters", {}):
				if field not in ["sort", "desc"]: pairs.append([field, query.filters[field]])
			return "#/wiki/c/" + Codec.encode_component(query.category) + query_string(pairs)
	return "#/wiki"

static func format_route(route: Dictionary) -> String:
	return wiki_href(route.get("view", {"v": "home"})) if route.page == "wiki" else "#/" + route.page

static func initial_context(search: String) -> Dictionary:
	var query: Dictionary = params(search, false).value
	var seed: float = Numbers.number(str(query.get("seed", "1")))
	if is_nan(seed) or seed == 0: seed = 1
	var scenario: String = query.get("scenario", "scenario/skirmish-whitegloves")
	if scenario != "debug-big" and not "/" in scenario: scenario = "scenario/" + scenario
	var result: Dictionary = {"seed": seed, "scenario": scenario, "spectate": query.get("spectate") == "1"}
	if scenario == "debug-big":
		var size: float = Numbers.number(str(query.get("size", "160")))
		if is_nan(size) or size == 0: size = 160
		result["size"] = maxf(121, size)
	if query.get("anim") in ["on", "fast", "off"]: result["animation"] = ["on", "fast", "off"].find(query.anim)
	return result
