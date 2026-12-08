extends RefCounted
const Start=preload("res://game/ops/content/start.gd")
const Commands=preload("res://game/ops/time/commands.gd")
const Actors=preload("res://game/ops/world/actors.gd")
const Golden=preload("res://tests/godot/ops/sim/golden_suite.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Save=preload("res://game/ops/sim/save.gd")

static func run(t: Variant,f: Dictionary,fixture: GDScript) -> bool:
	var worlds: Array=[]; var states: Array=[]
	for mode in 2:
		var world: Dictionary=fixture.cache_world(f)
		if not world.ok: t.ok(false,"golden owner fresh world"); return false
		var initial: Dictionary=Start.begin_campaign(f.db,world.value,"start/default",7)
		if not initial.ok: t.ok(false,"golden owner real initial state"); return false
		worlds.append(world.value); states.append(initial.value)
	for step in 6:
		for mode in 2:
			var before: Dictionary=states[mode]
			var seeded: Dictionary=fixture.seed_cache(before,worlds[mode])
			if not seeded.ok: t.ok(false,"golden owner cache seed"); return false
			var command: Dictionary={"v":"wait","days":1} if step%2==0 else {"v":"pay","account":"absent","amount":1}
			var output: Dictionary=Golden.apply_owned(before,f.db,worlds[mode],command) if mode==0 else Commands.apply_command(before,f.db,worlds[mode],command)
			t.eq(output.result.ok,step%2==0,"golden owner success/rejection "+str(step))
			states[mode]=output.state
			if mode==0:
				if not is_same(before,output.state): t.eq(fixture.cache_contains(worlds[mode],"depth",before),false,"golden owner discards only replaced input")
				fixture.cache_bound(t,worlds[mode],1,"golden owner six handoffs bounded")
		Compare.compare(t,states[0],states[1],"golden owned/raw exact state graph "+str(step))
	var first: Dictionary=Save.campaign_hash(states[0]); var second: Dictionary=Save.campaign_hash(states[1])
	t.ok(first.ok and second.ok,"golden owned/raw canonical hashes")
	if first.ok and second.ok: t.eq(first.value,second.value,"golden owned/raw exact final hash")
	# This test now owns and closes both complete histories; no root escapes.
	for world: RefCounted in worlds:
		for entry: Dictionary in world.get_meta("actor_depth_cache",[]).duplicate(): Actors.forget_state_cache(entry.state,world)
		for entry: Dictionary in world.get_meta("actor_route_cache",[]).duplicate(): Actors.forget_state_cache(entry.state,world)
	return true
