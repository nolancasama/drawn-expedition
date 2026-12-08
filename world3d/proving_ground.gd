extends Node3D
## 3D proving ground: a 700 m road with an object field, bumps, ramp, hill, low bar,
## narrow gate and a delivery zone. Everything is plain physics: no collection
## volumes, no shape recognition. The zone only *counts* objects resting in it.

signal leave_requested
signal milestone(result: Dictionary)

const LAYER_WORLD := 1
const LAYER_CARGO := 4
const COURSE_END := 680.0
const ZONE := AABB(Vector3(630.0, -1.0, -6.0), Vector3(30.0, 6.0, 12.0))

var design: Dictionary
var cache: GeometryCache
var vehicle: Vehicle3D
var camera: Camera3D
var camera_mode := 0  # 0 chase, 1 side, 2 front
var cargo: Array[RigidBody3D] = []
var elapsed := 0.0
var finished := false
var autopilot := false   # tests: full throttle, steer back to the road centre
var interactive := true
var hud_speed: Label
var hud_info: Label
var hud_message: Label
var _message_time := 0.0
var _collision_view := false

func _ready() -> void:
	_build_environment()
	_build_course()
	vehicle = Vehicle3D.create(design, cache)
	add_child(vehicle)
	vehicle.place(Vector3(0.0, 0.0, 0.0))
	camera = Camera3D.new()
	camera.fov = 62.0
	camera.far = 2000.0
	add_child(camera)
	camera.current = true
	_snap_camera()
	if interactive:
		_build_hud()

func _build_environment() -> void:
	var environment := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("4f86b8")
	sky_material.sky_horizon_color = Color("b9d3e2")
	sky_material.ground_horizon_color = Color("a9b9a0")
	sky_material.ground_bottom_color = Color("44523d")
	sky_material.sun_angle_max = 20.0
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.9
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.ssao_enabled = true
	environment.fog_enabled = true
	environment.fog_light_color = Color("b9cfdc")
	environment.fog_density = 0.0015
	environment.fog_sky_affect = 0.2
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	add_child(sun)

func _material(color: Color, roughness: float = 0.9, noise_scale: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	if noise_scale > 0.0:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.05
		var texture := NoiseTexture2D.new()
		texture.noise = noise
		texture.seamless = true
		texture.width = 256
		texture.height = 256
		material.albedo_texture = texture
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * noise_scale
	return material

func _static_box(size: Vector3, xf: Transform3D, material: Material, friction: float = 0.9) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.transform = xf
	body.set_meta("friction", friction)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh.mesh = box_mesh
	mesh.material_override = material
	body.add_child(mesh)
	add_child(body)
	return body

func _build_course() -> void:
	var grass := _material(Color("6f8f4e"), 0.95, 0.02)
	var asphalt := _material(Color("3c4044"), 0.85, 0.08)
	var concrete := _material(Color("9aa1a3"), 0.8, 0.1)
	var paint := _material(Color("e8e2c8"), 0.6)
	var hazard := _material(Color("e0a326"), 0.6)
	# Ground and road (the road is the same flat ground; only its surface differs).
	_static_box(Vector3(2400.0, 2.0, 600.0), Transform3D(Basis(), Vector3(300.0, -1.0, 0.0)), grass, 0.7)
	_static_box(Vector3(760.0, 0.04, 10.0), Transform3D(Basis(), Vector3(330.0, 0.0, 0.0)), asphalt, 0.95)
	var dashes := MultiMesh.new()
	dashes.transform_format = MultiMesh.TRANSFORM_3D
	var dash_mesh := BoxMesh.new()
	dash_mesh.size = Vector3(3.0, 0.01, 0.15)
	dash_mesh.material = paint
	dashes.mesh = dash_mesh
	dashes.instance_count = 120
	for i in 120:
		dashes.set_instance_transform(i, Transform3D(Basis(), Vector3(-20.0 + i * 6.0, 0.025, 0.0)))
	var dash_node := MultiMeshInstance3D.new()
	dash_node.multimesh = dashes
	add_child(dash_node)
	var posts := MultiMesh.new()
	posts.transform_format = MultiMesh.TRANSFORM_3D
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.12, 1.0, 0.12)
	post_mesh.material = paint
	posts.mesh = post_mesh
	posts.instance_count = 64
	for i in 32:
		posts.set_instance_transform(2 * i, Transform3D(Basis(), Vector3(i * 22.0, 0.5, -6.5)))
		posts.set_instance_transform(2 * i + 1, Transform3D(Basis(), Vector3(i * 22.0, 0.5, 6.5)))
	var post_node := MultiMeshInstance3D.new()
	post_node.multimesh = posts
	add_child(post_node)
	# Object field across the road width (push, plough, scoop or carry).
	var index := 0
	for row in 3:
		for column in 5:
			var position := Vector3(70.0 + row * 9.0, 0.6, -3.6 + column * 1.8 + (row % 2) * 0.6)
			match index % 3:
				0: _spawn_crate(position, 0.5, 20.0)
				1: _spawn_barrel(position)
				2: _spawn_rock(position, index)
			index += 1
	# Bumps: half-buried bars across the road.
	for i in 14:
		var bar := StaticBody3D.new()
		bar.collision_layer = LAYER_WORLD
		bar.position = Vector3(200.0 + i * 2.5, 0.0, 0.0)
		bar.set_meta("friction", 0.9)
		var shape := CollisionShape3D.new()
		var capsule := CylinderShape3D.new()
		capsule.radius = 0.12
		capsule.height = 10.0
		shape.shape = capsule
		shape.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		bar.add_child(shape)
		var mesh := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.12
		cylinder.bottom_radius = 0.12
		cylinder.height = 10.0
		mesh.mesh = cylinder
		mesh.material_override = hazard
		mesh.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		bar.add_child(mesh)
		add_child(bar)
	# Ramp: 9 m long, 1.2 m high, then a drop.
	var ramp_angle := atan2(1.2, 9.0)
	var ramp_length := sqrt(9.0 * 9.0 + 1.2 * 1.2)
	_static_box(Vector3(ramp_length, 0.4, 8.0), Transform3D(Basis(Vector3.BACK, ramp_angle), Vector3(304.5, 0.6 - 0.2 / cos(ramp_angle), 0.0)), concrete)
	# Hill: 12 % climb, plateau, descent.
	var hill_angle := atan(0.12)
	var hill_rise := 4.0
	var hill_run := hill_rise / 0.12
	var hill_len := hill_run / cos(hill_angle)
	var thick := 1.0
	_static_box(Vector3(hill_len, thick, 10.0), Transform3D(Basis(Vector3.BACK, hill_angle), Vector3(400.0 + hill_run * 0.5, hill_rise * 0.5 - thick * 0.5 / cos(hill_angle), 0.0)), asphalt)
	_static_box(Vector3(20.0, hill_rise, 10.0), Transform3D(Basis(), Vector3(400.0 + hill_run + 10.0, hill_rise * 0.5, 0.0)), asphalt)
	_static_box(Vector3(hill_len, thick, 10.0), Transform3D(Basis(Vector3.BACK, -hill_angle), Vector3(400.0 + hill_run + 20.0 + hill_run * 0.5, hill_rise * 0.5 - thick * 0.5 / cos(hill_angle), 0.0)), asphalt)
	# Low bar (2.6 m clearance) and a narrow gate (3.0 m wide).
	_static_box(Vector3(0.3, 0.3, 11.0), Transform3D(Basis(), Vector3(560.0, 2.75, 0.0)), hazard)
	for side in [-1.0, 1.0]:
		_static_box(Vector3(0.3, 3.0, 0.3), Transform3D(Basis(), Vector3(560.0, 1.5, side * 5.6)), concrete)
		_static_box(Vector3(3.0, 1.6, 3.0), Transform3D(Basis(), Vector3(600.0, 0.8, side * 3.0)), concrete)
	# Delivery zone: painted pad, counts objects resting inside.
	var pad := MeshInstance3D.new()
	var pad_mesh := BoxMesh.new()
	pad_mesh.size = Vector3(ZONE.size.x, 0.02, ZONE.size.z)
	pad.mesh = pad_mesh
	var pad_material := _material(Color(0.95, 0.75, 0.2, 0.55), 0.6)
	pad_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pad.material_override = pad_material
	pad.position = Vector3(ZONE.position.x + ZONE.size.x * 0.5, 0.03, 0.0)
	add_child(pad)
	# Loading pad with spare crates beside the start.
	for i in 4:
		_spawn_crate(Vector3(-6.0, 0.4 + i * 0.0, 7.5 + i * 0.9), 0.6, 40.0)

func _cargo_body(position: Vector3, mass_kg: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.collision_layer = LAYER_CARGO
	body.collision_mask = LAYER_WORLD | 2 | LAYER_CARGO
	body.mass = mass_kg
	body.continuous_cd = true
	body.position = position
	var physics_material := PhysicsMaterial.new()
	physics_material.friction = 0.6
	body.physics_material_override = physics_material
	add_child(body)
	cargo.append(body)
	return body

func _spawn_crate(position: Vector3, size: float, mass_kg: float) -> RigidBody3D:
	var body := _cargo_body(position, mass_kg)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3.ONE * size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3.ONE * size
	mesh.mesh = box_mesh
	mesh.material_override = _material(Color("b07a3c"), 0.85)
	body.add_child(mesh)
	return body

func _spawn_barrel(position: Vector3) -> RigidBody3D:
	var body := _cargo_body(position, 25.0)
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.3
	cylinder.height = 0.85
	shape.shape = cylinder
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var cylinder_mesh := CylinderMesh.new()
	cylinder_mesh.top_radius = 0.3
	cylinder_mesh.bottom_radius = 0.3
	cylinder_mesh.height = 0.85
	mesh.mesh = cylinder_mesh
	mesh.material_override = _material(Color("2f6f9f"), 0.5)
	body.add_child(mesh)
	return body

func _spawn_rock(position: Vector3, seed_value: int) -> RigidBody3D:
	var body := _cargo_body(position, 35.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + seed_value
	var points := PackedVector3Array()
	for i in 18:
		var direction := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.7, 0.7), rng.randf_range(-1, 1)).normalized()
		points.append(direction * rng.randf_range(0.22, 0.34))
	var convex := ConvexPolygonShape3D.new()
	convex.points = points
	var shape := CollisionShape3D.new()
	shape.shape = convex
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = _hull_mesh(points)
	mesh.material_override = _material(Color("7b766d"), 0.95)
	body.add_child(mesh)
	return body

## Brute-force convex hull faces (fine for the 18-point rocks): every triangle whose
## plane has all points on one side is a hull face, wound outward.
func _hull_mesh(points: PackedVector3Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	var center := Vector3.ZERO
	for p in points:
		center += p
	center /= points.size()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := points.size()
	for i in count:
		for j in range(i + 1, count):
			for k in range(j + 1, count):
				var a := points[i]
				var b := points[j]
				var c := points[k]
				var n := (b - a).cross(c - a)
				if n.length_squared() < 1e-10:
					continue
				var plane := Plane(a, b, c)
				var front := 0
				var back := 0
				for p in points:
					var d := plane.distance_to(p)
					if d > 1e-5:
						front += 1
					elif d < -1e-5:
						back += 1
				if front > 0 and back > 0:
					continue
				# Godot front faces are clockwise seen from outside.
				if n.dot(a - center) < 0.0:
					st.add_vertex(a)
					st.add_vertex(b)
					st.add_vertex(c)
				else:
					st.add_vertex(a)
					st.add_vertex(c)
					st.add_vertex(b)
	st.generate_normals()
	return st.commit()

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	layer.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	hud_speed = LabStyle.label("0 km/h", 30)
	column.add_child(hud_speed)
	hud_info = LabStyle.label("", 15)
	column.add_child(hud_info)
	var help := LabStyle.label("W/S drive, brake, reverse  •  A/D steer  •  Space brake\nL drop cargo on vehicle  •  R recover  •  C camera  •  V collision view  •  Esc garage", 14)
	help.position = Vector2(16, 0)
	help.anchor_top = 1.0
	help.anchor_bottom = 1.0
	help.offset_top = -56
	layer.add_child(help)
	hud_message = LabStyle.label("", 24)
	hud_message.anchor_left = 0.5
	hud_message.anchor_right = 0.5
	hud_message.offset_left = -400
	hud_message.offset_right = 400
	hud_message.offset_top = 150
	hud_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(hud_message)
	var back := LabStyle.button("Back to garage", func(): leave_requested.emit())
	back.anchor_left = 1.0
	back.anchor_right = 1.0
	back.offset_left = -190
	back.offset_right = -16
	back.offset_top = 16
	layer.add_child(back)
	_say("Proving ground: drive the course, push objects, carry cargo to the yellow pad.")

func _say(text: String) -> void:
	if hud_message != null:
		hud_message.text = text
		_message_time = 6.0

func _unhandled_input(event: InputEvent) -> void:
	if not interactive or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_ESCAPE:
			leave_requested.emit()
		KEY_R:
			recover()
		KEY_L:
			drop_cargo()
		KEY_C:
			camera_mode = (camera_mode + 1) % 3
			_snap_camera()
		KEY_V:
			_collision_view = not _collision_view
			vehicle.set_collision_overlay(_collision_view)

func recover() -> void:
	var x := vehicle.global_position.x
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, 40.0, 0.0), Vector3(x, -5.0, 0.0), LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	vehicle.place(Vector3(x, hit.position.y if not hit.is_empty() else 0.0, 0.0) + Vector3.UP * 0.3)
	_say("Recovered upright.")

## Drops three crates onto the top of the vehicle (tests containers and platforms).
func drop_cargo() -> void:
	# Aim at the roomiest open-top part if there is one, else over the centre of mass.
	# This only chooses where the crates fall; holding them is up to the geometry.
	var bounds: AABB = vehicle.vehicle_stats.bounds
	var top := bounds.end.y + 0.7
	var target := Vector3(vehicle.vehicle_stats.com.x, 0.0, vehicle.vehicle_stats.com.z)
	var best := 0.0
	for component in design.components:
		var info: Dictionary = vehicle.vehicle_stats.components.get(component.id, {})
		if info.get("construction", "") == "open" and float(info.get("interior_volume", 0.0)) > best:
			best = float(info.interior_volume)
			var b := Design3D.outline_bounds(component.outer)
			target = Design3D.component_transform(component) * Vector3(b.get_center().x, 0.0, 0.0)
	for i in 3:
		var local := Vector3(target.x + (i - 1) * 0.6, top + i * 0.05, target.z)
		_spawn_crate(vehicle.global_transform * local, 0.5, 30.0)
	_say("Three 30 kg crates dropped onto the vehicle.")

func delivered_count() -> int:
	var count := 0
	for body in cargo:
		if is_instance_valid(body) and ZONE.has_point(body.global_position) and body.linear_velocity.length() < 0.5:
			count += 1
	return count

func _physics_process(delta: float) -> void:
	elapsed += delta
	if autopilot:
		# Test driver: holds a target speed, slower through the object field, bumps and ramp.
		var x := vehicle.global_position.x
		var target := 14.0
		if (x > 55.0 and x < 100.0) or (x > 190.0 and x < 320.0):
			target = 6.0
		var v := vehicle.speed()
		vehicle.throttle = clampf((target - v) * 0.6, 0.0, 1.0)
		vehicle.brake = 1.0 if v > target + 2.0 else 0.0
		var heading := vehicle.global_basis.x
		var lateral := vehicle.global_position.z
		vehicle.steer_input = clampf(lateral * 0.25 + heading.z * 2.5, -1.0, 1.0)
	elif interactive:
		var forward := Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)
		var backward := Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)
		var speed := vehicle.speed()
		vehicle.throttle = 0.0
		vehicle.brake = 1.0 if Input.is_physical_key_pressed(KEY_SPACE) else 0.0
		if forward:
			if speed < -0.5:
				vehicle.brake = 1.0
			else:
				vehicle.throttle = 1.0
		elif backward:
			if speed > 0.5:
				vehicle.brake = 1.0
			else:
				vehicle.throttle = -1.0
		var left := Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)
		var right := Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)
		vehicle.steer_input = (1.0 if left else 0.0) - (1.0 if right else 0.0)
	if not finished and vehicle.global_position.x >= COURSE_END:
		finished = true
		var result := {"time": elapsed, "delivered": delivered_count(), "label": "Proving ground course completed"}
		_say("Course complete in %.1f s  •  %d objects delivered" % [elapsed, result.delivered])
		milestone.emit(result)

func _process(delta: float) -> void:
	_update_camera(delta)
	if hud_speed != null:
		hud_speed.text = "%.0f km/h" % absf(vehicle.speed() * 3.6)
		hud_info.text = "%.0f m  •  %d/%d wheels on ground  •  delivered %d\nDrag %.0f N (estimate)  •  engine %.1f kW  •  %.1f s" % [
			vehicle.global_position.x, vehicle.grounded_wheels, vehicle.wheels.size(), delivered_count(), vehicle.drag_force, vehicle.engine_power_used / 1000.0, elapsed]
		_message_time -= delta
		if _message_time <= 0.0:
			hud_message.text = ""

func _camera_target() -> Dictionary:
	var size: Vector3 = vehicle.vehicle_stats.bounds.size
	var reach := maxf(4.0, size.length() * 1.3)
	var focus := vehicle.global_transform * vehicle.center_of_mass
	var flat := vehicle.global_basis.x
	flat.y = 0.0
	flat = flat.normalized() if flat.length() > 0.1 else Vector3.RIGHT
	var position := focus - flat * reach + Vector3.UP * reach * 0.42
	if camera_mode == 1:
		position = focus + Vector3(0.0, reach * 0.25, reach * 1.1)
	elif camera_mode == 2:
		position = focus + flat * reach * 0.9 + Vector3(0.0, reach * 0.3, reach * 0.5)
	return {"position": position, "focus": focus}

func _snap_camera() -> void:
	if camera == null or vehicle == null:
		return
	var target := _camera_target()
	camera.global_position = target.position
	camera.look_at(target.focus, Vector3.UP)

func _update_camera(delta: float) -> void:
	var target := _camera_target()
	camera.global_position = camera.global_position.lerp(target.position, 1.0 - exp(-delta * 4.0))
	camera.look_at(target.focus, Vector3.UP)
