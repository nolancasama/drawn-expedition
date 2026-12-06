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
	var body := RigidBody2D.new()
	body.name = "Chassis"
	body.mass = maxf(float(rig.stats.get("body_mass", 50.0)), 1.0)
	body.center_of_mass_mode = RigidBody2D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = rig.stats.get("body_com", Vector2.ZERO) * SCALE
	body.inertia = maxf(float(rig.stats.get("body_inertia", 20.0)) * SCALE * SCALE, 1.0)
	configure_body(body)
	body.angular_damp = 0.12
	var chassis_material := PhysicsMaterial.new()
	chassis_material.friction = 0.65
	chassis_material.bounce = 0.0
	body.physics_material_override = chassis_material
	rig.add_child(body)
	rig.chassis = body
	var wheel_count := 0
	for part: Dictionary in design.get("parts", []):
		if part.get("kind") == "wheel":
			wheel_count += 1
	for part: Dictionary in design.get("parts", []):
		match str(part.get("kind", "")):
			"shape":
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
				add_wheel(rig, part, wheel_count)
	return rig

static func configure_body(body: RigidBody2D) -> void:
	body.collision_layer = 2
	body.collision_mask = 1
	body.continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
	body.linear_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	body.linear_damp = 0.0
	body.angular_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	body.angular_damp = 0.02
	body.can_sleep = false

static func add_wheel(rig: VehicleRig, part: Dictionary, wheel_count: int) -> void:
	var wheel := RigidBody2D.new()
	wheel.name = "Wheel%d" % rig.wheels.size()
	var coordinates: Array = part.get("position", [0.0, 0.0])
	wheel.position = Vector2(float(coordinates[0]), float(coordinates[1])) * SCALE
	var radius := clampf(float(part.get("radius", 0.45)), 0.2, 1.5)
	# Limit solver mass disparity, without ever reducing the calculated wheel mass.
	wheel.mass = maxf(Model.part_mass(part), rig.chassis.mass / 30.0)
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
	groove.node_a = groove.get_path_to(rig.chassis)
	groove.node_b = groove.get_path_to(wheel)
	groove.disable_collision = true
	var spring := DampedSpringJoint2D.new()
	spring.name = "Suspension%d" % (rig.wheels.size() - 1)
	spring.position = anchor
	spring.length = travel * 0.5
	spring.rest_length = travel * 0.5
	var stiffness := clampf(float(part.get("stiffness", 26000.0)), 1000.0, 200000.0)
	# Keep natural frequency below the 120 Hz solver's useful range for light rigs.
	var sprung_mass := rig.chassis.mass / maxf(float(wheel_count), 1.0)
	var reduced_mass := wheel.mass * sprung_mass / (wheel.mass + sprung_mass)
	spring.stiffness = minf(stiffness, reduced_mass * 45.0 * 45.0)
	spring.damping = clampf(float(part.get("damping", 3000.0)) / (2.0 * sqrt(spring.stiffness * reduced_mass)), 0.05, 1.0)
	rig.add_child(spring)
	spring.node_a = spring.get_path_to(rig.chassis)
	spring.node_b = spring.get_path_to(wheel)
	spring.disable_collision = true

static func material_friction(material: String) -> float:
	return float(Model.MATERIALS.get(material, Model.MATERIALS["Rubber"]).friction)
