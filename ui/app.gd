extends Control
## Campaign navigation owns the single saved design; driving always builds a copy.
const Workshop = preload("res://ui/workshop.gd")
const Session = preload("res://world/drive_session.gd")
const WindTunnel = preload("res://ui/wind_tunnel.gd")
const Forces = preload("res://physics/vehicle_forces.gd")
const Missions = preload("res://missions/mission_definition.gd")
const VehicleThumb = preload("res://ui/vehicle_thumb.gd")
const Garage = preload("res://ui3d/garage.gd")
const ProvingGround = preload("res://world3d/proving_ground.gd")
const Tunnel3D = preload("res://ui3d/wind_tunnel3d.gd")
var screen: Node
var developer := false
var active_mode := "race"
var active_mission := 1
var save_notice: Label
## One shared geometry cache: the garage, previews and drives reuse converted parts.
var geometry := GeometryCache.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = LabStyle.theme()
	if OS.get_cmdline_user_args().has("--d3d-selftest"):
		_runtime_selftest()
		return
	_show_hub()

## Proves runtime conversion works inside an exported build (no editor, no server):
## `DrawnExpedition.exe --headless -- --d3d-selftest` prints a line and exits.
func _runtime_selftest() -> void:
	var cache := GeometryCache.new()
	var design := Design3D.starter()
	var open := Design3D.make_component(design, [[-1.0, 0.7], [1.0, 0.7], [1.0, 1.4], [-1.0, 1.4]], "Steel")
	open.construction = "open"
	design.components.append(open)
	var check := Design3D.validate(design, cache)
	var stats := Design3D.stats(design, cache)
	var body := Vehicle3D.create(design, cache)
	var shapes := 0
	for child in body.get_children():
		if child is CollisionShape3D:
			shapes += 1
	body.free()
	var ok: bool = check.valid and cache.conversions >= 2 and shapes > 0
	print("D3D_SELFTEST %s conversions=%d shapes=%d mass=%.1f frontal=%.2f" % ["OK" if ok else "FAIL", cache.conversions, shapes, stats.mass, stats.frontal_area])
	if not ok:
		print("D3D_SELFTEST errors: ", check.errors)
	get_tree().quit(0 if ok else 1)

func _show_hub() -> void:
	var column := _page("DRAWN EXPEDITION", "Draw it. Build it in 3D. Drive it. Improve it.", "Hub")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(row)
	var design3d: Dictionary = SaveStore.data.design3d
	var stats3d := Design3D.stats(design3d, geometry)
	var cards := [
		["3D GARAGE", "%s  •  %.0f kg  •  %.1f kW\n\nDraw side profiles, give them width, choose solid, hollow, open-top or panel construction, add wheels and an engine, then test the result on the 3D proving ground.\n\nYour vehicle carries forward. Every saved version stays in its history." % [design3d.name, stats3d.mass, stats3d.power / 1000.0], "OPEN 3D GARAGE", _show_garage],
		["2D CAMPAIGN (classic)", "The original five-mission side-view campaign: race, supply delivery, roadside collection, mountain expedition and the combined expedition.\n\nIt stays playable while the missions are rebuilt in 3D.", "OPEN CAMPAIGN MAP", _show_map],
	]
	for card_data in cards:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(card)
		var body := VBoxContainer.new()
		body.add_theme_constant_override("separation", 14)
		card.add_child(body)
		body.add_child(LabStyle.label(card_data[0], 28))
		var text := LabStyle.paragraph(card_data[1])
		text.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(text)
		body.add_child(LabStyle.button(card_data[2], card_data[3]))
	column.add_child(LabStyle.paragraph("The 3D garage started from your 2D campaign vehicle. From now on the two are edited separately."))

func _show_garage() -> void:
	_clear()
	var garage := Garage.new()
	garage.setup(SaveStore.data.design3d, geometry)
	garage.back_requested.connect(_show_hub)
	garage.drive_requested.connect(_show_ground)
	garage.tunnel_requested.connect(func(design): _show_tunnel3d(design))
	garage.history_requested.connect(func(_design): _show_history3d())
	add_child(garage)
	screen = garage

func _show_ground(design: Dictionary) -> void:
	_clear()
	var ground := ProvingGround.new()
	ground.design = Design3D.clone(design)
	ground.cache = geometry
	ground.leave_requested.connect(func(): call_deferred("_show_garage"))
	ground.milestone.connect(func(result: Dictionary):
		SaveStore.add_snapshot3d(result.label, design, Design3D.stats(design, geometry), result))
	add_child(ground)
	screen = ground

func _show_tunnel3d(design: Dictionary) -> void:
	var stats := Design3D.stats(design, geometry)
	var column := _page("WIND TUNNEL", "%s  /  frontal area is calculated from the 3D geometry; drag uses an estimated Cd" % design.name)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 20)
	column.add_child(row)
	var view := Tunnel3D.new()
	view.grid = stats.frontal_grid
	view.design = design
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.custom_minimum_size = Vector2(560, 300)
	row.add_child(view)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 430
	row.add_child(panel)
	var info := VBoxContainer.new()
	panel.add_child(info)
	var features: Dictionary = stats.cd_features
	info.add_child(LabStyle.label("Frontal area  %.2f m²  (calculated)" % stats.frontal_area, 19))
	info.add_child(LabStyle.label("Cd  %.2f  (estimate)" % stats.cd, 19))
	info.add_child(LabStyle.paragraph("Cd = 0.95 − 0.30 × nose slope − 0.20 × tail taper + 0.12 × underbody gap, kept within 0.30–1.40.\nNose slope %.2f  •  tail taper %.2f  •  underbody gap %.2f m" % [features.nose_slope, features.tail_taper, features.underbody_gap]))
	var table := "Speed        Drag         Power to hold speed\n"
	for kmh in [30.0, 60.0, 90.0, 120.0]:
		var v: float = kmh / 3.6
		var drag: float = 0.5 * VehicleForces.AIR_DENSITY * stats.cd * stats.frontal_area * v * v
		var hold: float = VehicleForces.resistance_at_speed(v, stats.mass, stats.cd, stats.frontal_area) * v
		table += "%3.0f km/h    %5.0f N      %5.1f kW\n" % [kmh, drag, hold / 1000.0]
	info.add_child(LabStyle.label(table, 16))
	info.add_child(LabStyle.label("Estimated top speed  %.0f km/h" % (stats.top_speed * 3.6), 19))
	var previous: Dictionary = SaveStore.data.get("aero3d", {})
	if not previous.is_empty() and previous.get("name") == design.name:
		info.add_child(LabStyle.paragraph("Last measurement: frontal %.2f m², Cd %.2f, top speed %.0f km/h" % [previous.frontal_area, previous.cd, previous.top_speed * 3.6]))
	SaveStore.data["aero3d"] = {"name": design.name, "frontal_area": stats.frontal_area, "cd": stats.cd, "top_speed": stats.top_speed}
	SaveStore.save()
	info.add_child(LabStyle.paragraph("Lift and downforce are not modelled yet. No airflow is simulated; the Cd is a rough estimate from the side silhouette."))
	column.add_child(LabStyle.button("Back to garage", _show_garage))

func _show_history3d() -> void:
	var column := _page("VEHICLE HISTORY", "%s  /  every saved version can be reloaded; later versions are kept" % SaveStore.data.design3d.name)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	scroll.add_child(row)
	var entries: Array = SaveStore.data.history3d
	if entries.is_empty():
		column.add_child(LabStyle.paragraph("No saved versions yet. Use Save version in the garage, or finish the proving ground course."))
	for i in entries.size():
		var entry: Dictionary = entries[i]
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(250, 0)
		row.add_child(card)
		var body := VBoxContainer.new()
		card.add_child(body)
		body.add_child(LabStyle.label("v%d" % (i + 1), 24))
		body.add_child(LabStyle.label(str(entry.label), 15))
		var s: Dictionary = entry.stats
		var lines := "%s\n%.0f kg  •  %.1f kW\nCd %.2f  •  frontal %.2f m²\ntop speed ≈ %.0f km/h\n%d parts  •  %d wheel sets" % [str(entry.timestamp).replace("T", " "), s.mass, s.power / 1000.0, s.cd, s.frontal_area, float(s.top_speed) * 3.6, entry.design.components.size(), entry.design.wheels.size()]
		if entry.get("result", {}).has("time"):
			lines += "\nCourse %.1f s, delivered %d" % [entry.result.time, int(entry.result.get("delivered", 0))]
		body.add_child(LabStyle.paragraph(lines))
		body.add_child(LabStyle.button("Load this version", func():
			SaveStore.load_snapshot3d(i)
			_show_garage()))
	column.add_child(LabStyle.button("Back to garage", _show_garage))

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F1:
		developer = not developer
		if screen != null and screen.get_script() == Session:
			screen.developer = developer
		elif screen != null and screen.get_script() == Workshop:
			screen.developer = developer
			screen.refresh_unlocks()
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
	var thumb := VehicleThumb.new()
	thumb.design = design
	thumb.custom_minimum_size = Vector2(180, 90)
	summary_row.add_child(thumb)
	var actions := VBoxContainer.new()
	summary_row.add_child(actions)
	actions.add_child(LabStyle.button("OPEN WORKSHOP", _show_workshop))
	actions.add_child(LabStyle.button("VEHICLE TIMELINE", _show_timeline))
	actions.add_child(LabStyle.button("< MAIN MENU", _show_hub))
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
		contents.add_child(LabStyle.label("%02d  %s" % [index + 1, "OPEN" if unlocked else "LOCKED"], 22))
		var titles := ["THE RACE", "SUPPLY\nDELIVERY", "ROADSIDE\nCOLLECTION", "MOUNTAIN\nEXPEDITION", "COMBINED\nEXPEDITION"]
		contents.add_child(LabStyle.label(titles[index], 20))
		var definition = Missions.get_mission(index + 1)
		var preview := LabStyle.paragraph(definition.summary)
		preview.tooltip_text = definition.briefing
		preview.mouse_filter = Control.MOUSE_FILTER_PASS
		preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		contents.add_child(preview)
		var best: Dictionary = SaveStore.data.best_results.get(str(index + 1), {})
		contents.add_child(LabStyle.label("No recorded finish" if best.is_empty() else "%s · %.2f s" % ["Complete" if best.get("won", false) else "Attempt", best.get("time", 0.0)], 14))
		var prepare := LabStyle.button("Prepare vehicle" if unlocked else "Locked", _prepare_mission.bind(index + 1))
		prepare.disabled = not unlocked
		prepare.tooltip_text = "Complete the previous mission to unlock." if not unlocked else definition.briefing
		contents.add_child(prepare)
	column.add_child(LabStyle.paragraph("Complete each mission to open the next checkpoint. Your vehicle and history carry forward.\nHinges and springs unlock after Supply Delivery; powered hinges are available from Mission 3."))
	if developer:
		column.add_child(LabStyle.label("DEVELOPER MODE • All missions and components unlocked", 16))

## Timeline of the one vehicle: a card per completed-mission snapshot, then the current design.
## Each card shows what changed versus the card before it.
func _show_timeline() -> void:
	var column := _page("VEHICLE TIMELINE", "%s  /  how your invention evolved  /  loading a version keeps every later one" % SaveStore.data.design.name, "Timeline")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	scroll.add_child(row)
	var entries: Array = []
	for snapshot in SaveStore.data.history:
		entries.append({"design": snapshot.design, "title": Missions.get_mission(int(snapshot.get("mission", 1))).title, "result": snapshot.get("result", {}), "lab": snapshot.get("lab_results", {}), "index": entries.size()})
	entries.append({"design": SaveStore.data.design, "title": "Current workshop design", "result": {}, "lab": SaveStore.data.get("lab_results", {}), "index": -1})
	var previous: Dictionary = {}
	for entry in entries:
		var stats: Dictionary = VehicleDesign.stats(entry.design)
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(250, 0)
		row.add_child(card)
		var body := VBoxContainer.new()
		body.add_theme_constant_override("separation", 6)
		card.add_child(body)
		body.add_child(LabStyle.label("v%d" % (entry.index + 1) if entry.index >= 0 else "NOW", 24))
		body.add_child(LabStyle.label(entry.title, 15))
		var thumb := VehicleThumb.new()
		thumb.design = entry.design
		thumb.custom_minimum_size = Vector2(230, 110)
		body.add_child(thumb)
		var lines := PackedStringArray()
		lines.append("Mass %.0f kg%s" % [stats.mass, _delta(stats.mass, previous.get("mass", null), "kg")])
		lines.append("Power %.1f kW  •  Cd %.2f" % [stats.power / 1000.0, stats.get("cd", 0.0)])
		var top: Dictionary = entry.lab.get("top_speed", {}).get("current", {}) if entry.lab.get("top_speed", {}) is Dictionary else {}
		var accel: Dictionary = entry.lab.get("acceleration", {}).get("current", {}) if entry.lab.get("acceleration", {}) is Dictionary else {}
		if not top.is_empty():
			lines.append("Top speed %.1f km/h%s" % [top.get("top_speed", 0.0), _delta(top.get("top_speed", 0.0), previous.get("top", null), "km/h")])
		if not accel.is_empty() and float(accel.get("zero_sixty", -1.0)) > 0.0:
			lines.append("0–60 %.2f s" % accel.zero_sixty)
		var parts := {"shape": 0, "wheel": 0, "hinge": 0, "powered_hinge": 0, "spring": 0}
		for part in entry.design.parts:
			parts[part.kind] = int(parts.get(part.kind, 0)) + 1
		lines.append("%d panels • %d wheels • %d joints" % [parts.shape, parts.wheel, parts.hinge + parts.powered_hinge + parts.spring])
		if not entry.result.is_empty():
			lines.append("Mission time %.1f s • delivered %d" % [float(entry.result.get("time", 0.0)), int(entry.result.get("delivered", 0))])
		body.add_child(LabStyle.paragraph("\n".join(lines)))
		if entry.index >= 0:
			body.add_child(LabStyle.button("Load this version", _load_version.bind(entry.index)))
		previous = {"mass": stats.mass, "top": top.get("top_speed", null) if not top.is_empty() else null}
	column.add_child(LabStyle.button("Back to campaign map", _show_map))

func _delta(value: float, before: Variant, unit: String) -> String:
	if before == null:
		return ""
	var change := value - float(before)
	return "" if absf(change) < 0.05 else "  (%+.1f %s)" % [change, unit]

func _load_version(index: int) -> void:
	SaveStore.load_snapshot(index)
	_show_timeline()

func _prepare_mission(id: int) -> void:
	active_mission = id
	_show_workshop()

func _show_workshop() -> void:
	_clear()
	var workshop := Workshop.new()
	workshop.developer = developer
	workshop.mission_id = active_mission
	workshop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	workshop.setup(SaveStore.data.design)
	workshop.drive_requested.connect(func(design: Dictionary):
		SaveStore.set_design(design)
		_start_drive("race" if active_mission == 1 else "mission"))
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
	tests.add_child(LabStyle.paragraph("Automatic runs after the suspension settles; each ends by itself."))
	tests.add_child(LabStyle.button("Acceleration · 0–60 + 100 m", func(): _start_drive("acceleration")))
	tests.add_child(LabStyle.paragraph(_comparison_text("acceleration")))
	tests.add_child(LabStyle.button("Top speed · sustained run", func(): _start_drive("top_speed")))
	tests.add_child(LabStyle.paragraph(_comparison_text("top_speed")))
	tests.add_child(LabStyle.button("Incline · steepest climb", func(): _start_drive("incline")))
	tests.add_child(LabStyle.paragraph(_comparison_text("incline")))
	tests.add_child(LabStyle.button("Braking · stop from 50 km/h", func(): _start_drive("braking")))
	tests.add_child(LabStyle.paragraph(_comparison_text("braking")))
	column.add_child(LabStyle.button("Back to workshop", _show_workshop))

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
	if mode == "incline":
		return "max grade %.1f %% (%.1f°)" % [result.get("max_grade", 0.0), result.get("max_angle", 0.0)]
	if mode == "braking":
		return "stopped in %s from %.0f km/h" % [_measurement(result.get("stopping_distance", -1.0), "m"), result.get("brake_speed", 0.0)]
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
	session.mission_id = active_mission if mode in ["race", "mission"] else 0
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
	if active_mode in ["race", "mission"]:
		SaveStore.complete_mission(result)
		var title := "MISSION COMPLETE" if result.won else "MISSION INCOMPLETE"
		var text := "%s • %.2f s" % [Missions.get_mission(active_mission).title, result.time]
		if active_mode == "race":
			text += " • Margin %+.2f s" % result.margin
		if result.get("timeout", false):
			text += " • Time limit reached"
		var column := _page(title, text)
		column.add_child(LabStyle.label(SaveStore.data.design.name, 28))
		column.add_child(LabStyle.paragraph("Next checkpoint unlocked." if result.won and active_mission < 5 else "Expedition complete!" if result.won else "Return to the workshop or retry with this vehicle."))
		column.add_child(LabStyle.label("OPTIONAL RATINGS", 20))
		column.add_child(LabStyle.paragraph("Time %.2f s • Delivered %d • Vehicle mass %.1f kg" % [result.time, result.get("delivered", 0), VehicleDesign.stats(SaveStore.data.design).mass]))
		column.add_child(LabStyle.paragraph("Your exact vehicle and this attempt have been saved in Vehicle history."))
		column.add_child(LabStyle.button("Retry mission", func(): _start_drive(active_mode)))
		column.add_child(LabStyle.button("Return to workshop", _show_workshop))
		column.add_child(LabStyle.button("Campaign map", _show_map))
	else:
		SaveStore.record_lab(active_mode, result)
		var column := _page("TEST COMPLETE", _lab_summary(result, active_mode))
		column.add_child(LabStyle.paragraph(_comparison_text(active_mode)))
		column.add_child(LabStyle.button("Repeat run", func(): _start_drive(active_mode)))
		column.add_child(LabStyle.button("Wind tunnel + tests", _show_lab))
		column.add_child(LabStyle.button("Return to workshop", _show_workshop))
