extends SceneTree
## Deterministic headless integration checks. Invoke through `npm test`.

const Model = preload("res://vehicle/vehicle_design.gd")
const Builder = preload("res://vehicle/vehicle_builder.gd")
const Store = preload("res://vehicle/save_store.gd")
const SCALE := 50.0
const TICKS := 120
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func report(label: String, passed: bool, detail: String = "") -> void:
	checks += 1
	if not passed:
		failures += 1
	print("%s %s%s" % ["PASS" if passed else "FAIL", label, " — " + detail if not detail.is_empty() else ""])

func _run() -> void:
	Engine.physics_ticks_per_second = TICKS
	Engine.max_physics_steps_per_frame = 64
	Engine.time_scale = 1.0
	var design := Model.starter()
	var encoded := JSON.stringify(design, "", true, true)
	var decoded: Dictionary = JSON.parse_string(encoded)
	report("JSON round-trip preserves every design field", JSON.stringify(decoded, "", true, true) == encoded and Model.validate(decoded).valid)
	var before := Model.stats(design)
	var changed := Model.clone(design)
	changed.parts.append({"kind": "shape", "points": [[1.5, -0.7], [3.0, -0.7], [3.0, 0.3], [1.5, 0.3]], "material": "Steel"})
	var after := Model.stats(changed)
	report("Adding a part increases mass and shifts COM", after.mass > before.mass and after.com.x > before.com.x + 0.1 and after.inertia > before.inertia)
	await _test_scoop()
	await _test_acceleration()
	await _test_bumps()
	await _test_ccd()
	_test_persistence()
	print("%d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _new_world() -> Node2D:
	var world := Node2D.new()
	root.add_child(world)
	return world

func _rectangle(parent: Node, center: Vector2, size: Vector2) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.position = center * SCALE
	body.collision_layer = 1
	body.collision_mask = 2
	var shape := RectangleShape2D.new()
	shape.size = size * SCALE
	var collider := CollisionShape2D.new()
	collider.shape = shape
	body.add_child(collider)
	var material := PhysicsMaterial.new()
	material.friction = 1.0
	material.bounce = 0.0
	body.physics_material_override = material
	parent.add_child(body)
	return body

func _dispose(world: Node) -> void:
	world.queue_free()
	await process_frame
	await physics_frame

func _test_scoop() -> void:
	var shape := {"kind": "shape", "points": [[-2.0, 0.0], [-1.5, 0.0], [-1.5, 2.5], [1.5, 2.5], [1.5, 0.0], [2.0, 0.0], [2.0, 3.0], [-2.0, 3.0]], "material": "Wood"}
	var poly := Model.polygon(shape)
	var pieces := Geometry2D.decompose_polygon_in_convex(poly)
	var area := 0.0
	for convex in pieces:
		area += absf(Model.signed_area(convex))
	var world := _new_world()
	var rig := Builder.build({"name": "Scoop fixture", "color": "44aacaff", "parts": [shape]})
	rig.chassis.freeze = true
	world.add_child(rig)
	var ball := RigidBody2D.new()
	ball.mass = 1.0
	ball.position = Vector2(0.0, 0.5) * SCALE
	ball.collision_layer = 1
	ball.collision_mask = 2
	ball.continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
	var circle := CircleShape2D.new()
	circle.radius = 0.2 * SCALE
	var collider := CollisionShape2D.new()
	collider.shape = circle
	ball.add_child(collider)
	world.add_child(ball)
	for _tick in range(TICKS * 3):
		await physics_frame
	var position := ball.position / SCALE
	var retained := absf(position.x) < 1.3 and position.y > 1.8 and position.y < 2.6 and ball.linear_velocity.length() / SCALE < 0.4
	report("Convex decomposition retains U scoop; dropped ball rests inside", pieces.size() > 1 and absf(area - absf(Model.signed_area(poly))) < 0.001 and retained, "ball (%.2f, %.2f) m; %d convex pieces" % [position.x, position.y, pieces.size()])
	await _dispose(world)

func _test_acceleration() -> void:
	var world := _new_world()
	_rectangle(world, Vector2(1500.0, 6.0), Vector2(4000.0, 4.0))
	var light_design := Model.starter()
	light_design.parts[3].max_power = 80000.0
	light_design.parts[3].max_torque = 500.0
	var heavy_design := Model.clone(light_design)
	heavy_design.parts[3].mass += 600.0
	var light := Builder.build(light_design)
	var heavy := Builder.build(heavy_design)
	light.position = Vector2(0.0, 2.7) * SCALE
	heavy.position = Vector2(0.0, 2.7) * SCALE
	world.add_child(light)
	world.add_child(heavy)
	# Settle the same tyres onto the same road before timing.
	for _tick in range(TICKS):
		await physics_frame
	light.set_controls(1.0, 0.0)
	heavy.set_controls(1.0, 0.0)
	var light_time := -1.0
	var heavy_time := -1.0
	for tick in range(TICKS * 60):
		await physics_frame
		if light_time < 0.0 and light.velocity_mps().x >= 60.0 / 3.6:
			light_time = float(tick + 1) / TICKS
		if heavy_time < 0.0 and heavy.velocity_mps().x >= 60.0 / 3.6:
			heavy_time = float(tick + 1) / TICKS
		if light_time > 0.0 and heavy_time > 0.0:
			break
	report("Different vehicle mass gives different simulated 0–60 times", light_time > 0.0 and heavy_time > light_time + 0.1, "light %.2f s, heavy %.2f s" % [light_time, heavy_time])
	await _dispose(world)

func _test_bumps() -> void:
	var world := _new_world()
	_rectangle(world, Vector2(300.0, 6.0), Vector2(800.0, 4.0))
	for i in range(35):
		var bump := _rectangle(world, Vector2(6.0 + float(i) * 4.0, 3.97), Vector2(0.65, 0.16))
		bump.rotation = 0.08 if i % 2 == 0 else -0.08
	var rig := Builder.build(Model.starter())
	rig.position = Vector2(0.0, 2.7) * SCALE
	world.add_child(rig)
	rig.set_controls(1.0, 0.0)
	var stable := true
	var max_attachment_error := 0.0
	var max_angle := 0.0
	var max_speed := 0.0
	var min_chassis_y := INF
	for _tick in range(TICKS * 10):
		await physics_frame
		max_angle = maxf(max_angle, absf(rig.chassis.rotation))
		max_speed = maxf(max_speed, rig.velocity_mps().length())
		min_chassis_y = minf(min_chassis_y, rig.chassis.global_position.y / SCALE)
		if not rig.chassis.position.is_finite() or absf(rig.chassis.rotation) > 1.2 or rig.velocity_mps().length() > 100.0:
			stable = false
		for i in rig.wheels.size():
			var mount := rig.chassis.to_global(Model.point(rig.wheel_parts[i].position) * SCALE)
			var attachment_error := rig.wheels[i].global_position.distance_to(mount) / SCALE
			max_attachment_error = maxf(max_attachment_error, attachment_error)
			if attachment_error > 0.8:
				stable = false
	report("Wheels attached and chassis stable after 10 s over bumps", stable and rig.chassis.position.x > 4.0 * SCALE, "axle %.3f m, angle %.3f rad, speed %.3f m/s, min y %.3f m, progress %.3f m" % [max_attachment_error, max_angle, max_speed, min_chassis_y, rig.chassis.position.x / SCALE])
	await _dispose(world)

func _test_ccd() -> void:
	var world := _new_world()
	_rectangle(world, Vector2(5.0, 0.0), Vector2(0.1, 8.0))
	var box := RigidBody2D.new()
	box.mass = 50.0
	box.gravity_scale = 0.0
	box.linear_damp = 0.0
	box.collision_layer = 2
	box.collision_mask = 1
	box.continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2.ONE * 0.3 * SCALE
	var collider := CollisionShape2D.new()
	collider.shape = rectangle
	box.add_child(collider)
	world.add_child(box)
	box.linear_velocity = Vector2(40.0, 0.0) * SCALE
	for _tick in range(TICKS):
		await physics_frame
	report("CCD stops a 0.3 m box at 40 m/s at a 0.1 m wall", box.position.x < 5.0 * SCALE and box.position.x > 4.0 * SCALE and absf(box.linear_velocity.x) < SCALE, "box x %.3f m, vx %.3f m/s" % [box.position.x / SCALE, box.linear_velocity.x / SCALE])
	await _dispose(world)

func _test_persistence() -> void:
	var path := "user://phase_a_test_save.json"
	var first := Store.new()
	first.data = first._default()
	first.data.design.name = "Round-trip Ω cart"
	first.data.design.parts[0].points[0][0] = -2.123456789012345
	var expected := JSON.stringify(first.data.design, "", true, true)
	var saved: bool = first.save(path)
	var second := Store.new()
	var loaded: bool = second.load_save(path)
	var matches := saved and loaded and JSON.stringify(second.data.design, "", true, true) == expected
	# In-progress disconnected editor drafts must survive restarting too.
	first.data.design.parts[3].position = [9.0, 0.0]
	var draft_expected := JSON.stringify(first.data.design, "", true, true)
	var draft_saved: bool = first.save(path)
	var draft_loaded: bool = second.load_save(path)
	report("Save/load reproduces identical design, including invalid drafts", matches and draft_saved and draft_loaded and JSON.stringify(second.data.design, "", true, true) == draft_expected)
	first.free()
	second.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
