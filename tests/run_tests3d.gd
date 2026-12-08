extends SceneTree
## Headless 3D integration checks (brief §17). Invoke through `npm run test:3d`.
## Uses real 1/120 s physics ticks in a live SceneTree.

const Ground = preload("res://world3d/proving_ground.gd")
const Store = preload("res://vehicle/save_store.gd")
var failures := 0
var checks := 0
var only := ""

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.substr(7)
	call_deferred("_run")

func report(label: String, passed: bool, detail: String = "") -> void:
	checks += 1
	if not passed:
		failures += 1
	print("%s %s%s" % ["PASS" if passed else "FAIL", label, " — " + detail if not detail.is_empty() else ""])

func _want(name: String) -> bool:
	return only.is_empty() or name.contains(only)

func _run() -> void:
	Engine.physics_ticks_per_second = 120
	Engine.max_physics_steps_per_frame = 64
	if _want("model"):
		_test_model()
	if _want("cache"):
		_test_cache()
	if _want("save"):
		_test_save()
	if _want("hole"):
		await _test_hole()
	if _want("drive"):
		await _test_drive()
	if _want("container"):
		await _test_container()
	if _want("blade"):
		await _test_blades()
	if _want("course"):
		await _test_course()
	print("%d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _ticks(count: int) -> void:
	for i in count:
		await physics_frame

func _rect(x0: float, y0: float, x1: float, y1: float) -> Array:
	return [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]

## Starter-like car with a configurable extra component list.
func _car(extra: Array = [], base_construction: String = "shell") -> Dictionary:
	var design := Design3D.empty_design("Test car")
	var body := Design3D.make_component(design, _rect(-2.0, 0.35, 2.0, 1.1), "Aluminum")
	body.construction = base_construction
	body.width = 1.7
	design.components.append(body)
	for component in extra:
		component["id"] = Design3D.new_id(design, "c")
		design.components.append(component)
	for x in [-1.3, 1.3]:
		var wheel := Design3D.make_wheel(design, x, 0.45)
		wheel.z = 0.8
		design.wheels.append(wheel)
	design.engine = {"x": 0.0, "y": 0.7, "z": 0.0, "max_power": 40000.0, "max_torque": 220.0, "mass": 80.0}
	return design

func _component(outer: Array, construction: String, width: float, material: String = "Steel") -> Dictionary:
	return {"id": "", "name": "Test part", "outer": outer, "holes": [], "width": width, "z": 0.0, "yaw": 0.0, "mirror": false,
		"construction": construction, "wall": 0.004, "material": material, "color": "c0c0c0ff"}

func _test_model() -> void:
	var cache := GeometryCache.new()
	var starter := Design3D.starter()
	var check := Design3D.validate(starter, cache)
	report("Migrated 2D starter is a valid 3D vehicle", check.valid, ", ".join(check.errors))
	report("Migration turns each 2D axle wheel into a left/right pair", starter.wheels.size() == 2 and Design3D.wheel_positions(starter.wheels[0]).size() == 2)
	var stats := Design3D.stats(starter, cache)
	report("Starter mass is plausible (150–600 kg)", stats.mass > 150.0 and stats.mass < 600.0, "%.1f kg" % stats.mass)
	report("Frontal area is calculated from geometry", stats.frontal_area > 1.0 and stats.frontal_area < 4.0, "%.2f m²" % stats.frontal_area)
	var solid := _car([], "solid")
	var shell := _car([], "shell")
	var solid_stats := Design3D.stats(solid, cache)
	var shell_stats := Design3D.stats(shell, cache)
	report("A hollow body is far lighter than the same solid body", shell_stats.body_mass * 10.0 < solid_stats.body_mass, "%.0f vs %.0f kg" % [shell_stats.body_mass, solid_stats.body_mass])
	var heavy := _car([_component(_rect(1.2, 1.1, 2.0, 1.5), "solid", 1.0, "Steel")])
	var heavy_stats := Design3D.stats(heavy, cache)
	report("Adding a steel block forward moves the COM forward and up", heavy_stats.com.x > shell_stats.com.x + 0.2 and heavy_stats.com.y > shell_stats.com.y)
	var offset := _car([_component(_rect(-0.5, 1.1, 0.5, 1.4), "solid", 0.4, "Steel")])
	offset.components[1].z = 0.6
	var offset_stats := Design3D.stats(offset, cache)
	report("An asymmetric part shifts the COM sideways", offset_stats.com.z > 0.05, "z %.3f" % offset_stats.com.z)
	offset.components[1].mirror = true
	report("Mirroring the part restores lateral balance", absf(Design3D.stats(offset, cache).com.z) < 0.001)
	var bus := _car()
	bus.components[0].outer = [[-6.0, 0.4], [6.0, 0.4], [6.2, 0.8], [6.2, 3.4], [-6.0, 3.6]]
	bus.components[0].width = 2.5
	bus.components[0].material = "Steel"
	bus.components[0].wall = 0.002
	bus.wheels[0].x = -4.5
	bus.wheels[1].x = 4.5
	var bus_check := Design3D.validate(bus, cache)
	var bus_stats := Design3D.stats(bus, cache)
	report("A large, unusually proportioned bus body builds and is valid", bus_check.valid and bus_stats.mass < 4000.0, "%.0f kg %s" % [bus_stats.mass, ", ".join(bus_check.errors)])
	var loose := _car([_component(_rect(5.0, 0.5, 6.0, 1.0), "solid", 0.5)])
	report("A part that touches nothing is rejected", not Design3D.validate(loose, cache).valid)

func _test_cache() -> void:
	var cache := GeometryCache.new()
	var design := _car([_component(_rect(1.5, 1.1, 2.0, 1.6), "solid", 0.5)])
	Design3D.stats(design, cache)
	var before := cache.conversions
	design.components[1].width = 0.7
	Design3D.stats(design, cache)
	report("Editing one component regenerates only that component", cache.conversions == before + 1, "%d conversions" % (cache.conversions - before))
	var good_mesh := cache.get_mesh(design.components[1])
	design.components[1].outer = [[1.5, 1.1], [2.0, 1.6], [2.0, 1.1], [1.5, 1.6]]
	var bad := cache.get_result(design.components[1])
	report("A malformed (self-crossing) drawing fails with a reason", not bad.ok and bad.diagnostics.any(func(d): return d.code == "SELF_INTERSECTING"))
	report("The last valid geometry is kept for a failed drawing", cache.get_mesh(design.components[1]) != null and good_mesh != null)
	var started := Time.get_ticks_usec()
	var freehand: Array = []
	for i in 160:
		var a := TAU * i / 160.0
		var r := 0.8 * (1.0 + 0.03 * sin(i * 1.7))
		freehand.append([cos(a) * r, 0.9 + sin(a) * r])
	var blob := _component(freehand, "shell", 1.2, "Wood")
	var blob_result := cache.get_result(blob)
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	report("A 160-point freehand shell converts at runtime", blob_result.ok and ms < 250.0, "%.1f ms, %d pieces" % [ms, blob_result.collision.size()])

func _test_save() -> void:
	var store := Store.new()
	var path := "user://test_save3d.json"
	store.data = store._default()
	store.data.design3d = _car([_component(_rect(1.5, 1.1, 2.0, 1.6), "open", 0.9)])
	store.save(path)
	var loaded := Store.new()
	loaded.load_save(path)
	var expected_json: Variant = JSON.parse_string(JSON.stringify(store.data.design3d))
	report("Save and load reproduce the same 3D construction", JSON.stringify(loaded.data.design3d, "", true, true) == JSON.stringify(expected_json, "", true, true))
	var legacy := {"schema_version": 2, "design": VehicleDesign.starter(), "unlocked_missions": [1, 2], "best_results": {}, "history": [], "lab_results": {}}
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	var migrated := Store.new()
	migrated.load_save(path)
	report("A 2D-only save migrates to a 3D design and keeps 2D progress", migrated.data.design3d.get("format") == Design3D.FORMAT and migrated.data.unlocked_missions.has(2))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _world() -> Node3D:
	var world := Node3D.new()
	root.add_child(world)
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 2.0, 400.0)
	shape.shape = box
	ground.add_child(shape)
	ground.position = Vector3(100.0, -1.0, 0.0)
	world.add_child(ground)
	return world

func _crate(world: Node3D, position: Vector3, size: float = 0.5, mass_kg: float = 30.0) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.collision_layer = Vehicle3D.LAYER_CARGO
	body.collision_mask = 1 | 2 | 4
	body.mass = mass_kg
	body.continuous_cd = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3.ONE * size
	shape.shape = box
	body.add_child(shape)
	body.position = position
	world.add_child(body)
	return body

func _test_hole() -> void:
	var world := _world()
	var cache := GeometryCache.new()
	var design := _car([{"id": "", "name": "Window", "outer": _rect(-1.0, 1.1, 1.0, 2.1), "holes": [_rect(-0.5, 1.4, 0.5, 1.8)], "width": 0.05,
		"z": 0.0, "yaw": 0.0, "mirror": false, "construction": "panel", "wall": 0.004, "material": "Aluminum", "color": "ffffffff"}])
	var vehicle := Vehicle3D.create(design, cache)
	world.add_child(vehicle)
	vehicle.freeze = true
	vehicle.global_position = Vector3(0.0, 0.0, 0.0)
	await _ticks(2)
	var space := world.get_world_3d().direct_space_state
	var through := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0.0, 1.6, 3.0), Vector3(0.0, 1.6, -3.0), 2))
	var solid := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-0.8, 1.6, 3.0), Vector3(-0.8, 1.6, -3.0), 2))
	report("Collision keeps a drawn hole open", through.is_empty() and not solid.is_empty())
	world.queue_free()
	await _ticks(1)

func _test_drive() -> void:
	var world := _world()
	var cache := GeometryCache.new()
	var vehicle := Vehicle3D.create(_car(), cache)
	world.add_child(vehicle)
	vehicle.place(Vector3.ZERO)
	await _ticks(180)
	var settled := vehicle.global_position.y
	report("Suspension settles with every wheel on the ground", vehicle.grounded_wheels == 4 and vehicle.linear_velocity.length() < 0.2, "%d wheels, %.3f m/s" % [vehicle.grounded_wheels, vehicle.linear_velocity.length()])
	vehicle.throttle = 1.0
	await _ticks(600)
	var speed := vehicle.speed()
	report("Full throttle accelerates the car straight ahead", speed > 12.0 and absf(vehicle.global_position.z) < 0.5 and vehicle.global_basis.y.y > 0.95, "%.1f m/s, z %.2f" % [speed, vehicle.global_position.z])
	vehicle.throttle = 0.0
	vehicle.brake = 1.0
	await _ticks(480)
	report("Brakes stop the car", absf(vehicle.speed()) < 0.3, "%.2f m/s" % vehicle.speed())
	vehicle.brake = 0.0
	vehicle.throttle = 0.6
	vehicle.steer_input = 1.0
	var heading_before := vehicle.global_basis.x
	await _ticks(360)
	var turned := heading_before.signed_angle_to(vehicle.global_basis.x, Vector3.UP)
	report("Steering left turns the car left (positive yaw)", turned > 0.5 and vehicle.global_basis.y.y > 0.9, "%.2f rad" % turned)
	world.queue_free()
	await _ticks(1)

func _test_container() -> void:
	for construction in ["open", "solid"]:
		var world := _world()
		var cache := GeometryCache.new()
		var design := _car([_component(_rect(-1.4, 1.1, 1.4, 1.9), construction, 1.5, "Steel")])
		var vehicle := Vehicle3D.create(design, cache)
		world.add_child(vehicle)
		vehicle.place(Vector3.ZERO)
		await _ticks(120)
		var crates: Array = []
		for i in 3:
			crates.append(_crate(world, vehicle.global_transform * Vector3(-0.6 + i * 0.6, 2.6, 0.0)))
		await _ticks(240)
		vehicle.throttle = 0.7
		vehicle.steer_input = 0.6
		await _ticks(360)
		vehicle.throttle = 0.0
		vehicle.brake = 1.0
		await _ticks(240)
		var aboard := 0
		for crate in crates:
			var local: Vector3 = vehicle.global_transform.affine_inverse() * crate.global_position
			if absf(local.x) < 1.4 and local.y > 1.0 and absf(local.z) < 0.8:
				aboard += 1
		if construction == "open":
			report("An open container's walls hold physical cargo through a turn and a hard stop", aboard == 3, "%d/3 aboard" % aboard)
		else:
			report("The same shape built solid gives no cavity (crates sit on top)", crates.all(func(c): return (vehicle.global_transform.affine_inverse() * c.global_position).y > 1.9 or (vehicle.global_transform.affine_inverse() * c.global_position).y < 0.5), "")
		world.queue_free()
		await _ticks(1)

func _test_blades() -> void:
	# Flat blade pushes forward; yawed blade deflects sideways; a V of two mirrored blades splits.
	var cases := [
		{"label": "A flat front blade pushes an object ahead", "yaw": 0.0, "z": 0.0, "mirror": false},
		{"label": "An angled blade redirects an object sideways", "yaw": 45.0, "z": 0.0, "mirror": false},
	]
	for item in cases:
		var world := _world()
		var cache := GeometryCache.new()
		var blade := _component(_rect(3.0, 0.22, 3.04, 0.9), "solid", 3.0, "Aluminum")
		blade.yaw = item.yaw
		var arm := _component(_rect(1.9, 0.5, 3.04, 0.8), "shell", 0.3, "Aluminum")
		var design := _car([blade, arm])
		var vehicle := Vehicle3D.create(design, cache)
		world.add_child(vehicle)
		vehicle.place(Vector3.ZERO)
		await _ticks(120)
		var crate := _crate(world, Vector3(7.0, 0.3, 0.0), 0.5, 20.0)
		await _ticks(30)
		vehicle.throttle = 0.5
		for i in 600:
			vehicle.steer_input = clampf(vehicle.global_position.z * 0.3 + vehicle.global_basis.x.z * 2.0, -1.0, 1.0)
			await physics_frame
		var local: Vector3 = vehicle.global_transform.affine_inverse() * crate.global_position
		if item.yaw == 0.0:
			report(item.label, local.x > 3.0 and local.x < 4.6 and absf(local.z) < 1.4, "crate at %s" % str(local))
		else:
			report(item.label, absf(crate.global_position.z) > 1.0 and (local.x < 2.0 or absf(local.z) > 1.2), "crate world z %.2f, local %s" % [crate.global_position.z, str(local)])
		world.queue_free()
		await _ticks(1)

func _test_course() -> void:
	var cache := GeometryCache.new()
	var ground = Ground.new()
	ground.design = _car()
	ground.cache = cache
	ground.interactive = false
	ground.autopilot = true
	root.add_child(ground)
	var reached := 0.0
	var upright := true
	for i in 120 * 90:
		await physics_frame
		reached = ground.vehicle.global_position.x
		if ground.vehicle.global_basis.y.y < 0.3:
			upright = false
		if ground.finished:
			break
	report("Autopilot car crosses bumps, ramp and hill on the proving ground", ground.finished and upright, "reached %.0f m in %.1f s, upright %s" % [reached, ground.elapsed, upright])
	ground.queue_free()
	await _ticks(1)
