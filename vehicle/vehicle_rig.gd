class_name VehicleRig
extends Node2D
## A built design. The editor only manipulates dictionaries; this node owns simulation.

const Forces = preload("res://physics/vehicle_forces.gd")
const SI = preload("res://physics/units.gd")
const SCALE := SI.SCALE
const GRAVITY := SI.GRAVITY

var chassis: RigidBody2D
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

func set_controls(throttle_value: float, brake_value: float) -> void:
	throttle = clampf(throttle_value, -1.0, 1.0)
	brake = clampf(brake_value, 0.0, 1.0)

func velocity_mps() -> Vector2:
	return chassis.linear_velocity / SCALE if is_instance_valid(chassis) else Vector2.ZERO

func bounds_metres() -> Rect2:
	var result := Rect2()
	var first := true
	for part: Dictionary in design.get("parts", []):
		if part.get("kind") == "shape":
			for point: Array in part.get("points", []):
				var vertex := Vector2(float(point[0]), float(point[1]))
				if first:
					result = Rect2(vertex, Vector2.ZERO)
					first = false
				else:
					result = result.expand(vertex)
		elif part.get("kind") == "wheel":
			var coordinates: Array = part.get("position", [0.0, 0.0])
			var center := Vector2(float(coordinates[0]), float(coordinates[1]))
			var radius := float(part.get("radius", 0.45))
			var bounds := Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)
			result = bounds if first else result.merge(bounds)
			first = false
	return result

func _physics_process(delta: float) -> void:
	if not is_instance_valid(chassis):
		return
	var velocity := velocity_mps()
	chassis.apply_central_force(Forces.drag_force(velocity, float(stats.get("cd", 0.8)), float(stats.get("frontal_area", 2.0))) * SCALE)
	var average_omega := 0.0
	for wheel: RigidBody2D in driven_wheels:
		average_omega += absf(wheel.angular_velocity)
	if not driven_wheels.is_empty():
		average_omega /= float(driven_wheels.size())
	var torque := Forces.drive_torque(engine_power, engine_torque, average_omega) * throttle
	power_use = minf(engine_power, absf(torque) * average_omega)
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
	draw_set_transform_matrix(chassis.transform)
	for part: Dictionary in design.get("parts", []):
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
		draw_circle(chassis.center_of_mass, 6.0, Color.YELLOW)
		draw_line(chassis.center_of_mass - Vector2(9.0, 0.0), chassis.center_of_mass + Vector2(9.0, 0.0), Color.BLACK, 1.0)
		draw_line(chassis.center_of_mass - Vector2(0.0, 9.0), chassis.center_of_mass + Vector2(0.0, 9.0), Color.BLACK, 1.0)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	for index in range(wheels.size()):
		var wheel := wheels[index]
		var coordinates: Array = wheel_parts[index].get("position", [0.0, 0.0])
		var mount := chassis.transform * (Vector2(float(coordinates[0]), float(coordinates[1])) * SCALE - Vector2(0.0, 12.0))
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
	if debug_draw:
		draw_line(chassis.position, chassis.position + velocity_mps() * 7.0, Color.GREEN_YELLOW, 2.0, true)
