extends Node2D
## Generic mission session, also shared by instrumented laboratory runs.
signal finished(result: Dictionary)
signal leave_requested
signal restart_requested

const Builder = preload("res://vehicle/vehicle_builder.gd")
const Road = preload("res://world/test_road.gd")
const Missions = preload("res://missions/mission_definition.gd")
const Backdrop = preload("res://world/backdrop.gd")
const MECHANISM_KEYS := [[KEY_1, KEY_2], [KEY_3, KEY_4], [KEY_5, KEY_6], [KEY_Q, KEY_E], [KEY_Z, KEY_X]]
var design: Dictionary
var mode := "race"
var mission_id := 1
var mission: RefCounted
var objectives: Dictionary = {}
var developer := false
var rig: Node2D
var rival: Node2D
var road: Node2D
var camera: Camera2D
var hud: Label
var dev_hud: Label
var pause_panel: PanelContainer
var elapsed := 0.0
var start_x := 200.0
var player_time := -1.0
var rival_time := -1.0
var sixty_time := -1.0
var hundred_time := -1.0
var peak_speed := 0.0
var stable_seconds := 0.0
var last_speed := 0.0
var manual_zoom := 1.0
var complete := false
var stepping := 0
var sample_timer := 0.0
var lab_countdown := 1.5
var brake_start_x := -1.0
var brake_speed := 0.0
var max_grade := 0.0
var stalled_seconds := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mission = Missions.get_mission(mission_id if mission_id > 0 else 1)
	if mode == "mission":
		road = mission.create_level()
	else:
		road = Road.new()
		road.flat = mode != "race"
		road.incline = mode == "incline"
	add_child(road)
	rig = Builder.build(design)
	rig.position = road.spawn_position(design, start_x) if mode == "mission" else _road_spawn(design)
	rig.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(rig)
	if mode == "race":
		var opponent := RaceRules.opponent_design()
		rival = Builder.build(opponent)
		rival.position = _road_spawn(opponent)
		rival.modulate = Color(0.6, 0.75, 1.0, 0.55)
		rival.z_index = -1
		rival.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(rival)
		for player_body in rig.bodies + rig.wheels:
			for rival_body in rival.bodies + rival.wheels:
				player_body.add_collision_exception_with(rival_body)
	camera = Camera2D.new()
	camera.position = rig.position + Vector2(120, -70)
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 4.0
	add_child(camera)
	var backdrop := Backdrop.new()
	backdrop.camera = camera
	backdrop.theme_name = "mountain" if mode == "mission" and mission_id in [4, 5] else "plains"
	add_child(backdrop)
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = LabStyle.theme()
	layer.add_child(root)
	var top := PanelContainer.new()
	top.position = Vector2(22, 18)
	root.add_child(top)
	var column := VBoxContainer.new()
	top.add_child(column)
	hud = LabStyle.label("Settling suspension…", 22)
	column.add_child(hud)
	column.add_child(LabStyle.label("A/D or arrows  throttle   •   Space  brake   •   R  restart   •   Esc  pause   •   wheel  zoom", 14))
	dev_hud = LabStyle.label("", 14)
	column.add_child(dev_hud)
	pause_panel = PanelContainer.new()
	pause_panel.position = Vector2(470, 210)
	pause_panel.custom_minimum_size = Vector2(400, 240)
	pause_panel.visible = false
	root.add_child(pause_panel)
	var menu := VBoxContainer.new()
	pause_panel.add_child(menu)
	menu.add_child(LabStyle.label("DRIVE PAUSED", 26))
	menu.add_child(LabStyle.button("Resume", _resume))
	menu.add_child(LabStyle.button("Restart", _restart))
	menu.add_child(LabStyle.button("End attempt / workshop" if mission_id == 5 else "Back to workshop", _leave))
	queue_redraw()

func _road_spawn(vehicle: Dictionary) -> Vector2:
	var bounds: Rect2 = VehicleDesign.stats(vehicle).bounds
	var ground: float = road.height_at(start_x)
	for sample in range(41):
		ground = minf(ground, road.height_at(start_x + lerpf(bounds.position.x, bounds.end.x, float(sample) / 40.0) * Units.SCALE))
	return Vector2(start_x, ground - bounds.end.y * Units.SCALE - 2.0)

func _bottom(vehicle: Dictionary) -> float:
	var bottom := -INF
	for part in vehicle.parts:
		if part.kind == "shape":
			for point in VehicleDesign.polygon(part):
				bottom = maxf(bottom, point.y)
		elif part.kind == "wheel":
			bottom = maxf(bottom, float(part.position[1]) + float(part.radius))
	return bottom

func _physics_process(delta: float) -> void:
	if stepping > 0:
		stepping -= 1
		if stepping == 0:
			get_tree().paused = true
	if get_tree().paused or complete:
		return
	if lab_countdown > 0.0:
		lab_countdown -= delta
		rig.set_controls(0.0, 1.0)
		if rival != null:
			rival.set_controls(0.0, 1.0)
		hud.text = "%s • starting in %.1f" % [_mode_title(), maxf(lab_countdown, 0.0)]
		return
	elapsed += delta
	var throttle := 1.0 if mode in ["acceleration", "top_speed", "incline"] else _input_throttle()
	var brake := 1.0 if Input.is_physical_key_pressed(KEY_SPACE) else 0.0
	if mode == "braking":
		throttle = 0.0 if brake_start_x >= 0.0 else 1.0
		brake = 1.0 if brake_start_x >= 0.0 else 0.0
	rig.set_controls(throttle, brake)
	for pair in MECHANISM_KEYS.size():
		rig.set_mechanism_input(pair, float(Input.is_physical_key_pressed(MECHANISM_KEYS[pair][1])) - float(Input.is_physical_key_pressed(MECHANISM_KEYS[pair][0])))
	if rival != null:
		rival.set_controls(1.0, 0.0)
	var speed: float = absf(rig.velocity_mps().x)
	var distance: float = maxf(0.0, (rig.chassis.global_position.x - start_x) / Units.SCALE)
	peak_speed = maxf(peak_speed, speed * 3.6)
	if sixty_time < 0.0 and speed * 3.6 >= 60.0:
		sixty_time = elapsed
	if hundred_time < 0.0 and distance >= 100.0:
		hundred_time = elapsed
	if mode == "race":
		if player_time < 0.0 and distance >= RaceRules.LENGTH_METRES:
			player_time = elapsed
		if rival_time < 0.0 and (rival.chassis.global_position.x - start_x) / Units.SCALE >= RaceRules.LENGTH_METRES:
			rival_time = elapsed
		if player_time >= 0.0 and rival_time >= 0.0:
			var result := RaceRules.result(player_time, rival_time)
			result["top_speed"] = peak_speed
			result["zero_sixty"] = sixty_time
			_finish(result)
		elif elapsed > 180.0:
			# A completed timeout is a recorded failed attempt; no invented finish time.
			_finish({"mission": 1, "won": false, "time": elapsed, "margin": 0.0, "timeout": true})
	elif mode == "mission":
		road.update_progress(rig.chassis.global_position.x, elapsed)
		objectives = mission.evaluate(road, elapsed)
		if objectives.get("complete", false) or objectives.get("failed", false):
			var result := objectives.duplicate(true)
			result.merge({"mission": mission_id, "won": objectives.get("complete", false), "time": elapsed, "vehicle_mass": rig.stats.mass, "top_speed": peak_speed, "timeout": elapsed >= road.time_limit}, true)
			_finish(result)
	elif mode == "braking":
		if brake_start_x < 0.0 and speed * 3.6 >= 50.0:
			brake_start_x = rig.chassis.global_position.x
			brake_speed = speed * 3.6
		if brake_start_x >= 0.0 and speed < 0.2:
			_finish({"mode": mode, "time": elapsed, "stopping_distance": (rig.chassis.global_position.x - brake_start_x) / Units.SCALE, "brake_speed": brake_speed})
		elif elapsed >= 60.0:
			_finish({"mode": mode, "time": elapsed, "stopping_distance": -1.0, "brake_speed": brake_speed})
	elif mode == "incline":
		var d := maxf(0.0, (rig.chassis.global_position.x - 700.0) / Units.SCALE)
		if rig.velocity_mps().x > 0.3:
			max_grade = maxf(max_grade, 0.002 * d)
			stalled_seconds = 0.0
		else:
			stalled_seconds += delta
		if (elapsed > 3.0 and stalled_seconds >= 2.0) or elapsed >= 90.0:
			_finish({"mode": mode, "time": elapsed, "max_grade": max_grade * 100.0, "max_angle": rad_to_deg(atan(max_grade))})
	else:
		sample_timer += delta
		if sample_timer >= 1.0:
			stable_seconds = stable_seconds + sample_timer if absf(speed - last_speed) < 0.04 and speed > 1.0 else 0.0
			last_speed = speed
			sample_timer = 0.0
		if (mode == "acceleration" and hundred_time > 0.0 and sixty_time > 0.0) or (mode == "top_speed" and stable_seconds >= 5.0) or elapsed >= 90.0:
			_finish({"mode": mode, "time": elapsed, "zero_sixty": sixty_time, "hundred_metres": hundred_time, "top_speed": peak_speed, "converged": stable_seconds >= 5.0})
	_update_hud(speed, distance)

func _input_throttle() -> float:
	var positive := Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)
	var negative := Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)
	return float(positive) - float(negative)

func _process(delta: float) -> void:
	if rig == null:
		return
	var speed: float = rig.velocity_mps().x
	var viewport_size := get_viewport_rect().size
	var bounds: Rect2 = rig.bounds_metres()
	if mode == "mission":
		for object in road.objects:
			if is_instance_valid(object) and object.global_position.distance_to(rig.chassis.global_position) < 12.0 * Units.SCALE:
				var relative: Vector2 = (object.global_position - rig.chassis.global_position) / Units.SCALE
				bounds = bounds.expand(relative - Vector2.ONE).expand(relative + Vector2.ONE)
	var desired := minf(1.35, minf(viewport_size.x / (bounds.size.x * Units.SCALE + 550.0 + absf(speed) * 8.0), viewport_size.y / (bounds.size.y * Units.SCALE + 310.0)))
	var zoom_value := clampf(desired * manual_zoom, 0.03, 2.5)
	camera.zoom = camera.zoom.lerp(Vector2.ONE * zoom_value, minf(delta * 3.0, 1.0))
	var lookahead := Vector2(clampf(speed * 6.0, -300, 500), -90)
	lookahead.x = clampf(lookahead.x, -viewport_size.x / zoom_value * 0.15, viewport_size.x / zoom_value * 0.15)
	camera.position = rig.chassis.global_position + bounds.get_center() * Units.SCALE + lookahead
	dev_hud.visible = developer
	if developer:
		dev_hud.text = "DEV • P pause / O step • [ ] time x%.2f • COM + velocity + collision shapes" % Engine.time_scale
	queue_redraw()

func _update_hud(speed: float, distance: float) -> void:
	var rival_info := ""
	if rival != null:
		var gap: float = (rig.chassis.global_position.x - rival.chassis.global_position.x) / Units.SCALE
		rival_info = "  |  You lead by %.1f m" % gap if gap >= 0.0 else "  |  Rival ahead by %.1f m" % -gap
	hud.text = "%s  •  %.1f km/h  |  %.0f m  |  %.2f s  |  %.1f kW%s" % [_mode_title(), speed * 3.6, distance, elapsed, rig.power_use / 1000.0, rival_info]
	if mode == "mission":
		for line in objectives.get("checklist", []):
			hud.text += "\n" + str(line)
	var mechanism_text: String = rig.mechanism_hud()
	if not mechanism_text.is_empty():
		hud.text += "\n" + mechanism_text

func _mode_title() -> String:
	if mode == "mission":
		return mission.title
	return {"race": "THE RACE · 800 m", "acceleration": "ACCELERATION · automatic throttle", "top_speed": "TOP SPEED · automatic throttle", "incline": "INCLINE · grade rises 0.2 % per metre", "braking": "BRAKING · full stop from 50 km/h"}.get(mode, mode)

func _finish(result: Dictionary) -> void:
	if complete:
		return
	complete = true
	get_tree().paused = false
	Engine.time_scale = 1.0
	finished.emit(result)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			manual_zoom *= 1.1
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			manual_zoom /= 1.1
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_ESCAPE:
			pause_panel.visible = not pause_panel.visible
			get_tree().paused = pause_panel.visible
		KEY_R:
			_restart()
		KEY_P:
			if developer:
				get_tree().paused = not get_tree().paused
		KEY_O:
			if developer and get_tree().paused:
				stepping = 2
				get_tree().paused = false
		KEY_BRACKETLEFT:
			if developer:
				Engine.time_scale = maxf(0.125, Engine.time_scale * 0.5)
		KEY_BRACKETRIGHT:
			if developer:
				Engine.time_scale = minf(4.0, Engine.time_scale * 2.0)

func _resume() -> void:
	pause_panel.hide()
	get_tree().paused = false

func _restart() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	restart_requested.emit()

func _leave() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	if mode == "mission" and mission_id == 5 and not complete:
		var result: Dictionary = mission.evaluate(road, elapsed)
		result.merge({"mission": 5, "won": false, "complete": false, "time": elapsed, "abandoned": true}, true)
		_finish(result)
		return
	leave_requested.emit()

func _draw() -> void:
	var start := Vector2(start_x, 420)
	draw_line(start, start + Vector2(0, -190), Color("58d6d3"), 4)
	draw_string(ThemeDB.fallback_font, start + Vector2(10, -150), "START", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("58d6d3"))
	var finish_x := start_x + RaceRules.LENGTH_METRES * Units.SCALE
	if mode == "race" and road != null:
		var finish := Vector2(finish_x, road.height_at(finish_x))
		draw_line(finish, finish + Vector2(0, -250), Color("f3c779"), 6)
		draw_string(ThemeDB.fallback_font, finish + Vector2(10, -190), "FINISH · 800 m", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color("f3c779"))
	if not developer or rig == null:
		return
	var body: RigidBody2D = rig.chassis
	var com: Vector2 = body.to_global(body.center_of_mass)
	draw_circle(com, 7.0, Color("ffdb7c"))
	draw_line(com, com + body.linear_velocity * 0.25, Color("6cffad"), 3.0)
	for item in rig.get_children():
		if item is RigidBody2D:
			for shape in item.get_children():
				if shape is CollisionPolygon2D:
					var points := PackedVector2Array()
					for point in shape.polygon:
						points.append(shape.to_global(point))
					if not points.is_empty():
						points.append(points[0])
						draw_polyline(points, Color("ff8f70"), 1.5)
				elif shape is CollisionShape2D and shape.shape is CircleShape2D:
					draw_arc(shape.global_position, shape.shape.radius, 0, TAU, 40, Color("ff8f70"), 1.5)
