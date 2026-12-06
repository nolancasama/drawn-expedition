class_name VehicleDesign
extends RefCounted
## Geometry stays in metres and JSON-compatible arrays. No physics nodes live here.

const WIDTH := 1.8
const MATERIALS := {
	"Steel": {"density": 7850.0, "friction": 0.55},
	"Aluminum": {"density": 2700.0, "friction": 0.45},
	"Wood": {"density": 600.0, "friction": 0.65},
	"Rubber": {"density": 1100.0, "friction": 1.25},
}
const CONNECTION_TOLERANCE := 0.04
const KEY_PAIRS := ["1/2", "3/4", "5/6", "Q/E", "Z/X"]
const MECHANISMS := ["hinge", "powered_hinge", "spring"]

static func starter() -> Dictionary:
	return {"name": "Woodland Cart", "color": "5bb8caff", "parts": [
		{"kind": "shape", "points": [[-2.0, -0.7], [2.0, -0.7], [2.0, 0.5], [-2.0, 0.5]], "material": "Wood"},
		{"kind": "wheel", "position": [-1.3, 0.8], "radius": 0.45, "material": "Rubber", "driven": true, "stiffness": 26000.0, "damping": 3000.0, "travel": 0.3},
		{"kind": "wheel", "position": [1.3, 0.8], "radius": 0.45, "material": "Rubber", "driven": true, "stiffness": 26000.0, "damping": 3000.0, "travel": 0.3},
		{"kind": "engine", "position": [0.0, 0.0], "max_power": 12000.0, "max_torque": 130.0, "mass": 45.0},
	]}

static func clone(design: Dictionary) -> Dictionary:
	return design.duplicate(true)

static func point(value: Array) -> Vector2:
	return Vector2(float(value[0]), float(value[1]))

static func polygon(part: Dictionary) -> PackedVector2Array:
	var result := PackedVector2Array()
	for value in part.get("points", []):
		if value is Array and value.size() == 2:
			result.append(point(value))
	return result

static func signed_area(poly: PackedVector2Array) -> float:
	var total := 0.0
	for i in poly.size():
		total += poly[i].cross(poly[(i + 1) % poly.size()])
	return total * 0.5

static func centroid(poly: PackedVector2Array) -> Vector2:
	var weighted := Vector2.ZERO
	var cross_sum := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var cross := a.cross(b)
		weighted += (a + b) * cross
		cross_sum += cross
	if absf(cross_sum) < 0.000001:
		return Vector2.ZERO
	return weighted / (3.0 * cross_sum)

static func perimeter(poly: PackedVector2Array) -> float:
	var total := 0.0
	for i in poly.size():
		total += poly[i].distance_to(poly[(i + 1) % poly.size()])
	return total

static func part_mass(part: Dictionary) -> float:
	var density: float = MATERIALS.get(part.get("material", "Wood"), MATERIALS.Wood).density
	match part.get("kind", ""):
		"shape":
			var poly := polygon(part)
			return (perimeter(poly) * 0.01 + absf(signed_area(poly)) * 0.008) * WIDTH * density
		"wheel":
			return maxf(4.0, PI * pow(float(part.get("radius", 0.45)), 2.0) * WIDTH * 0.08 * density)
		"engine":
			return float(part.get("mass", 45.0))
		"hinge", "powered_hinge", "spring":
			return 8.0 if part.get("kind") == "powered_hinge" else 2.0
	return 0.0

static func groups(design: Dictionary) -> Array:
	# An explicit joint is a cut in the weld graph, including indirect weld paths.
	# Unconstrained touching panels retain Phase A's rigid fusion behaviour.
	var parts: Array = design.get("parts", [])
	var result: Array = []
	var cuts: Array = []
	for index in parts.size():
		if parts[index].get("kind") == "shape":
			result.append([index])
		elif parts[index].get("kind") in MECHANISMS:
			cuts.append([int(parts[index].get("shape_a", -1)), int(parts[index].get("shape_b", -1))])
	var changed := true
	while changed:
		changed = false
		for a in result.size():
			for b in range(a + 1, result.size()):
				var forbidden := false
				for cut in cuts:
					if (result[a].has(cut[0]) and result[b].has(cut[1])) or (result[a].has(cut[1]) and result[b].has(cut[0])):
						forbidden = true
				if forbidden:
					continue
				var touches := false
				for i in result[a]:
					for j in result[b]:
						if touching(polygon(parts[i]), polygon(parts[j])):
							touches = true
				if touches:
					result[a].append_array(result[b])
					result.remove_at(b)
					changed = true
					break
			if changed:
				break
	return result

static func group_for_part(design: Dictionary, index: int, body_groups: Array = []) -> int:
	var parts: Array = design.get("parts", [])
	if index < 0 or index >= parts.size():
		return -1
	if body_groups.is_empty():
		body_groups = groups(design)
	var part: Dictionary = parts[index]
	var mount := int(part.get("mount_shape", part.get("shape_a", index)))
	for group_index in body_groups.size():
		if body_groups[group_index].has(mount):
			return group_index
	var position := point(part.get("position", [0.0, 0.0]))
	var nearest := INF
	var found := -1
	for group_index in body_groups.size():
		for shape_index in body_groups[group_index]:
			var distance := distance_to_polygon(position, polygon(parts[shape_index]))
			if distance < nearest:
				nearest = distance
				found = group_index
	return found

static func group_stats(design: Dictionary, group_index: int, body_groups: Array = []) -> Dictionary:
	if body_groups.is_empty():
		body_groups = groups(design)
	var items: Array = []
	var mass_value := 0.0
	var weighted := Vector2.ZERO
	var parts: Array = design.get("parts", [])
	for index in parts.size():
		var part: Dictionary = parts[index]
		if part.get("kind") == "wheel" or group_for_part(design, index, body_groups) != group_index:
			continue
		var mass_part := part_mass(part)
		var center := point(part.get("position", [0.0, 0.0]))
		var moment := mass_part * 0.08
		if part.get("kind") == "shape":
			var properties := _shell_properties(part)
			center = properties.com
			moment = properties.inertia
		mass_value += mass_part
		weighted += mass_part * center
		items.append({"mass": mass_part, "center": center, "moment": moment})
	var com := weighted / maxf(mass_value, 0.001)
	var inertia := 0.0
	for item in items:
		inertia += item.moment + item.mass * item.center.distance_squared_to(com)
	return {"mass": mass_value, "com": com, "inertia": inertia}

static func self_intersects(poly: PackedVector2Array) -> bool:
	for i in poly.size():
		var next := (i + 1) % poly.size()
		if poly[i].distance_to(poly[next]) < 0.0001:
			return true
		for j in range(i + 1, poly.size()):
			var end := (j + 1) % poly.size()
			if i == j or next == j or end == i:
				continue
			if Geometry2D.segment_intersects_segment(poly[i], poly[next], poly[j], poly[end]) != null:
				return true
	return false

static func distance_to_polygon(position: Vector2, poly: PackedVector2Array) -> float:
	if poly.size() < 3:
		return INF
	if Geometry2D.is_point_in_polygon(position, poly):
		return 0.0
	var distance := INF
	for i in poly.size():
		distance = minf(distance, position.distance_to(Geometry2D.get_closest_point_to_segment(position, poly[i], poly[(i + 1) % poly.size()])))
	return distance

static func touching(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if not Geometry2D.intersect_polygons(a, b).is_empty():
		return true
	for p in a:
		if distance_to_polygon(p, b) <= CONNECTION_TOLERANCE:
			return true
	for p in b:
		if distance_to_polygon(p, a) <= CONNECTION_TOLERANCE:
			return true
	return false

static func validate(design: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var invalid: Dictionary = {}
	var shapes: Array[int] = []
	var driven := 0
	var engines := 0
	var parts: Array = design.get("parts", [])
	for i in parts.size():
		var part: Dictionary = parts[i]
		var reason := ""
		match part.get("kind", ""):
			"shape":
				var poly := polygon(part)
				if poly.size() < 3 or absf(signed_area(poly)) < 0.004:
					reason = "Shape needs three vertices and a nonzero area."
				elif self_intersects(poly):
					reason = "Shape crosses itself."
				elif Geometry2D.decompose_polygon_in_convex(poly).is_empty():
					reason = "Shape cannot be decomposed."
				else:
					for vertex in poly:
						if not vertex.is_finite() or vertex.abs().x > 40.0 or vertex.abs().y > 40.0:
							reason = "Keep geometry within 40 m of the origin."
				if reason.is_empty():
					shapes.append(i)
			"wheel":
				var radius := float(part.get("radius", 0.0))
				if not is_finite(radius) or radius < 0.2 or radius > 1.5:
					reason = "Wheel radius must be 0.2–1.5 m."
				if float(part.get("stiffness", 26000.0)) < 1000.0 or float(part.get("damping", 3000.0)) < 100.0 or float(part.get("travel", 0.3)) < 0.05 or float(part.get("travel", 0.3)) > 1.0:
					reason = "Suspension stiffness/damping or travel is outside safe limits."
				if part.get("driven", false):
					driven += 1
			"engine":
				engines += 1
				if float(part.get("mass", 0.0)) < 5.0 or float(part.get("max_power", 0.0)) <= 0.0 or float(part.get("max_power", 0.0)) > 200000.0 or float(part.get("max_torque", 0.0)) <= 0.0 or float(part.get("max_torque", 0.0)) > 3000.0:
					reason = "Engine needs positive power/torque and at least 5 kg mass."
			"hinge", "powered_hinge", "spring":
				var a := int(part.get("shape_a", -1))
				var b := int(part.get("shape_b", -1))
				if a < 0 or b < 0 or a >= parts.size() or b >= parts.size() or a == b:
					reason = "Joint must connect two different shapes."
				elif parts[a].get("kind") != "shape" or parts[b].get("kind") != "shape":
					reason = "Joint endpoints must reference shapes."
				if part.kind == "powered_hinge":
					if int(part.get("key_pair", 0)) < 0 or int(part.get("key_pair", 0)) >= KEY_PAIRS.size():
						reason = "Choose an available motor key pair."
					if not is_finite(float(part.get("max_torque", 300.0))) or float(part.get("max_torque", 300.0)) < 1.0 or float(part.get("max_torque", 300.0)) > 5000.0 or not is_finite(float(part.get("angular_speed", 0.8))) or float(part.get("angular_speed", 0.8)) < 0.05 or float(part.get("angular_speed", 0.8)) > 5.0:
						reason = "Motor torque must be 1–5000 N·m and speed 0.05–5 rad/s."
					if bool(part.get("limits_enabled", false)) and (not is_finite(float(part.get("lower_angle", -PI))) or not is_finite(float(part.get("upper_angle", PI))) or float(part.get("lower_angle", -PI)) >= float(part.get("upper_angle", PI))):
						reason = "Motor lower angle must be below upper angle."
				if part.kind == "spring":
					var end: Array = part.get("end", [])
					if end.size() != 2 or not point(end).is_finite():
						reason = "Spring needs a finite second anchor."
					if not is_finite(float(part.get("stiffness", 3000.0))) or float(part.get("stiffness", 3000.0)) < 10.0 or float(part.get("stiffness", 3000.0)) > 200000.0 or not is_finite(float(part.get("damping", 300.0))) or float(part.get("damping", 300.0)) < 0.0 or not is_finite(float(part.get("rest_length", 1.0))) or float(part.get("rest_length", 1.0)) < 0.02:
						reason = "Spring needs positive stiffness/rest length and nonnegative damping."
			_:
				reason = "Unknown part type."
		if part.get("kind", "") in ["shape", "wheel"] and not MATERIALS.has(part.get("material", "")):
			reason = "Choose a supported material."
		if part.get("kind", "") in ["wheel", "engine", "hinge", "powered_hinge", "spring"]:
			var pos: Array = part.get("position", [])
			if pos.size() != 2 or not point(pos).is_finite() or point(pos).abs().x > 40.0 or point(pos).abs().y > 40.0:
				reason = "Component needs a valid position within 40 m."
		if not reason.is_empty():
			invalid[i] = reason
	if shapes.is_empty():
		errors.append("Draw at least one valid chassis shape.")
	else:
		var body_groups := groups(design)
		var connected: Array[int] = [0]
		var changed := true
		while changed:
			changed = false
			for i in parts.size():
				var joint: Dictionary = parts[i]
				if invalid.has(i) or joint.get("kind") not in MECHANISMS:
					continue
				var a := group_for_part(design, int(joint.shape_a), body_groups)
				var b := group_for_part(design, int(joint.shape_b), body_groups)
				if a == b:
					invalid[i] = "Joint endpoints must belong to different rigid groups."
					continue
				var anchor := point(joint.position)
				var end := point(joint.get("end", joint.position)) if joint.kind == "spring" else anchor
				if distance_to_polygon(anchor, polygon(parts[int(joint.shape_a)])) > 0.15 or distance_to_polygon(end, polygon(parts[int(joint.shape_b)])) > 0.15:
					invalid[i] = "Joint anchors must sit on their referenced shapes."
					continue
				if connected.has(a) and not connected.has(b):
					connected.append(b)
					changed = true
				elif connected.has(b) and not connected.has(a):
					connected.append(a)
					changed = true
		for group_index in body_groups.size():
			if not connected.has(group_index):
				for i in body_groups[group_index]:
					invalid[i] = "Shape group must connect through a hinge or spring."
		for i in parts.size():
			var part: Dictionary = parts[i]
			if invalid.has(i) or part.get("kind", "") not in ["wheel", "engine"]:
				continue
			var nearest := INF
			var mounted_group := group_for_part(design, i, body_groups)
			if mounted_group >= 0:
				for j in body_groups[mounted_group]:
					nearest = minf(nearest, distance_to_polygon(point(part.position), polygon(parts[j])))
			var reach := CONNECTION_TOLERANCE
			if part.kind == "wheel":
				reach += float(part.radius) + float(part.get("travel", 0.3)) * 0.5
			if nearest > reach:
				invalid[i] = "Engine must sit on a shape." if part.kind == "engine" else "Wheel axle cannot reach the chassis."
	if driven == 0:
		errors.append("Choose at least one driven wheel.")
	if engines == 0:
		errors.append("Place an engine on the chassis.")
	for i in invalid:
		errors.append("Part %d: %s" % [int(i) + 1, invalid[i]])
	if invalid.is_empty() and not shapes.is_empty():
		var values := stats(design)
		if values.mass < 50.0 or values.mass > 3000.0:
			errors.append("Vehicle mass must be 50–3000 kg.")
		for part in parts:
			if part.kind == "wheel" and (values.body_mass / part_mass(part) > 30.0 or values.body_mass / part_mass(part) < 0.2):
				warnings.append("Extreme chassis/wheel mass ratio: suspension uses clamped effective wheel mass for stability.")
				break
	return {"valid": errors.is_empty(), "errors": errors, "invalid_parts": invalid, "warnings": warnings}

static func _inertia(poly: PackedVector2Array, mass_value: float) -> float:
	# Exact uniform polygon polar moment about its centroid, then parallel axis.
	var cross_sum := 0.0
	var moment := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var cross := a.cross(b)
		cross_sum += cross
		moment += cross * (a.dot(a) + a.dot(b) + b.dot(b))
	if absf(cross_sum) < 0.00001:
		return mass_value * 0.01
	return maxf(mass_value * (moment / (6.0 * cross_sum) - centroid(poly).length_squared()), mass_value * 0.001)

static func _shell_properties(part: Dictionary) -> Dictionary:
	var poly := polygon(part)
	var density: float = MATERIALS.get(part.get("material", "Wood"), MATERIALS.Wood).density
	var line_density := 0.01 * WIDTH * density
	var shell_mass := perimeter(poly) * line_density
	var fill_mass := absf(signed_area(poly)) * 0.008 * WIDTH * density
	var fill_center := centroid(poly)
	var weighted := fill_center * fill_mass
	var origin_inertia := _inertia(poly, fill_mass) + fill_mass * fill_center.length_squared()
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var edge_mass := a.distance_to(b) * line_density
		weighted += (a + b) * 0.5 * edge_mass
		origin_inertia += edge_mass * (a.dot(a) + a.dot(b) + b.dot(b)) / 3.0
	var mass_value := shell_mass + fill_mass
	var center := weighted / maxf(mass_value, 0.001)
	return {"com": center, "inertia": maxf(0.001, origin_inertia - mass_value * center.length_squared())}

static func stats(design: Dictionary) -> Dictionary:
	var masses: Array[Dictionary] = []
	var total := 0.0
	var body_mass := 0.0
	var weighted := Vector2.ZERO
	var body_weighted := Vector2.ZERO
	var power := 0.0
	var min_corner := Vector2(INF, INF)
	var max_corner := Vector2(-INF, -INF)
	var wheel_left := INF
	var wheel_right := -INF
	var wheel_bottom := -INF
	var chassis_bottom := -INF
	var nose: Array[Vector2] = []
	var tail: Array[Vector2] = []
	var raw_body_mass := 0.0
	var body_groups := groups(design)
	for part in design.get("parts", []):
		if part.kind != "wheel":
			raw_body_mass += part_mass(part)
	for part in design.get("parts", []):
		var mass_value := part_mass(part)
		var position := Vector2.ZERO
		var local_inertia := 0.0
		if part.kind == "shape":
			var poly := polygon(part)
			var properties := _shell_properties(part)
			position = properties.com
			local_inertia = properties.inertia
			for p in poly:
				min_corner = min_corner.min(p)
				max_corner = max_corner.max(p)
				chassis_bottom = maxf(chassis_bottom, p.y)
				nose.append(p)
				tail.append(p)
		else:
			position = point(part.get("position", [0.0, 0.0]))
			if part.kind == "wheel":
				var radius := float(part.radius)
				var group_index := group_for_part(design, design.parts.find(part), body_groups)
				var mount_mass := float(group_stats(design, group_index, body_groups).mass) if group_index >= 0 else raw_body_mass
				mass_value = maxf(mass_value, mount_mass / 30.0)
				local_inertia = mass_value * radius * radius * 0.5
				min_corner = min_corner.min(position - Vector2.ONE * radius)
				max_corner = max_corner.max(position + Vector2.ONE * radius)
				wheel_left = minf(wheel_left, position.x)
				wheel_right = maxf(wheel_right, position.x)
				wheel_bottom = maxf(wheel_bottom, position.y + radius)
			else:
				local_inertia = mass_value * 0.08
				power += float(part.get("max_power", 0.0))
		masses.append({"mass": mass_value, "position": position, "inertia": local_inertia, "wheel": part.kind == "wheel"})
		total += mass_value
		weighted += position * mass_value
		if part.kind != "wheel":
			body_mass += mass_value
			body_weighted += position * mass_value
	var com := weighted / maxf(total, 0.001)
	var body_com := body_weighted / maxf(body_mass, 0.001)
	var inertia := 0.0
	var body_inertia := 0.0
	for item in masses:
		inertia += item.inertia + item.mass * item.position.distance_squared_to(com)
		if not item.wheel:
			body_inertia += item.inertia + item.mass * item.position.distance_squared_to(body_com)
	if not min_corner.is_finite():
		min_corner = Vector2.ZERO
		max_corner = Vector2.ONE
	var dimensions := max_corner - min_corner
	var clearance := maxf(0.0, wheel_bottom - chassis_bottom) if is_finite(wheel_bottom) and is_finite(chassis_bottom) else 0.0
	# Silhouette features are geometric estimates, never a vehicle-style classifier.
	var nose_slope := 0.0
	var taper := 0.0
	for p in nose:
		if p.x > max_corner.x - dimensions.x * 0.3:
			nose_slope = maxf(nose_slope, (max_corner.x - p.x) / maxf(dimensions.y, 0.1))
	for p in tail:
		if p.x < min_corner.x + dimensions.x * 0.25:
			taper = maxf(taper, (p.x - min_corner.x) / maxf(dimensions.y, 0.1))
	var cd := clampf(0.95 - 0.3 * minf(nose_slope, 1.0) - 0.2 * minf(taper, 1.0) + 0.12 * minf(clearance, 1.5), 0.3, 1.4)
	return {"mass": total, "com": com, "inertia": inertia, "body_mass": body_mass, "body_com": body_com, "body_inertia": body_inertia, "wheelbase": maxf(0.0, wheel_right - wheel_left) if is_finite(wheel_left) else 0.0, "ground_clearance": clearance, "cd": cd, "frontal_area": maxf(0.1, dimensions.y * WIDTH), "power": power, "power_weight": power / maxf(total, 0.001), "bounds": Rect2(min_corner, dimensions)}
