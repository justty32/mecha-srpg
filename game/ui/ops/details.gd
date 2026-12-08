extends RefCounted
const Vm = preload("res://game/ui/ops/viewmodel.gd")
const Formation = preload("res://game/ui/ops/formation.gd")

static func rows(c: RefCounted, tab: String) -> Array:
	var s: Dictionary = c._state; var ctx: Dictionary = c._ctx(); var out: Array = []
	match tab:
		"roster":
			for id: String in s.roster.persons:
				var person: Dictionary = s.roster.persons[id]; var terms: Dictionary = s.roster.employment.get(id,{})
				var def: Variant = c.db.get_def("person",person.def)
				var growth: Dictionary = c.db.rules.get("cockpit",{}).get("growth",{})
				var age: Variant = load("res://game/core/age.gd").apparent_age(def,person,s.clock.day,growth) if def != null and not growth.is_empty() else null
				var buttons: Array = [Vm.button(c,"解僱",{"v":"fire","person":id})]
				for role: String in ["pilot","technician","medic","crew"]: buttons.append(Vm.button(c,"職務 · "+role,{"v":"assign","person":id,"role":role}))
				for mech: String in s.mechs:
					for seat: Dictionary in Formation.seats(s,ctx,mech): buttons.append(Vm.button(c,"配置到%s %s" % [Vm.name(c,mech),seat.id],{"v":"assign","person":id,"seat":{"mech":mech,"seat":seat.id}}))
				out.append({"id":id,"title":Vm.name(c,id),"lines":["職務 %s · 月薪 %s · 欠薪 %s" % [terms.get("role","機魂"),terms.get("wage",0),terms.get("owed",0)],"生命 %s / %s · 士氣 %s" % [person.pools.get("hp",{}).get("cur","—"),person.pools.get("hp",{}).get("max","—"),terms.get("mood",0)],"驅動時數 %s · 外貌年齡 %s" % [person.get("driveHours",0),age if age != null else "—"],"座位 · "+str(person.get("seat",{}).get("mech","待命"))],"buttons":buttons})
			for candidate: Dictionary in s.get("crew",{}).get("candidates",{}).values(): out.append({"id":candidate.id,"title":"可招募 · "+str(candidate.person.def),"lines":["招募費 %s · 月薪 %s" % [candidate.fee,candidate.wage]],"buttons":[Vm.button(c,"招募",{"v":"hire","candidate":candidate.id})]})
		"mechs":
			for id: String in s.mechs:
				var mech: Dictionary = s.mechs[id]; var lines: Array = ["型號 "+Vm.name(c,mech.frame)]; var buttons: Array = []
				for part: String in mech.parts:
					var template: Dictionary = load("res://game/ops/crew/workqueue.gd").part_template(s,ctx,id,part)
					var hp: float = 0; var maximum: float = 0
					for index: int in mech.parts[part].layers.size():
						var layer: Dictionary = mech.parts[part].layers[index]; hp += layer.hp
						maximum += layer.get("maxHp",template.value.layers[index].hp if template.ok and template.value != null and index < template.value.layers.size() else layer.hp)
					var part_name: String = template.value.get("name",part) if template.ok and template.value != null else part
					lines.append("%s · %s · HP %s / %s" % [part_name,"損壞" if mech.parts[part].broken else "正常",hp,maximum])
					for index: int in mech.parts[part].layers.size():
						var layer: Dictionary = mech.parts[part].layers[index]
						var definition: Dictionary = template.value.layers[index] if template.ok and template.value != null and index < template.value.layers.size() else {}
						var kind: String = "rebuild" if definition.get("structural",false) and layer.hp <= 0 else "repair"
						buttons.append(Vm.button(c,("重建 " if kind == "rebuild" else "修理 ")+part_name+" · "+str(index+1),{"v":"queue","job":{"kind":kind,"target":id,"part":part,"layer":index}}))
				for pool: String in mech.pools: lines.append("%s %s / %s" % [pool,mech.pools[pool].cur,mech.pools[pool].max])
				if id in s.hangar.dormant:
					for person: String in s.roster.persons: buttons.append(Vm.button(c,"由%s喚醒" % Vm.name(c,person),{"v":"wake","mech":id,"by":person}))
				var beast: Dictionary = s.restraint.beasts.get(id,{})
				if not beast.is_empty(): lines.append("拘束 · %s · 磨損 %s · 活性 %s" % [beast.kind,beast.wear,beast.vitality])
				out.append({"id":id,"title":Vm.name(c,id),"lines":lines,"buttons":buttons})
		"ledger":
			for account: String in s.ledger.balances: out.append({"id":account,"title":account,"lines":[str(s.ledger.balances[account])],"buttons":[]})
			for i: int in range(maxi(0,s.ledger.entries.size()-30),s.ledger.entries.size()):
				var entry: Dictionary = s.ledger.entries[i]
				out.append({"id":"entry:"+str(i),"title":"第 %s 日 · %s" % [entry.day,entry.account],"lines":["%+d · %s" % [entry.delta,entry.reason]],"buttons":[]})
		"market": out = _market(c)
		"calendar":
			out = load("res://game/ui/ops/calendar.gd").rows(c)
	return out

static func _market(c: RefCounted) -> Array:
	var s: Dictionary = c._state; var ctx: Dictionary = c._ctx(); var out: Array = []
	var here: Dictionary = load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
	var market_script: GDScript = load("res://game/ops/world/market.gd")
	for market: Dictionary in c.world.all("market"):
		if market.place != here.get("value"): continue
		var listings: Dictionary = market_script.market_listings(s,ctx,market)
		if not listings.ok: return [{"id":"error","title":"市場無法讀取","lines":[str(listings.error)],"buttons":[]}]
		for listing: Dictionary in listings.value:
			var item: Dictionary = listing.item
			var price: Dictionary = market_script.market_price(s,ctx,market,item)
			var buttons: Array = [Vm.button(c,"買一件",{"v":"trade","market":market.id,"buy":[item.def]})]
			if not listing.kind in ["component","frame"]: buttons.append(Vm.button(c,"賣一件",{"v":"trade","market":market.id,"sell":[item.def]}))
			var lines: Array = ["%s · 售價 %s · 庫存 %s" % [listing.kind,price.get("value","—"),s.get("markets",{}).get(market.id,{}).get("stock",{}).get(item.def,item.get("stockMax",0))]]
			if listing.kind == "frame":
				var reputation: Dictionary = market_script.market_reputation(s,ctx,item)
				if reputation.ok and reputation.value != null: lines.append("需要 %s 聲望 %s（目前 %s）" % [Vm.name(c,reputation.value.faction),reputation.value.need,reputation.value.have])
			out.append({"id":item.def,"title":Vm.name(c,item.def),"lines":lines,"buttons":buttons})
		for owned: Dictionary in s.inventory.components:
			out.append({"id":owned.id,"title":"持有 · "+Vm.name(c,owned.def),"lines":[],"buttons":[Vm.button(c,"出售",{"v":"trade","market":market.id,"sell":[owned.id]})]})
		for id: String in s.inventory.mechs:
			if s.mechs.has(id): out.append({"id":id,"title":"持有 · "+Vm.name(c,id),"lines":[],"buttons":[Vm.button(c,"出售",{"v":"trade","market":market.id,"sell":[id]})]})
	if out.is_empty(): out.append({"id":"empty","title":"此地沒有市場","lines":["航行到港口並停泊後可交易。"],"buttons":[]})
	return out
