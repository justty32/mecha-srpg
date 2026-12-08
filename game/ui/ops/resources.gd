extends HFlowContainer
const W = preload("res://game/ui/shared/widgets.gd")
var _values: Dictionary = {}
var _notes: Dictionary = {}
var _meters: Dictionary = {}

func _ready() -> void:
	for item: Array in [["cash","艦隊資金"],["fuel","航行燃料"],["hull","艦體完整"],["pressure","世界壓力"]]:
		var id: String = item[0]
		var stack := VBoxContainer.new(); stack.custom_minimum_size.x = 112
		stack.add_child(W.label(item[1],14))
		var value := W.label("",26); stack.add_child(value); _values[id] = value
		var note := W.label("",14); stack.add_child(note); _notes[id] = note
		if id in ["fuel","hull"]:
			var meter := ProgressBar.new(); meter.show_percentage = false; meter.custom_minimum_size.y = 6; stack.add_child(meter); _meters[id] = meter
		var panel := W.panel(stack); panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL; add_child(panel)

func refresh(header: Dictionary) -> void:
	_values.cash.text = str(header.cash); _notes.cash.text = "債務 "+str(header.debt)
	for id: String in ["fuel","hull"]:
		_values[id].text = str(header[id].cur); _notes[id].text = "/ "+str(header[id].max)
		_meters[id].max_value = maxf(1,float(header[id].max)); _meters[id].value = float(header[id].cur)
		_values[id].modulate = Color("edbd68") if float(header[id].cur) < float(header[id].max)*0.25 else Color("66d6db")
	_values.pressure.text = str(header.pressure); _notes.pressure.text = "關注事件與世界動向"; _values.pressure.modulate = Color("edbd68")
