extends Control
## Construction UI never owns physics nodes; the canvas edits VehicleDesign data.
signal drive_requested(design: Dictionary)
signal test_requested(design: Dictionary)
signal back_requested

const CanvasScript = preload("res://ui/design_canvas.gd")
var canvas: CanvasScript
var stats_label: Label
var validation_label: Label
var message_label: Label
var selected_label: Label
var properties: VBoxContainer
var history: ItemList
var laboratory_label: Label
var drive_button: Button
var test_button: Button
var name_edit: LineEdit
var color_picker: ColorPickerButton
var material_picker: OptionButton
var pending_design: Dictionary = {}
var autosave: Timer
var developer := false
var mission_id := 1
var mechanism_buttons: Dictionary = {}

func setup(design: Dictionary) -> void:
	pending_design = VehicleDesign.clone(design)
	if is_node_ready():
		canvas.setup(pending_design)
		_sync_identity()
		_refresh_history()
		refresh_unlocks()
		canvas.call_deferred("fit_vehicle")

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	margin.add_child(layout)
	var heading := HBoxContainer.new()
	layout.add_child(heading)
	var title := Label.new()
	title.text = "WORKSHOP  /  Vehicle engineering"
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	_button(heading, "Campaign map", func():
		SaveStore.set_design(canvas.design)
		back_requested.emit())
	test_button = _button(heading, "Test lab", func():
		SaveStore.set_design(canvas.design)
		test_requested.emit(VehicleDesign.clone(canvas.design)))
	drive_button = _button(heading, "Drive mission", func():
		SaveStore.set_design(canvas.design)
		drive_requested.emit(VehicleDesign.clone(canvas.design)))
	var toolbar := HFlowContainer.new()
	layout.add_child(toolbar)
	canvas = CanvasScript.new()
	autosave = Timer.new()
	autosave.one_shot = true
	autosave.wait_time = 0.6
	add_child(autosave)
	autosave.timeout.connect(func(): SaveStore.set_design(canvas.design))
	var group := ButtonGroup.new()
	for item in [["Select / Move", "select"], ["Freehand", "draw"], ["Polygon", "polygon"], ["Vertices", "vertex"], ["Rotate", "rotate"], ["Scale", "scale"], ["Erase", "erase"], ["Wheel +", "wheel"], ["Engine +", "engine"], ["Hinge +", "hinge"], ["Powered hinge +", "powered_hinge"], ["Spring +", "spring"]]:
		var button := _button(toolbar, item[0], canvas.set_tool.bind(item[1]))
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = item[1] == "select"
		if item[1] in CanvasScript.MECHANISMS:
			mechanism_buttons[item[1]] = button
	_button(toolbar, "Undo", canvas.undo)
	_button(toolbar, "Redo", canvas.redo)
	_button(toolbar, "Duplicate", canvas.duplicate_selected)
	_button(toolbar, "Delete", canvas.delete_selected)
	_button(toolbar, "Fit", canvas.fit_vehicle)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(body)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(canvas)
	var side_scroll := ScrollContainer.new()
	side_scroll.custom_minimum_size.x = 300
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(side_scroll)
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 282
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 9)
	side_scroll.add_child(side)
	_label(side, "VEHICLE RECORD", 16)
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Vehicle name"
	side.add_child(name_edit)
	name_edit.text_submitted.connect(func(value: String): canvas.set_design_property("name", value))
	name_edit.focus_exited.connect(func(): canvas.set_design_property("name", name_edit.text))
	var color_row := HBoxContainer.new()
	side.add_child(color_row)
	_label(color_row, "Chassis color", 14).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	color_picker = ColorPickerButton.new()
	color_picker.custom_minimum_size = Vector2(90, 30)
	color_picker.edit_alpha = false
	color_row.add_child(color_picker)
	color_picker.popup_closed.connect(func(): canvas.set_design_property("color", color_picker.color.to_html(false)))
	var material_row := HBoxContainer.new()
	side.add_child(material_row)
	_label(material_row, "Material", 14).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	material_picker = OptionButton.new()
	for material in ["Steel", "Aluminum", "Wood", "Rubber"]:
		material_picker.add_item(material)
	material_picker.select(2)
	material_row.add_child(material_picker)
	material_picker.item_selected.connect(func(index: int):
		canvas.selected_material = material_picker.get_item_text(index)
		if canvas.selected >= 0 and canvas.design.parts[canvas.selected].kind in ["shape", "wheel"]:
			canvas.set_property_value("material", canvas.selected_material))
	var brush_row := HBoxContainer.new()
	side.add_child(brush_row)
	_label(brush_row, "Eraser radius (m)", 13).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var brush := SpinBox.new()
	brush.min_value = 0.05
	brush.max_value = 2.0
	brush.step = 0.05
	brush.value = 0.25
	brush_row.add_child(brush)
	brush.value_changed.connect(func(value: float): canvas.erase_radius = value)
	selected_label = _label(side, "No part selected", 15)
	properties = VBoxContainer.new()
	side.add_child(properties)
	_label(side, "ENGINEERING STATS", 16)
	stats_label = _label(side, "", 14)
	validation_label = _label(side, "", 13)
	validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	validation_label.custom_minimum_size.x = 275
	_label(side, "TEST LAB / PREVIOUS VERSION", 16)
	laboratory_label = _label(side, "No recorded measurements yet.", 13)
	laboratory_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(side, "VEHICLE HISTORY", 16)
	history = ItemList.new()
	history.custom_minimum_size = Vector2(275, 130)
	side.add_child(history)
	_button(side, "Load selected snapshot", _load_history)
	_label(side, "Snapshots stay in history when loaded.\nCtrl+Z / Ctrl+Y: undo / redo\nCtrl+D: duplicate  |  Delete: remove", 12)
	message_label = _label(layout, "MISSION: " + MissionDefinition.get_mission(mission_id).briefing, 14)
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	canvas.design_changed.connect(_design_changed)
	canvas.selection_changed.connect(_selection_changed)
	canvas.message_changed.connect(func(value: String): message_label.text = value)
	if pending_design.is_empty():
		pending_design = VehicleDesign.starter()
	canvas.setup(pending_design)
	_sync_identity()
	_refresh_history()
	refresh_unlocks()
	canvas.call_deferred("fit_vehicle")

func refresh_unlocks() -> void:
	if not is_instance_valid(drive_button):
		return
	var titles := ["The Race", "Supply Delivery", "Roadside Collection", "Mountain Expedition", "Combined Expedition"]
	drive_button.text = "Drive: " + titles[clampi(mission_id - 1, 0, 4)]
	drive_button.tooltip_text = MissionDefinition.get_mission(mission_id).briefing
	var mechanisms_unlocked: bool = developer or SaveStore.data.get("unlocked_missions", [1]).has(3)
	for kind in mechanism_buttons:
		var button: Button = mechanism_buttons[kind]
		button.disabled = not mechanisms_unlocked
		button.tooltip_text = ("Available from Mission 3. Complete Mission 2 to unlock." if kind == "powered_hinge" else "Complete Mission 2 to unlock hinges and springs.") if button.disabled else ("Choose two shapes, then a pin position." if kind != "spring" else "Choose an anchor on each of two separate rigid groups; pair with a hinge.")
	if not mechanisms_unlocked and canvas.tool in CanvasScript.MECHANISMS:
		canvas.set_tool("select")

func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _label(parent: Node, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

func _sync_identity() -> void:
	name_edit.text = str(canvas.design.get("name", "My expedition vehicle"))
	color_picker.color = Color.from_string(str(canvas.design.get("color", "64c4cc")), Color("64c4cc"))

func _design_changed(design: Dictionary) -> void:
	autosave.start()
	var stats: Dictionary = VehicleDesign.stats(design)
	var com: Vector2 = stats.get("com", Vector2.ZERO)
	stats_label.text = "Mass              %.1f kg\nCOM               %.2f, %.2f m\nWheelbase         %.2f m\nGround clearance  %.2f m\nEstimated Cd      %.3f\nFrontal area       %.2f m²\nPower              %.1f kW\nPower / weight    %.1f W/kg" % [stats.get("mass", 0), com.x, com.y, stats.get("wheelbase", 0), stats.get("ground_clearance", 0), stats.get("cd", 0), stats.get("frontal_area", 0), float(stats.get("power", 0)) / 1000.0, stats.get("power_weight", 0)]
	var validation: Dictionary = VehicleDesign.validate(design)
	drive_button.disabled = not validation.get("valid", false)
	test_button.disabled = drive_button.disabled
	var reasons := PackedStringArray()
	for reason in validation.get("errors", []):
		reasons.append(str(reason))
	var warnings := PackedStringArray()
	for warning in validation.get("warnings", []):
		warnings.append(str(warning))
	validation_label.text = "Ready for test and mission." if reasons.is_empty() else "Fix before driving:\n" + "\n".join(reasons)
	if not warnings.is_empty():
		validation_label.text += "\nWarning: " + "; ".join(warnings)
	validation_label.modulate = Color("9dd6bd") if reasons.is_empty() else Color("ff9292")
	drive_button.tooltip_text = "\n".join(reasons)
	test_button.tooltip_text = drive_button.tooltip_text
	if not name_edit.has_focus():
		name_edit.text = str(design.get("name", ""))
	color_picker.color = Color.from_string(str(design.get("color", "64c4cc")), Color("64c4cc"))
	_refresh_lab()

func _selection_changed(index: int) -> void:
	for child in properties.get_children():
		properties.remove_child(child)
		child.queue_free()
	if index < 0 or index >= canvas.design.get("parts", []).size():
		selected_label.text = "No part selected"
		return
	var part: Dictionary = canvas.design.parts[index]
	selected_label.text = "SELECTED / " + str(part.kind).to_upper()
	if part.has("material"):
		for i in material_picker.item_count:
			if material_picker.get_item_text(i) == part.material:
				material_picker.select(i)
	if part.kind == "wheel":
		_number("Radius (m)", "radius", 0.2, 1.5, 0.05, part)
		var driven := CheckBox.new()
		driven.text = "Driven wheel"
		driven.button_pressed = part.get("driven", false)
		properties.add_child(driven)
		driven.toggled.connect(func(value: bool): canvas.set_property_value("driven", value))
		_number("Spring (N/m)", "stiffness", 1000, 150000, 1000, part)
		_number("Damping (N·s/m)", "damping", 100, 20000, 100, part)
		_number("Travel (m)", "travel", 0.1, 0.8, 0.05, part)
	elif part.kind == "engine":
		_number("Power (W)", "max_power", 1000, 200000, 1000, part)
		_number("Torque (N·m)", "max_torque", 10, 1500, 10, part)
		_number("Mass (kg)", "mass", 20, 400, 5, part)
	elif part.kind in CanvasScript.MECHANISMS:
		_label(properties, "Shape %d <-> Shape %d\nSeparate rigid bodies; pin/anchor in metres." % [int(part.get("shape_a", -1)) + 1, int(part.get("shape_b", -1)) + 1], 12)
		if part.kind == "powered_hinge":
			var keys := OptionButton.new()
			for pair in CanvasScript.KEY_PAIRS:
				keys.add_item(pair)
			keys.select(clampi(int(part.get("key_pair", 0)), 0, 4))
			properties.add_child(keys)
			keys.item_selected.connect(func(value: int): canvas.set_property_value("key_pair", value))
			_number("Max torque (N m)", "max_torque", 1, 5000, 10, part)
			_number("Speed (rad/s)", "angular_speed", 0.05, 4, 0.05, part)
			_label(properties, "Consumes engine power. Released keys hold the joint with bounded torque.", 12).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var limits := CheckBox.new()
			limits.text = "Enable angle limits"
			limits.button_pressed = part.get("limits_enabled", false)
			properties.add_child(limits)
			limits.toggled.connect(func(value: bool): canvas.set_property_value("limits_enabled", value))
			_angle_number("Lower angle (deg)", "lower_angle", part, -PI * 0.5)
			_angle_number("Upper angle (deg)", "upper_angle", part, PI * 0.5)
		elif part.kind == "spring":
			_number("Stiffness (N/m)", "stiffness", 10, 100000, 100, part)
			_number("Damping (N s/m)", "damping", 0, 20000, 10, part)
			_number("Rest length (m)", "rest_length", 0.05, 20, 0.05, part)
			_label(properties, "A spring supplies force along its length. Use a hinge to constrain travel.", 12).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		_label(properties, "%d vertices · rigidly fused\nSelect Vertices to reshape the outline." % part.get("points", []).size(), 13)

func _angle_number(caption: String, key: String, part: Dictionary, default_value: float) -> void:
	var row := HBoxContainer.new()
	properties.add_child(row)
	_label(row, caption, 12).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var spin := SpinBox.new()
	spin.min_value = -180
	spin.max_value = 180
	spin.step = 5
	spin.value = rad_to_deg(float(part.get(key, default_value)))
	spin.custom_minimum_size.x = 108
	row.add_child(spin)
	spin.value_changed.connect(func(value: float): canvas.set_property_value(key, deg_to_rad(value)))

func _number(caption: String, key: String, minimum: float, maximum: float, increment: float, part: Dictionary) -> void:
	var row := HBoxContainer.new()
	properties.add_child(row)
	_label(row, caption, 12).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = increment
	spin.value = float(part.get(key, minimum))
	spin.custom_minimum_size.x = 108
	row.add_child(spin)
	spin.value_changed.connect(func(value: float): canvas.set_property_value(key, value))

func _refresh_history() -> void:
	history.clear()
	var snapshots: Array = SaveStore.data.get("history", [])
	for i in snapshots.size():
		var snapshot: Dictionary = snapshots[i]
		var vehicle: Dictionary = snapshot.get("design", {})
		var mission: String = MissionDefinition.get_mission(int(snapshot.get("mission", 1))).title
		var timestamp := str(snapshot.get("timestamp", ""))
		history.add_item("%d · %s\n%s · %s" % [i + 1, vehicle.get("name", "Vehicle"), mission, timestamp])
		history.set_item_metadata(history.item_count - 1, i)
	if snapshots.is_empty():
		history.add_item("Complete a mission to record a snapshot.")
		history.set_item_disabled(0, true)

func _load_history() -> void:
	var selected_indices := history.get_selected_items()
	if selected_indices.is_empty():
		message_label.text = "Choose a history snapshot first."
		return
	var index: int = history.get_item_metadata(selected_indices[0])
	var snapshots: Array = SaveStore.data.get("history", [])
	if index < 0 or index >= snapshots.size():
		return
	canvas.setup(snapshots[index].get("design", VehicleDesign.starter()), true)
	SaveStore.set_design(canvas.design)
	_sync_identity()
	canvas.fit_vehicle()
	message_label.text = "History snapshot loaded. Later snapshots are retained; Undo restores your previous design."

func _refresh_lab() -> void:
	var results: Variant = SaveStore.data.get("lab_results", {})
	if results is Dictionary and not results.is_empty():
		var lines := PackedStringArray()
		for key in results:
			var value: Variant = results[key]
			if value is Dictionary:
				lines.append(str(key).capitalize() + ":")
				var current: Dictionary = value.get("current", value)
				var previous: Dictionary = value.get("previous", {})
				for metric in current:
					if current[metric] is float or current[metric] is int:
						var comparison := ""
						if previous.has(metric) and (previous[metric] is float or previous[metric] is int):
							comparison = " (%+.2f vs previous)" % (float(current[metric]) - float(previous[metric]))
						lines.append("  %s: %.2f%s" % [str(metric).replace("_", " "), float(current[metric]), comparison])
			elif value is float or value is int:
				lines.append("%s: %.2f" % [str(key).replace("_", " "), float(value)])
		laboratory_label.text = "\n".join(lines) if not lines.is_empty() else "Run acceleration or top speed in the test lab."
	else:
		laboratory_label.text = "No recorded measurements. Test lab compares each new run with the previous version."
