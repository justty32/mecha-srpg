extends SceneTree
const Files=preload("res://game/platform/content_files.gd")
const Codec=preload("res://tests/godot/value_codec.gd")
const Replay=preload("res://tests/godot/oracles/ops/services/replay.gd")
const Context=preload("res://tests/godot/oracles/ops/services/context_adapter.gd")
const Events=preload("res://game/ops/state/events.gd")
const Support=preload("res://tests/godot/test_support.gd")

func _initialize() -> void:
	var t: RefCounted=Support.new()
	var read: Dictionary=Files.read_json("res://tests/godot/oracles/ops/services/context-probe.json")
	t.ok(read.ok,"source context fixture exists")
	if read.ok:
		var decoded: Dictionary=Codec.decode(read.value)
		t.ok(decoded.ok,"source context fixture codec")
		if decoded.ok: _run(t,decoded.value)
	Context.reset()
	print("RESULT context owner passed=",t.passed," failed=",t.failed)
	quit(1 if t.failed else 0)

func _run(t: RefCounted,fixture: Dictionary) -> void:
	t.eq(fixture.schema,"ops-context-owner/1","context owner schema")
	t.eq(fixture.sourceChecks,10,"real source owner and unknown-callback checks")
	for row: Dictionary in fixture.rows:
		Context.reset()
		var decoded: Dictionary=Replay._decode(row.before,{})
		t.ok(decoded.ok,"context owner decode "+row.kind)
		if not decoded.ok: continue
		var args: Array=decoded.value
		var ctx: Dictionary=args[int(row.ctxIndex)]
		var emitted: Dictionary=ctx.emit.call("Fixture",{"amount":3})
		t.ok(emitted.ok,"native emit "+row.kind)
		if not emitted.ok: continue
		var difference: String=Replay._difference_encoded({"args":args,"value":emitted.value},row.after)
		t.eq(difference,"","full context owner and returned event graph "+row.kind)
		var owner: Dictionary=Context.owner(ctx)
		t.ok(owner.ok and is_same(owner.value.log[0],emitted.value),"emitted return aliases exact owner log "+row.kind)
		if row.kind=="owner-in-args": t.ok(is_same(owner.value,args[1]),"owner already in args is same node")
		if row.kind=="same": t.ok(is_same(owner.value,args[0]),"legacy same-owner marker remains compatible")
		if row.kind=="foreign":
			Context.reset()
			var wrong: Dictionary=Replay._decode(row.before,{})
			t.ok(wrong.ok,"wrong-root counterexample decode")
			if not wrong.ok: continue
			var wrong_args: Array=wrong.value
			var wrong_ctx: Dictionary=wrong_args[int(row.ctxIndex)]
			wrong_ctx["emit"]=func(type: String,payload: Dictionary={}) -> Dictionary: return Events.emit(wrong_args[0],type,payload)
			var wrong_event: Dictionary=wrong_ctx.emit.call("Fixture",{"amount":3})
			t.ok(wrong_event.ok,"wrong-root event invocation succeeds")
			if wrong_event.ok:
				var mismatch: String=Replay._difference_encoded({"args":wrong_args,"value":wrong_event.value},row.after)
				t.ok(mismatch!="","wrong bound root is detected by full graph")
