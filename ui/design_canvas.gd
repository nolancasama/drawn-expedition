extends Control
## A physics-free editor: every operation changes only serializable design data.
signal design_changed(design: Dictionary)
signal selection_changed(index: int)
signal message_changed(text: String)

var design: Dictionary = {}
var tool := "select"
var selected := -1
var selected_material := "Wood"
var erase_radius := 0.25
var zoom := 65.0
var focus := Vector2(0.0, -1.0)
var undo_stack: Array[Dictionary] = []
var redo_stack: Array[Dictionary] = []
var stroke := PackedVector2Array()
var dragging := false
var drag_start := Vector2.ZERO
var drag_part: Dictionary = {}
var drag_vertex := -1
var drag_center := Vector2.ZERO
var last_erase := Vector2.INF
var invalid_parts: Dictionary = {}
var mouse_world := Vector2.ZERO
var panning := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(420, 400)
	resized.connect(queue_redraw)

func setup(value: Dictionary, remember := false) -> void:
	if remember and not design.is_empty():
		remember_state()
	design = VehicleDesign.clone(value)
	selected = -1
	stroke.clear()
	refresh()
	selection_changed.emit(selected)

func refresh() -> void:
	invalid_parts = VehicleDesign.validate(design).get("invalid_parts", {})
	queue_redraw()
	design_changed.emit(design)

func remember_state() -> void:
	undo_stack.append(VehicleDesign.clone(design))
	if undo_stack.size() > 80:
		undo_stack.pop_front()
	redo_stack.clear()

func set_property_value(key: String, value: Variant) -> void:
	if selected < 0 or selected >= design.get("parts", []).size():
		return
	if design.parts[selected].get(key) == value:
		return
	remember_state()
	design.parts[selected][key] = value
	refresh()

func set_design_property(key: String, value: Variant) -> void:
	if design.get(key) == value:
		return
	remember_state()
	design[key] = value
	refresh()

func set_tool(value: String) -> void:
	tool = value
	stroke.clear()
	dragging = false
	message_changed.emit({"draw": "Drag a closed outline; release to close.", "polygon": "Click vertices. Enter or double-click closes. Esc cancels.", "vertex": "Select a shape, then drag its vertices.", "erase": "Drag to subtract circles; use the brush radius control.", "rotate": "Drag around the selected part's center to rotate.", "scale": "Drag away from the selected part's center to scale.", "wheel": "Click to place a driven wheel; Select moves it.", "engine": "Click inside a shape to place an engine."}.get(tool, "Click a part and drag to move. Mouse wheel zooms; middle-drag pans."))
	queue_redraw()

func undo() -> void:
	if undo_stack.is_empty():
		return
	redo_stack.append(VehicleDesign.clone(design))
	design = undo_stack.pop_back()
	selected = -1
	refresh()
	selection_changed.emit(selected)

func redo() -> void:
	if redo_stack.is_empty():
		return
	undo_stack.append(VehicleDesign.clone(design))
	design = redo_stack.pop_back()
	selected = -1
	refresh()
	selection_changed.emit(selected)

func delete_selected() -> void:
	if selected < 0:
		return
	remember_state()
	design.parts.remove_at(selected)
	selected = -1
	refresh()
	selection_changed.emit(selected)

func duplicate_selected() -> void:
	if selected < 0:
		return
	remember_state()
	var part: Dictionary = design.parts[selected].duplicate(true)
	_translate(part, Vector2(0.25, -0.25))
	design.parts.append(part)
	selected = design.parts.size() - 1
	refresh()
	selection_changed.emit(selected)

func fit_vehicle() -> void:
	var points := PackedVector2Array()
	for part in design.get("parts", []):
		if part.kind == "shape":
			points.append_array(VehicleDesign.polygon(part))
		else:
			var p := _position(part)
			var radius := float(part.get("radius", 0.3))
			points.append(p - Vector2.ONE * radius)
			points.append(p + Vector2.ONE * radius)
	if points.is_empty():
		return
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	focus = bounds.get_center()
	zoom = clampf(minf((size.x - 100) / maxf(bounds.size.x, 1), (size.y - 100) / maxf(bounds.size.y, 1)), 15, 150)
	queue_redraw()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		# Text fields retain their normal editing shortcuts.
		var owner_control := get_viewport().gui_get_focus_owner()
		if owner_control is LineEdit or owner_control is TextEdit:
			return
		if event.ctrl_pressed and event.keycode == KEY_Z:
			undo()
			get_viewport().set_input_as_handled()
		elif event.ctrl_pressed and event.keycode == KEY_Y:
			redo()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_DELETE:
			delete_selected()
		elif event.ctrl_pressed and event.keycode == KEY_D:
			duplicate_selected()
		elif event.keycode == KEY_ENTER and tool == "polygon":
			_finish_shape(stroke)
		elif event.keycode == KEY_ESCAPE:
			stroke.clear()
			dragging = false
			queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if design.is_empty():
		return
	if event is InputEventMouseButton:
		mouse_world = _world(event.position)
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			panning = event.pressed
			return
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom * (1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12), 10, 220)
			queue_redraw()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		if event.pressed:
			_begin(mouse_world, event.double_click)
		else:
			_end()
		accept_event()
	elif event is InputEventMouseMotion:
		if panning:
			focus -= event.relative / zoom
			queue_redraw()
			return
		mouse_world = _world(event.position)
		if dragging:
			_drag(mouse_world)
		queue_redraw()

func _begin(point: Vector2, double_click: bool) -> void:
	drag_start = point
	if tool == "draw":
		stroke = PackedVector2Array([point])
		dragging = true
	elif tool == "polygon":
		if double_click:
			_finish_shape(stroke)
		elif stroke.size() > 2 and point.distance_to(stroke[0]) < 12 / zoom:
			_finish_shape(stroke)
		else:
			stroke.append(point)
	elif tool == "erase":
		remember_state()
		dragging = true
		_erase(point)
	elif tool in ["wheel", "engine"]:
		remember_state()
		var part: Dictionary
		if tool == "wheel":
			part = {"kind": "wheel", "position": [point.x, point.y], "radius": 0.45, "material": "Rubber", "driven": true, "stiffness": 26000.0, "damping": 3000.0, "travel": 0.3}
		else:
			part = {"kind": "engine", "position": [point.x, point.y], "max_power": 12000.0, "max_torque": 130.0, "mass": 45.0}
		design.parts.append(part)
		selected = design.parts.size() - 1
		refresh()
		selection_changed.emit(selected)
	else:
		if tool == "vertex" and selected >= 0 and design.parts[selected].kind == "shape":
			var vertices := VehicleDesign.polygon(design.parts[selected])
			drag_vertex = -1
			for i in vertices.size():
				if point.distance_to(vertices[i]) < 13 / zoom:
					drag_vertex = i
					break
			if drag_vertex >= 0:
				_start_part_drag()
				return
		selected = _hit(point)
		selection_changed.emit(selected)
		if selected >= 0:
			drag_vertex = -1
			_start_part_drag()
	queue_redraw()

func _start_part_drag() -> void:
	remember_state()
	drag_part = design.parts[selected].duplicate(true)
	drag_center = _center(drag_part)
	dragging = true

func _drag(point: Vector2) -> void:
	if tool == "draw":
		if stroke.is_empty() or point.distance_to(stroke[-1]) > 3 / zoom:
			stroke.append(point)
	elif tool == "erase":
		if point.distance_to(last_erase) > erase_radius * 0.4:
			_erase(point)
	elif selected >= 0:
		var part := drag_part.duplicate(true)
		if tool == "vertex" and drag_vertex >= 0:
			part.points[drag_vertex] = [point.x, point.y]
		elif tool == "rotate":
			var angle := (point - drag_center).angle() - (drag_start - drag_center).angle()
			_transform(part, angle, 1.0)
		elif tool == "scale":
			var factor := clampf(point.distance_to(drag_center) / maxf(drag_start.distance_to(drag_center), 0.1), 0.15, 6.0)
			_transform(part, 0.0, factor)
		else:
			_translate(part, point - drag_start)
		design.parts[selected] = part
		refresh()

func _end() -> void:
	if not dragging:
		return
	if tool == "draw":
		_finish_shape(_simplify(stroke, 0.035))
	elif selected >= 0 and tool == "vertex":
		var polygon := VehicleDesign.polygon(design.parts[selected])
		if not _simple(polygon):
			design.parts[selected] = drag_part
			message_changed.emit("Vertex edit rejected: outline crosses itself or has no area.")
	dragging = false
	refresh()

func _finish_shape(points: PackedVector2Array) -> void:
	if points.size() > 2 and points[0].distance_to(points[-1]) < 0.04:
		points.resize(points.size() - 1)
	if not _simple(points):
		message_changed.emit("Shape rejected: use at least three vertices and an outline that does not cross itself.")
		stroke.clear()
		dragging = false
		queue_redraw()
		return
	remember_state()
	if Geometry2D.is_polygon_clockwise(points):
		points.reverse()
	design.parts.append(_shape(points, selected_material))
	selected = design.parts.size() - 1
	stroke.clear()
	dragging = false
	refresh()
	selection_changed.emit(selected)
	message_changed.emit("Shape added. Touch or overlap another shape to fuse it into the chassis.")

func _erase(point: Vector2) -> void:
	last_erase = point
	var circle := PackedVector2Array()
	for i in 24:
		circle.append(point + Vector2.from_angle(TAU * i / 24.0) * erase_radius)
	var new_parts: Array = []
	for part in design.parts:
		if part.kind != "shape":
			new_parts.append(part)
			continue
		var original := VehicleDesign.polygon(part)
		var pieces := Geometry2D.clip_polygons(original, circle)
		var contains_hole := false
		for piece in pieces:
			if Geometry2D.is_polygon_clockwise(piece):
				contains_hole = true
		if contains_hole:
			pieces = _subtract_convex(original, circle)
		for piece in pieces:
			if piece.size() >= 3 and absf(_area(piece)) > 0.0005:
				new_parts.append(_shape(piece, part.get("material", "Wood")))
	design.parts = new_parts
	selected = -1
	selection_changed.emit(selected)
	refresh()

func _subtract_convex(subject: PackedVector2Array, cutter: PackedVector2Array) -> Array[PackedVector2Array]:
	# A circle entirely inside a shape creates a hole. Store it as simple adjacent
	# panels by peeling off each exterior half-plane; never turn a hole into a fill.
	var remaining: Array[PackedVector2Array] = [subject]
	var output: Array[PackedVector2Array] = []
	for i in cutter.size():
		var a := cutter[i]
		var b := cutter[(i + 1) % cutter.size()]
		var tangent := (b - a).normalized() * 10000.0
		var normal := Vector2(-(b - a).y, (b - a).x).normalized() * 10000.0
		var inside := PackedVector2Array([a - tangent, b + tangent, b + tangent + normal, a - tangent + normal])
		var next: Array[PackedVector2Array] = []
		for piece in remaining:
			output.append_array(Geometry2D.clip_polygons(piece, inside))
			next.append_array(Geometry2D.intersect_polygons(piece, inside))
		remaining = next
		if remaining.is_empty():
			break
	return output

func _simple(points: PackedVector2Array) -> bool:
	if points.size() < 3 or absf(_area(points)) < 0.005:
		return false
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		if a.distance_to(b) < 0.002:
			return false
		for j in range(i + 1, points.size()):
			if j == i + 1 or (i == 0 and j == points.size() - 1):
				continue
			if Geometry2D.segment_intersects_segment(a, b, points[j], points[(j + 1) % points.size()]) != null:
				return false
	return not Geometry2D.triangulate_polygon(points).is_empty()

func _simplify(points: PackedVector2Array, tolerance: float) -> PackedVector2Array:
	if points.size() < 3:
		return points
	var farthest := 0.0
	var index := 0
	for i in range(1, points.size() - 1):
		var distance := points[i].distance_to(Geometry2D.get_closest_point_to_segment(points[i], points[0], points[-1]))
		if distance > farthest:
			farthest = distance
			index = i
	if farthest <= tolerance:
		return PackedVector2Array([points[0], points[-1]])
	var left := _simplify(points.slice(0, index + 1), tolerance)
	left.resize(left.size() - 1)
	left.append_array(_simplify(points.slice(index), tolerance))
	return left

func _area(points: PackedVector2Array) -> float:
	var area := 0.0
	for i in points.size():
		area += points[i].cross(points[(i + 1) % points.size()]) * 0.5
	return area

func _shape(points: PackedVector2Array, surface: String) -> Dictionary:
	if Geometry2D.is_polygon_clockwise(points):
		points.reverse()
	var serialized: Array = []
	for point in points:
		serialized.append([point.x, point.y])
	return {"kind": "shape", "points": serialized, "material": surface}

func _position(part: Dictionary) -> Vector2:
	return Vector2(float(part.position[0]), float(part.position[1]))

func _center(part: Dictionary) -> Vector2:
	if part.kind != "shape":
		return _position(part)
	var points := VehicleDesign.polygon(part)
	var result := Vector2.ZERO
	for point in points:
		result += point
	return result / maxf(points.size(), 1)

func _translate(part: Dictionary, delta: Vector2) -> void:
	if part.kind == "shape":
		for point in part.points:
			point[0] = float(point[0]) + delta.x
			point[1] = float(point[1]) + delta.y
	else:
		part.position = [float(part.position[0]) + delta.x, float(part.position[1]) + delta.y]

func _transform(part: Dictionary, angle: float, factor: float) -> void:
	if part.kind == "shape":
		for i in part.points.size():
			var point := Vector2(float(part.points[i][0]), float(part.points[i][1]))
			point = drag_center + (point - drag_center).rotated(angle) * factor
			part.points[i] = [point.x, point.y]
	elif part.kind == "wheel":
		part.radius = clampf(float(part.radius) * factor, 0.2, 1.5)

func _hit(point: Vector2) -> int:
	for i in range(design.get("parts", []).size() - 1, -1, -1):
		var part: Dictionary = design.parts[i]
		if part.kind == "wheel" and point.distance_to(_position(part)) <= float(part.radius):
			return i
		if part.kind == "engine" and Rect2(_position(part) - Vector2(0.35, 0.25), Vector2(0.7, 0.5)).has_point(point):
			return i
		if part.kind == "shape" and Geometry2D.is_point_in_polygon(point, VehicleDesign.polygon(part)):
			return i
	return -1

func _screen(point: Vector2) -> Vector2:
	return size * 0.5 + (point - focus) * zoom

func _world(point: Vector2) -> Vector2:
	return (point - size * 0.5) / zoom + focus

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101d2b"))
	var start := _world(Vector2.ZERO)
	var end := _world(size)
	var spacing := 0.5 if zoom > 30 else 1.0
	for x in range(floori(start.x / spacing), ceili(end.x / spacing) + 1):
		var px := _screen(Vector2(x * spacing, 0)).x
		draw_line(Vector2(px, 0), Vector2(px, size.y), Color(0.22, 0.38, 0.5, 0.28), 1)
	for y in range(floori(start.y / spacing), ceili(end.y / spacing) + 1):
		var py := _screen(Vector2(0, y * spacing)).y
		draw_line(Vector2(0, py), Vector2(size.x, py), Color(0.22, 0.38, 0.5, 0.28), 1)
	draw_dashed_line(Vector2(0, _screen(Vector2.ZERO).y), Vector2(size.x, _screen(Vector2.ZERO).y), Color("466274"), 1, 8)
	var color := Color.from_string(str(design.get("color", "64c4cc")), Color("64c4cc"))
	for i in design.get("parts", []).size():
		var part: Dictionary = design.parts[i]
		var invalid := invalid_parts.has(i) or invalid_parts.has(str(i))
		var outline := Color("ff6b70") if invalid else (Color("fff2af") if selected == i else Color("99dce3"))
		if part.kind == "shape":
			var points := PackedVector2Array()
			for point in VehicleDesign.polygon(part):
				points.append(_screen(point))
			if points.size() >= 3:
				if not Geometry2D.triangulate_polygon(points).is_empty():
					draw_colored_polygon(points, Color(color, 0.6))
				var loop := points.duplicate()
				loop.append(loop[0])
				draw_polyline(loop, outline, 2.5, true)
				if selected == i and tool == "vertex":
					for point in points:
						draw_circle(point, 5, Color("fff2af"))
		elif part.kind == "wheel":
			var center := _screen(_position(part))
			var radius := float(part.radius) * zoom
			draw_circle(center, radius, Color("263440"))
			draw_arc(center, radius, 0, TAU, 48, outline, 3, true)
			draw_circle(center, 5, Color("f4c578") if part.get("driven", false) else Color("7b92a2"))
			draw_line(center - Vector2(10, 0), center + Vector2(10, 0), outline, 1.5)
			draw_line(center - Vector2(0, 10), center + Vector2(0, 10), outline, 1.5)
		elif part.kind == "engine":
			var rect := Rect2(_screen(_position(part)) - Vector2(0.35, 0.25) * zoom, Vector2(0.7, 0.5) * zoom)
			draw_rect(rect, Color("a16f42"))
			draw_rect(rect, outline, false, 2)
			draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 17), "E", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
		if invalid:
			var reason: String = str(invalid_parts.get(i, invalid_parts.get(str(i), "Invalid part")))
			draw_string(ThemeDB.fallback_font, _screen(_center(part)) + Vector2(9, -14), reason, HORIZONTAL_ALIGNMENT_LEFT, 280, 13, Color("ff8f92"))
	if not design.is_empty():
		var stats: Dictionary = VehicleDesign.stats(design)
		var com: Vector2 = stats.get("com", Vector2.ZERO)
		var p := _screen(com)
		draw_circle(p, 8, Color("ffcf72"), false, 2)
		draw_line(p - Vector2(12, 0), p + Vector2(12, 0), Color("ffcf72"), 1)
		draw_line(p - Vector2(0, 12), p + Vector2(0, 12), Color("ffcf72"), 1)
		draw_string(ThemeDB.fallback_font, p + Vector2(13, -8), "COM", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("ffcf72"))
	if not stroke.is_empty():
		var preview := PackedVector2Array()
		for point in stroke:
			preview.append(_screen(point))
		preview.append(_screen(mouse_world))
		if preview.size() > 1:
			draw_polyline(preview, Color("6ee0dc"), 2, true)
			draw_dashed_line(preview[-1], preview[0], Color("6ee0dc"), 1, 5)
		for point in preview:
			draw_circle(point, 3, Color("6ee0dc"))
	if tool == "erase":
		draw_circle(_screen(mouse_world), erase_radius * zoom, Color(1, 0.4, 0.4, 0.15))
		draw_arc(_screen(mouse_world), erase_radius * zoom, 0, TAU, 32, Color("ff8f92"), 1.5, true)
	draw_string(ThemeDB.fallback_font, Vector2(16, size.y - 18), "SIDE VIEW  /  grid %.1f m  /  wheel zoom  /  middle-drag pan" % spacing, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("8ca6b9"))
