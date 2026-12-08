extends RefCounted

const Rng = preload("res://game/core/rng.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func engage_factors(r: float, m: float) -> Dictionary:
	var loss: float
	if r == 0:
		var bytes: PackedByteArray = PackedByteArray(); bytes.resize(8); bytes.encode_double(0, r)
		loss = -INF if bytes.decode_s64(0) < 0 else INF
	else: loss = 0.12 / r
	return {"progress": clamp(0.25 * sqrt(r) * m, 0.05, 0.6), "loss": clamp(loss, 0.03, 0.25), "enemyLoss": clamp(0.2 * r, 0.05, 0.4)}

static func terminal_phase(op: Dictionary) -> Variant:
	if op.progress >= 1: return "resolve"
	if op.force.morale <= -2 or Forces.strength(op.force, op.get("power", {})) < 0.3 * op.get("initialStr", 0): return "failed"
	if op.force.supply <= 0: return "aborted"
	return null

static func resolve_engage(op: Dictionary, rng: Dictionary) -> Dictionary:
	var copied: Dictionary = Clone.clone_value(op)
	if not Result.is_ok(copied): return copied
	var next: Dictionary = copied.value
	var ratio: float = Forces.strength(op.force, op.get("power", {})) / max(2.220446049250313e-16, op.enemyStr)
	var factors: Dictionary = engage_factors(ratio, 0.7 + Rng.next_float(rng.duplicate()) * 0.6)
	next["progress"] = min(1, op.progress + factors.progress)
	next.force["units"] = []
	for u: Dictionary in op.force.units:
		var copy: Dictionary = u.duplicate()
		copy["readiness"] = u.readiness * (1 - factors.loss)
		copy["count"] = max(0, floor(u.count * (1 - factors.loss) + 0.5))
		next.force.units.append(copy)
	next["enemyStr"] *= 1 - factors.enemyLoss
	next.force["supply"] = max(0, next.force.supply - 10)
	next["engagesLeft"] -= 1
	var terminal: Variant = terminal_phase(next)
	next["phase"] = terminal if terminal != null else ("failed" if next.engagesLeft <= 0 else "engage")
	return Result.success(next)
