extends RefCounted

static func offer_contract(s: Dictionary, ctx: Dictionary, template: String, issuer: String, target: Dictionary) -> Dictionary:
	return load("res://game/ops/contracts/lifecycle.gd").offer_contract(s, ctx, template, issuer, target)

static func contracts_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/contracts/lifecycle.gd").contracts_daily2(s, ctx)

static func contracts_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/contracts/lifecycle.gd").contracts_daily7(s, ctx)

static func cmd_board(s: Dictionary, _ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/contracts/lifecycle.gd").cmd_board(s, _ctx, cmd)

static func cmd_accept(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/contracts/lifecycle.gd").cmd_accept(s, ctx, cmd)

static func cmd_drop(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/contracts/lifecycle.gd").cmd_drop(s, ctx, cmd)

static func negotiate(state: Dictionary, ask: String, rng: Dictionary) -> Dictionary:
	return load("res://game/ops/contracts/negotiate.gd").negotiate(state, ask, rng)

static func negotiation_policy(ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/contracts/negotiate.gd").negotiation_policy(ctx)

static func tally_heads(contract: Dictionary, unit_died_events: Array) -> float:
	return load("res://game/ops/contracts/tally.gd").tally_heads(contract, unit_died_events)

static func settle_contract(s: Dictionary, ctx: Dictionary, id: String, outcome: String, reward_factor: float = 1) -> Dictionary:
	return load("res://game/ops/contracts/tally.gd").settle_contract(s, ctx, id, outcome, reward_factor)
