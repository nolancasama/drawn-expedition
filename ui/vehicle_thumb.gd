extends Control
## Small read-only silhouette of a vehicle design (timeline cards, comparisons).
var design: Dictionary = {}

func _draw() -> void:
	if design.is_empty():
		return
	var bounds := Rect2()
	var initialized := false
	for part in design.get("parts", []):
		var pts: Array[Vector2] = []
		if part.kind == "shape":
			pts.assign(VehicleDesign.polygon(part))
		elif part.kind == "wheel":
			var c := Vector2(part.position[0], part.position[1])
			pts = [c - Vector2.ONE * float(part.radius), c + Vector2.ONE * float(part.radius)]
		for p in pts:
			bounds = Rect2(p, Vector2.ZERO) if not initialized else bounds.expand(p)
			initialized = true
	if not initialized:
		return
	var scale_factor := minf((size.x - 16.0) / maxf(bounds.size.x, 0.1), (size.y - 16.0) / maxf(bounds.size.y, 0.1))
	var center := size * 0.5
	var base_color := Color(design.get("color", "5bb8ca"))
	for part in design.parts:
		if part.kind == "shape":
			var points := PackedVector2Array()
			for point in VehicleDesign.polygon(part):
				points.append(center + (point - bounds.get_center()) * scale_factor)
			if not Geometry2D.triangulate_polygon(points).is_empty():
				draw_colored_polygon(points, base_color)
			points.append(points[0])
			draw_polyline(points, Color("c1e5e8"), 1.5, true)
	for part in design.parts:
		if part.kind == "wheel":
			var c: Vector2 = center + (Vector2(part.position[0], part.position[1]) - bounds.get_center()) * scale_factor
			draw_circle(c, float(part.radius) * scale_factor, Color("1a2733"))
			draw_arc(c, float(part.radius) * scale_factor, 0, TAU, 24, Color("8aa1ad"), 1.5)
		elif part.kind == "engine":
			var e: Vector2 = center + (Vector2(part.position[0], part.position[1]) - bounds.get_center()) * scale_factor
			draw_rect(Rect2(e - Vector2(5, 4), Vector2(10, 8)), Color("d9944e"))
