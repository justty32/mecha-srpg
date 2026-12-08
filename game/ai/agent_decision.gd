extends RefCounted

const Policy = preload("res://game/ai/policy.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Intent = preload("res://game/ai/intent.gd")


static func choose(env: Dictionary, agent: Dictionary, frame_profile: Variant, ctx: Dictionary, base: Variant) -> Dictionary:
	var q: Variant = env.q
	var s: Dictionary = env.s
	if Query.failed(base):
		return base
	var mode: Variant = ctx.assignment.get("intentMode") if ctx.assignment != null else null
	var mobile: Variant = Intent.mobile(q, s, agent.unit)
	if Query.failed(mobile):
		return mobile
	var withdraw: Variant = false
	if mobile and not Query.runtime(s).get("noRetreat", false):
		withdraw = true if mode == "retreat" else Intent.individual_retreat(ctx, agent.unit)
		if Query.failed(withdraw):
			return withdraw
	var frame: bool = frame_profile != null and base == "tactical" and not withdraw and (mode == null or mode == "instinct")
	var id: String = base
	if s.units[agent.unit].controlMode == "berserk":
		id = "berserk"
	elif withdraw:
		id = "flee"
	elif mode in ["regroup", "instinct", "gather"]:
		id = {"regroup": "regroup", "instinct": "tactical", "gather": "swarm"}[mode]
	elif frame:
		id = frame_profile.policy
	var policy := Policy.get_policy(id)
	if Query.failed(policy):
		return policy
	return {"policy": policy, "useFrame": frame}
