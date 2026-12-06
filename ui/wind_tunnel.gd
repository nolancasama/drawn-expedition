extends Control
## Illustrative airflow around the vehicle silhouette. Streamlines are bent around the real
## upper/lower envelope of the drawn geometry (and squeezed through the underbody gap), but this
## is NOT a flow solution: the numbers beside it come from the documented Cd estimate.
var design: Dictionary = {}
var phase := 0.0
const COLUMNS := 140

func _process(delta: float) -> void:
	phase = fmod(phase + delta * 0.18, 1.0)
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
		elif part.kind == "wheel":
			var c := Vector2(part.position[0], part.position[1])
			var r := float(part.radius)
			bounds = Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0) if not initialized else bounds.expand(c - Vector2(r, r)).expand(c + Vector2(r, r))
			initialized = true
	if not initialized:
		return
	var scale_factor := minf(size.x * 0.5 / maxf(bounds.size.x, 1.0), size.y * 0.42 / maxf(bounds.size.y, 1.0))
	var center := size * Vector2(0.5, 0.52)
	var to_screen := func(p: Vector2) -> Vector2: return center + (p - bounds.get_center()) * scale_factor
	# Envelope per screen column: highest and lowest solid point of the silhouette.
	var top := PackedFloat32Array()
	var bottom := PackedFloat32Array()
	top.resize(COLUMNS + 1)
	bottom.resize(COLUMNS + 1)
	for i in COLUMNS + 1:
		top[i] = INF
		bottom[i] = -INF
	var column_x := func(i: int) -> float: return size.x * float(i) / COLUMNS
	var polygons: Array[PackedVector2Array] = []
	var ground := -INF
	for part in design.parts:
		if part.kind == "shape":
			var poly := PackedVector2Array()
			for point in VehicleDesign.polygon(part):
				poly.append(to_screen.call(point))
			polygons.append(poly)
		elif part.kind == "wheel":
			var c: Vector2 = to_screen.call(Vector2(part.position[0], part.position[1]))
			var r := float(part.radius) * scale_factor
			# Wheels set the ground line only; they are narrow in 3D and do not block the envelope.
			ground = maxf(ground, c.y + r)
	for poly in polygons:
		for e in poly.size():
			var a := poly[e]
			var b := poly[(e + 1) % poly.size()]
			var i0 := int(ceil(minf(a.x, b.x) / size.x * COLUMNS))
			var i1 := int(floor(maxf(a.x, b.x) / size.x * COLUMNS))
			for i in range(maxi(i0, 0), mini(i1, COLUMNS) + 1):
				var x: float = column_x.call(i)
				var t := 0.0 if absf(b.x - a.x) < 0.001 else (x - a.x) / (b.x - a.x)
				var y := lerpf(a.y, b.y, clampf(t, 0.0, 1.0))
				top[i] = minf(top[i], y)
				bottom[i] = maxf(bottom[i], y)
	if not is_finite(ground):
		ground = center.y + bounds.size.y * scale_factor * 0.5
	# Smooth the envelope into a soft "cone" so flow deflects ahead of the nose and rejoins
	# slowly behind the tail (longer influence downstream = wake).
	var top_s := PackedFloat32Array()
	var bottom_s := PackedFloat32Array()
	top_s.resize(COLUMNS + 1)
	bottom_s.resize(COLUMNS + 1)
	var px := size.x / COLUMNS
	for i in COLUMNS + 1:
		var best_top := INF
		var best_bottom := -INF
		for j in range(maxi(0, i - 40), mini(COLUMNS, i + 40) + 1):
			if not is_finite(top[j]):
				continue
			var distance := float(i - j) * px
			var cost := distance * 0.55 if distance > 0.0 else -distance * 1.1
			best_top = minf(best_top, top[j] + cost)
			best_bottom = maxf(best_bottom, bottom[j] - cost)
		top_s[i] = best_top
		bottom_s[i] = best_bottom
	var body_top := INF
	var body_bottom := -INF
	for i in COLUMNS + 1:
		if is_finite(top[i]):
			body_top = minf(body_top, top[i])
			body_bottom = maxf(body_bottom, bottom[i])
	# Ground strip.
	draw_rect(Rect2(0, ground, size.x, size.y - ground), Color(0.08, 0.13, 0.17))
	draw_line(Vector2(0, ground), Vector2(size.x, ground), Color("3f6070"), 2.0)
	var spacing := 17.0
	var cd := float(VehicleDesign.stats(design).get("cd", 0.8))
	var mid := (body_top + body_bottom) * 0.5
	# Rows whose undisturbed height is above mid-body are pushed over the roof, packed closer
	# together right above it (faster flow); far rows barely move.
	var over_rows := mini(int((mid - 10.0) / spacing), 16)
	for rank in over_rows:
		var free_y := mid - (rank + 0.5) * spacing
		var margin := 6.0 + rank * spacing * 0.55
		var points := PackedVector2Array()
		for i in COLUMNS + 1:
			var y := free_y
			if is_finite(top_s[i]):
				y = minf(free_y, top_s[i] - margin)
			points.append(Vector2(column_x.call(i), y))
		_stream(points, Color(0.32, 0.8, 0.86, maxf(0.18, 0.6 - rank * 0.03)))
	# Rows below mid-body squeeze through the underbody gap (wheels are thin in 3D and ignored).
	var under_rows := clampi(int((ground - mid) / spacing), 1, 4)
	for rank in under_rows:
		var points := PackedVector2Array()
		var fraction := float(rank + 1) / (under_rows + 1)
		var free_y := lerpf(mid, ground, fraction)
		for i in COLUMNS + 1:
			var y := free_y
			if bottom_s[i] > -INF:
				y = maxf(free_y, lerpf(minf(bottom_s[i], ground - 3.0), ground - 2.0, fraction))
			points.append(Vector2(column_x.call(i), y))
		_stream(points, Color(0.32, 0.8, 0.86, 0.35))
	# Wake: turbulent swirls behind the tail, size grows with the estimated Cd.
	var tail_x := 0.0
	for i in range(COLUMNS, -1, -1):
		if is_finite(top[i]):
			tail_x = column_x.call(i)
			break
	var wake_height := (body_bottom - body_top) * clampf(cd, 0.3, 1.4) * 0.6
	for k in 6:
		var wx := tail_x + 14.0 + k * 22.0 + fmod(phase * 60.0, 22.0)
		var wy := (body_top + body_bottom) * 0.5 + sin(phase * TAU * 2.0 + k) * wake_height * 0.3
		var radius := wake_height * (0.18 + 0.05 * k) * (1.0 - k / 7.0)
		if radius > 2.0:
			draw_arc(Vector2(wx, wy), radius, phase * TAU + k, phase * TAU + k + PI * 1.3, 16, Color(0.95, 0.6, 0.4, 0.45 - k * 0.06), 1.6)
	# Vehicle.
	for part in design.parts:
		if part.kind == "shape":
			var points := PackedVector2Array()
			for point in VehicleDesign.polygon(part):
				points.append(to_screen.call(point))
			if not Geometry2D.triangulate_polygon(points).is_empty():
				draw_colored_polygon(points, Color(design.color))
			points.append(points[0])
			draw_polyline(points, Color("c1e5e8"), 2, true)
		elif part.kind == "wheel":
			draw_circle(to_screen.call(Vector2(part.position[0], part.position[1])), float(part.radius) * scale_factor, Color("12212f"))
	draw_string(ThemeDB.fallback_font, Vector2(16, 28), "AIRFLOW • illustrative (shaped by your silhouette; numbers are estimates)", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("77dce2"))

func _stream(points: PackedVector2Array, color: Color) -> void:
	draw_polyline(points, color, 1.4, true)
	# Moving tracer dashes along the line.
	var n := points.size()
	for k in 4:
		var t := fmod(phase + k * 0.25, 1.0)
		var i := int(t * (n - 2))
		draw_line(points[i], points[i + 1], Color(0.6, 0.95, 1.0, 0.95), 3.0)
