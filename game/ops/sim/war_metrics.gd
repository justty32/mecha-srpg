extends RefCounted
const TERMINAL: Array=["done","failed","aborted"]
const MAJOR: Array=["state","city","company","cult","guild"]

static func _power(s: Dictionary) -> float:
	var total: float=0
	for faction: Dictionary in s.factions.values():
		for unit: Dictionary in faction.get("forces",{}).get("units",[]): total+=unit.count*unit.readiness
	return total

static func initial_war_metrics(s: Dictionary) -> Dictionary:
	return {"initialPower":_power(s),"minPowerRatio":1,"maxOperations":0,"maxDays":0,"maxWarRatio":0,"maxAlliedRatio":0,"maxWarStreakDays":0,"minMajorStates":6,"days":0,"errors":[],"operations":0,"war":0,"allied":0,"released":0,"joins":0}

static func update_war_metrics(previous: Dictionary,s: Dictionary) -> Dictionary:
	var alive: int=s.factions.values().filter(func(f: Dictionary) -> bool: return f.alive).size()
	var pairs: float=alive*(alive-1)/2.0
	var rels: Array=s.get("relations",{}).values().filter(func(r: Dictionary) -> bool: return s.factions.get(r.a,{}).get("alive",false) and s.factions.get(r.b,{}).get("alive",false))
	var war: int=rels.filter(func(r: Dictionary) -> bool: return r.state=="war").size()
	var allied: int=rels.filter(func(r: Dictionary) -> bool: return r.state=="allied").size()
	var major_states: Dictionary={}
	for r: Dictionary in rels:
		if s.factions[r.a].scaleNow in MAJOR and s.factions[r.b].scaleNow in MAJOR: major_states[r.state]=true
	var ops: Array=s.get("operations",{}).values()
	var operations: int=ops.filter(func(o: Dictionary) -> bool: return not o.phase in TERMINAL).size()
	var max_days: float=previous.maxDays
	for o: Dictionary in ops: max_days=maxf(max_days,(o.phaseEnd if o.phase in TERMINAL else s.clock.day)-o.startDay)
	var max_streak: float=previous.maxWarStreakDays
	for r: Dictionary in rels:
		if r.state=="war": max_streak=maxf(max_streak,s.clock.day-r.since)
	var ratio: float=_power(s)/previous.initialPower if previous.initialPower>0 else 1.0
	var errors: Array=previous.errors.duplicate()
	for pair: Array in [[war>pairs*0.3,"war ratio > 30%"],[allied>pairs*0.4,"allied ratio > 40%"],[major_states.size()<3,"major states < 3"],[max_streak>6*28,"war streak > 6 months"],[ratio<0.3,"world power < 30%"],[operations>15,"operations > 15"],[max_days>45,"operation > 45 days"]]:
		if pair[0] and not pair[1] in errors: errors.append(pair[1])
	var out: Dictionary=previous.duplicate()
	out.merge({"days":previous.days+1,"minPowerRatio":minf(previous.minPowerRatio,ratio),"maxOperations":maxf(previous.maxOperations,operations),"maxDays":max_days,"maxWarStreakDays":max_streak,"maxWarRatio":maxf(previous.maxWarRatio,war/pairs if pairs>0 else 0),"maxAlliedRatio":maxf(previous.maxAlliedRatio,allied/pairs if pairs>0 else 0),"minMajorStates":mini(previous.minMajorStates,major_states.size()),"errors":errors,"operations":operations,"war":war,"allied":allied,"released":s.get("models",{}).values().filter(func(m: Dictionary) -> bool: return m.has("releasedDay")).size(),"joins":s.log.filter(func(e: Dictionary) -> bool: return e.type=="ContractAccepted" and e.payload.get("kind")=="join").size()},true)
	return out

static func war_statistics(m: Dictionary,events: Array) -> Dictionary:
	var out: Dictionary={"enteredWar":events.filter(func(e: Dictionary) -> bool: return e.type=="RelationChanged" and e.payload.get("to")=="war").size(),"ceasefires":events.filter(func(e: Dictionary) -> bool: return e.type=="TreatySigned" and e.payload.get("kind")=="ceasefire").size(),"PlaceTransferred":events.filter(func(e: Dictionary) -> bool: return e.type=="PlaceTransferred").size(),"OperationResolved":events.filter(func(e: Dictionary) -> bool: return e.type=="OperationResolved").size()}
	for key in ["maxOperations","maxDays","maxWarRatio","maxAlliedRatio","maxWarStreakDays","minMajorStates","minPowerRatio","errors"]: out[key]=m[key]
	return out
