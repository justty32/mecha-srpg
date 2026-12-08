extends RefCounted

static func transition(page: Variant, previous: Dictionary) -> void:
	var current: Dictionary = page.controller.mode
	if previous.kind != "part" and current.kind == "part":
		page._show_details = true
		page._responsive()
		for button: Button in page.part_buttons.values():
			if button.visible and not button.disabled:
				button.grab_focus()
				page.detail_scroll.ensure_control_visible(button)
				break
	elif previous.kind == "part" and current.kind != "part":
		var id: String = "ability:" + previous.ability
		var button: Button = page.buttons.get(id)
		if button != null and button.visible and not button.disabled:
			button.grab_focus()
