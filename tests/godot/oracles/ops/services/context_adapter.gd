extends RefCounted
const Result=preload("res://game/core/result.gd")
const Events=preload("res://game/ops/state/events.gd")
static var bindings: Array=[]

# Test-only side metadata: no extra fields enter a product OpsCtx Dictionary.
static func reset() -> void: bindings.clear()

static func owner(context: Dictionary) -> Dictionary:
	for entry: Dictionary in bindings:
		if is_same(entry.context,context): return Result.success(entry.state)
	return Result.failure("oracle context has no registered emit owner")

static func decode(context: Dictionary,manifest: Dictionary,refs: Dictionary,pointer: String,state: Variant,decoder: Callable) -> Dictionary:
	var world: Dictionary=decoder.call(context.world,manifest)
	if not world.ok: return world
	var ctx: Dictionary={"world":world.value}; refs[pointer]=ctx
	if context.has("db"):
		var db: Dictionary=decoder.call(context.db,manifest)
		if not db.ok: return db
		ctx["db"]=db.value
	var target: Variant=state
	if context.has("emitState"):
		var decoded: Dictionary=decoder.call(context.emitState,manifest,refs,pointer+"/@emitState",state)
		if not decoded.ok: return decoded
		target=decoded.value
		if not target is Dictionary or not target.has("log"): return Result.failure("oracle explicit emit owner is not state")
	if target is Dictionary and target.has("log"):
		bindings.append({"context":ctx,"state":target})
		var adapter: String=context.get("emitAdapter","default")
		ctx["emit"]=func(type: String,payload: Dictionary={}) -> Dictionary:
			if adapter=="stage2":
				var staged: Dictionary=payload.duplicate(); staged["stage"]=2
				return Events.emit(target,type,staged)
			return Events.emit(target,type,payload)
	return Result.success(ctx)
