class_name VehicleBuilder
extends RefCounted
## Converts the serialisable SI design into a self-contained physics rig.

const Model = preload("res://vehicle/vehicle_design.gd")
const Rig = preload("res://vehicle/vehicle_rig.gd")
const SI = preload("res://physics/units.gd")
const SCALE := SI.SCALE

static func build(design: Dictionary) -> VehicleRig:
	var rig := Rig.new()
	rig.name = "Vehicle"
	rig.design = design.duplicate(true)
	rig.stats = Model.stats(design)
	var body_groups := Model.groups(design)
	for group_index in body_groups.size():
		var properties := Model.group_stats(design, group_index, body_groups)
		var body := RigidBody2D.new()
		body.name = "Chassis" if group_index == 0 else "Body%d" % group_index
		body.mass = maxf(float(properties.mass), 1.0)
		body.center_of_mass_mode = RigidBody2D.CENTER_OF_MASS_MODE_CUSTOM
		body.center_of_mass = properties.com * SCALE
		body.inertia = maxf(float(properties.inertia) * SCALE * SCALE, 1.0)
		configure_body(body)
		body.angular_damp = 0.12
		var material := PhysicsMaterial.new()
		material.friction = material_friction(str(design.parts[body_groups[group_index][0]].get("material", "Wood")))
		material.bounce = 0.0
		body.physics_material_override = material
		rig.add_child(body)
		rig.bodies.append(body)
	if rig.bodies.is_empty():
		return rig
	rig.chassis = rig.bodies[0]
	for index in design.get("parts", []).size():
		rig.part_bodies[index] = rig.bodies[Model.group_for_part(design, index, body_groups)]
	var wheel_count := 0
	for part: Dictionary in design.get("parts", []):
		if part.get("kind") == "wheel":
			wheel_count += 1
	for index in design.get("parts", []).size():
		var part: Dictionary = design.parts[index]
		match str(part.get("kind", "")):
			"shape":
				var body: RigidBody2D = rig.part_bodies[index]
				var polygon: PackedVector2Array = Model.polygon(part)
				# One collision polygon per convex piece retains every concave recess.
				for convex: PackedVector2Array in Geometry2D.decompose_polygon_in_convex(polygon):
					var collision := CollisionPolygon2D.new()
					var pixels := PackedVector2Array()
					for point: Vector2 in convex:
						pixels.append(point * SCALE)
					collision.polygon = pixels
					body.add_child(collision)
			"engine":
				rig.engine_power += maxf(float(part.get("max_power", 0.0)), 0.0)
				rig.engine_torque += maxf(float(part.get("max_torque", 0.0)), 0.0)
			"wheel":
				add_wheel(rig, part, wheel_count, rig.part_bodies[index])
	for part: Dictionary in design.get("parts", []):
		if part.get("kind") in Model.MECHANISMS:
			add_mechanism(rig, part)
	return rig

static func add_mechanism(rig: VehicleRig, part: Dictionary) -> void:
	var a: RigidBody2D = rig.part_bodies.get(int(part.get("shape_a", -1)))
	var b: RigidBody2D = rig.part_bodies.get(int(part.get("shape_b", -1)))
	if a == null or b == null or a == b:
		return
	var anchor := Model.point(part.position) * SCALE
	var joint: Joint2D
	if part.kind == "spring":
		var spring := DampedSpringJoint2D.new()
		var offset := Model.point(part.get("end", part.position)) * SCALE - anchor
		spring.rotation = offset.angle() - PI * 0.5
		spring.length = maxf(offset.length(), 1.0)
		spring.rest_length = maxf(float(part.get("rest_length", offset.length() / SCALE)), 0.02) * SCALE
		var reduced_mass := a.mass * b.mass / (a.mass + b.mass)
		spring.stiffness = minf(clampf(float(part.get("stiffness", 3000.0)), 10.0, 200000.0), reduced_mass * 45.0 * 45.0)
		spring.damping = clampf(float(part.get("damping", 300.0)) / (2.0 * sqrt(spring.stiffness * reduced_mass)), 0.0, 1.0)
		joint = spring
	else:
		var pin := PinJoint2D.new()
		pin.softness = 0.0
		if bool(part.get("limits_enabled", false)):
			pin.angular_limit_enabled = true
			pin.angular_limit_lower = float(part.get("lower_angle", -PI))
			pin.angular_limit_upper = float(part.get("upper_angle", PI))
		joint = pin
		if part.kind == "powered_hinge":
			rig.motors.append({"part": part.duplicate(true), "a": a, "b": b, "target": 0.0, "last_torque": 0.0, "angle": 0.0, "input": 0.0, "was_active": false})
			rig.motor_energy_capacity += 60000.0
			rig.motor_energy += 60000.0
	joint.name = "Mechanism%d" % rig.joints.size()
	joint.position = anchor
	rig.add_child(joint)
	joint.node_a = joint.get_path_to(a)
	joint.node_b = joint.get_path_to(b)
	joint.disable_collision = true
	rig.joints.append(joint)
	a.add_collision_exception_with(b)

static func configure_body(body: RigidBody2D) -> void:
	body.collision_layer = 2
	body.collision_mask = 1 | 2 | 4
	body.continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
	body.linear_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	body.linear_damp = 0.0
	body.angular_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	body.angular_damp = 0.02
	body.can_sleep = false

static func add_wheel(rig: VehicleRig, part: Dictionary, wheel_count: int, mount: RigidBody2D) -> void:
	var wheel := RigidBody2D.new()
	wheel.name = "Wheel%d" % rig.wheels.size()
	var coordinates: Array = part.get("position", [0.0, 0.0])
	wheel.position = Vector2(float(coordinates[0]), float(coordinates[1])) * SCALE
	var radius := clampf(float(part.get("radius", 0.45)), 0.2, 1.5)
	# Limit solver mass disparity, without ever reducing the calculated wheel mass.
	wheel.mass = maxf(Model.part_mass(part), mount.mass / 30.0)
	wheel.inertia = 0.5 * wheel.mass * radius * radius * SCALE * SCALE
	configure_body(wheel)
	wheel.contact_monitor = true
	wheel.max_contacts_reported = 4
	var material := PhysicsMaterial.new()
	material.friction = material_friction(str(part.get("material", "Rubber")))
	material.bounce = 0.0
	wheel.physics_material_override = material
	var shape := CircleShape2D.new()
	shape.radius = radius * SCALE
	var collision := CollisionShape2D.new()
	collision.shape = shape
	wheel.add_child(collision)
	rig.add_child(wheel)
	rig.wheels.append(wheel)
	rig.wheel_parts.append(part.duplicate(true))
	rig.wheel_mounts.append(mount)
	if bool(part.get("driven", false)):
		rig.driven_wheels.append(wheel)
	var travel := clampf(float(part.get("travel", 0.3)), 0.05, 1.5) * SCALE
	var anchor := wheel.position - Vector2(0.0, travel * 0.5)
	var groove := GrooveJoint2D.new()
	groove.name = "Axle%d" % (rig.wheels.size() - 1)
	groove.position = anchor
	groove.length = travel
	groove.initial_offset = travel * 0.5
	rig.add_child(groove)
	groove.node_a = groove.get_path_to(mount)
	groove.node_b = groove.get_path_to(wheel)
	groove.disable_collision = true
	var spring := DampedSpringJoint2D.new()
	spring.name = "Suspension%d" % (rig.wheels.size() - 1)
	spring.position = anchor
	spring.length = travel * 0.5
	spring.rest_length = travel * 0.5
	var stiffness := clampf(float(part.get("stiffness", 26000.0)), 1000.0, 200000.0)
	# Keep natural frequency below the 120 Hz solver's useful range for light rigs.
	var sprung_mass := mount.mass / maxf(float(wheel_count), 1.0)
	var reduced_mass := wheel.mass * sprung_mass / (wheel.mass + sprung_mass)
	spring.stiffness = minf(stiffness, reduced_mass * 45.0 * 45.0)
	spring.damping = clampf(float(part.get("damping", 3000.0)) / (2.0 * sqrt(spring.stiffness * reduced_mass)), 0.05, 1.0)
	rig.add_child(spring)
	spring.node_a = spring.get_path_to(mount)
	spring.node_b = spring.get_path_to(wheel)
	spring.disable_collision = true

static func material_friction(material: String) -> float:
	return float(Model.MATERIALS.get(material, Model.MATERIALS["Rubber"]).friction)
