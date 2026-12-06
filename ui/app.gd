extends Control
## Campaign navigation owns the single saved design; driving always builds a copy.
const Workshop = preload("res://ui/workshop.gd")
const Session = preload("res://world/drive_session.gd")
const WindTunnel = preload("res://ui/wind_tunnel.gd")
const Forces = preload("res://physics/vehicle_forces.gd")
var screen: Node
var developer := false
var active_mode := "race"
var save_notice: Label

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = LabStyle.theme()
	_show_map()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F1:
		developer = not developer
		if screen != null and screen.get_script() == Session:
			screen.developer = developer
		elif screen != null and screen.name == "CampaignMap":
			_show_map()
		get_viewport().set_input_as_handled()

func _clear() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	if screen != null:
		remove_child(screen)
		screen.queue_free()
	screen = null

func _page(title: String, subtitle: String, page_name: String = "Page") -> VBoxContainer:
	_clear()
	var root := Control.new()
	root.name = page_name
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	screen = root
	var margin := LabStyle.margin(root)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)
	column.add_child(LabStyle.label(title, 36))
	column.add_child(LabStyle.paragraph(subtitle))
	return column

func _show_map() -> void:
	var column := _page("DRAWN EXPEDITION", "A vehicle engineering journey  /  CAMPAIGN 01  /  F1 developer tools", "CampaignMap")
	var summary := PanelContainer.new()
	column.add_child(summary)
	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", 30)
	summary.add_child(summary_row)
	var design: Dictionary = SaveStore.data.design
	var stats: Dictionary = VehicleDesign.stats(design)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_row.add_child(details)
	details.add_child(LabStyle.label(design.name, 26))
	details.add_child(LabStyle.label("%.0f kg  •  %.1f kW  •  %d saved expeditions" % [stats.mass, stats.power / 1000.0, SaveStore.data.history.size()]))
	details.add_child(LabStyle.paragraph("Your vehicle carries forward. Draw, tune, measure, and try again."))
	summary_row.add_child(LabStyle.button("OPEN WORKSHOP →", _show_workshop))
	var route := HBoxContainer.new()
	route.size_flags_vertical = Control.SIZE_EXPAND_FILL
	route.add_theme_constant_override("separation", 14)
	column.add_child(route)
	for index in range(5):
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		route.add_child(card)
		var contents := VBoxContainer.new()
		contents.add_theme_constant_override("separation", 14)
		card.add_child(contents)
		var unlocked: bool = developer or SaveStore.data.unlocked_missions.has(index + 1)
		contents.add_child(LabStyle.label("%02d  %s" % [index + 1, "●" if unlocked else "○"], 28))
		var titles := ["THE RACE", "SUPPLY\nDELIVERY", "ROADSIDE\nCOLLECTION", "MOUNTAIN\nEXPEDITION", "COMBINED\nEXPEDITION"]
		contents.add_child(LabStyle.label(titles[index], 20))
		var preview := LabStyle.paragraph(RaceRules.PREVIEWS[index])
		preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		contents.add_child(preview)
		if index == 0:
			var best: Dictionary = SaveStore.data.best_results.get("1", {})
			contents.add_child(LabStyle.label("No recorded finish" if best.is_empty() else "%s · %.2f s" % ["Won" if best.get("won", false) else "Attempt", best.get("time", 0.0)]))
			contents.add_child(LabStyle.button("Prepare vehicle", _show_workshop))
		else:
			contents.add_child(LabStyle.label("UNLOCKED · Phase B" if unlocked else "LOCKED · Phase B", 14))
	column.add_child(LabStyle.paragraph("Mission 1: reach the 800 m finish before the blue rival. Win to open the next checkpoint.\nMissions 2–5 are route previews for Phase B."))
	if developer:
		column.add_child(LabStyle.label("DEVELOPER MODE • All mission previews unlocked", 16))

func _show_workshop() -> void:
	_clear()
	var workshop := Workshop.new()
	workshop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	workshop.setup(SaveStore.data.design)
	workshop.drive_requested.connect(func(design: Dictionary):
		SaveStore.set_design(design)
		_start_drive("race"))
	workshop.test_requested.connect(func(design: Dictionary):
		SaveStore.set_design(design)
		_show_lab())
	workshop.back_requested.connect(_show_map)
	add_child(workshop)
	screen = workshop

func _show_lab() -> void:
	var design: Dictionary = SaveStore.data.design
	var stats: Dictionary = VehicleDesign.stats(design)
	var column := _page("VEHICLE TEST LAB", "Measured road tests and estimated aerodynamic loads  /  " + str(design.name))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(row)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	left.add_child(LabStyle.label("WIND TUNNEL · estimate", 24))
	var airflow := WindTunnel.new()
	airflow.design = design
	airflow.custom_minimum_size = Vector2(400, 260)
	airflow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(airflow)
	left.add_child(LabStyle.paragraph("2D silhouette estimate; assumed width 1.8 m. Streamlines are illustrative.\nCd comes from nose slope, tail taper, underbody gap, and silhouette edges."))
	var top_speed: float = Forces.estimated_top_speed(stats.power, stats.mass, stats.cd, stats.frontal_area) * 3.6
	left.add_child(LabStyle.label("Cd %.3f  |  Frontal area %.2f m²  |  Top speed %.1f km/h (estimate)" % [stats.cd, stats.frontal_area, top_speed], 17))
	var table := "Speed             Drag force            Hold power\n"
	for kmh in [30.0, 60.0, 90.0, 120.0]:
		var speed: float = kmh / 3.6
		var drag: float = 0.5 * Units.AIR_DENSITY * stats.cd * stats.frontal_area * speed * speed
		var power: float = Forces.resistance_at_speed(speed, stats.mass, stats.cd, stats.frontal_area) * speed
		table += "%3.0f km/h          %6.0f N              %5.1f kW\n" % [kmh, drag, power / 1000.0]
	left.add_child(LabStyle.label(table, 18))
	var right := PanelContainer.new()
	right.custom_minimum_size.x = 385
	row.add_child(right)
	var tests := VBoxContainer.new()
	tests.add_theme_constant_override("separation", 16)
	right.add_child(tests)
	tests.add_child(LabStyle.label("INSTRUMENTED RUNS", 24))
	tests.add_child(LabStyle.paragraph("Automatic full throttle on level ground. Measurements start after suspension settles. Each run ends automatically; timeout is 90 seconds."))
	tests.add_child(LabStyle.button("Acceleration · 0–60 + 100 m", func(): _start_drive("acceleration")))
	tests.add_child(LabStyle.paragraph(_comparison_text("acceleration")))
	tests.add_child(LabStyle.button("Top speed · sustained run", func(): _start_drive("top_speed")))
	tests.add_child(LabStyle.paragraph(_comparison_text("top_speed")))
	column.add_child(LabStyle.button("← Back to workshop", _show_workshop))

func _measurement(value: float, unit: String) -> String:
	return "not reached" if value < 0.0 else "%.2f %s" % [value, unit]

func _comparison_text(mode: String) -> String:
	var record: Dictionary = SaveStore.data.lab_results.get(mode, {})
	if record.is_empty():
		return "No measured run yet."
	var text := "Latest: " + _lab_summary(record.get("current", {}), mode)
	var previous: Dictionary = record.get("previous", {})
	if not previous.is_empty():
		text += "\nPrevious: " + _lab_summary(previous, mode)
	return text

func _lab_summary(result: Dictionary, mode: String) -> String:
	if mode == "acceleration":
		return "0–60 %s; 100 m %s" % [_measurement(result.get("zero_sixty", -1.0), "s"), _measurement(result.get("hundred_metres", -1.0), "s")]
	return "%.1f km/h (%s)" % [result.get("top_speed", 0.0), "steady" if result.get("converged", false) else "90 s peak"]

func _start_drive(mode: String) -> void:
	if not VehicleDesign.validate(SaveStore.data.design).valid:
		_show_workshop()
		return
	_clear()
	active_mode = mode
	var session := Session.new()
	session.design = VehicleDesign.clone(SaveStore.data.design)
	session.mode = mode
	session.developer = developer
	session.finished.connect(_on_finished)
	session.leave_requested.connect(_show_workshop)
	session.restart_requested.connect(func(): _start_drive(active_mode))
	screen = session
	add_child(session)

func _on_finished(result: Dictionary) -> void:
	# Defer removal until the current physics callback has returned.
	call_deferred("_show_results", result)

func _show_results(result: Dictionary) -> void:
	if active_mode == "race":
		SaveStore.complete_mission(result)
		var title := "RACE WON" if result.won else "RACE LOST"
		var text := "Finish time %.2f s  •  Margin %+.2f s" % [result.time, result.margin]
		if result.get("timeout", false):
			text = "180 s limit reached. Return to the workshop to tune your vehicle."
		var column := _page(title, text)
		column.add_child(LabStyle.label(SaveStore.data.design.name, 28))
		column.add_child(LabStyle.paragraph("Mission 2 checkpoint unlocked. Its cargo challenge arrives in Phase B." if result.won else "Try reducing mass, increasing engine power, or tuning wheel radius and traction in the workshop."))
		column.add_child(LabStyle.paragraph("Your exact vehicle and this attempt have been saved in Vehicle history."))
		column.add_child(LabStyle.button("Retry The Race", func(): _start_drive("race")))
		column.add_child(LabStyle.button("Return to workshop", _show_workshop))
		column.add_child(LabStyle.button("Campaign map", _show_map))
	else:
		SaveStore.record_lab(active_mode, result)
		var column := _page("TEST COMPLETE", _lab_summary(result, active_mode))
		column.add_child(LabStyle.paragraph(_comparison_text(active_mode)))
		column.add_child(LabStyle.button("Repeat run", func(): _start_drive(active_mode)))
		column.add_child(LabStyle.button("Wind tunnel + tests", _show_lab))
		column.add_child(LabStyle.button("Return to workshop", _show_workshop))
