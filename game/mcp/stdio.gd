extends SceneTree
const Protocol = preload("res://game/mcp/protocol.gd")

func _frame(source: String, server: Variant, chunks: Array) -> int:
	var parser := JSON.new()
	if parser.parse(source) != OK or not parser.data is Dictionary:
		printerr("Invalid internal transport envelope: chars=%s newlines=%s" % [source.length(), source.count("\n")])
		return -1
	var frame: Dictionary = parser.data
	if frame.get("eof") == true: return 1 if chunks.is_empty() else -1
	if frame.get("invalid") == true:
		chunks.clear()
		print(server.protocol.handle("{"))
		return 0
	if frame.get("chunk") is String:
		chunks.append(frame.chunk)
		return 0
	if frame.get("commit") != true: return -1
	var response: Variant = server.protocol.handle("".join(chunks))
	chunks.clear()
	if response != null: print(response)
	return 0

func _initialize() -> void:
	var factory: Variant = load("res://game/mcp/server.gd")
	if factory == null or not factory.can_instantiate():
		quit(1)
		return
	var server: Variant = factory.new()
	if server == null or server.protocol == null:
		quit(1)
		return
	var chunks: Array = []
	var buffered := ""
	var status := 0
	while true:
		# Pipe read可聚合或切割frame；不能把一次read當作一行。
		var received := OS.read_string_from_stdin(512)
		if received.is_empty():
			if not buffered.is_empty() or not chunks.is_empty():
				printerr("Truncated internal transport envelope at EOF")
				status = -1
			break
		buffered += received
		while buffered.contains("\n"):
			var at := buffered.find("\n")
			var line := buffered.substr(0, at)
			buffered = buffered.substr(at + 1)
			if line.strip_edges().is_empty(): continue
			status = _frame(line, server, chunks)
			if status != 0: break
		if status != 0: break
		# Console/readline平台可剝掉換行；完整JSON envelope亦可立即消費。
		if not buffered.is_empty():
			var parser := JSON.new()
			if parser.parse(buffered) == OK and parser.data is Dictionary:
				status = _frame(buffered, server, chunks)
				buffered = ""
				if status != 0: break
	server.close()
	quit(1 if status < 0 else 0)
