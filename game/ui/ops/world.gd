extends RefCounted
const Grid = preload("res://game/ops/world/grid.gd")
const Fog = preload("res://game/ops/world/fog.gd")
const Places = preload("res://game/ops/world/places.gd")
const Move = preload("res://game/ops/world/move.gd")
const Vm = preload("res://game/ui/ops/viewmodel.gd")
const COLORS: Dictionary = {"tidesea":"#233e54","shoal":"#396371","plain":"#4c5941","waste":"#655b45","forest":"#2e5141","ridge":"#706861","cloudwall":"#666d80","sandsea":"#826d46","mire":"#3b625d","ice":"#8d9caa","urban":"#737169","regolith":"#686477","crater":"#494352","lunarridge":"#85818c"}

static func ensure(c: RefCounted) -> void:
	if c.ui.has("map"): return
	c.ui["map"] = {"id":c._state.ship.pos.map,"cursor":c._state.ship.pos.cell.duplicate(),"viewport":Rect2i(maxi(0,int(c._state.ship.pos.cell.x)-12),maxi(0,int(c._state.ship.pos.cell.y)-8),26,18),"layers":{"terrain":true,"blight":true,"places":true,"actors":true,"path":true,"region":true,"fog":true,"sight":true,"territory":true},"preview":true}

static func build(c: RefCounted) -> Dictionary:
	ensure(c)
	var s: Dictionary = c._state; var ui: Dictionary = c.ui.map; var ctx: Dictionary = c._ctx()
	var result: Dictionary = Grid.grid_of(c.world,ui.id)
	if not result.ok: return {"error":str(result.error),"cells":[],"width":1,"height":1,"maps":[]}
	var map: Dictionary = result.value; var cells: Array = []; var places: Dictionary = {}
	for place: Dictionary in Places.all_places(s,ctx):
		if place.map != map.id: continue
		var footprint: Dictionary = Grid.footprint_of(place)
		if footprint.ok:
			for cell: Dictionary in footprint.value: places[Grid.cell_key(cell)] = place
	var actors: Dictionary = {}
	var decor: Dictionary = load("res://game/ui/ops/world_decor.gd").build(c,map,places,COLORS)
	for observed: Dictionary in Fog.known_actors(s):
		if observed.actor.pos.map == map.id: actors[Grid.cell_key(observed.actor.pos.cell)] = observed
	var rect: Rect2i = ui.viewport
	var path: Dictionary = preview(c,map,places)
	var path_keys: Dictionary = {}
	for cell: Dictionary in path.get("cells",[]): path_keys[Grid.cell_key(cell)] = true
	for y: int in range(maxi(0,rect.position.y),mini(int(map.height),rect.end.y)):
		for x: int in range(maxi(0,rect.position.x),mini(int(map.width),rect.end.x)):
			var at: Dictionary = {"x":x,"y":y}; var key: String = Grid.cell_key(at)
			var known: Variant = s.maps.get(map.id,{}).get("known",{}).get(key)
			var unknown: bool = bool(map.dark[Grid.idx(map,at)]) and known == null
			var hide: bool = unknown and ui.layers.fog
			var terrain: Dictionary = Grid.terrain_at(map,at)
			if not terrain.ok: continue
			var def: Dictionary = terrain.value
			var color: String = COLORS.get(str(def.id).get_file(),"#555e61") if ui.layers.terrain else "#242b34"
			var depth: String = known.get("blight",{}).get("depth","") if known != null else ""
			if ui.layers.blight and not hide: color = {"shallow":"#78634a","deep":"#784366","core":"#9c344f"}.get(depth,color)
			if ui.layers.territory and decor.territory.has(key) and not hide: color = Color(color).lerp(Color("517d85"),0.18).to_html()
			if ui.layers.sight and decor.sight.has(key) and not hide: color = Color(color).lightened(0.12).to_html()
			var badge: String = ""
			if not hide:
				if s.ship.pos.map == map.id and Grid.cell_key(s.ship.pos.cell) == key: badge = "艦"
				elif actors.has(key) and ui.layers.actors: badge = "隊"
				elif places.has(key) and ui.layers.places: badge = str(places[key].name).left(2)
			var data: Dictionary = {"x":x,"y":y,"terrain":{"color":"#050608" if hide else color,"glyph":"" if hide or not ui.layers.terrain else def.get("glyph","")},"selected":Grid.cell_key(ui.cursor) == key,"highlight":"path" if path_keys.has(key) and ui.layers.path and not hide else "","title":"%d,%d %s" % [x,y,"未知" if hide else def.name]}
			if not badge.is_empty(): data["unit"] = {"label":badge,"friendly":badge == "艦","kind":"vehicle" if badge == "艦" else "infantry"}
			cells.append(data)
	var key: String = Grid.cell_key(ui.cursor); var place: Variant = places.get(key)
	var unknown: bool = bool(map.dark[Grid.idx(map,ui.cursor)]) and not s.maps.get(map.id,{}).get("known",{}).has(key)
	var to: Variant = place.id if place != null and not unknown else ui.cursor.duplicate()
	var action_key: String = "actions:"+map.id+":"+key
	if not c.map_cache.has(action_key):
		var action_keys: Array = c.map_cache.keys().filter(func(k: String) -> bool: return k.begins_with("actions:"))
		if action_keys.size() >= 16: c.map_cache.erase(action_keys[0])
		c.map_cache[action_key] = [Vm.button(c,"航向此地",{"v":"sail","to":to},"跨圖航行請選已知地點" if not to is String and map.id != s.ship.pos.map else ""),Vm.button(c,"停泊",{"v":"dock"}),Vm.button(c,"懸停",{"v":"drift"}),Vm.button(c,"航行一天",{"v":"wait","days":1},"先處理待命戰鬥" if s.get("pendingBattle") != null else "")]
	var actions: Array = c.map_cache[action_key]
	var lines: Array = ["座標 %d,%d" % [ui.cursor.x,ui.cursor.y],"地點 "+(str(place.name) if place != null and not unknown else "未知"),"航程 %s 天 · 燃料 %s" % [path.get("days","—"),path.get("fuel","—")],path.get("note","")]
	if not unknown:
		var terrain: Dictionary = Grid.terrain_at(map,ui.cursor)
		if terrain.ok: lines.append("地形 · "+str(terrain.value.name))
		var known: Dictionary = s.maps.get(map.id,{}).get("known",{}).get(key,{})
		lines.append("蝕域 · "+str(known.get("blight",{}).get("depth","無")))
		if place != null:
			lines.append("所有權 · "+Vm.name(c,s.places.get(place.id,{}).get("ownerOverride",place.get("owner"))))
			lines.append("服務 · "+"、".join(place.services))
		for observed: Dictionary in actors.values():
			if Grid.cell_key(observed.actor.pos.cell) == key: lines.append("隊伍 · %s · 最後所見第 %s 日" % [observed.actor.id,observed.day])
	return {"id":map.id,"width":map.width,"height":map.height,"cells":cells,"regionLabels":decor.labels if ui.layers.region else [],"minimap":decor.minimap,"showMinimap":ui.get("minimap",true),"maps":c.world.all("map").map(func(m: Dictionary) -> Dictionary: return {"id":m.id,"name":m.name}),"layers":ui.layers,"cursor":ui.cursor,"path":path,"detail":lines,"buttons":actions}

static func preview(c: RefCounted, map: Dictionary, places: Dictionary) -> Dictionary:
	var ui: Dictionary = c.ui.map
	if not ui.preview: return {"cells":[],"note":"已取消預覽"}
	var key: String = Grid.cell_key(ui.cursor)
	var cache_key: String = "route:"+map.id+":"+key
	if c.map_cache.has(cache_key): return c.map_cache[cache_key]
	var unknown: bool = bool(map.dark[Grid.idx(map,ui.cursor)]) and not c._state.maps.get(map.id,{}).get("known",{}).has(key)
	var place: Variant = places.get(key)
	var target: Variant = place.id if place != null and not unknown else {"map":map.id,"cell":ui.cursor,"region":""}
	var route: Dictionary = Move.shortest_path(c._state,c._ctx(),c._state.ship.pos,target)
	if not route.ok or route.value == null: return {"cells":[],"note":str(route.get("error","沒有可通行航線"))}
	var cells: Array = []
	for leg: Dictionary in route.value.legs:
		if leg.map == map.id: cells.append_array(leg.cells)
	var days: Variant = route.value.days; var fuel: Variant = route.value.fuel
	if route.value.legs.size() == 1 and not route.value.legs[0].get("lane") and c._state.ship.pos.map == map.id:
		if place != null and not unknown:
			var footprint: Dictionary = Grid.footprint_of(place)
			if footprint.ok:
				var keys: Array = footprint.value.map(func(at: Dictionary) -> String: return Grid.cell_key(at))
				if Grid.cell_key(c._state.ship.pos.cell) in keys: cells = []
				else:
					for i: int in cells.size():
						if Grid.cell_key(cells[i]) in keys: cells = cells.slice(0,i+1); break
		var estimated: Dictionary = load("res://game/ui/ops/travel.gd").estimate(c._state,c._ctx(),map.id,cells)
		days = estimated.days; fuel = estimated.fuel
	var out: Dictionary = {"cells":cells,"days":days,"fuel":fuel,"note":"預估燃料不足" if fuel > Move.available_fuel(c._state) else ""}
	var routes: Array = c.map_cache.keys().filter(func(k: String) -> bool: return k.begins_with("route:"))
	if routes.size() >= 16: c.map_cache.erase(routes[0])
	c.map_cache[cache_key] = out
	return out

static func action(c: RefCounted, value: Dictionary) -> void:
	ensure(c)
	match value.type:
		"mapSelect": c.ui.map.cursor = value.cell
		"mapMove": c.ui.map.cursor = {"x":int(c.ui.map.cursor.x)+int(value.dx),"y":int(c.ui.map.cursor.y)+int(value.dy)}
		"mapCenter": c.ui.map.id = c._state.ship.pos.map; c.ui.map.cursor = c._state.ship.pos.cell.duplicate()
		"mapCancel": c.ui.map.preview = false
		"mapMinimap": c.ui.map["minimap"] = not c.ui.map.get("minimap",true)
		"mapNext":
			var places: Array = Places.all_places(c._state,c._ctx()).filter(func(p: Dictionary) -> bool: return p.map == c.ui.map.id)
			if not places.is_empty():
				var index: int = -1
				for i: int in places.size():
					var footprint: Dictionary = Grid.footprint_of(places[i])
					if footprint.ok and footprint.value.any(func(at: Dictionary) -> bool: return Grid.cell_key(at) == Grid.cell_key(c.ui.map.cursor)): index = i
				c.ui.map.cursor = places[posmod(index+int(value.dir),places.size())].at.duplicate()
		"mapViewport": c.ui.map.viewport = value.rect
		"mapLayer": c.ui.map.layers[value.layer] = value.enabled
		"mapSwitch":
			c.ui.map.id = value.id; c.ui.map.cursor = {"x":0,"y":0}; c.ui.map.viewport = Rect2i(0,0,26,18)
	var grid: Dictionary = Grid.grid_of(c.world,c.ui.map.id)
	if grid.ok:
		c.ui.map.cursor.x = clampi(int(c.ui.map.cursor.x),0,int(grid.value.width)-1)
		c.ui.map.cursor.y = clampi(int(c.ui.map.cursor.y),0,int(grid.value.height)-1)
	if value.type in ["mapMove","mapSelect","mapNext","mapCenter"]: c.ui.map.preview = true
