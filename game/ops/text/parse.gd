extends RefCounted
const Tokens=preload("res://game/ops/text/tokenize.gd")
const Resolve=preload("res://game/ops/text/resolve.gd")
const Names=preload("res://game/ops/text/names.gd")
const Verbs=preload("res://game/ops/text/verbs.gd")
const NumberText=preload("res://game/core/number_text.gd")

var args: Array=[]
var state: Dictionary
var world: Variant
var error: Dictionary={}
var active_domain: String=""
var grammar: String=""
var direct_error: bool=false

static func entity_name(id: String,s: Dictionary,w: Variant) -> String: return Names.entity_name(id,s,w)

static func parse(line: String,s: Dictionary,w: Variant) -> Dictionary:
	var parser:=new()
	parser.state=s; parser.world=w
	var tokens:=Tokens.tokenize(line)
	if not tokens.ok: parser.error=tokens
	else: parser.args=tokens.value
	var cmd:=parser._build() if parser.error.is_empty() else {}
	if parser.error.is_empty() and not parser.args.is_empty(): parser._fail("多餘參數")
	if parser.error.is_empty(): return cmd
	var out: Dictionary=parser.error.duplicate()
	out.erase("ok")
	if parser.direct_error: return out
	if out.has("candidates"): return out
	out["error"] = "%s。用法：%s。合法動詞：%s"%[out.error,parser.grammar,Verbs.legal_verbs()]
	if not parser.active_domain.is_empty():
		var found:=Resolve.candidates(parser.active_domain,s,w)
		if not found.ok: return {"error":found.error}
		out["candidates"]=found.value.slice(0,8).map(func(c: Dictionary) -> String: return "%s（%s）"%[Names.entity_name(c.id,s,w),c.id])
	return out

func _fail(message: String) -> void:
	if error.is_empty(): error={"error":message}

func _take() -> String:
	if not error.is_empty(): return ""
	if args.is_empty(): _fail("缺少參數"); return ""
	var word: String=args.pop_front()
	if word.is_empty(): _fail("缺少參數")
	return word

func _id(domain: String) -> String:
	if not error.is_empty(): return ""
	active_domain=domain
	var word:=_take()
	if not error.is_empty(): return ""
	var resolved:=Resolve.resolve(word,domain,state,world)
	if not resolved.ok: error=resolved; return ""
	return resolved.value

func _num(minimum: int=0) -> int:
	var raw:=_take()
	if not error.is_empty(): return 0
	var number: float=NumberText.number(raw)
	if RegEx.create_from_string("^[0-9]+$").search(raw)==null or not NumberText.is_safe_integer(number) or number<minimum:
		_fail("需要不小於 %d 的整數"%minimum); return 0
	return int(number)

func _structured(kind: String) -> Dictionary:
	var text:=_take()
	if not error.is_empty(): return {}
	var parsed:=Tokens.structured(text,kind)
	if not parsed.ok: error=parsed; return {}
	return parsed.value

func _waypoint(word: String) -> Variant:
	if not error.is_empty(): return null
	if RegEx.create_from_string("^\\d+,\\d+$").search(word)!=null:
		var xy:=word.split(",")
		var x: float=NumberText.number(xy[0]); var y: float=NumberText.number(xy[1])
		if not NumberText.is_safe_integer(x) or not NumberText.is_safe_integer(y): _fail("座標須為整數"); return null
		return {"x":int(x),"y":int(y)}
	var found:=Resolve.resolve(word,"place",state,world)
	if not found.ok: error=found; return null
	return found.value

func _build() -> Dictionary:
	var word: String=args.pop_front() if not args.is_empty() else ""
	var shortcut: String={"修":"repair","研":"research","植":"graft","育":"incubate"}.get(word,"")
	var v: Variant="queue" if not shortcut.is_empty() else "trade" if word in ["買","賣"] else Verbs.find_verb(word)
	if v==null: error={"error":"未知動詞「%s」。合法動詞：%s"%[word,Verbs.legal_verbs()]}; direct_error=true; return {}
	for entry: Dictionary in Verbs.VERBS:
		if entry.v==v: grammar=entry.zh+" "+entry.grammar
	var cmd: Dictionary={"v":v}
	match v:
		"map","dock","drift","save": pass
		"look":
			if not args.is_empty(): cmd["target"]=_id("all")
		"talk":
			cmd["who"]=_id("person")
			if not args.is_empty(): cmd["topic"]=" ".join(args); args.clear()
		"go": cmd["room"]=_id("room")
		"sail":
			var target:=_take()
			if target.begins_with("@"):
				var id:=target.substr(1)
				if id.is_empty(): _fail("缺少行動者名稱"); return {}
				var found:=Resolve.resolve(id,"actor",state,world)
				if not found.ok: error=found; return {}
				cmd["to"]={"actor":found.value}
			else: cmd["to"]=_waypoint(target)
			if not args.is_empty():
				if not _take() in ["經","via"]: _fail("航點前要寫經／via"); return {}
				cmd["via"]=[]
				while not args.is_empty() and error.is_empty(): cmd.via.append(_waypoint(_take()))
		"wait": cmd["days"]=_num(1)
		"board":
			if not args.is_empty(): cmd["contract"]=_id("contract")
		"accept","drop":
			if not args.is_empty() and args[0]=="契約": _take()
			cmd["contract"]=_id("contract")
			if v=="accept" and not args.is_empty():
				var ask: Variant={"加價":"total","預付":"advance","按頭":"perHead","total":"total","advance":"advance","perHead":"perHead"}.get(_take())
				if ask==null: _fail("議價須為加價、預付或按頭")
				else: cmd["ask"]=ask
		"sortie": cmd["sortie"]=_structured("sortie") if not args.is_empty() else {}
		"assign":
			cmd["person"]=_id("person")
			if not args.is_empty() and not args[0] in ["職務","role"]:
				var mech:=_id("mech")
				if not error.is_empty(): return {}
				var seat: Variant=null
				if not args.is_empty() and not args[0] in ["職務","role"]: seat=_take()
				else:
					var seats: Array=state.mechs[mech].seats.keys(); seats.sort()
					if not seats.is_empty(): seat=seats[0]
				if seat==null: _fail("請指定座位"); return {}
				cmd["seat"]={"mech":mech,"seat":seat}
			if not args.is_empty():
				if not _take() in ["職務","role"]: _fail("職務前需要 role"); return {}
				cmd["role"]=_take()
		"queue":
			if not args.is_empty() and args[0].begins_with("{"): cmd["job"]=_structured("job")
			else:
				var kind:=shortcut if not shortcut.is_empty() else _take()
				if not kind in Tokens.JOB_KINDS: _fail("未知工作種類"); return {}
				cmd["job"]={"kind":kind,"target":_id("research" if kind=="research" else "mech")}
				if not args.is_empty(): cmd.job["part"]=_take()
		"reorder": cmd["job"]=_id("job"); cmd["priority"]=_num()
		"devour": cmd["beast"]=_id("mech"); cmd["amount"]=_num(1)
		"accompany":
			cmd["soul"]=_id("person"); cmd["by"]=_id("person")
			if not args.is_empty(): cmd["node"]=_take()
		"trade":
			cmd["market"]=_id("market")
			if word in ["買","賣"]: args.push_front(word)
			while not args.is_empty() and error.is_empty():
				var mode:=_take()
				var key: String="buy" if mode in ["買","buy"] else "sell" if mode in ["賣","sell"] else ""
				if key.is_empty() or cmd.has(key): _fail("買賣清單需各用一次買／賣"); return {}
				cmd[key]=[]
				while not args.is_empty() and not args[0] in ["買","賣","buy","sell"] and error.is_empty(): cmd[key].append(_id("item"))
		"hire": cmd["candidate"]=_id("candidate")
		"fire": cmd["person"]=_id("person")
		"explore":
			cmd["ruin"]=_id("place"); cmd["party"]=[]
			while not args.is_empty() and error.is_empty(): cmd.party.append(_id("person"))
		"wake": cmd["shell"]=_id("mech"); cmd["by"]=_id("person")
		"choose": cmd["choice"]=_num(1)
		"pay":
			if not args.is_empty() and args[0] in ["債","debt"]: _take(); cmd["account"]="debt"
			else: cmd["account"]=_id("person")
			cmd["amount"]=_num(1)
		"borrow": cmd["amount"]=_num(1)
		"load": cmd["slot"]=_num()
		"help":
			if not args.is_empty(): cmd["v2"]=_take()
	return cmd
