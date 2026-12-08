class_name Design3D
extends RefCounted
## 3D vehicle construction data. Pure JSON-compatible Dictionaries, SI units.
## Frame: +X forward, +Y up, +Z to the vehicle's right. The side view looks from +Z.
## Bodies are side profiles drawn in the XY plane and extruded across Z by the shared
## draw-to-3d module (addons/draw_to_3d, via GeometryCache). The game never builds
## geometry itself.

const FORMAT := "drawn-expedition-vehicle3d"
const VERSION := 1
const CONSTRUCTIONS := ["solid", "shell", "open", "panel"]
const CONSTRUCTION_LABELS := {"solid": "Solid", "shell": "Hollow shell", "open": "Open-top container", "panel": "Thin panel"}
const MATERIALS := {
	"Steel": {"density": 7850.0, "friction": 0.55, "wall": 0.003, "metal": 0.7, "rough": 0.45},
	"Aluminum": {"density": 2700.0, "friction": 0.45, "wall": 0.004, "metal": 0.6, "rough": 0.35},
	"Wood": {"density": 600.0, "friction": 0.65, "wall": 0.012, "metal": 0.0, "rough": 0.85},
	"Rubber": {"density": 1100.0, "friction": 1.0, "wall": 0.01, "metal": 0.0, "rough": 0.95},
}
const TOUCH_TOLERANCE := 0.06
const LIMIT := 40.0

static func starter() -> Dictionary:
	return from_2d(VehicleDesign.starter())

static func empty_design(design_name: String = "Untitled") -> Dictionary:
	return {"format": FORMAT, "version": VERSION, "name": design_name, "color": "5bb8caff", "next_id": 1,
		"components": [], "wheels": [], "engine": {"x": 0.0, "y": 0.8, "z": 0.0, "max_power": 12000.0, "max_torque": 130.0, "mass": 45.0}}

static func clone(design: Dictionary) -> Dictionary:
	return design.duplicate(true)

static func new_id(design: Dictionary, prefix: String) -> String:
	var next := int(design.get("next_id", 1))
	design["next_id"] = next + 1
	return "%s%d" % [prefix, next]

static func make_component(design: Dictionary, outer: Array, material: String = "Aluminum") -> Dictionary:
	var count := 0
	for c in design.components:
		count += 1
	return {"id": new_id(design, "c"), "name": "Part %d" % (count + 1), "outer": outer, "holes": [],
		"width": 1.6, "z": 0.0, "yaw": 0.0, "mirror": false, "construction": "shell",
		"wall": float(MATERIALS[material].wall), "material": material, "color": design.get("color", "5bb8caff")}

static func make_wheel(design: Dictionary, x: float, y: float) -> Dictionary:
	return {"id": new_id(design, "w"), "x": x, "y": y, "z": 0.75, "radius": 0.45, "width": 0.3, "driven": true, "steer": x > 0.0,
		"mirror": true, "stiffness": 13000.0, "damping": 1500.0, "travel": 0.3, "material": "Rubber"}

## Migrates a 2D campaign design (y down, one wheel = one axle across 1.8 m).
static func from_2d(design2d: Dictionary) -> Dictionary:
	var design := empty_design(str(design2d.get("name", "Vehicle")))
	design["color"] = str(design2d.get("color", "5bb8caff"))
	var lowest := -INF
	var front := -INF
	for part in design2d.get("parts", []):
		if part.get("kind") == "wheel":
			front = maxf(front, float(part.position[0]))
	for part in design2d.get("parts", []):
		match part.get("kind", ""):
			"shape":
				var outer: Array = []
				for p in part.get("points", []):
					outer.append([float(p[0]), -float(p[1])])
				var component := make_component(design, outer, str(part.get("material", "Wood")) if MATERIALS.has(part.get("material", "")) else "Wood")
				component["width"] = 1.8
				design.components.append(component)
			"wheel":
				var wheel := make_wheel(design, float(part.position[0]), -float(part.position[1]))
				wheel["radius"] = float(part.get("radius", 0.45))
				wheel["driven"] = bool(part.get("driven", true))
				wheel["steer"] = float(part.position[0]) >= front - 0.01
				wheel["z"] = 0.9 - 0.15
				# A 2D wheel stood for a whole axle: split its spring and damper over two wheels.
				wheel["stiffness"] = float(part.get("stiffness", 26000.0)) * 0.5
				wheel["damping"] = float(part.get("damping", 3000.0)) * 0.5
				wheel["travel"] = float(part.get("travel", 0.3))
				design.wheels.append(wheel)
			"engine":
				design.engine = {"x": float(part.position[0]), "y": -float(part.position[1]), "z": 0.0,
					"max_power": float(part.get("max_power", 12000.0)), "max_torque": float(part.get("max_torque", 130.0)), "mass": float(part.get("mass", 45.0))}
	design["migrated_from"] = "2d"
	return design

## Profile request for the shared module.
static func profile_request(component: Dictionary) -> Dictionary:
	var material: Dictionary = MATERIALS.get(component.get("material", "Aluminum"), MATERIALS.Aluminum)
	var construction := str(component.get("construction", "shell"))
	var request := {"outer": component.get("outer", []), "holes": component.get("holes", []), "depth": float(component.get("width", 1.6)),
		"construction": {"kind": construction, "wall": float(component.get("wall", material.wall))},
		"densityKgPerM3": float(material.density), "simplifyTolerance": 0.01, "limits": {"maxPoints": 300, "maxPieces": 400}}
	return request

## Rigid transform of a component (and of its mirrored twin when mirror_copy is true).
static func component_transform(component: Dictionary, mirror_copy: bool = false) -> Transform3D:
	var bounds := outline_bounds(component.get("outer", []))
	var pivot := Vector3(bounds.position.x + bounds.size.x * 0.5, 0.0, 0.0)
	var yaw := deg_to_rad(float(component.get("yaw", 0.0)))
	var z := float(component.get("z", 0.0))
	if mirror_copy:
		yaw = -yaw
		z = -z
	var basis := Basis(Vector3.UP, yaw)
	return Transform3D(basis, pivot + Vector3(0.0, 0.0, z) - basis * pivot)

static func instances(component: Dictionary) -> Array[Transform3D]:
	var result: Array[Transform3D] = [component_transform(component)]
	if bool(component.get("mirror", false)) and absf(float(component.get("z", 0.0))) > 0.001:
		result.append(component_transform(component, true))
	return result

static func wheel_positions(wheel: Dictionary) -> Array[Vector3]:
	var p := Vector3(float(wheel.x), float(wheel.y), float(wheel.z))
	var result: Array[Vector3] = [p]
	if bool(wheel.get("mirror", true)) and absf(p.z) > 0.001:
		result.append(Vector3(p.x, p.y, -p.z))
	return result

static func outline_bounds(outer: Array) -> Rect2:
	if outer.is_empty():
		return Rect2()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in outer:
		lo = lo.min(Vector2(p[0], p[1]))
		hi = hi.max(Vector2(p[0], p[1]))
	return Rect2(lo, hi - lo)

static func wheel_mass(wheel: Dictionary) -> float:
	var density: float = MATERIALS.get(wheel.get("material", "Rubber"), MATERIALS.Rubber).density
	return maxf(4.0, PI * pow(float(wheel.radius), 2.0) * float(wheel.get("width", 0.3)) * 0.08 * density)

## World-space AABB of one component instance from its convex pieces.
static func instance_aabb(result: Dictionary, xf: Transform3D) -> AABB:
	var box := AABB()
	var first := true
	for piece in result.get("collision", []):
		var pts: Array = piece.points
		for i in range(0, pts.size(), 3):
			var p := xf * Vector3(pts[i], pts[i + 1], pts[i + 2])
			if first:
				box = AABB(p, Vector3.ZERO)
				first = false
			else:
				box = box.expand(p)
	return box

## Mass, centre of mass, inertia tensor and geometry measures for the whole vehicle.
static func stats(design: Dictionary, cache: GeometryCache) -> Dictionary:
	var items: Array = []  # {mass, com: Vector3, inertia: Basis (about own COM, world axes)}
	var body_mass := 0.0
	var bounds := AABB()
	var have_bounds := false
	var lowest_body := INF
	var silhouette: Array = []  # side-view points for the Cd estimate
	var component_stats := {}
	for component in design.get("components", []):
		var result: Dictionary = cache.get_result(component)
		if not result.get("ok", false):
			continue
		var props: Dictionary = result.properties
		var t: Array = props.inertiaTensor
		var local_inertia := Basis(Vector3(t[0], t[3], t[6]), Vector3(t[1], t[4], t[7]), Vector3(t[2], t[5], t[8]))
		var c: Array = props.centerOfMass
		var copies := 0
		for xf in instances(component):
			copies += 1
			var rotated := xf.basis * local_inertia * xf.basis.transposed()
			items.append({"mass": float(props.mass), "com": xf * Vector3(c[0], c[1], c[2]), "inertia": rotated})
			body_mass += float(props.mass)
			var box := instance_aabb(result, xf)
			bounds = box if not have_bounds else bounds.merge(box)
			have_bounds = true
			lowest_body = minf(lowest_body, box.position.y)
			for p in result.outer:
				silhouette.append(Vector2(p[0], p[1]))
		component_stats[component.id] = {"mass": float(props.mass) * copies, "material_volume": float(props.materialVolume) * copies,
			"interior_volume": float(props.interiorVolume) * copies, "pieces": result.collision.size() * copies, "construction": result.construction}
	var engine: Dictionary = design.get("engine", {})
	var engine_mass := float(engine.get("mass", 0.0))
	var engine_pos := Vector3(float(engine.get("x", 0.0)), float(engine.get("y", 0.0)), float(engine.get("z", 0.0)))
	if engine_mass > 0.0:
		var e := engine_mass * 0.06
		items.append({"mass": engine_mass, "com": engine_pos, "inertia": Basis.from_scale(Vector3(e, e, e))})
		body_mass += engine_mass
	var wheel_count := 0
	var wheel_bottom := INF
	var x_min := INF
	var x_max := -INF
	var z_max := 0.0
	var wheel_mass_total := 0.0
	for wheel in design.get("wheels", []):
		var m := wheel_mass(wheel)
		var r := float(wheel.radius)
		for p in wheel_positions(wheel):
			wheel_count += 1
			wheel_mass_total += m
			var axial := 0.5 * m * r * r
			var radial := m * (3.0 * r * r + pow(float(wheel.get("width", 0.3)), 2.0)) / 12.0
			items.append({"mass": m, "com": p, "inertia": Basis.from_scale(Vector3(radial, radial, axial))})
			wheel_bottom = minf(wheel_bottom, p.y - r)
			x_min = minf(x_min, p.x)
			x_max = maxf(x_max, p.x)
			z_max = maxf(z_max, absf(p.z))
			var wheel_box := AABB(p - Vector3(r, r, float(wheel.get("width", 0.3)) * 0.5), Vector3(2.0 * r, 2.0 * r, float(wheel.get("width", 0.3))))
			bounds = wheel_box if not have_bounds else bounds.merge(wheel_box)
			have_bounds = true
	var total := 0.0
	var weighted := Vector3.ZERO
	for item in items:
		total += item.mass
		weighted += item.com * item.mass
	var com := weighted / maxf(total, 0.001)
	var inertia := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	for item in items:
		var d: Vector3 = item.com - com
		var parallel := Basis.from_scale(Vector3.ONE * d.length_squared())
		var outer_product := Basis(d * d.x, d * d.y, d * d.z)
		var shift := Basis(parallel.x - outer_product.x, parallel.y - outer_product.y, parallel.z - outer_product.z)
		var own: Basis = item.inertia
		inertia = Basis(inertia.x + own.x + shift.x * item.mass, inertia.y + own.y + shift.y * item.mass, inertia.z + own.z + shift.z * item.mass)
	var clearance := maxf(0.0, lowest_body - wheel_bottom) if is_finite(lowest_body) and is_finite(wheel_bottom) else 0.0
	var frontal := frontal_area(design, cache)
	var cd := cd_estimate(silhouette, clearance)
	var power := float(engine.get("max_power", 0.0))
	return {"mass": total, "body_mass": body_mass, "wheel_mass": wheel_mass_total, "com": com, "inertia": inertia,
		"inertia_diagonal": Vector3(inertia.x.x, inertia.y.y, inertia.z.z), "bounds": bounds, "wheels": wheel_count,
		"wheelbase": maxf(0.0, x_max - x_min) if wheel_count > 0 else 0.0, "track": 2.0 * z_max, "ground_clearance": clearance,
		"frontal_area": frontal.area, "frontal_grid": frontal, "cd": cd.cd, "cd_features": cd, "power": power,
		"power_weight": power / maxf(total, 0.001), "components": component_stats,
		"top_speed": VehicleForces.estimated_top_speed(power, total, cd.cd, maxf(frontal.area, 0.1))}

## Frontal (YZ-plane) projection of every collision piece and wheel, rasterised on a 4 cm grid.
## This is a calculated measurement, not an estimate.
static func frontal_area(design: Dictionary, cache: GeometryCache, cell: float = 0.04) -> Dictionary:
	var hulls: Array = []
	for component in design.get("components", []):
		var result: Dictionary = cache.get_result(component)
		if not result.get("ok", false):
			continue
		for xf in instances(component):
			for piece in result.collision:
				var pts := PackedVector2Array()
				var raw: Array = piece.points
				for i in range(0, raw.size(), 3):
					var p := xf * Vector3(raw[i], raw[i + 1], raw[i + 2])
					pts.append(Vector2(p.z, p.y))
				var hull := Geometry2D.convex_hull(pts)
				if hull.size() >= 3:
					hulls.append(hull)
	for wheel in design.get("wheels", []):
		var r := float(wheel.radius)
		var w := float(wheel.get("width", 0.3)) * 0.5
		for p in wheel_positions(wheel):
			hulls.append(PackedVector2Array([Vector2(p.z - w, p.y - r), Vector2(p.z + w, p.y - r), Vector2(p.z + w, p.y + r), Vector2(p.z - w, p.y + r), Vector2(p.z - w, p.y - r)]))
	if hulls.is_empty():
		return {"area": 0.0, "origin": Vector2.ZERO, "cell": cell, "columns": 0, "rows": 0, "cells": PackedByteArray()}
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for hull in hulls:
		for p in hull:
			lo = lo.min(p)
			hi = hi.max(p)
	var columns := int(ceil((hi.x - lo.x) / cell)) + 1
	var rows := int(ceil((hi.y - lo.y) / cell)) + 1
	var cells := PackedByteArray()
	cells.resize(columns * rows)
	var count := 0
	for hull in hulls:
		var hlo := Vector2(INF, INF)
		var hhi := Vector2(-INF, -INF)
		for p in hull:
			hlo = hlo.min(p)
			hhi = hhi.max(p)
		for row in range(int((hlo.y - lo.y) / cell), mini(rows, int((hhi.y - lo.y) / cell) + 1)):
			for column in range(int((hlo.x - lo.x) / cell), mini(columns, int((hhi.x - lo.x) / cell) + 1)):
				var index := row * columns + column
				if cells[index] == 1:
					continue
				var center := lo + Vector2((column + 0.5) * cell, (row + 0.5) * cell)
				if Geometry2D.is_point_in_polygon(center, hull):
					cells[index] = 1
					count += 1
	return {"area": count * cell * cell, "origin": lo, "cell": cell, "columns": columns, "rows": rows, "cells": cells}

## Drag coefficient estimate from side-silhouette features (same model as the 2D campaign).
## Never a vehicle-type classifier.
static func cd_estimate(points: Array, clearance: float) -> Dictionary:
	if points.is_empty():
		return {"cd": 1.0, "nose_slope": 0.0, "tail_taper": 0.0, "underbody_gap": clearance}
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in points:
		lo = lo.min(p)
		hi = hi.max(p)
	var size := hi - lo
	var nose := 0.0
	var taper := 0.0
	for p in points:
		if p.x > hi.x - size.x * 0.3:
			nose = maxf(nose, (hi.x - p.x) / maxf(size.y, 0.1))
		if p.x < lo.x + size.x * 0.25:
			taper = maxf(taper, (p.x - lo.x) / maxf(size.y, 0.1))
	var cd := clampf(0.95 - 0.3 * minf(nose, 1.0) - 0.2 * minf(taper, 1.0) + 0.12 * minf(clearance, 1.5), 0.3, 1.4)
	return {"cd": cd, "nose_slope": nose, "tail_taper": taper, "underbody_gap": clearance}

static func validate(design: Dictionary, cache: GeometryCache) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var invalid := {}
	var boxes := {}
	for component in design.get("components", []):
		var result: Dictionary = cache.get_result(component)
		if not result.get("ok", false):
			var message := "cannot be built"
			for d in result.get("diagnostics", []):
				if d.severity == "error":
					message = d.message
			invalid[component.id] = message
			continue
		for d in result.diagnostics:
			if d.severity == "warning":
				warnings.append("%s: %s" % [component.get("name", component.id), d.message])
		var w := float(component.get("width", 1.6))
		if w < 0.002 or w > 6.0:
			invalid[component.id] = "Width must be 2 mm to 6 m."
		var list: Array = []
		for xf in instances(component):
			var box := instance_aabb(result, xf)
			if box.position.abs().x > LIMIT or box.end.abs().x > LIMIT or box.end.y > LIMIT or box.position.y < -LIMIT:
				invalid[component.id] = "Keep parts within 40 m of the origin."
			list.append(box)
		boxes[component.id] = list
	if design.get("components", []).is_empty():
		errors.append("Draw at least one body part.")
	# Every part must connect to the first one through touching parts (one rigid body).
	var ids: Array = boxes.keys()
	if not ids.is_empty():
		var connected: Array = [ids[0]]
		var changed := true
		while changed:
			changed = false
			for id in ids:
				if connected.has(id):
					continue
				for other in connected:
					if _boxes_touch(boxes[id], boxes[other]):
						connected.append(id)
						changed = true
						break
		for id in ids:
			if not connected.has(id):
				invalid[id] = "Not touching the rest of the vehicle."
	var all_boxes: Array = []
	for id in boxes:
		all_boxes.append_array(boxes[id])
	var driven := 0
	for wheel in design.get("wheels", []):
		var r := float(wheel.get("radius", 0.0))
		var reason := ""
		if not is_finite(r) or r < 0.15 or r > 1.5:
			reason = "Wheel radius must be 0.15–1.5 m."
		elif float(wheel.get("width", 0.3)) < 0.05 or float(wheel.get("width", 0.3)) > 1.5:
			reason = "Wheel width must be 0.05–1.5 m."
		elif float(wheel.get("stiffness", 0.0)) < 500.0 or float(wheel.get("damping", 0.0)) < 50.0 or float(wheel.get("travel", 0.0)) < 0.05 or float(wheel.get("travel", 0.0)) > 1.0:
			reason = "Suspension stiffness, damping or travel is outside safe limits."
		else:
			var reach := r + float(wheel.get("travel", 0.3)) + TOUCH_TOLERANCE
			for p in wheel_positions(wheel):
				if _distance_to_boxes(p, all_boxes) > reach:
					reason = "Wheel cannot reach the body."
		if not reason.is_empty():
			invalid[wheel.id] = reason
		elif bool(wheel.get("driven", false)):
			driven += 1
	if design.get("wheels", []).is_empty():
		errors.append("Add wheels.")
	elif driven == 0:
		errors.append("Choose at least one driven wheel.")
	var engine: Dictionary = design.get("engine", {})
	if engine.is_empty():
		errors.append("Place an engine.")
	else:
		if float(engine.get("max_power", 0.0)) <= 0.0 or float(engine.get("max_power", 0.0)) > 300000.0 or float(engine.get("max_torque", 0.0)) <= 0.0 or float(engine.get("max_torque", 0.0)) > 3000.0:
			invalid["engine"] = "Engine power must be up to 300 kW and torque up to 3000 N·m."
		elif _distance_to_boxes(Vector3(float(engine.x), float(engine.y), float(engine.z)), all_boxes) > 0.3:
			invalid["engine"] = "Engine must sit on or inside the body."
	for key in invalid:
		errors.append("%s: %s" % [_label(design, key), invalid[key]])
	if errors.is_empty():
		var values := stats(design, cache)
		if values.mass < 50.0 or values.mass > 8000.0:
			errors.append("Vehicle mass must be 50–8000 kg (now %.0f kg)." % values.mass)
	return {"valid": errors.is_empty(), "errors": errors, "warnings": warnings, "invalid": invalid}

static func _label(design: Dictionary, id: String) -> String:
	if id == "engine":
		return "Engine"
	for c in design.get("components", []):
		if c.id == id:
			return str(c.get("name", id))
	for i in design.get("wheels", []).size():
		if design.wheels[i].id == id:
			return "Wheel %d" % (i + 1)
	return id

static func _boxes_touch(a: Array, b: Array) -> bool:
	for x in a:
		for y in b:
			if x.grow(TOUCH_TOLERANCE).intersects(y):
				return true
	return false

static func _distance_to_boxes(p: Vector3, boxes: Array) -> float:
	var best := INF
	for box in boxes:
		var clamped := p.clamp(box.position, box.end)
		best = minf(best, clamped.distance_to(p))
	return best
