extends SceneTree
## Visual capture tool (not part of npm test). Run windowed:
##   node tools/run-godot.js --path . -s res://tests/capture.gd -- <out_dir> [mode]
## Saves PNGs of map, workshop, lab and a race drive with throttle held.

var out_dir := "user://captures"
var app: Node

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()

func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("captured ", name)

func _wait(seconds: float) -> void:
	await create_timer(seconds, true, true).timeout

func _key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _run() -> void:
	app = load("res://ui/main.tscn").instantiate()
	root.add_child(app)
	await _wait(0.5)
	var main: Node = app if app.has_method("_show_map") else app.find_child("*", true, false)
	var mode: String = OS.get_cmdline_user_args()[1] if OS.get_cmdline_user_args().size() > 1 else "core"
	if mode == "draw":
		await _draw_session(main)
		quit(0)
		return
	if mode == "lab":
		for test in ["incline", "braking"]:
			main._start_drive(test)
			await _wait(12.0)
			await _shot("lab_%s_run" % test)
			for _i in 60:
				if main.screen != null and main.screen.get_script() != main.Session:
					break
				await _wait(1.0)
			await _shot("lab_%s_result" % test)
		main._show_lab()
		await _wait(0.5)
		await _shot("lab_panel")
		main._show_timeline()
		await _wait(0.5)
		await _shot("timeline")
		quit(0)
		return
	if mode == "3d":
		await _session_3d(main)
		quit(0)
		return
	if mode == "missions":
		await _missions(main)
		quit(0)
		return
	await _shot("01_map")
	main._show_workshop()
	await _wait(0.5)
	await _shot("02_workshop")
	main._show_lab()
	await _wait(0.5)
	await _shot("03_lab")
	main._start_drive("race")
	await _wait(1.0)
	await _shot("04_race_start")
	_key(KEY_D, true)
	await _wait(4.0)
	await _shot("05_race_4s")
	await _wait(8.0)
	await _shot("06_race_12s")
	await _wait(30.0)
	await _shot("07_race_42s")
	_key(KEY_D, false)
	quit(0)

func _mouse(canvas: Control, world_point: Vector2, kind: String) -> void:
	var p: Vector2 = canvas._screen(world_point)
	var ev: InputEvent
	if kind == "move":
		ev = InputEventMouseMotion.new()
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = kind == "down"
	ev.position = p
	ev.global_position = canvas.get_global_transform() * p
	canvas._gui_input(ev)

## Freehand-draw a concave scoop on the nose with real mouse events, erase a notch, then drive.
func _draw_session(main: Node) -> void:
	main._show_workshop()
	await _wait(0.5)
	var workshop: Node = main.screen
	var canvas: Control = workshop.canvas
	canvas.set_tool("draw")
	# U-shaped scoop outline (metres, y down) overlapping the front of the 4 m cart.
	var outline: Array[Vector2] = [Vector2(1.8, -0.2), Vector2(3.6, -0.2), Vector2(3.6, -1.2), Vector2(3.4, -1.2), Vector2(3.4, -0.4), Vector2(2.4, -0.4), Vector2(2.4, -1.2), Vector2(1.8, -1.2)]
	_mouse(canvas, outline[0], "down")
	for i in range(1, outline.size() + 1):
		var a: Vector2 = outline[i - 1]
		var b: Vector2 = outline[i % outline.size()]
		for s in 8:
			_mouse(canvas, a.lerp(b, float(s + 1) / 8.0), "move")
	_mouse(canvas, outline[0], "up")
	await _wait(0.3)
	canvas.set_tool("erase")
	_mouse(canvas, Vector2(-1.0, -0.7), "down")
	_mouse(canvas, Vector2(-0.6, -0.7), "move")
	_mouse(canvas, Vector2(-0.6, -0.7), "up")
	await _wait(0.3)
	canvas.fit_vehicle()
	await _wait(0.3)
	await _shot("draw_workshop")
	print("valid=", VehicleDesign.validate(canvas.design).valid, " parts=", canvas.design.parts.size())
	root.get_node("SaveStore").set_design(canvas.design)
	main.active_mission = 3
	main._start_drive("mission")
	_key(KEY_D, true)
	await _wait(6.0)
	await _shot("draw_drive")
	_key(KEY_D, false)

## Visit Missions 2-5 with developer unlocks: start frame, then a throttle run.
func _missions(main: Node) -> void:
	main.developer = true
	main._show_map()
	await _wait(0.3)
	await _shot("m_map")
	for id in range(2, 6):
		main.active_mission = id
		main._start_drive("mission")
		await _wait(1.2)
		await _shot("m%d_start" % id)
		var session: Node = main.screen
		if session.camera != null:
			session.manual_zoom = 0.35
		await _wait(1.0)
		await _shot("m%d_overview" % id)
		session.manual_zoom = 1.0
		_key(KEY_D, true)
		await _wait(7.0)
		await _shot("m%d_drive" % id)
		_key(KEY_D, false)
		await _wait(0.2)

func _canvas_mouse(canvas: Control, world_point: Vector2, kind: String) -> void:
	var p: Vector2 = canvas.to_screen(world_point)
	var ev: InputEvent
	if kind == "move":
		ev = InputEventMouseMotion.new()
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = kind == "down"
	ev.position = p
	canvas._gui_input(ev)

## 3D garage: hub, draw an open-top cargo box on the starter with real mouse events,
## top view, wind tunnel, then the proving ground (drive, drop cargo, object field).
func _session_3d(main: Node) -> void:
	await _shot("3d_01_hub")
	main._show_garage()
	await _wait(0.8)
	await _shot("3d_02_garage")
	var garage: Node = main.screen
	var canvas: Control = garage.canvas
	garage._set_tool("draw")
	var outline: Array[Vector2] = [Vector2(-1.6, 0.5), Vector2(0.6, 0.5), Vector2(0.6, 1.3), Vector2(-1.6, 1.3)]
	_canvas_mouse(canvas, outline[0], "down")
	for i in range(1, outline.size() + 1):
		var a: Vector2 = outline[i - 1]
		var b: Vector2 = outline[i % outline.size()]
		for s in 10:
			_canvas_mouse(canvas, a.lerp(b, float(s + 1) / 10.0), "move")
	_canvas_mouse(canvas, outline[0], "up")
	await _wait(0.3)
	var part: Dictionary = canvas._component(canvas.selection.id)
	print("drew part ", part.get("id"), " points=", part.get("outer", []).size())
	garage._apply(part, "construction", "open", "Construction")
	garage._apply(part, "material", "Steel", "Material")
	garage._apply(part, "color", "d9822bff", "Colour")
	garage._apply(part, "width", 1.5, "Width")
	await _wait(0.5)
	await _shot("3d_03_garage_drawn")
	garage._set_view("top")
	await _wait(0.3)
	await _shot("3d_04_top")
	garage._set_view("front")
	await _wait(0.3)
	await _shot("3d_05_front")
	print("valid=", garage.validation.valid, " ", garage.validation.errors)
	main._show_tunnel3d(root.get_node("SaveStore").data.design3d)
	await _wait(0.5)
	await _shot("3d_06_tunnel")
	main._show_ground(root.get_node("SaveStore").data.design3d)
	await _wait(1.5)
	await _shot("3d_07_ground_start")
	_key(KEY_W, true)
	await _wait(5.0)
	await _shot("3d_08_driving")
	_key(KEY_W, false)
	_key(KEY_SPACE, true)
	await _wait(3.0)
	_key(KEY_SPACE, false)
	var ground: Node = main.screen
	ground.drop_cargo()
	await _wait(2.5)
	ground.camera_mode = 1
	await _wait(1.0)
	await _shot("3d_09_cargo_side")
	ground.camera_mode = 0
	ground.vehicle.place(Vector3(55.0, 0.0, 0.0))
	await _wait(0.5)
	_key(KEY_W, true)
	await _wait(3.5)
	await _shot("3d_10_object_field")
	_key(KEY_W, false)
	ground.vehicle.place(Vector3(395.0, 0.0, 0.0))
	_key(KEY_W, true)
	await _wait(4.0)
	await _shot("3d_11_hill")
	_key(KEY_W, false)
