extends Control
## Orthographic construction view. "side" (XY, drawing), "top" (XZ) or "front" (ZY).
## Side view: draw new parts (drag = freehand, clicks = polygon), edit vertices,
## place wheels and the engine. Every view: select and drag parts, wheels and engine.
## The canvas edits the shared design Dictionary in place; the garage owns undo/save.

signal edited(reason: String)
signal selection_changed
signal message(text: String)
signal live_changed

const Poly = preload("res://addons/draw_to_3d/profile_polygon.gd")
const SNAP := 0.05
const HANDLE := 7.0

var design: Dictionary
var cache: GeometryCache
var view := "side"
var tool := "select"
var selection := {"kind": "", "id": ""}
var invalid := {}
var com := Vector3.ZERO
var show_com := true
var scale_px := 90.0
var pan := Vector2(0.0, 1.0)
var _stroke: PackedVector2Array = PackedVector2Array()
var _poly_points: PackedVector2Array = PackedVector2Array()
var _drawing := false
var _dragging := false
var _drag_start := Vector2.ZERO
var _drag_backup: Dictionary = {}
var _drag_vertex := -1
var _panning := false
var _mouse_world := Vector2.ZERO

func _ready() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP

# ── Coordinate mapping ───────────────────────────────────────────────

## 3D point -> this view's 2D world plane (metres; +y up on screen in side/front).
func project(p: Vector3) -> Vector2:
	match view:
		"top": return Vector2(p.x, -p.z)
		"front": return Vector2(-p.z, p.y)
	return Vector2(p.x, p.y)

func to_screen(w: Vector2) -> Vector2:
	return size * 0.5 + Vector2(w.x - pan.x, -(w.y - pan.y)) * scale_px

func to_world(s: Vector2) -> Vector2:
	var d := (s - size * 0.5) / scale_px
	return Vector2(d.x + pan.x, -d.y + pan.y)

func snap(v: Vector2) -> Vector2:
	if Input.is_key_pressed(KEY_SHIFT):
		return v
	return (v / SNAP).round() * SNAP

func frame_design() -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for item in _footprints():
		for p in item.points:
			lo = lo.min(p)
			hi = hi.max(p)
	if not is_finite(lo.x):
		lo = Vector2(-2.5, -1.0)
		hi = Vector2(2.5, 2.0)
	pan = (lo + hi) * 0.5
	var extent := (hi - lo).max(Vector2(2.0, 1.5))
	scale_px = clampf(minf(size.x / extent.x, size.y / extent.y) * 0.7, 20.0, 400.0)
	queue_redraw()

# ── Geometry in this view ───────────────────────────────────────────

func _component(id: String) -> Dictionary:
	for c in design.components:
		if c.id == id:
			return c
	return {}

func _wheel(id: String) -> Dictionary:
	for w in design.wheels:
		if w.id == id:
			return w
	return {}

## Each part's outline in this view: {kind, id, points, mirror_copy}.
func _footprints() -> Array:
	var out: Array = []
	for c in design.components:
		var copies := Design3D.instances(c)
		for index in copies.size():
			var xf: Transform3D = copies[index]
			var points := PackedVector2Array()
			if view == "side":
				for p in c.outer:
					points.append(Vector2(p[0], p[1]))
			else:
				var b := Design3D.outline_bounds(c.outer)
				var w := float(c.width) * 0.5
				var corners: Array[Vector3] = []
				for x in [b.position.x, b.end.x]:
					for y in [b.position.y, b.end.y]:
						for z in [-w, w]:
							corners.append(xf * Vector3(x, y, z))
				var pts := PackedVector2Array()
				for q in corners:
					pts.append(project(q))
				points = Geometry2D.convex_hull(pts)
			out.append({"kind": "component", "id": c.id, "points": points, "mirror_copy": index > 0, "color": Color(str(c.get("color", "5bb8caff")))})
	return out

func _wheel_shapes() -> Array:
	var out: Array = []
	for w in design.wheels:
		var r := float(w.radius)
		var half := float(w.get("width", 0.3)) * 0.5
		var positions := Design3D.wheel_positions(w)
		for index in positions.size():
			var p: Vector3 = positions[index]
			var c := project(p)
			var points := PackedVector2Array()
			if view == "side":
				for i in 24:
					points.append(c + Vector2.from_angle(TAU * i / 24.0) * r)
			elif view == "top":
				points = PackedVector2Array([c + Vector2(-r, -half), c + Vector2(r, -half), c + Vector2(r, half), c + Vector2(-r, half)])
			else:
				points = PackedVector2Array([c + Vector2(-half, -r), c + Vector2(half, -r), c + Vector2(half, r), c + Vector2(-half, r)])
			out.append({"kind": "wheel", "id": w.id, "points": points, "center": c, "mirror_copy": index > 0})
	return out

func _engine_point() -> Vector2:
	var e: Dictionary = design.engine
	return project(Vector3(float(e.x), float(e.y), float(e.z)))

# ── Drawing ─────────────────────────────────────────────────────────

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("0c1824"))
	_draw_grid()
	for item in _footprints():
		var selected: bool = selection.kind == "component" and selection.id == item.id
		var bad: bool = invalid.has(item.id)
		var fill: Color = item.color
		fill.a = 0.18 if item.mirror_copy else 0.38
		var screen := PackedVector2Array()
		for p in item.points:
			screen.append(to_screen(p))
		if screen.size() >= 3:
			var triangles := Geometry2D.triangulate_polygon(screen)
			if not triangles.is_empty():
				draw_colored_polygon(screen, fill)
			screen.append(screen[0])
			var line: Color = Color("ff6b5a") if bad else (Color("ffffff") if selected else item.color.lightened(0.3))
			draw_polyline(screen, line, 2.5 if selected else 1.5, true)
		if view == "side" and not item.mirror_copy:
			var c := _component(item.id)
			for hole in c.get("holes", []):
				var hs := PackedVector2Array()
				for p in hole:
					hs.append(to_screen(Vector2(p[0], p[1])))
				if hs.size() >= 3:
					draw_colored_polygon(hs, Color("0c1824"))
					hs.append(hs[0])
					draw_polyline(hs, item.color.lightened(0.3), 1.5, true)
	if view == "side" and selection.kind == "component" and tool in ["vertex", "select"]:
		var c := _component(selection.id)
		if not c.is_empty() and tool == "vertex":
			for p in c.outer:
				var s := to_screen(Vector2(p[0], p[1]))
				draw_rect(Rect2(s - Vector2.ONE * HANDLE * 0.5, Vector2.ONE * HANDLE), Color("ffd25a"))
	for item in _wheel_shapes():
		var selected: bool = selection.kind == "wheel" and selection.id == item.id
		var screen := PackedVector2Array()
		for p in item.points:
			screen.append(to_screen(p))
		draw_colored_polygon(screen, Color(0.1, 0.1, 0.12, 0.5 if item.mirror_copy else 0.85))
		screen.append(screen[0])
		var colour := Color("ff6b5a") if invalid.has(item.id) else (Color.WHITE if selected else Color("8fa6b2"))
		draw_polyline(screen, colour, 2.0 if selected else 1.2, true)
		var w := _wheel(item.id)
		if view == "side" and bool(w.get("driven", false)):
			draw_circle(to_screen(item.center), 4.0, Color("5bd18b"))
		if view == "side" and bool(w.get("steer", false)):
			draw_arc(to_screen(item.center), float(w.radius) * scale_px * 0.6, -0.6, 0.6, 8, Color("ffd25a"), 1.5)
	if not design.engine.is_empty():
		var e := to_screen(_engine_point())
		var selected: bool = selection.kind == "engine"
		draw_rect(Rect2(e - Vector2(9, 7), Vector2(18, 14)), Color("ff6b5a") if invalid.has("engine") else Color("3a3f44"))
		draw_rect(Rect2(e - Vector2(9, 7), Vector2(18, 14)), Color.WHITE if selected else Color("c7d0d5"), false, 1.5)
	if show_com:
		var c := to_screen(project(com))
		draw_circle(c, 7.0, Color(1, 1, 1, 0.9), false, 2.0)
		draw_line(c - Vector2(10, 0), c + Vector2(10, 0), Color.WHITE, 1.5)
		draw_line(c - Vector2(0, 10), c + Vector2(0, 10), Color.WHITE, 1.5)
	if _stroke.size() > 1:
		var s := PackedVector2Array()
		for p in _stroke:
			s.append(to_screen(p))
		draw_polyline(s, Color("ffd25a"), 2.0, true)
	if _poly_points.size() > 0:
		var s := PackedVector2Array()
		for p in _poly_points:
			s.append(to_screen(p))
		s.append(to_screen(snap(_mouse_world)))
		draw_polyline(s, Color("ffd25a"), 2.0, true)
		for p in _poly_points:
			draw_circle(to_screen(p), 4.0, Color("ffd25a"))
	var font := get_theme_default_font()
	var label: String = {"side": "SIDE VIEW  (from the right, forward = right)", "top": "TOP VIEW  (forward = right, vehicle right = down)", "front": "FRONT VIEW  (looking at the nose)"}[view]
	draw_string(font, Vector2(12, 22), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("8fb3c2"))
	draw_string(font, Vector2(12, size.y - 12), "%.2f, %.2f m   |   grid 0.5 m   |   wheel: zoom   right-drag: pan   Shift: no snap" % [_mouse_world.x, _mouse_world.y], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("6d8a97"))

func _draw_grid() -> void:
	var lo := to_world(Vector2(0, size.y))
	var hi := to_world(Vector2(size.x, 0))
	var step := 0.5
	var x := floorf(lo.x / step) * step
	while x <= hi.x:
		var major := absf(fmod(x, 1.0)) < 0.01
		draw_line(to_screen(Vector2(x, lo.y)), to_screen(Vector2(x, hi.y)), Color(1, 1, 1, 0.07 if major else 0.03))
		x += step
	var y := floorf(lo.y / step) * step
	while y <= hi.y:
		var major := absf(fmod(y, 1.0)) < 0.01
		draw_line(to_screen(Vector2(lo.x, y)), to_screen(Vector2(hi.x, y)), Color(1, 1, 1, 0.07 if major else 0.03))
		y += step
	if view != "top":
		var ground := _ground_level()
		draw_line(to_screen(Vector2(lo.x, ground)), to_screen(Vector2(hi.x, ground)), Color("6f8f4e"), 2.0)
	var axis := Color(0.4, 0.7, 1.0, 0.25)
	draw_line(to_screen(Vector2(0, lo.y)), to_screen(Vector2(0, hi.y)), axis)
	if view == "top":
		draw_line(to_screen(Vector2(lo.x, 0)), to_screen(Vector2(hi.x, 0)), axis)

func _ground_level() -> float:
	var ground := INF
	for w in design.wheels:
		ground = minf(ground, float(w.y) - float(w.radius))
	return ground if is_finite(ground) else 0.0

# ── Input ──────────────────────────────────────────────────────────

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_world = to_world(event.position)
		if _panning:
			pan -= Vector2(event.relative.x, -event.relative.y) / scale_px
		elif _drawing:
			if _stroke.is_empty() or to_screen(_stroke[_stroke.size() - 1]).distance_to(event.position) > 3.0:
				_stroke.append(_mouse_world)
		elif _dragging:
			_drag_to(_mouse_world)
		queue_redraw()
	elif event is InputEventMouseButton:
		grab_focus()
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var before := to_world(mb.position)
				scale_px = clampf(scale_px * (1.12 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12), 15.0, 600.0)
				pan += before - to_world(mb.position)
				queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE or (mb.button_index == MOUSE_BUTTON_RIGHT and not (tool == "vertex" and view == "side")):
			_panning = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_delete_vertex_at(mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press(mb)
			else:
				_release()
			queue_redraw()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE and (_poly_points.size() > 0 or _drawing):
			_poly_points.clear()
			_stroke.clear()
			_drawing = false
			queue_redraw()
			accept_event()
		elif event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER] and _poly_points.size() >= 3:
			_finish_shape(_poly_points)
			_poly_points.clear()
			accept_event()

func _press(mb: InputEventMouseButton) -> void:
	var w := to_world(mb.position)
	if view == "side" and tool == "draw":
		if _poly_points.size() > 0:
			if mb.double_click or (to_screen(_poly_points[0]).distance_to(mb.position) < 10.0 and _poly_points.size() >= 3):
				_finish_shape(_poly_points)
				_poly_points.clear()
			else:
				_poly_points.append(snap(w))
			return
		_drawing = true
		_stroke = PackedVector2Array([w])
		return
	if view == "side" and tool == "wheel":
		var wheel := Design3D.make_wheel(design, snap(w).x, snap(w).y)
		wheel.z = _default_track()
		design.wheels.append(wheel)
		selection = {"kind": "wheel", "id": wheel.id}
		selection_changed.emit()
		edited.emit("Add wheel pair")
		return
	if view == "side" and tool == "engine":
		design.engine.x = snap(w).x
		design.engine.y = snap(w).y
		selection = {"kind": "engine", "id": "engine"}
		selection_changed.emit()
		edited.emit("Move engine")
		return
	if view == "side" and tool == "vertex" and selection.kind == "component":
		var c := _component(selection.id)
		for i in c.outer.size():
			if to_screen(Vector2(c.outer[i][0], c.outer[i][1])).distance_to(mb.position) <= HANDLE:
				_begin_drag(w)
				_drag_vertex = i
				return
		if mb.double_click:
			_insert_vertex(c, w)
			return
	var hit := _hit(mb.position)
	if hit.kind != selection.kind or hit.id != selection.id:
		selection = hit
		selection_changed.emit()
	if hit.kind != "":
		_begin_drag(w)
		_drag_vertex = -1

func _begin_drag(w: Vector2) -> void:
	_dragging = true
	_drag_start = w
	_drag_backup = Design3D.clone(design)

func _hit(screen: Vector2) -> Dictionary:
	var w := to_world(screen)
	if not design.engine.is_empty() and to_screen(_engine_point()).distance_to(screen) < 12.0:
		return {"kind": "engine", "id": "engine"}
	for item in _wheel_shapes():
		if Geometry2D.is_point_in_polygon(w, item.points):
			return {"kind": "wheel", "id": item.id}
	var items := _footprints()
	for i in range(items.size() - 1, -1, -1):
		if items[i].points.size() >= 3 and Geometry2D.is_point_in_polygon(w, items[i].points):
			return {"kind": "component", "id": items[i].id}
	return {"kind": "", "id": ""}

## Applies the drag delta from the backup (so snapping never accumulates error).
func _drag_to(w: Vector2) -> void:
	var delta := snap(w - _drag_start)
	var axes := _axes(delta)  # Vector3 delta in design space
	match selection.kind:
		"component":
			var src: Dictionary = {}
			for c in _drag_backup.components:
				if c.id == selection.id:
					src = c
			var dst := _component(selection.id)
			if src.is_empty() or dst.is_empty():
				return
			if _drag_vertex >= 0:
				var p: Array = src.outer[_drag_vertex]
				dst.outer[_drag_vertex] = [snapped(float(p[0]) + delta.x, 0.001), snapped(float(p[1]) + delta.y, 0.001)]
			else:
				var moved: Array = []
				for p in src.outer:
					moved.append([float(p[0]) + axes.x, float(p[1]) + axes.y])
				dst.outer = moved
				var holes: Array = []
				for hole in src.get("holes", []):
					var h: Array = []
					for p in hole:
						h.append([float(p[0]) + axes.x, float(p[1]) + axes.y])
					holes.append(h)
				dst.holes = holes
				dst.z = float(src.z) + axes.z
		"wheel":
			for i in design.wheels.size():
				if design.wheels[i].id == selection.id:
					var src: Dictionary = _drag_backup.wheels[i]
					design.wheels[i].x = float(src.x) + axes.x
					design.wheels[i].y = float(src.y) + axes.y
					design.wheels[i].z = float(src.z) + axes.z
		"engine":
			for key in ["x", "y", "z"]:
				design.engine[key] = float(_drag_backup.engine[key]) + axes[["x", "y", "z"].find(key)]
	live_changed.emit()

func _axes(delta: Vector2) -> Vector3:
	match view:
		"top": return Vector3(delta.x, 0.0, -delta.y)
		"front": return Vector3(0.0, delta.y, -delta.x)
	return Vector3(delta.x, delta.y, 0.0)

func _release() -> void:
	if _drawing:
		_drawing = false
		var screen_length := 0.0
		for i in range(1, _stroke.size()):
			screen_length += (_stroke[i] - _stroke[i - 1]).length() * scale_px
		if _stroke.size() >= 6 and screen_length > 40.0:
			_finish_shape(_stroke)
		else:
			_poly_points = PackedVector2Array([snap(_stroke[0])])
			message.emit("Polygon: click to add corners, click the first corner or press Enter to close, Esc cancels. Or drag to draw freehand.")
		_stroke.clear()
		return
	if not _dragging:
		return
	_dragging = false
	if JSON.stringify(_drag_backup) == JSON.stringify(design):
		return
	if selection.kind == "component":
		var c := _component(selection.id)
		var error := cache.first_error(c)
		if not error.is_empty():
			_restore(_drag_backup)
			message.emit("That change was undone: " + error)
			return
	edited.emit("Move" if _drag_vertex < 0 else "Edit vertex")
	_drag_vertex = -1

func _restore(backup: Dictionary) -> void:
	for key in backup:
		design[key] = backup[key]
	live_changed.emit()
	queue_redraw()

## Closes a stroke or polygon into a new component (simplified to ~2 px at the current zoom).
func _finish_shape(points: PackedVector2Array) -> void:
	var ring: Array = []
	for p in points:
		ring.append([snapped(p.x, 0.001), snapped(p.y, 0.001)])
	ring = Poly.clean_ring(ring, 0.002)
	if ring.size() > 12:
		ring = Poly.simplify_ring(ring, 2.0 / scale_px)
	if ring.size() < 3:
		message.emit("The shape needs at least three corners.")
		return
	var component := Design3D.make_component(design, ring, "Aluminum")
	var error := cache.first_error(component)
	if not error.is_empty():
		message.emit("Shape not added: " + error)
		return
	design.components.append(component)
	selection = {"kind": "component", "id": component.id}
	selection_changed.emit()
	edited.emit("Draw part")
	message.emit("New part: set its width, construction and material on the right.")

func _insert_vertex(c: Dictionary, w: Vector2) -> void:
	var best := -1
	var best_distance := INF
	for i in c.outer.size():
		var a := Vector2(c.outer[i][0], c.outer[i][1])
		var b := Vector2(c.outer[(i + 1) % c.outer.size()][0], c.outer[(i + 1) % c.outer.size()][1])
		var d := w.distance_to(Geometry2D.get_closest_point_to_segment(w, a, b))
		if d < best_distance:
			best_distance = d
			best = i
	if best >= 0 and best_distance * scale_px < 12.0:
		c.outer.insert(best + 1, [snapped(w.x, 0.001), snapped(w.y, 0.001)])
		edited.emit("Insert vertex")

func _delete_vertex_at(screen: Vector2) -> void:
	if selection.kind != "component":
		return
	var c := _component(selection.id)
	if c.outer.size() <= 3:
		message.emit("A part needs at least three corners.")
		return
	for i in c.outer.size():
		if to_screen(Vector2(c.outer[i][0], c.outer[i][1])).distance_to(screen) <= HANDLE:
			var backup := Design3D.clone(design)
			c.outer.remove_at(i)
			var error := cache.first_error(c)
			if not error.is_empty():
				_restore(backup)
				message.emit("That change was undone: " + error)
				return
			edited.emit("Delete vertex")
			return

func _default_track() -> float:
	var widest := 0.6
	for c in design.components:
		widest = maxf(widest, float(c.width) * 0.5 + absf(float(c.z)))
	return snapped(widest - 0.1, 0.05)
