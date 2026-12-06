class_name VehicleForces
extends RefCounted
## All inputs/outputs are SI. Conversion to Godot pixel units happens at the rig.

const SI = preload("res://physics/units.gd")
const AIR_DENSITY := SI.AIR_DENSITY
const GEAR_RATIO := 6.0
const ROLLING_COEFFICIENT := 0.018

static func drive_torque(power: float, peak_torque: float, wheel_omega: float) -> float:
	var engine_omega := absf(wheel_omega) * GEAR_RATIO
	return minf(peak_torque, power / maxf(engine_omega, 0.1)) * GEAR_RATIO

static func drag_force(velocity: Vector2, cd: float, area: float) -> Vector2:
	return -velocity * velocity.length() * (0.5 * AIR_DENSITY * cd * area)

static func resistance_at_speed(speed: float, mass: float, cd: float, area: float) -> float:
	return 0.5 * AIR_DENSITY * cd * area * speed * speed + ROLLING_COEFFICIENT * mass * SI.GRAVITY

static func estimated_top_speed(power: float, mass: float, cd: float, area: float) -> float:
	var low := 0.0
	var high := 150.0
	for _iteration in range(48):
		var speed := (low + high) * 0.5
		if resistance_at_speed(speed, mass, cd, area) * speed > power:
			high = speed
		else:
			low = speed
	return (low + high) * 0.5
