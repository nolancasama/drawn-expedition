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
