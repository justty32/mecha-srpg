extends RefCounted

static func encode_component(value: String) -> String:
	var encoded: String = value.uri_encode()
	for pair: Array in [["%21", "!"], ["%27", "'"], ["%28", "("], ["%29", ")"], ["%2A", "*"]]:
		encoded = encoded.replace(pair[0], pair[1])
	return encoded

static func decode_component(value: String, plus: bool = false, strict: bool = true) -> Dictionary:
	var input: PackedByteArray = (value.replace("+", " ") if plus else value).to_utf8_buffer()
	var bytes := PackedByteArray()
	var at: int = 0
	while at < input.size():
		if input[at] == 37:
			var code: String = String.chr(input[at + 1]) + String.chr(input[at + 2]) if at + 2 < input.size() else ""
			if code.length() == 2 and code[0].to_lower() in "0123456789abcdef" and code[1].to_lower() in "0123456789abcdef":
				bytes.append(code.hex_to_int())
				at += 3
				continue
			if strict: return {"ok": false}
		bytes.append(input[at])
		at += 1
	var decoded: String = ""
	at = 0
	while at < bytes.size():
		var lead: int = bytes[at]
		var length: int = 1 if lead < 128 else (2 if lead >= 194 and lead <= 223 else (3 if lead >= 224 and lead <= 239 else (4 if lead >= 240 and lead <= 244 else 0)))
		var scalar: int = lead if length == 1 else (lead & ((1 << (7 - length)) - 1))
		var consumed: int = 1
		var valid: bool = length > 0 and at + length <= bytes.size()
		if length > 1:
			for index: int in range(1, length):
				if at + index >= bytes.size() or bytes[at + index] < 128 or bytes[at + index] > 191:
					valid = false
					break
				consumed += 1
				scalar = (scalar << 6) | (bytes[at + index] & 63)
		if valid and ((length == 2 and scalar < 128) or (length == 3 and scalar < 2048) or (length == 4 and scalar < 65536) or scalar > 1114111 or (scalar >= 55296 and scalar <= 57343)):
			valid = false
			consumed = 1
		if not valid:
			if strict: return {"ok": false}
			decoded += String.chr(65533)
			at += consumed
		else:
			decoded += String.chr(scalar)
			at += length
	return {"ok": true, "value": decoded}
