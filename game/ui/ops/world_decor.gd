extends RefCounted
const Grid = preload("res://game/ops/world/grid.gd")
const Fog = preload("res://game/ops/world/fog.gd")
const Anchors = preload("res://game/ui/ops/world_labels.gd")

static func build(c: RefCounted, map: Dictionary, places: Dictionary, colors: Dictionary) -> Dictionary:
	if c.map_cache.has(map.id): return c.map_cache[map.id]
	var regions: Dictionary = {}
	for definition: Dictionary in c.world.all("regions"):
		if definition.map == map.id: regions = definition.regions
	var labels: Array = []
	for anchor: Dictionary in Anchors.anchors(map):
		var at: Dictionary = anchor.at
		if map.dark[Grid.idx(map,at)] and not c._state.maps.get(map.id,{}).get("known",{}).has(Grid.cell_key(at)): continue
		labels.append({"at":at,"id":anchor.id,"name":regions.get(anchor.id,{}).get("name",anchor.id)})
	var width: int = mini(96,int(map.width)); var height: int = mini(64,int(map.height)); var samples: Array = []
	for y: int in height:
		for x: int in width:
			var at: Dictionary = {"x":floori(float(x)*map.width/width),"y":floori(float(y)*map.height/height)}
			var unknown: bool = bool(map.dark[Grid.idx(map,at)]) and not c._state.maps.get(map.id,{}).get("known",{}).has(Grid.cell_key(at))
			var t: Dictionary = Grid.terrain_at(map,at)
			samples.append("#050608" if unknown or not t.ok else colors.get(str(t.value.id).get_file(),"#555e61"))
	var sight: Dictionary = Fog.visible_cells(c._state,c._ctx(),map.id)
	var territory: Dictionary = {}
	for place: Dictionary in places.values():
		var owner: Variant = c._state.places.get(place.id,{}).get("ownerOverride",place.get("owner"))
		if owner == null: continue
		for cell: Dictionary in Grid.cells_within(map,place.at,2): territory[Grid.cell_key(cell)] = owner
	var out: Dictionary = {"labels":labels,"minimap":{"width":width,"height":height,"colors":samples},"sight":sight.get("value",{}),"territory":territory}
	c.map_cache[map.id] = out
	return out
