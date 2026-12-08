extends RefCounted

const DOMAINS: Array[String] = [
	"state", "content", "world", "crew", "contracts", "war", "time", "sortie", "sim", "text",
]

static func run(t: RefCounted) -> bool:
	var selected: Array[String] = []
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ops-domain="):
			var domain: String = arg.trim_prefix("--ops-domain=")
			if domain not in DOMAINS:
				t.ok(false, "known ops domain: " + domain)
				return false
			if domain not in selected:
				selected.append(domain)
	if selected.is_empty():
		selected = DOMAINS.duplicate()
	for domain: String in selected:
		var path: String = "res://tests/godot/ops/%s/suite.gd" % domain
		print("OPS_DOMAIN ", domain)
		var suite: Variant = load(path)
		if suite == null or not suite.has_method("run"):
			t.ok(false, "ops suite loads: " + domain)
			continue
		t.eq(suite.run(t), true, "ops suite completed: " + domain)
	return true
