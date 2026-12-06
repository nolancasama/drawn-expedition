class_name VehicleRig
extends Node2D
## A built design. The editor only manipulates dictionaries; this node owns simulation.

const Forces = preload("res://physics/vehicle_forces.gd")
const Model = preload("res://vehicle/vehicle_design.gd")
const SI = preload("res://physics/units.gd")
const SCALE := SI.SCALE
const GRAVITY := SI.GRAVITY

var chassis: RigidBody2D
var bodies: Array[RigidBody2D] = []
var joints: Array[Joint2D] = []
var motors: Array[Dictionary] = []
var part_bodies: Dictionary = {}
var wheel_mounts: Array[RigidBody2D] = []
var motor_energy := 0.0
var motor_energy_capacity := 0.0
var motor_power_use := 0.0
var wheels: Array[RigidBody2D] = []
var driven_wheels: Array[RigidBody2D] = []
var design: Dictionary = {}
var stats: Dictionary = {}
var wheel_parts: Array[Dictionary] = []
var throttle := 0.0
var brake := 0.0
var power_use := 0.0
var engine_power := 0.0
var engine_torque := 0.0
var debug_draw := false

func set_mechanism_input(pair: int, direction: float) -> void:
	for motor in motors:
		if int(motor.part.get("key_pair", 0)) == pair:
			motor.input = clampf(direction, -1.0, 1.0)

func mechanism_hud() -> String:
	if motors.is_empty():
		return ""
	var labels: PackedStringArray = []
	for motor in motors:
		var label: String = Model.KEY_PAIRS[int(motor.part.get("key_pair", 0))]
		if not labels.has(label):
			labels.append(label)
	return "Hinges %s | energy %.0f%% (%.0f W)" % [", ".join(labels), 100.0 * motor_energy / maxf(motor_energy_capacity, 1.0), motor_power_use]

func set_controls(throttle_value: float, brake_value: float) -> void:
	throttle = clampf(throttle_value, -1.0, 1.0)
	brake = clampf(brake_value, 0.0, 1.0)

func velocity_mps() -> Vector2:
	return chassis.linear_velocity / SCALE if is_instance_valid(chassis) else Vector2.ZERO

func bounds_metres() -> Rect2:
	var result := Rect2()
	var first := true
	for index in design.get("parts", []).size():
		var part: Dictionary = design.parts[index]
		if part.get("kind") == "shape":
			var body: RigidBody2D = part_bodies.get(index, chassis)
			for point: Array in part.get("points", []):
				var vertex := (body.transform * (Vector2(float(point[0]), float(point[1])) * SCALE) - chassis.position) / SCALE
				if first:
					result = Rect2(vertex, Vector2.ZERO)
					first = false
				else:
					result = result.expand(vertex)
		elif part.get("kind") == "wheel":
			var coordinates: Array = part.get("position", [0.0, 0.0])
			var wheel_index := wheel_parts.find(part)
			var center := (wheels[wheel_index].position - chassis.position) / SCALE if wheel_index >= 0 else Vector2(float(coordinates[0]), float(coordinates[1]))
			var radius := float(part.get("radius", 0.45))
			var bounds := Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)
			result = bounds if first else result.merge(bounds)
			first = false
	return result

func _update_motors(delta: float) -> void:
	motor_power_use = 0.0
	for motor in motors:
		var a: RigidBody2D = motor.a
		var b: RigidBody2D = motor.b
		var part: Dictionary = motor.part
		var relative := b.rotation - a.rotation
		var omega := b.angular_velocity - a.angular_velocity
		var direction := float(motor.input)
		var speed := clampf(float(part.get("angular_speed", 0.8)), 0.05, 5.0)
		var desired_velocity := direction * speed
		if absf(direction) > 0.001:
			motor.target = clampf(float(motor.target) + desired_velocity * delta, relative - 0.5, relative + 0.5)
		elif bool(motor.was_active):
			motor.target = relative
		motor.was_active = absf(direction) > 0.001
		if bool(part.get("limits_enabled", false)):
			motor.target = clampf(float(motor.target), float(part.get("lower_angle", -PI)), float(part.get("upper_angle", PI)))
			if (relative <= float(part.get("lower_angle", -PI)) and desired_velocity < 0.0) or (relative >= float(part.get("upper_angle", PI)) and desired_velocity > 0.0):
				desired_velocity = 0.0
		var anchor := Model.point(part.position) * SCALE
		var inertia_a := a.inertia / (SCALE * SCALE) + a.mass * (a.center_of_mass - anchor).length_squared() / (SCALE * SCALE)
		var inertia_b := b.inertia / (SCALE * SCALE) + b.mass * (b.center_of_mass - anchor).length_squared() / (SCALE * SCALE)
		var reduced_inertia := inertia_b if a.freeze else inertia_a * inertia_b / maxf(inertia_a + inertia_b, 0.001)
		# Bounded physical servo: holding uses the same torque ceiling as motion.
		var requested := reduced_inertia * (144.0 * (float(motor.target) - relative) + 24.0 * (desired_velocity - omega))
		var limit := clampf(float(part.get("max_torque", 300.0)), 1.0, 5000.0)
		var torque := clampf(requested, -limit, limit)
		# Finite mechanism battery (recharged by the engine, see _physics_process); losses apply even while holding load.
		var watts := absf(torque * omega) / 0.8 + absf(torque) * speed * 0.1
		if watts * delta > motor_energy:
			var fraction := motor_energy / maxf(watts * delta, 0.0001)
			torque *= fraction
			watts *= fraction
		motor_energy = maxf(0.0, motor_energy - watts * delta)
		motor_power_use += watts
		motor.last_torque = torque
		motor.angle = relative
		a.apply_torque(-torque * SCALE * SCALE)
		b.apply_torque(torque * SCALE * SCALE)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(chassis):
		return
	_update_motors(delta)
	var velocity := velocity_mps()
	chassis.apply_central_force(Forces.drag_force(velocity, float(stats.get("cd", 0.8)), float(stats.get("frontal_area", 2.0))) * SCALE)
	var average_omega := 0.0
	for wheel: RigidBody2D in driven_wheels:
		average_omega += absf(wheel.angular_velocity)
	if not driven_wheels.is_empty():
		average_omega /= float(driven_wheels.size())
	# The engine recharges the mechanism battery with up to 10% of its output (80% efficient),
	# and that power is unavailable to the wheels: mechanisms cost real performance.
	var charge_power := 0.0
	if motor_energy_capacity > 0.0 and motor_energy < motor_energy_capacity:
		charge_power = engine_power * 0.1
		motor_energy = minf(motor_energy_capacity, motor_energy + charge_power * 0.8 * delta)
	var drive_power := engine_power - charge_power
	var torque := Forces.drive_torque(drive_power, engine_torque, average_omega) * throttle
	power_use = minf(drive_power, absf(torque) * average_omega) + charge_power
	var supported_mass := float(stats.get("mass", chassis.mass)) / maxf(float(wheels.size()), 1.0)
	for index in range(wheels.size()):
		var wheel := wheels[index]
		var part := wheel_parts[index]
		var radius := float(part.get("radius", 0.45))
		if driven_wheels.has(wheel):
			wheel.apply_torque(torque / float(driven_wheels.size()) * SCALE * SCALE)
		# Contact friction performs traction/slip. Resistance and brakes cannot create
		# energy or reverse a wheel within one tick, and do not act in mid-air.
		if wheel.get_contact_count() > 0:
			var normal_force := supported_mass * GRAVITY
			var friction := wheel.physics_material_override.friction
			var opposing := Forces.ROLLING_COEFFICIENT * normal_force * radius
			opposing += brake * friction * normal_force * radius
			var stop_torque := absf(wheel.angular_velocity) * wheel.inertia / (SCALE * SCALE * maxf(delta, 0.0001))
			wheel.apply_torque(-signf(wheel.angular_velocity) * minf(opposing, stop_torque) * SCALE * SCALE)
	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(chassis):
		return
	var paint := Color.from_string(str(design.get("color", "#49b8c8")), Color.CORNFLOWER_BLUE)
	for index in design.get("parts", []).size():
		var part: Dictionary = design.parts[index]
		var body: RigidBody2D = part_bodies.get(index, chassis)
		draw_set_transform_matrix(body.transform)
		if part.get("kind") == "shape":
			var polygon := PackedVector2Array()
			for coordinates: Array in part.get("points", []):
				polygon.append(Vector2(float(coordinates[0]), float(coordinates[1])) * SCALE)
			if polygon.size() >= 3:
				draw_colored_polygon(polygon, paint)
				polygon.append(polygon[0])
				draw_polyline(polygon, paint.lightened(0.4), 1.8, true)
		elif part.get("kind") == "engine":
			var coordinates: Array = part.get("position", [0.0, 0.0])
			var center := Vector2(float(coordinates[0]), float(coordinates[1])) * SCALE
			draw_rect(Rect2(center - Vector2(13.0, 10.0), Vector2(26.0, 20.0)), Color("d8994c"))
			draw_line(center + Vector2(-8.0, -3.0), center + Vector2(8.0, -3.0), Color("5b3e2c"), 3.0)
	if debug_draw:
		for body in bodies:
			draw_set_transform_matrix(body.transform)
			draw_circle(body.center_of_mass, 6.0, Color.YELLOW)
			draw_line(body.center_of_mass - Vector2(9.0, 0.0), body.center_of_mass + Vector2(9.0, 0.0), Color.BLACK, 1.0)
			draw_line(body.center_of_mass - Vector2(0.0, 9.0), body.center_of_mass + Vector2(0.0, 9.0), Color.BLACK, 1.0)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	for index in range(wheels.size()):
		var wheel := wheels[index]
		var coordinates: Array = wheel_parts[index].get("position", [0.0, 0.0])
		var mount := wheel_mounts[index].transform * (Vector2(float(coordinates[0]), float(coordinates[1])) * SCALE - Vector2(0.0, 12.0))
		draw_line(mount, wheel.position, Color("adc5d4"), 4.0, true)
		draw_set_transform_matrix(wheel.transform)
		var radius := float(wheel_parts[index].get("radius", 0.45)) * SCALE
		draw_circle(Vector2.ZERO, radius, Color("17202b"))
		draw_arc(Vector2.ZERO, radius - 2.0, 0.0, TAU, 32, Color("667788"), 3.0, true)
		for spoke in range(6):
			var direction := Vector2.from_angle(float(spoke) * TAU / 6.0)
			draw_line(direction * 4.0, direction * radius * 0.73, Color("8b9ca8"), 2.0, true)
		draw_circle(Vector2.ZERO, 5.0, Color("f0bd69") if wheel_parts[index].get("driven", false) else Color("c4d0d8"))
		draw_set_transform_matrix(Transform2D.IDENTITY)
	for index in design.get("parts", []).size():
		var part: Dictionary = design.parts[index]
		if part.get("kind") not in Model.MECHANISMS:
			continue
		var body: RigidBody2D = part_bodies.get(index, chassis)
		var anchor: Vector2 = body.transform * (Model.point(part.position) * SCALE)
		if part.kind == "spring":
			var end_body: RigidBody2D = part_bodies.get(int(part.shape_b), chassis)
			var end: Vector2 = end_body.transform * (Model.point(part.end) * SCALE)
			draw_line(anchor, end, Color("adc5d4"), 3.0, true)
		else:
			draw_circle(anchor, 6.0, Color("f0bd69") if part.kind == "powered_hinge" else Color("adc5d4"))
			draw_circle(anchor, 2.0, Color("17202b"))
	if debug_draw:
		draw_line(chassis.position, chassis.position + velocity_mps() * 7.0, Color.GREEN_YELLOW, 2.0, true)
