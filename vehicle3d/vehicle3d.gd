class_name Vehicle3D
extends RigidBody3D
## One rigid chassis built from the design's converted components, carried by custom
## raycast wheels (any number, any position). SI units throughout.
## Godot's VehicleBody3D was rejected: it ties wheels to VehicleWheel3D child nodes
## with a fixed tyre model and cannot later be split across hinged bodies.

const LAYER_WORLD := 1
const LAYER_VEHICLE := 2
const LAYER_CARGO := 4
const ROLLING_COEFFICIENT := 0.018
const MAX_STEER := deg_to_rad(32.0)
const REVERSE_POWER := 0.5

var design: Dictionary
var vehicle_stats: Dictionary
var throttle := 0.0          # -1..1 (negative = reverse)
var steer_input := 0.0       # -1 (right) .. 1 (left)
var brake := 0.0             # 0..1
var wheels: Array = []       # runtime wheel state dictionaries
var collision_overlay: Node3D
var grounded_wheels := 0
var engine_power_used := 0.0
var drag_force := 0.0
var _steer := 0.0

static func create(source: Dictionary, cache: GeometryCache) -> Vehicle3D:
	var body := Vehicle3D.new()
	body.design = Design3D.clone(source)
	body.vehicle_stats = Design3D.stats(source, cache)
	body.collision_layer = LAYER_VEHICLE
	body.collision_mask = LAYER_WORLD | LAYER_VEHICLE | LAYER_CARGO
	body.mass = maxf(1.0, body.vehicle_stats.mass)
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = body.vehicle_stats.com
	var diagonal: Vector3 = body.vehicle_stats.inertia_diagonal
	body.inertia = diagonal.max(Vector3.ONE * 0.5)
	body.continuous_cd = true
	body.can_sleep = false
	body.angular_damp = 0.05
	body.linear_damp = 0.0
	var physics_material := PhysicsMaterial.new()
	physics_material.friction = 0.5
	body.physics_material_override = physics_material
	for component in source.get("components", []):
		var result := cache.get_result(component)
		if not result.ok:
			result = cache.last_valid.get(component.id, {})
		if result.is_empty():
			continue
		for xf in Design3D.instances(component):
			for shape in DrawTo3DGodot.collision_shapes(result, 0.002):
				var holder := CollisionShape3D.new()
				holder.shape = shape
				holder.transform = xf
				body.add_child(holder)
	body.add_child(build_visual(source, cache))
	body.collision_overlay = build_collision_overlay(source, cache)
	body.collision_overlay.visible = false
	body.add_child(body.collision_overlay)
	body._setup_wheels()
	return body

## Visual model shared by the garage preview and the drive scene.
static func build_visual(source: Dictionary, cache: GeometryCache) -> Node3D:
	var root := Node3D.new()
	root.name = "Visual"
	for component in source.get("components", []):
		var mesh := cache.get_mesh(component)
		if mesh == null:
			continue
		var material := StandardMaterial3D.new()
		var info: Dictionary = Design3D.MATERIALS.get(component.get("material", "Aluminum"), Design3D.MATERIALS.Aluminum)
		material.albedo_color = Color(str(component.get("color", "5bb8caff")))
		material.metallic = info.metal
		material.roughness = info.rough
		material.cull_mode = BaseMaterial3D.CULL_DISABLED if component.get("construction") == "panel" else BaseMaterial3D.CULL_BACK
		for xf in Design3D.instances(component):
			var instance := MeshInstance3D.new()
			instance.mesh = mesh
			instance.material_override = material
			instance.transform = xf
			instance.set_meta("component_id", component.id)
			root.add_child(instance)
	var engine: Dictionary = source.get("engine", {})
	if not engine.is_empty():
		var block := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.45, 0.35, 0.4)
		block.mesh = box
		var engine_material := StandardMaterial3D.new()
		engine_material.albedo_color = Color("3a3f44")
		engine_material.metallic = 0.8
		engine_material.roughness = 0.4
		block.material_override = engine_material
		block.position = Vector3(float(engine.x), float(engine.y), float(engine.z))
		root.add_child(block)
	var tyre := StandardMaterial3D.new()
	tyre.albedo_color = Color("1d1f22")
	tyre.roughness = 0.95
	var hub := StandardMaterial3D.new()
	hub.albedo_color = Color("b9c3c9")
	hub.metallic = 0.85
	hub.roughness = 0.3
	for wheel in source.get("wheels", []):
		for p in Design3D.wheel_positions(wheel):
			root.add_child(make_wheel_mesh(wheel, p, tyre, hub))
	return root

static func make_wheel_mesh(wheel: Dictionary, position: Vector3, tyre: Material, hub: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = position
	pivot.set_meta("wheel_id", wheel.id)
	var spinner := Node3D.new()
	spinner.name = "Spin"
	pivot.add_child(spinner)
	var r := float(wheel.radius)
	var w := float(wheel.get("width", 0.3))
	var tyre_mesh := CylinderMesh.new()
	tyre_mesh.top_radius = r
	tyre_mesh.bottom_radius = r
	tyre_mesh.height = w
	tyre_mesh.radial_segments = 28
	var tyre_instance := MeshInstance3D.new()
	tyre_instance.mesh = tyre_mesh
	tyre_instance.material_override = tyre
	tyre_instance.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	spinner.add_child(tyre_instance)
	var hub_mesh := CylinderMesh.new()
	hub_mesh.top_radius = r * 0.55
	hub_mesh.bottom_radius = r * 0.55
	hub_mesh.height = w * 1.04
	hub_mesh.radial_segments = 6
	var hub_instance := MeshInstance3D.new()
	hub_instance.mesh = hub_mesh
	hub_instance.material_override = hub
	hub_instance.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	spinner.add_child(hub_instance)
	return pivot

static func build_collision_overlay(source: Dictionary, cache: GeometryCache) -> Node3D:
	var root := Node3D.new()
	root.name = "CollisionOverlay"
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.35, 0.2, 0.35)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	for component in source.get("components", []):
		var result := cache.get_result(component)
		if not result.ok:
			continue
		for xf in Design3D.instances(component):
			for shape in DrawTo3DGodot.collision_shapes(result):
				var instance := MeshInstance3D.new()
				instance.mesh = shape.get_debug_mesh()
				instance.material_override = material
				instance.transform = xf
				root.add_child(instance)
	return root

func _setup_wheels() -> void:
	var visual := get_node("Visual")
	var pivots := {}
	for child in visual.get_children():
		if child.has_meta("wheel_id"):
			if not pivots.has(child.get_meta("wheel_id")):
				pivots[child.get_meta("wheel_id")] = []
			pivots[child.get_meta("wheel_id")].append(child)
	var com: Vector3 = vehicle_stats.com
	for wheel in design.get("wheels", []):
		var positions := Design3D.wheel_positions(wheel)
		for i in positions.size():
			var rest: Vector3 = positions[i]
			var travel := float(wheel.get("travel", 0.3))
			var friction: float = Design3D.MATERIALS.get(wheel.get("material", "Rubber"), Design3D.MATERIALS.Rubber).friction
			wheels.append({"id": wheel.id, "rest": rest, "mount": rest + Vector3.UP * travel * 0.5, "radius": float(wheel.radius),
				"travel": travel, "k": float(wheel.stiffness), "c": float(wheel.damping), "driven": bool(wheel.driven),
				"steer": bool(wheel.get("steer", false)), "steer_sign": 1.0 if rest.x >= com.x else -1.0, "friction": friction,
				"compression": 0.0, "grounded": false, "spin": 0.0, "load": 0.0, "slip": 0.0,
				"node": pivots.get(wheel.id, [])[i] if pivots.get(wheel.id, []).size() > i else null})

func speed() -> float:
	return linear_velocity.dot(global_basis.x)

func _physics_process(delta: float) -> void:
	var state_space := get_world_3d().direct_space_state
	var up := global_basis.y
	var forward_body := global_basis.x
	var com_global := global_transform * center_of_mass
	var forward_speed := linear_velocity.dot(forward_body)
	var steer_limit := MAX_STEER / (1.0 + absf(forward_speed) / 18.0)
	_steer = move_toward(_steer, steer_input * steer_limit, delta * 2.5)
	# Pass 1: suspension raycasts and normal loads.
	var contacts: Array = []
	var total_load := 0.0
	grounded_wheels = 0
	for wheel in wheels:
		var mount: Vector3 = global_transform * wheel.mount
		var reach: float = wheel.travel + wheel.radius
		var query := PhysicsRayQueryParameters3D.create(mount, mount - up * reach, LAYER_WORLD | LAYER_CARGO, [get_rid()])
		var hit := state_space.intersect_ray(query)
		wheel.grounded = not hit.is_empty()
		if hit.is_empty():
			wheel.compression = move_toward(wheel.compression, 0.0, delta * 2.0)
			wheel.load = 0.0
			contacts.append(null)
			continue
		var distance: float = mount.distance_to(hit.position)
		var raw: float = reach - distance
		var compression: float = clampf(raw, 0.0, wheel.travel)
		var rate: float = (compression - wheel.compression) / delta
		wheel.compression = compression
		var force: float = wheel.k * compression + wheel.c * rate
		if raw > wheel.travel:
			force += (raw - wheel.travel) * wheel.k * 12.0  # bump stop
		force = maxf(0.0, force)
		wheel.load = force
		total_load += force
		grounded_wheels += 1
		contacts.append(hit)
	# Drivetrain: power-limited torque through the fixed gear, shared by grounded driven wheels.
	var driven_grounded := 0
	var radius_sum := 0.0
	for i in wheels.size():
		if wheels[i].driven and contacts[i] != null:
			driven_grounded += 1
			radius_sum += wheels[i].radius
	var drive_per_wheel := 0.0
	engine_power_used = 0.0
	if driven_grounded > 0 and absf(throttle) > 0.01:
		var radius := radius_sum / driven_grounded
		var engine: Dictionary = design.get("engine", {})
		var power := float(engine.get("max_power", 0.0)) * (1.0 if throttle > 0.0 else REVERSE_POWER)
		var torque := VehicleForces.drive_torque(power, float(engine.get("max_torque", 0.0)), forward_speed / radius)
		drive_per_wheel = throttle * torque / radius / driven_grounded
		engine_power_used = absf(drive_per_wheel * driven_grounded * forward_speed)
	# Pass 2: tyre forces with a friction circle.
	for i in wheels.size():
		var wheel: Dictionary = wheels[i]
		var hit: Variant = contacts[i]
		if hit == null:
			continue
		var normal: Vector3 = hit.normal
		var point: Vector3 = hit.position
		var steer_angle: float = _steer * wheel.steer_sign if wheel.steer else 0.0
		var heading := global_basis * Vector3(cos(steer_angle), 0.0, -sin(steer_angle))
		var forward := (heading - normal * heading.dot(normal)).normalized()
		var side := normal.cross(forward).normalized()
		var velocity := linear_velocity + angular_velocity.cross(point - com_global)
		var collider: Object = hit.collider
		if collider is RigidBody3D:
			velocity -= collider.linear_velocity
		var v_long := velocity.dot(forward)
		var v_lat := velocity.dot(side)
		var mu: float = minf(wheel.friction, _surface_friction(collider))
		var load: float = wheel.load
		var share: float = mass * load / maxf(total_load, 1.0)
		var fx := 0.0
		if wheel.driven:
			fx += drive_per_wheel
		fx -= ROLLING_COEFFICIENT * load * clampf(v_long / 0.5, -1.0, 1.0)
		if brake > 0.0:
			fx -= clampf(v_long * share / delta * 0.5, -mu * load, mu * load) * brake
		var fy := -v_lat * share / delta * 0.5
		var limit: float = mu * load
		var total := sqrt(fx * fx + fy * fy)
		wheel.slip = 0.0
		if total > limit and total > 0.0:
			wheel.slip = 1.0 - limit / total
			fx *= limit / total
			fy *= limit / total
		var force := normal * load + forward * fx + side * fy
		apply_force(force, point - global_position)
		if collider is RigidBody3D:
			collider.apply_force(-force, point - collider.global_position)
		wheel.spin += v_long / wheel.radius * delta
	# Aerodynamic drag at the centre of mass (estimate: Cd from silhouette, calculated frontal area).
	var air_speed := linear_velocity.length()
	drag_force = 0.5 * VehicleForces.AIR_DENSITY * float(vehicle_stats.cd) * float(vehicle_stats.frontal_area) * air_speed * air_speed
	if air_speed > 0.01:
		apply_central_force(-linear_velocity / air_speed * drag_force)
	_update_wheel_visuals()

func _surface_friction(collider: Object) -> float:
	if collider == null:
		return 0.9
	if collider.has_meta("friction"):
		return float(collider.get_meta("friction"))
	if collider is StaticBody3D and collider.physics_material_override != null:
		return collider.physics_material_override.friction
	if collider is RigidBody3D and collider.physics_material_override != null:
		return collider.physics_material_override.friction
	return 0.9

func _update_wheel_visuals() -> void:
	for wheel in wheels:
		var node: Node3D = wheel.node
		if node == null:
			continue
		node.position = wheel.rest + Vector3.UP * (wheel.travel * 0.5 - (wheel.travel - wheel.compression)) if wheel.grounded else wheel.rest - Vector3.UP * wheel.travel * 0.5
		node.rotation = Vector3(0.0, _steer * wheel.steer_sign if wheel.steer else 0.0, 0.0)
		node.get_node("Spin").rotation = Vector3(0.0, 0.0, -wheel.spin)

## Places the vehicle so its lowest wheel touches y = ground at the given point, upright.
func place(at: Vector3, heading_yaw: float = 0.0) -> void:
	var lowest := INF
	for wheel in wheels:
		lowest = minf(lowest, wheel.rest.y - wheel.radius - wheel.travel * 0.5)
	if not is_finite(lowest):
		lowest = vehicle_stats.bounds.position.y
	lowest = minf(lowest, vehicle_stats.bounds.position.y)
	global_transform = Transform3D(Basis(Vector3.UP, heading_yaw), at - Vector3.UP * (lowest - 0.05))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	for wheel in wheels:
		wheel.compression = 0.0

func set_collision_overlay(enabled: bool) -> void:
	collision_overlay.visible = enabled
