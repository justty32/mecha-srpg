extends "res://game/sim/run.gd"

const Save = preload("res://game/sim/save.gd")
const Replay = preload("res://game/sim/replay.gd")
const Session = preload("res://game/sim/session.gd")
const Cli = preload("res://game/sim/cli.gd")


static func create_session(opts: Dictionary) -> Dictionary:
	return Session.create_session(opts)


static func replay(db: Variant, setup: Dictionary, seed: Variant, commands: Array) -> Dictionary:
	return Replay.replay(db, setup, seed, commands)


static func verify_replay(db: Variant, run: Dictionary) -> Dictionary:
	return Replay.verify_replay(db, run)


static func rerun_ai_and_compare(opts: Dictionary, expected: Array) -> Dictionary:
	return Replay.rerun_ai_and_compare(opts, expected)


static func pack_hash(db: Variant, pack_id: String) -> Dictionary:
	return Save.pack_hash(db, pack_id)


static func create_save(db: Variant, data: Dictionary) -> Dictionary:
	return Save.create_save(db, data)


static func serialize_save(save: Variant) -> Dictionary:
	return Save.serialize_save(save)


static func parse_save(source: String) -> Dictionary:
	return Save.parse_save(source)


static func load_save(db: Variant, save: Variant, opts: Dictionary = {}) -> Dictionary:
	return Save.load_save(db, save, opts)


static func main(argv: Array, out: Callable = Callable()) -> int:
	return Cli.main(argv, out)
