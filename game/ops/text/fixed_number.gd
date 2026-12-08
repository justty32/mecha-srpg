extends RefCounted
const Number=preload("res://game/core/js_number.gd")

static func fixed(value: float,places: int) -> String:
	if is_nan(value): return "NaN"
	if is_inf(value): return "-Infinity" if value<0 else "Infinity"
	if absf(value)>=1e21: return Number.format_number(value)
	var bytes:=PackedByteArray(); bytes.resize(8); bytes.encode_double(0,absf(value))
	var bits: int=bytes.decode_u64(0)
	var exponent: int=(bits>>52)&0x7ff
	var significand: int=bits&((1<<52)-1)
	if exponent!=0: significand|=1<<52
	var power: int=maxi(exponent,1)-1023-52
	var decimal: String=Number._decimal_integer(significand,power)
	var scale: int=maxi(0,-power)
	if decimal.length()<scale+1: decimal="0".repeat(scale+1-decimal.length())+decimal
	var cut: int=decimal.length()-scale+places
	if cut>=decimal.length(): decimal+="0".repeat(cut-decimal.length())
	else:
		var round_up: bool=decimal.unicode_at(cut)>=53
		decimal=decimal.substr(0,cut)
		if round_up:
			var chars: Array=[]
			for ch: String in decimal: chars.append(ch)
			var i: int=chars.size()-1
			while i>=0 and chars[i]=="9": chars[i]="0"; i-=1
			if i<0: chars.push_front("1")
			else: chars[i]=str(int(chars[i])+1)
			decimal="".join(chars)
	if places>0: decimal=decimal.substr(0,decimal.length()-places)+"."+decimal.substr(decimal.length()-places)
	return ("-" if value<0 else "")+decimal
