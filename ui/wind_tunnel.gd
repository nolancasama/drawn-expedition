extends Control
var design: Dictionary = {}
var phase := 0.0

func _process(delta: float) -> void:
	phase = fmod(phase + delta * 35.0, 80.0)
	queue_redraw()

func _draw() -> void:
	if design.is_empty():
		return
	var bounds := Rect2()
	var initialized := false
	for part in design.parts:
		if part.kind == "shape":
			for point in VehicleDesign.polygon(part):
				if not initialized:
					bounds = Rect2(point, Vector2.ZERO)
					initialized = true
				else:
					bounds = bounds.expand(point)
	var scale_factor := minf(size.x * 0.55 / maxf(bounds.size.x, 1.0), size.y * 0.4 / maxf(bounds.size.y, 1.0))
	var center := size * Vector2(0.5, 0.55)
	for row in range(-5, 6):
		var points := PackedVector2Array()
		for column in range(61):
			var x := size.x * column / 60.0
			var offset := float(row) * 19.0
			var bulge := exp(-pow((x - center.x) / maxf(size.x * 0.22, 1.0), 2.0)) * (bounds.size.y * scale_factor * 0.5 + 16.0)
			points.append(Vector2(x, center.y + offset + signf(offset) * bulge))
		draw_polyline(points, Color(0.23, 0.7, 0.8, 0.4), 1.3, true)
		for column in range(5):
			var x := fmod(column * size.x / 5.0 + phase, maxf(size.x, 1.0))
			draw_line(Vector2(x, center.y + row * 19.0), Vector2(x + 8, center.y + row * 19.0), Color("51cbd3"), 1.5)
	for part in design.parts:
		if part.kind == "shape":
			var points := PackedVector2Array()
			for point in VehicleDesign.polygon(part):
				points.append(center + (point - bounds.get_center()) * scale_factor)
			draw_colored_polygon(points, Color(design.color))
			points.append(points[0])
			draw_polyline(points, Color("c1e5e8"), 2, true)
		elif part.kind == "wheel":
			var p := Vector2(part.position[0], part.position[1])
			draw_circle(center + (p - bounds.get_center()) * scale_factor, part.radius * scale_factor, Color("12212f"))
	draw_string(ThemeDB.fallback_font, Vector2(16, 28), "AIRFLOW • illustrative", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("77dce2"))
