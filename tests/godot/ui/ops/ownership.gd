extends RefCounted

static func run(t: SceneTree, c: RefCounted) -> void:
	var world: RefCounted = c.world
	var original: Dictionary = c._state
	var other: Dictionary = c.state()
	world.set_meta("actor_route_cache",[{"state":original},{"state":other}])
	c._execute({"v":"accept","contract":"missing"})
	var entries: Array = world.get_meta("actor_route_cache",[])
	t.check(entries.size() == 1 and is_same(entries[0].state,other),"replace forgets only owned old state")
	var current: Dictionary = c._state
	world.set_meta("actor_route_cache",[{"state":current},{"state":other}])
	# Clone 的反例會回傳原輸入；不能釋仍 current 的快取。
	c._state["testUnsupported"] = RefCounted.new()
	var failed: Dictionary = c._execute({"v":"look"})
	t.check(not failed.result.ok and is_same(c._state,current),"clone rejection keeps current identity")
	t.check(world.get_meta("actor_route_cache").size() == 2,"same input rollback retains current cache")
	c._state.erase("testUnsupported"); c._cache = {}
	var before: Dictionary = c._state
	var loaded: Dictionary = c.import_save("{\"start\":\"start/default\",\"seed\":3,\"commands\":[],\"snapshotHash\":\"0000000000000000\"}")
	t.check(not loaded.ok and is_same(c._state,before),"failed import preserves current owner")
	t.check(world.get_meta("actor_route_cache").any(func(e: Dictionary) -> bool: return is_same(e.state,before)),"failed import does not release current cache")
	var foreign: RefCounted = load("res://game/ui/ops/controller.gd").new()
	foreign.db = c.db; foreign.world = world; foreign._state = c.state()
	var foreign_old: Dictionary = foreign._state; var held: Dictionary = {}
	entries = world.get_meta("actor_route_cache",[]); entries.append({"state":foreign_old}); world.set_meta("actor_route_cache",entries)
	var callback: Callable = func(s: Dictionary,ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
		held["state"] = s; held["ctx"] = ctx
		var working: Array = world.get_meta("actor_route_cache",[]); working.append({"state":s}); world.set_meta("actor_route_cache",working)
		return {"ok":false,"error":"external-retained"}
	foreign._execute({"v":"sortie","sortie":{}},callback)
	t.check(not held.is_empty(),"unknown callback sees genuine working state")
	if not held.is_empty():
		entries = world.get_meta("actor_route_cache",[])
		t.check(entries.any(func(e: Dictionary) -> bool: return is_same(e.state,held.state)),"unknown callback retains transient working cache")
		t.check(entries.any(func(e: Dictionary) -> bool: return is_same(e.state,foreign_old)),"unknown callback retains old input cache")
		load("res://game/ops/world/actors.gd").forget_state_cache(held.state,world)
	var retained: Dictionary = foreign._state
	retained["testUnsupported"] = RefCounted.new()
	entries = world.get_meta("actor_route_cache",[]); entries.append({"state":retained}); world.set_meta("actor_route_cache",entries)
	foreign._execute({"v":"look"})
	t.check(is_same(foreign._state,retained) and not foreign._owns_current_cache,"retain survives same-identity default clone failure")
	foreign._execute({"v":"look"},null,true)
	t.check(is_same(foreign._state,retained) and not foreign._owns_current_cache,"retain survives keep-before clone failure")
	retained.erase("testUnsupported"); foreign.close()
	t.check(world.get_meta("actor_route_cache").any(func(e: Dictionary) -> bool: return is_same(e.state,retained)),"retained current cache remains after close")
	load("res://game/ops/world/actors.gd").forget_state_cache(retained,world)
	load("res://game/ops/world/actors.gd").forget_state_cache(foreign_old,world); held.clear(); foreign.close()
	c.close(); c.close()
	entries = world.get_meta("actor_route_cache",[])
	t.check(entries.size() == 1 and is_same(entries[0].state,other),"close idempotent and preserves other campaign cache")
	load("res://game/ops/world/actors.gd").forget_state_cache(other,world)
