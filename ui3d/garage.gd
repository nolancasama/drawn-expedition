extends Control
## 3D engineering garage. Simplest loop: draw a side profile -> set its width ->
## (it is converted to 3D immediately) -> add wheels + engine -> Test drive.
## Top and front views place parts across the width; advanced settings stay in the
## inspector until a part is selected.

signal drive_requested(design: Dictionary)
signal tunnel_requested(design: Dictionary)
signal history_requested(design: Dictionary)
signal back_requested

const ViewCanvas = preload("res://ui3d/view_canvas.gd")
const Preview = preload("res://ui3d/preview3d.gd")

var design: Dictionary
var cache: GeometryCache
var canvas: ViewCanvas
var preview: Preview
var inspector: VBoxContainer
var stats_label: Label
var status: Label
var name_edit: LineEdit
var tool_buttons := {}
var view_buttons := {}
var undo_stack: Array[String] = []
var redo_stack: Array[String] = []
var current_stats: Dictionary = {}
var validation: Dictionary = {}
var _rebuilding := false

func setup(source: Dictionary, shared_cache: GeometryCache) -> void:
	design = Design3D.clone(source)
	cache = shared_cache

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("08121b")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var margin := LabStyle.margin(self, 12)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)
	# Top bar
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	column.add_child(bar)
	bar.add_child(_small_button("< Menu", func(): back_requested.emit(), "Back to the main menu (the design is saved)"))
	name_edit = LineEdit.new()
	name_edit.text = str(design.get("name", "Vehicle"))
	name_edit.custom_minimum_size.x = 170
	name_edit.text_submitted.connect(func(text): design.name = text; _commit("Rename"))
	name_edit.focus_exited.connect(func(): if name_edit.text != design.name: design.name = name_edit.text; _commit("Rename"))
	bar.add_child(name_edit)
	bar.add_child(VSeparator.new())
	var group := ButtonGroup.new()
	for item in [["select", "Select", "Select and drag parts, wheels and the engine (any view)"], ["draw", "Draw", "Side view: drag to draw freehand, or click corners to draw a polygon"],
			["vertex", "Corners", "Side view: drag corners, double-click an edge to add one, right-click to remove"],
			["wheel", "+ Wheels", "Side view: click to add a wheel pair"], ["engine", "Engine", "Side view: click to place the engine"]]:
		var b := _small_button(item[1], _set_tool.bind(item[0]), item[2])
		b.toggle_mode = true
		b.button_group = group
		tool_buttons[item[0]] = b
		bar.add_child(b)
	bar.add_child(VSeparator.new())
	bar.add_child(_small_button("Undo", undo, "Ctrl+Z"))
	bar.add_child(_small_button("Redo", redo, "Ctrl+Y"))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	bar.add_child(_small_button("History", func(): history_requested.emit(design), "Saved versions of this vehicle"))
	bar.add_child(_small_button("Save version", _save_version, "Keep a copy of this exact vehicle in its history"))
	bar.add_child(_small_button("Wind tunnel", func(): tunnel_requested.emit(design), "Frontal area and drag estimate"))
	var drive := _small_button("TEST DRIVE >", _drive, "Drive this vehicle on the proving ground")
	drive.add_theme_color_override("font_color", Color("9df0b8"))
	bar.add_child(drive)
	# Main area
	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 10)
	column.add_child(main)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(left)
	var tabs := HBoxContainer.new()
	left.add_child(tabs)
	var view_group := ButtonGroup.new()
	for item in [["side", "Side (draw)"], ["top", "Top"], ["front", "Front"]]:
		var b := _small_button(item[1], _set_view.bind(item[0]), "")
		b.toggle_mode = true
		b.button_group = view_group
		view_buttons[item[0]] = b
		tabs.add_child(b)
	tabs.add_child(_small_button("Frame", func(): canvas.frame_design(), "Fit the vehicle in the view"))
	canvas = ViewCanvas.new()
	canvas.design = design
	canvas.cache = cache
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.edited.connect(_commit)
	canvas.selection_changed.connect(_rebuild_inspector)
	canvas.message.connect(_say)
	canvas.live_changed.connect(_on_live_change)
	left.add_child(canvas)
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 440
	main.add_child(right)
	preview = Preview.new()
	preview.custom_minimum_size = Vector2(440, 270)
	right.add_child(preview)
	var toggles := HBoxContainer.new()
	right.add_child(toggles)
	toggles.add_child(_check("Collision", false, func(on): preview.show_collision = on; _refresh_preview()))
	toggles.add_child(_check("Centre of mass", true, func(on): preview.show_com = on; canvas.show_com = on; canvas.queue_redraw(); _refresh_preview()))
	toggles.add_child(_check("Spin", false, func(on): preview.auto_rotate = on))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	var scroll_column := VBoxContainer.new()
	scroll_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(scroll_column)
	inspector = VBoxContainer.new()
	inspector.add_theme_constant_override("separation", 4)
	scroll_column.add_child(inspector)
	stats_label = LabStyle.label("", 14)
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scroll_column.add_child(stats_label)
	status = LabStyle.label("", 15)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y = 40
	column.add_child(status)
	tool_buttons.select.button_pressed = true
	view_buttons.side.button_pressed = true
	undo_stack.append(JSON.stringify(design))
	_refresh_all(true)
	await get_tree().process_frame
	canvas.frame_design()
	if design.components.is_empty():
		_set_tool("draw")
		tool_buttons.draw.button_pressed = true
		_say("Start by drawing the side profile of your vehicle: drag to draw freehand, or click corners.")
	else:
		_say("Drag parts to move them. Draw new parts in the side view; use the top view to place parts across the width.")

func _small_button(text: String, callback: Callable, tip: String) -> Button:
	var b := LabStyle.button(text, callback)
	b.tooltip_text = tip
	b.add_theme_font_size_override("font_size", 14)
	return b

func _check(text: String, on: bool, callback: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.toggled.connect(callback)
	c.add_theme_font_size_override("font_size", 14)
	return c

func _set_tool(id: String) -> void:
	canvas.tool = id
	if id in ["draw", "vertex", "wheel", "engine"] and canvas.view != "side":
		_set_view("side")
		view_buttons.side.button_pressed = true
	canvas.queue_redraw()

func _set_view(id: String) -> void:
	canvas.view = id
	canvas.frame_design()
	if id != "side" and canvas.tool != "select":
		canvas.tool = "select"
		tool_buttons.select.button_pressed = true

func _say(text: String) -> void:
	status.text = text

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return
	if event.ctrl_pressed and event.physical_keycode == KEY_Z:
		undo()
	elif event.ctrl_pressed and event.physical_keycode == KEY_Y:
		redo()
	elif event.ctrl_pressed and event.physical_keycode == KEY_D:
		_duplicate()
	elif event.physical_keycode == KEY_DELETE:
		_delete_selected()
	elif event.physical_keycode == KEY_Q or event.physical_keycode == KEY_E:
		_rotate_selected(5.0 if event.physical_keycode == KEY_Q else -5.0)

# ── Undo / commit ──────────────────────────────────────────────────

func _commit(reason: String) -> void:
	var encoded := JSON.stringify(design)
	if not undo_stack.is_empty() and undo_stack[undo_stack.size() - 1] == encoded:
		return
	undo_stack.append(encoded)
	if undo_stack.size() > 200:
		undo_stack.pop_front()
	redo_stack.clear()
	SaveStore.set_design3d(design)
	_refresh_all()
	_say(reason + " - saved.")

func undo() -> void:
	if undo_stack.size() < 2:
		return
	redo_stack.append(undo_stack.pop_back())
	_load_state(undo_stack[undo_stack.size() - 1])
	_say("Undone.")

func redo() -> void:
	if redo_stack.is_empty():
		return
	var state: String = redo_stack.pop_back()
	undo_stack.append(state)
	_load_state(state)
	_say("Redone.")

func _load_state(encoded: String) -> void:
	var restored: Dictionary = JSON.parse_string(encoded)
	design.clear()
	for key in restored:
		design[key] = restored[key]
	SaveStore.set_design3d(design)
	_refresh_all()

# ── Refresh ─────────────────────────────────────────────────────────

func _refresh_all(reframe: bool = false) -> void:
	validation = Design3D.validate(design, cache)
	current_stats = Design3D.stats(design, cache)
	canvas.invalid = validation.invalid
	canvas.com = current_stats.com
	canvas.queue_redraw()
	preview.show_design(design, cache, current_stats, reframe)
	_rebuild_inspector()
	_update_stats()

func _refresh_preview() -> void:
	preview.show_design(design, cache, current_stats)

func _on_live_change() -> void:
	canvas.queue_redraw()

func _update_stats() -> void:
	var s := current_stats
	var lines := PackedStringArray()
	lines.append("VEHICLE")
	lines.append("Mass %.0f kg (body %.0f, wheels %.0f)  •  %d wheels" % [s.mass, s.body_mass, s.wheel_mass, s.wheels])
	lines.append("Centre of mass %.2f, %.2f, %.2f m" % [s.com.x, s.com.y, s.com.z])
	lines.append("Wheelbase %.2f m  •  track %.2f m  •  clearance %.2f m" % [s.wheelbase, s.track, s.ground_clearance])
	lines.append("Size %.2f × %.2f × %.2f m" % [s.bounds.size.x, s.bounds.size.y, s.bounds.size.z])
	lines.append("Power %.1f kW  •  %.0f W/kg" % [s.power / 1000.0, s.power_weight])
	lines.append("Frontal area %.2f m² (calculated)  •  Cd %.2f (estimate)" % [s.frontal_area, s.cd])
	lines.append("Top speed ≈ %.0f km/h (estimate)" % (s.top_speed * 3.6))
	lines.append("Geometry: last conversion %.1f ms, %d conversions this session" % [cache.last_ms, cache.conversions])
	if not validation.valid:
		lines.append("")
		lines.append("NOT DRIVABLE YET")
		for e in validation.errors:
			lines.append("• " + e)
	if not validation.warnings.is_empty():
		lines.append("")
		for w in validation.warnings:
			lines.append("! " + w)
	stats_label.text = "\n".join(lines)

# ── Inspector ──────────────────────────────────────────────────────

func _rebuild_inspector() -> void:
	if _rebuilding or inspector == null:
		return
	for child in inspector.get_children():
		inspector.remove_child(child)
		child.queue_free()
	var sel: Dictionary = canvas.selection
	match sel.kind:
		"component":
			_component_inspector(canvas._component(sel.id))
		"wheel":
			_wheel_inspector(canvas._wheel(sel.id))
		"engine":
			_engine_inspector()
		_:
			inspector.add_child(LabStyle.label("PARTS", 16))
			for c in design.components:
				inspector.add_child(_small_button("%s  •  %s, %s" % [c.name, Design3D.CONSTRUCTION_LABELS.get(c.construction, c.construction), c.material], _select.bind("component", c.id), "Select"))
			if design.components.is_empty():
				inspector.add_child(LabStyle.paragraph("No parts yet. Choose Draw and sketch a side profile."))

func _select(kind: String, id: String) -> void:
	canvas.selection = {"kind": kind, "id": id}
	canvas.queue_redraw()
	_rebuild_inspector()

func _row(text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var label := LabStyle.label(text, 14)
	label.custom_minimum_size.x = 150
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	inspector.add_child(row)

func _spin(value: float, lo: float, hi: float, step: float, suffix: String, callback: Callable) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = lo
	spin.max_value = hi
	spin.step = step
	spin.value = value
	spin.suffix = suffix
	spin.custom_arrow_step = step
	spin.value_changed.connect(callback)
	return spin

func _apply(target: Dictionary, key: String, value: Variant, reason: String) -> void:
	var before = target.get(key)
	target[key] = value
	if target.has("outer"):
		var error := cache.first_error(target)
		if not error.is_empty():
			target[key] = before
			_say("Not applied: " + error)
			_rebuild_inspector()
			return
	_commit(reason)

func _component_inspector(c: Dictionary) -> void:
	if c.is_empty():
		return
	inspector.add_child(LabStyle.label("PART", 16))
	var title := LineEdit.new()
	title.text = str(c.name)
	title.text_submitted.connect(func(text): _apply(c, "name", text, "Rename part"))
	_row("Name", title)
	var construction := OptionButton.new()
	for kind in Design3D.CONSTRUCTIONS:
		construction.add_item(Design3D.CONSTRUCTION_LABELS[kind])
	construction.selected = Design3D.CONSTRUCTIONS.find(c.construction)
	construction.item_selected.connect(func(i): _apply(c, "construction", Design3D.CONSTRUCTIONS[i], "Construction"))
	construction.tooltip_text = "Solid: filled. Hollow shell: closed walls of the chosen thickness. Open-top container: like a shell with the upward-facing edges left open. Thin panel: a plate as thick as its width."
	_row("Construction", construction)
	_row("Width (across)", _spin(float(c.width), 0.002, 6.0, 0.05, " m", func(v): _apply(c, "width", v, "Width")))
	if c.construction in ["shell", "open"]:
		_row("Wall thickness", _spin(float(c.wall) * 1000.0, 0.5, 200.0, 0.5, " mm", func(v): _apply(c, "wall", v / 1000.0, "Wall thickness")))
	var material := OptionButton.new()
	var names := Design3D.MATERIALS.keys()
	for n in names:
		material.add_item(n)
	material.selected = names.find(c.material)
	material.item_selected.connect(func(i): _apply(c, "material", names[i], "Material"))
	_row("Material", material)
	var colour := ColorPickerButton.new()
	colour.color = Color(str(c.color))
	colour.custom_minimum_size.y = 30
	colour.popup_closed.connect(func(): _apply(c, "color", colour.color.to_html(), "Colour"))
	_row("Colour", colour)
	_row("Side offset (z)", _spin(float(c.z), -4.0, 4.0, 0.05, " m", func(v): _apply(c, "z", v, "Side offset")))
	_row("Turn (yaw)", _spin(float(c.yaw), -90.0, 90.0, 5.0, "°", func(v): _apply(c, "yaw", v, "Turn")))
	var mirror := CheckBox.new()
	mirror.text = "Mirror to the other side"
	mirror.button_pressed = bool(c.mirror)
	mirror.toggled.connect(func(on): _apply(c, "mirror", on, "Mirror"))
	_row("Symmetry", mirror)
	var actions := HBoxContainer.new()
	actions.add_child(_small_button("Duplicate", _duplicate, "Ctrl+D"))
	actions.add_child(_small_button("Delete", _delete_selected, "Delete key"))
	actions.add_child(_small_button("Done", _select.bind("", ""), "Deselect"))
	inspector.add_child(actions)
	var result := cache.get_result(c)
	var info: Dictionary = current_stats.get("components", {}).get(c.id, {})
	var lines := PackedStringArray()
	if result.ok:
		lines.append("%s  •  %.1f kg  •  material %.1f L" % [Design3D.CONSTRUCTION_LABELS[result.construction], float(info.get("mass", result.properties.mass)), float(info.get("material_volume", result.properties.materialVolume)) * 1000.0])
		if result.construction in ["shell", "open"]:
			lines.append("Inside space %.0f L" % (float(info.get("interior_volume", result.properties.interiorVolume)) * 1000.0))
		lines.append("%d convex collision pieces" % result.collision.size())
	for d in result.diagnostics:
		if d.severity != "info":
			lines.append("! " + str(d.message))
	inspector.add_child(LabStyle.paragraph("\n".join(lines)))

func _wheel_inspector(w: Dictionary) -> void:
	if w.is_empty():
		return
	inspector.add_child(LabStyle.label("WHEEL" + (" PAIR" if bool(w.mirror) else ""), 16))
	_row("Radius", _spin(float(w.radius), 0.15, 1.5, 0.05, " m", func(v): _apply(w, "radius", v, "Wheel radius")))
	_row("Tyre width", _spin(float(w.width), 0.05, 1.5, 0.05, " m", func(v): _apply(w, "width", v, "Tyre width")))
	_row("Side offset (z)", _spin(float(w.z), -4.0, 4.0, 0.05, " m", func(v): _apply(w, "z", v, "Wheel offset")))
	for item in [["driven", "Driven by the engine"], ["steer", "Steers"], ["mirror", "Pair (mirror to the other side)"]]:
		var check := CheckBox.new()
		check.text = item[1]
		check.button_pressed = bool(w.get(item[0], false))
		check.toggled.connect(func(on): _apply(w, item[0], on, item[1]))
		inspector.add_child(check)
	_row("Spring", _spin(float(w.stiffness), 500.0, 200000.0, 500.0, " N/m", func(v): _apply(w, "stiffness", v, "Spring")))
	_row("Damper", _spin(float(w.damping), 50.0, 30000.0, 50.0, " N·s/m", func(v): _apply(w, "damping", v, "Damper")))
	_row("Travel", _spin(float(w.travel), 0.05, 1.0, 0.05, " m", func(v): _apply(w, "travel", v, "Travel")))
	var actions := HBoxContainer.new()
	actions.add_child(_small_button("Duplicate", _duplicate, "Ctrl+D"))
	actions.add_child(_small_button("Delete", _delete_selected, "Delete key"))
	actions.add_child(_small_button("Done", _select.bind("", ""), "Deselect"))
	inspector.add_child(actions)
	inspector.add_child(LabStyle.paragraph("%.1f kg each. Wheels ahead of the centre of mass steer the usual way, wheels behind it steer the opposite way." % Design3D.wheel_mass(w)))

func _engine_inspector() -> void:
	var e: Dictionary = design.engine
	inspector.add_child(LabStyle.label("ENGINE", 16))
	_row("Peak power", _spin(float(e.max_power) / 1000.0, 1.0, 300.0, 1.0, " kW", func(v): _apply(e, "max_power", v * 1000.0, "Engine power")))
	_row("Peak torque", _spin(float(e.max_torque), 10.0, 3000.0, 10.0, " N·m", func(v): _apply(e, "max_torque", v, "Engine torque")))
	_row("Engine mass", _spin(float(e.mass), 5.0, 2000.0, 5.0, " kg", func(v): _apply(e, "mass", v, "Engine mass")))
	_row("Side offset (z)", _spin(float(e.z), -4.0, 4.0, 0.05, " m", func(v): _apply(e, "z", v, "Engine offset")))
	inspector.add_child(LabStyle.paragraph("Torque at the wheels is limited by power at speed (fixed 6:1 gear). More power usually needs a heavier engine."))

func _duplicate() -> void:
	var sel: Dictionary = canvas.selection
	if sel.kind == "component":
		var copy := Design3D.clone(canvas._component(sel.id))
		copy.id = Design3D.new_id(design, "c")
		copy.name = str(copy.name) + " copy"
		var moved: Array = []
		for p in copy.outer:
			moved.append([float(p[0]) + 0.3, float(p[1]) + 0.3])
		copy.outer = moved
		var holes: Array = []
		for hole in copy.get("holes", []):
			var h: Array = []
			for p in hole:
				h.append([float(p[0]) + 0.3, float(p[1]) + 0.3])
			holes.append(h)
		copy.holes = holes
		design.components.append(copy)
		canvas.selection = {"kind": "component", "id": copy.id}
		_commit("Duplicate part")
	elif sel.kind == "wheel":
		var copy := Design3D.clone(canvas._wheel(sel.id))
		copy.id = Design3D.new_id(design, "w")
		copy.x = float(copy.x) - 1.0
		design.wheels.append(copy)
		canvas.selection = {"kind": "wheel", "id": copy.id}
		_commit("Duplicate wheel")

func _delete_selected() -> void:
	var sel: Dictionary = canvas.selection
	if sel.kind == "component":
		design.components = design.components.filter(func(c): return c.id != sel.id)
	elif sel.kind == "wheel":
		design.wheels = design.wheels.filter(func(w): return w.id != sel.id)
	else:
		return
	canvas.selection = {"kind": "", "id": ""}
	_commit("Delete")

func _rotate_selected(degrees: float) -> void:
	var sel: Dictionary = canvas.selection
	if sel.kind == "component":
		var c := canvas._component(sel.id)
		_apply(c, "yaw", clampf(float(c.yaw) + degrees, -90.0, 90.0), "Turn")

func _save_version() -> void:
	SaveStore.add_snapshot3d("Saved in the garage", design, current_stats)
	_say("This version is saved in the vehicle's history (%d versions)." % SaveStore.data.history3d.size())

func _drive() -> void:
	if not validation.valid:
		_say("Not drivable yet: " + "  ".join(validation.errors))
		return
	SaveStore.set_design3d(design)
	drive_requested.emit(design)
