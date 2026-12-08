extends RefCounted
const Clock = preload("res://game/ops/state/clock.gd")
const Omens = preload("res://game/ops/state/omens.gd")
const LOOKAHEAD: int = 800

static func next_great_tide(day: Variant, cal: Dictionary, defs: Array) -> Variant:
	for away: int in range(LOOKAHEAD+1):
		var sky: Dictionary = Clock.sky_at(day+away,cal,defs)
		if not sky.ok: return null
		if sky.value.clock.tide >= Omens.GREAT_TIDE: return {"day":day+away,"daysAway":away,"tide":sky.value.clock.tide,"omens":sky.value.omens}
	return null

static func rows(c: RefCounted) -> Array:
	var s: Dictionary = c._state
	var cal: Variant = c.world.get_def("calendar",s.calendar)
	if cal == null: return []
	var defs: Array = c.world.all("omen")
	var out: Array = []
	var current: Dictionary = Clock.sky_at(s.clock.day,cal,defs)
	if current.ok:
		for id: String in current.value.omens:
			var def: Variant = c.world.get_def("omen",id)
			if def != null: out.append({"id":id,"title":def.name,"lines":[def.get("text",""),"天象分類 · "+str(def.layer)],"buttons":[]})
	var next: Variant = next_great_tide(s.clock.day,cal,defs)
	out.append({"id":"next-tide","title":"下一次大潮","lines":["未來800天沒有大潮預報" if next == null else "第 %s 日 · %s 天後 · 潮級 %s" % [next.day,next.daysAway,next.tide]],"buttons":[]})
	for contract: Dictionary in s.contracts.values():
		if contract.status in ["active","stage"]: out.append({"id":"deadline:"+contract.id,"title":"契約期限","lines":["%s · 第 %s 日到期" % [contract.id,contract.deadlineDay]],"buttons":[]})
	for dom: int in range(1,int(cal.daysPerMonth)+1):
		var sky: Dictionary = Clock.clock(s.clock.day-s.clock.dom+dom,cal,defs)
		if not sky.ok: continue
		out.append({"id":"day:"+str(dom),"title":"第 %d 日%s" % [dom," · 今天" if dom == s.clock.dom else ""],"lines":["%s · %s · 潮位 %s" % [sky.value.phase,sky.value.stage,sky.value.tide]],"buttons":[]})
	return out
