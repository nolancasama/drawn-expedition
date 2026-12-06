class_name LabStyle
extends RefCounted

static func theme() -> Theme:
	var result := Theme.new()
	result.default_font_size = 17
	result.set_color("font_color", "Label", Color("c6dbe3"))
	for type in ["Button", "OptionButton", "LineEdit", "SpinBox", "PopupMenu"]:
		result.set_color("font_color", type, Color("d2e7ed"))
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			var box := StyleBoxFlat.new()
			box.bg_color = Color("203847") if state == "normal" else Color("305262")
			if state == "disabled":
				box.bg_color = Color("18232d")
			box.border_color = Color("3b6676")
			box.set_border_width_all(1)
			box.set_corner_radius_all(5)
			box.content_margin_left = 14
			box.content_margin_right = 14
			box.content_margin_top = 9
			box.content_margin_bottom = 9
			result.set_stylebox(state, type, box)
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("101f2d")
	panel.border_color = Color("294655")
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(8)
	panel.content_margin_left = 24
	panel.content_margin_right = 24
	panel.content_margin_top = 20
	panel.content_margin_bottom = 20
	result.set_stylebox("panel", "PanelContainer", panel)
	return result

static func label(text: String, font_size: int = 17) -> Label:
	var item := Label.new()
	item.text = text
	item.add_theme_font_size_override("font_size", font_size)
	return item

static func button(text: String, callback: Callable) -> Button:
	var item := Button.new()
	item.text = text
	item.pressed.connect(callback)
	return item

static func margin(parent: Node, amount: int = 28) -> MarginContainer:
	var item := MarginContainer.new()
	item.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		item.add_theme_constant_override("margin_" + side, amount)
	parent.add_child(item)
	return item

static func paragraph(text: String) -> Label:
	var item := label(text)
	item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return item
