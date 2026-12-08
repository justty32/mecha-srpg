extends "res://game/ui/shared/grid.gd"
var region_labels: Array = []
var minimap: Dictionary = {}
var show_minimap: bool = true

func _draw() -> void:
	super._draw()
	var area: Rect2i = visible_rect(); var font: Font = get_theme_default_font()
	for item: Dictionary in region_labels:
		var at := Vector2i(int(item.at.x),int(item.at.y))
		if not area.has_point(at): continue
		var pos: Vector2 = Vector2(at-origin)*tile_size+Vector2(4,18)
		draw_string(font,pos,str(item.name),HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("e4ca91"))
	if show_minimap and not minimap.is_empty():
		var rect: Rect2 = mini_rect(); var w: int = int(minimap.width); var h: int = int(minimap.height)
		var step: Vector2 = rect.size/Vector2(w,h)
		for y: int in h:
			for x: int in w: draw_rect(Rect2(rect.position+Vector2(x,y)*step,step+Vector2.ONE),Color(minimap.colors[y*w+x]))
		draw_rect(rect,Color("86bac6"),false,1)
		var scale: Vector2 = rect.size/Vector2(map_size)
		draw_rect(Rect2(rect.position+Vector2(area.position)*scale,Vector2(area.size)*scale),Color("e7c17e"),false,2)

func mini_rect() -> Rect2:
	var bound := Rect2(Vector2(maxf(0,size.x-160),8),Vector2(152,100))
	var scale: float = minf(bound.size.x/maxi(1,map_size.x),bound.size.y/maxi(1,map_size.y))
	var fitted: Vector2 = Vector2(map_size)*scale
	return Rect2(bound.position+(bound.size-fitted)/2,fitted)

func _gui_input(event: InputEvent) -> void:
	if show_minimap and not minimap.is_empty() and event is InputEventMouseButton:
		var click := event as InputEventMouseButton
		if click.pressed and click.button_index == MOUSE_BUTTON_LEFT and mini_rect().has_point(click.position):
			var uv: Vector2 = (click.position-mini_rect().position)/mini_rect().size
			pan_to(Vector2i(uv*Vector2(map_size))-visible_rect().size/2); accept_event(); return
	super._gui_input(event)
