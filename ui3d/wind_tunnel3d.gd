extends Control
## Draws the vehicle's calculated frontal projection (what the oncoming air meets)
## next to its side silhouette. No airflow is simulated or drawn.

var grid: Dictionary = {}
var design: Dictionary = {}
var cache: GeometryCache

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("0c1824"))
	var font := get_theme_default_font()
	var half := Rect2(Vector2(10, 30), Vector2(size.x * 0.5 - 20, size.y - 40))
	draw_string(font, Vector2(12, 20), "FRONTAL PROJECTION (calculated, 4 cm grid)", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("8fb3c2"))
	if not grid.is_empty() and int(grid.columns) > 0:
		var cell_px := minf(half.size.x / grid.columns, half.size.y / grid.rows)
		var origin := half.position + (half.size - Vector2(grid.columns, grid.rows) * cell_px) * 0.5
		var cells: PackedByteArray = grid.cells
		for row in int(grid.rows):
			for column in int(grid.columns):
				if cells[row * int(grid.columns) + column] == 1:
					# Front view: vehicle right (+z) on the viewer's left, +y up.
					var x := origin.x + (int(grid.columns) - 1 - column) * cell_px
					var y := origin.y + (int(grid.rows) - 1 - row) * cell_px
					draw_rect(Rect2(x, y, cell_px + 0.5, cell_px + 0.5), Color("5bb8ca"))
	var right := Rect2(Vector2(size.x * 0.5 + 10, 30), Vector2(size.x * 0.5 - 20, size.y - 40))
	draw_string(font, Vector2(right.position.x, 20), "SIDE SILHOUETTE (drives the Cd estimate)", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("8fb3c2"))
	if design.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in design.components:
		for p in c.outer:
			lo = lo.min(Vector2(p[0], p[1]))
			hi = hi.max(Vector2(p[0], p[1]))
	for w in design.wheels:
		lo = lo.min(Vector2(float(w.x) - float(w.radius), float(w.y) - float(w.radius)))
		hi = hi.max(Vector2(float(w.x) + float(w.radius), float(w.y) + float(w.radius)))
	if not is_finite(lo.x):
		return
	var extent := (hi - lo).max(Vector2(0.5, 0.5))
	var scale := minf(right.size.x / extent.x, right.size.y / extent.y) * 0.9
	var offset := right.position + right.size * 0.5
	var center := (lo + hi) * 0.5
	for c in design.components:
		var pts := PackedVector2Array()
		for p in c.outer:
			pts.append(offset + Vector2(p[0] - center.x, -(p[1] - center.y)) * scale)
		if pts.size() >= 3 and not Geometry2D.triangulate_polygon(pts).is_empty():
			draw_colored_polygon(pts, Color(str(c.color)).darkened(0.1))
	for w in design.wheels:
		draw_circle(offset + Vector2(float(w.x) - center.x, -(float(w.y) - center.y)) * scale, float(w.radius) * scale, Color("1d1f22"))
	draw_string(font, Vector2(right.position.x, size.y - 10), "travel  ->   (the air meets the right-hand end first)", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("6d8a97"))
