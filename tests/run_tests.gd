extends SceneTree
## Deterministic headless integration checks. Invoke through `npm test`.

const Model = preload("res://vehicle/vehicle_design.gd")
const Builder = preload("res://vehicle/vehicle_builder.gd")
const Store = preload("res://vehicle/save_store.gd")
const Cargo = preload("res://world/cargo_object.gd")
const Zone = preload("res://world/cargo_zone.gd")
const Missions = preload("res://missions/mission_definition.gd")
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
	await _test_hinge()
	await _test_motor()
	await _test_cargo_driving()
	await _test_zone()
	await _test_missions()
	_test_persistence()
	_test_campaign()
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
	# Comparison rigs share the same road, as the ghost rival does in the race.
	for light_body in light.bodies + light.wheels:
		for heavy_body in heavy.bodies + heavy.wheels:
			light_body.add_collision_exception_with(heavy_body)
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
	first.data.design.parts.append({"kind": "shape", "points": [[2, -0.4], [4, -0.4], [4, -0.1], [2, -0.1]], "material": "Wood"})
	first.data.design.parts.append({"kind": "powered_hinge", "shape_a": 0, "shape_b": 4, "position": [2, -0.25], "key_pair": 3, "max_torque": 900, "angular_speed": 0.7, "limits_enabled": true, "lower_angle": -1.0, "upper_angle": 0.5})
	first.data.design.parts.append({"kind": "spring", "shape_a": 0, "shape_b": 4, "position": [1.9, -0.5], "end": [3, -0.25], "stiffness": 1200, "damping": 150, "rest_length": 1.2})
	var expected := JSON.stringify(JSON.parse_string(JSON.stringify(first.data.design, "", true, true)), "", true, true)
	var saved: bool = first.save(path)
	var second := Store.new()
	var loaded: bool = second.load_save(path)
	var matches := saved and loaded and JSON.stringify(second.data.design, "", true, true) == expected
	# In-progress disconnected editor drafts must survive restarting too.
	first.data.design.parts[3].position = [9.0, 0.0]
	var draft_expected := JSON.stringify(JSON.parse_string(JSON.stringify(first.data.design, "", true, true)), "", true, true)
	var draft_saved: bool = first.save(path)
	var draft_loaded: bool = second.load_save(path)
	report("Save/load reproduces identical design, including invalid drafts", matches and draft_saved and draft_loaded and JSON.stringify(second.data.design, "", true, true) == draft_expected)
	first.free()
	second.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _arm_design(powered: bool = false, torque: float = 3000.0) -> Dictionary:
	var design := Model.starter()
	design.parts.append({"kind": "shape", "points": [[2.0, -0.4], [4.0, -0.4], [4.0, -0.1], [2.0, -0.1]], "material": "Wood"})
	design.parts.append({"kind": "powered_hinge" if powered else "hinge", "position": [2.0, -0.25], "shape_a": 0, "shape_b": 4, "key_pair": 0, "max_torque": torque, "angular_speed": 0.5, "limits_enabled": false})
	return design

func _test_hinge() -> void:
	var world := _new_world()
	_rectangle(world, Vector2(500, 6), Vector2(1200, 4))
	var design := _arm_design()
	var rig := Builder.build(design)
	rig.position = Vector2(0, 2.73) * SCALE
	world.add_child(rig)
	rig.set_controls(1, 0)
	var max_error := 0.0
	for _tick in range(TICKS * 5):
		await physics_frame
		var a: Vector2 = rig.bodies[0].to_global(Vector2(2, -0.25) * SCALE)
		var b: Vector2 = rig.bodies[1].to_global(Vector2(2, -0.25) * SCALE)
		max_error = maxf(max_error, a.distance_to(b) / SCALE)
	report("Hinge builds two bodies and stays attached after 5 s driving", Model.validate(design).valid and rig.bodies.size() == 2 and rig.joints[0] is PinJoint2D and max_error < 0.15 and rig.chassis.position.x > SCALE, "pin error %.4f m" % max_error)
	await _dispose(world)

func _test_motor() -> void:
	var world := _new_world()
	var rig := Builder.build(_arm_design(true))
	var weak := Builder.build(_arm_design(true, 30.0))
	weak.position.x = 10 * SCALE
	for vehicle in [rig, weak]:
		vehicle.chassis.freeze = true
		for wheel in vehicle.wheels:
			wheel.freeze = true
		world.add_child(vehicle)
	# The arm's actual shell mass loads the motor through a 1 m lever.
	rig.set_mechanism_input(0, -1.0)
	weak.set_mechanism_input(0, -1.0)
	var torque_bounded := true
	for _tick in range(TICKS * 2):
		await physics_frame
		torque_bounded = torque_bounded and absf(float(weak.motors[0].last_torque)) <= 30.001
	var lifted: float = rig.bodies[1].rotation
	rig.set_mechanism_input(0, 0.0)
	for _tick in range(TICKS * 2):
		await physics_frame
	var held: float = rig.bodies[1].rotation
	report("Powered hinge lifts and holds its loaded arm on release", lifted < -0.3 and absf(held - lifted) < 0.15, "lift %.3f rad, hold %.3f rad" % [lifted, held])
	var load_torque: float = weak.bodies[1].mass * 9.81
	report("Motor torque is bounded and cannot lift beyond torque × lever limit", torque_bounded and load_torque > 30.0 and weak.bodies[1].rotation > -0.1, "load %.1f Nm, arm angle %.3f" % [load_torque, weak.bodies[1].rotation])
	await _dispose(world)

func _cargo_design(container: bool) -> Dictionary:
	var design := Model.starter()
	design.parts[0].points = [[-2, -1.2], [-1.7, -1.2], [-1.7, 0.3], [1.7, 0.3], [1.7, -1.2], [2, -1.2], [2, 0.6], [-2, 0.6]] if container else [[-2, 0.2], [2, 0.2], [2, 0.5], [-2, 0.5]]
	design.parts[3].position = [0, 0.4]
	return design

func _test_cargo_driving() -> void:
	var world := _new_world()
	_rectangle(world, Vector2(500, 6), Vector2(1200, 4))
	var container := Builder.build(_cargo_design(true))
	container.position = Vector2(0, 2.73) * SCALE
	world.add_child(container)
	var box := Cargo.create()
	box.position = container.position + Vector2(0, -0.05) * SCALE
	world.add_child(box)
	for _tick in range(TICKS * 2):
		await physics_frame
	for body in container.bodies + container.wheels:
		body.linear_velocity = Vector2(30.0 / 3.6, 0) * SCALE
	for wheel in container.wheels:
		wheel.angular_velocity = (30.0 / 3.6) / 0.45
	box.linear_velocity = Vector2(30.0 / 3.6, 0) * SCALE
	var slowest := INF
	for _tick in range(TICKS * 10):
		container.set_controls(clampf((30.0 / 3.6 - container.velocity_mps().x) * 0.7, 0.0, 1.0), 0)
		await physics_frame
		slowest = minf(slowest, container.velocity_mps().x)
	var local: Vector2 = container.chassis.to_local(box.global_position) / SCALE
	report("Loose 40 kg box stays in drawn U at 30 km/h for 10 s", absf(local.x) < 1.7 and local.y > -1.2 and local.y < 0.4 and slowest > 7.0, "box local %.2f, %.2f m; min speed %.1f km/h" % [local.x, local.y, slowest * 3.6])
	await _dispose(world)
	world = _new_world()
	_rectangle(world, Vector2(500, 6), Vector2(1200, 4))
	var bed := Builder.build(_cargo_design(false))
	bed.position = Vector2(0, 2.73) * SCALE
	world.add_child(bed)
	box = Cargo.create()
	box.position = bed.position + Vector2(0, -0.12) * SCALE
	world.add_child(box)
	for _tick in range(TICKS * 2):
		await physics_frame
	for body in bed.bodies + bed.wheels:
		body.linear_velocity = Vector2(25.0, 0) * SCALE
	for wheel in bed.wheels:
		wheel.angular_velocity = 25.0 / 0.45
	box.linear_velocity = Vector2(25.0, 0) * SCALE
	bed.set_controls(0, 1)
	var slid_off := false
	for _tick in range(TICKS * 5):
		await physics_frame
		local = bed.chassis.to_local(box.global_position) / SCALE
		slid_off = slid_off or local.x > 2.3
	report("Loose box slides off flat bed under hard braking from 90 km/h", slid_off, "box relative x %.2f m" % local.x)
	await _dispose(world)

func _test_zone() -> void:
	var world := _new_world()
	var zone := Zone.new()
	zone.rectangle = Rect2(Vector2(-2, -2) * SCALE, Vector2(4, 4) * SCALE)
	world.add_child(zone)
	var stable := Cargo.create()
	stable.freeze = true
	world.add_child(stable)
	var edge := Cargo.create()
	edge.freeze = true
	edge.position.x = 2.1 * SCALE
	world.add_child(edge)
	var moving := Cargo.create("crate", "collectible")
	moving.gravity_scale = 0
	moving.position.y = -SCALE
	moving.linear_velocity.x = SCALE
	world.add_child(moving)
	zone.objects = [stable, edge, moving]
	for _tick in range(TICKS / 2):
		await physics_frame
	var no_early_credit: bool = zone.count() == 0
	for _tick in range(TICKS):
		await physics_frame
	var only_resting: bool = zone.count() == 1 and zone.count("cargo") == 1 and zone.count("collectible") == 0
	stable.position.x = -3 * SCALE
	await physics_frame
	await physics_frame
	report("Cargo zone counts COM inside only after 1 s below 0.5 m/s and resets on exit", no_early_credit and only_resting and zone.count() == 0)
	await _dispose(world)

func _test_missions() -> void:
	for id in range(1, 6):
		var world := _new_world()
		var definition = Missions.get_mission(id)
		var level = definition.create_level()
		world.add_child(level)
		var design := Model.starter()
		var rig := Builder.build(design)
		rig.position = level.spawn_position(design)
		for body in rig.bodies + rig.wheels:
			body.freeze = true
		world.add_child(rig)
		await physics_frame
		await physics_frame
		var clear := true
		for body in rig.bodies + rig.wheels:
			for collider in body.get_children():
				var shape: Shape2D
				if collider is CollisionPolygon2D:
					var convex := ConvexPolygonShape2D.new()
					convex.points = collider.polygon
					shape = convex
				elif collider is CollisionShape2D:
					shape = collider.shape
				else:
					continue
				var query := PhysicsShapeQueryParameters2D.new()
				query.shape = shape
				query.transform = collider.global_transform
				query.collision_mask = 1 | 4
				clear = clear and world.get_world_2d().direct_space_state.intersect_shape(query).is_empty()
		var expected: int = [0, 0, 5, 8, 7, 12][id]
		report("Mission %d builds with a terrain/cargo-clear starter spawn" % id, clear and level.objects.size() == expected)
		if id > 1:
			var initial: Dictionary = definition.evaluate(level, 0.0)
			level.update_progress(0, level.time_limit + 1)
			var timed_out: Dictionary = definition.evaluate(level, level.time_limit + 1)
			report("Mission %d objective checklist and timeout" % id, not initial.complete and not initial.checklist.is_empty() and timed_out.failed)
		await _dispose(world)

func _test_campaign() -> void:
	var store := Store.new()
	store.data = store._default()
	var expected := JSON.stringify(store.data.design, "", true, true)
	var path := "user://phase_b_campaign_test.json"
	for id in range(1, 6):
		store.complete_mission({"mission": id, "complete": true, "won": true, "time": float(id * 10), "delivered": id}, path)
	var loaded := Store.new()
	var ok := loaded.load_save(path)
	report("All campaign checkpoints unlock and append history without resetting vehicle", ok and loaded.data.unlocked_missions.size() == 5 and loaded.data.history.size() == 5 and JSON.stringify(loaded.data.design, "", true, true) == expected)
	store.free()
	loaded.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
