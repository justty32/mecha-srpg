extends RefCounted
const Tick = preload("res://game/ops/time/tick.gd")
const Commands = preload("res://game/ops/time/commands.gd")
static func tick(s: Dictionary,ctx: Dictionary) -> Dictionary: return Tick.tick(s,ctx)
static func advance_days(s: Dictionary,ctx: Dictionary,n: Variant) -> Dictionary: return Tick.advance_days(s,ctx,n)
static func apply_command(s: Dictionary,db: Variant,world: Variant,cmd: Dictionary,opts: Dictionary={}) -> Dictionary: return Commands.apply_command(s,db,world,cmd,opts)
