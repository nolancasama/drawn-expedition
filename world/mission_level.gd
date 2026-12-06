extends Node2D
## Route colliders and their simple line rendering use the same metre-space profiles.
const Cargo = preload("res://world/cargo_object.gd")
const Zone = preload("res://world/cargo_zone.gd")
const SCALE := 50.0
var mission_id := 2
var length_metres := 600.0
var time_limit := 360.0
var objects: Array = []
var cargo_zone: Area2D
var zone: Area2D
var profiles: Array[Dictionary] = []
var solid_rects: Array[Rect2] = []
var gate_x := 0.0
var gate_deadline := 24.0
var gate_passed := false
var gate_failed := false
var start_x := 200.0
var dock_height_metres := 1.4
var route_labels: Array[Dictionary] = []

func _ready() -> void:
	_build_layout()
	_build_colliders()
	_spawn_objects()
	_add_delivery_zone()
	queue_redraw()

func _build_layout() -> void:
	profiles.clear()
	solid_rects.clear()
	route_labels.clear()
	match mission_id:
		2:
			length_metres = 600.0
			time_limit = 360.0
			_rolling_road(0.0, 640.0, 0.26)
			_loading_dock(11.0, 16.0)
			_label(35, "SUPPLY ROAD · five loose boxes")
		3:
			length_metres = 500.0
			time_limit = 480.0
			_profile([[-80, 0], [45, 0], [60, 0.7], [65, 0.7], [75, 0], [125, 0], [135, -2], [150, -2], [165, 0], [215, 0], [225, 0.8], [233, 0.8], [242, 0], [290, 0], [310, -4], [330, -4], [350, 0], [470, 0], [478, 1.0], [525, 1.0], [550, 0]])
			_solid(Rect2(Vector2(96.0, -1.0), Vector2(0.35, 1.0)))
			_solid(Rect2(Vector2(265.0, -0.9), Vector2(0.3, 0.9)))
			_label(35, "ROADSIDE COLLECTION · six of eight")
		4:
			length_metres = 440.0
			time_limit = 600.0
			_mountain_road(0.0)
			_loading_dock(11.0, 16.0)
		5:
			length_metres = 900.0
			time_limit = 720.0
			_profile([[-80, 0], [250, 0], [265, -0.25], [280, 0], [440, 0]])
			gate_x = (start_x / SCALE + 220.0) * SCALE
			gate_deadline = 24.0
			_loading_dock(290.0, 295.0)
			_mountain_road(460.0)
			_label(225, "TIME GATE · 24 s · no rival")
			_label(290, "LOAD THREE BOXES · no workshop until restart")
			_label(345, "COLLECT THREE OF FIVE")
		_:
			length_metres = 800.0
			_profile([[-80, 0], [850, 0]])

func _rolling_road(from: float, to: float, amplitude: float) -> void:
	var points: Array = [[-80.0, 0.0]]
	for x in range(int(from), int(to) + 1, 2):
		var y := 0.0
		if x > 30 and x < 560:
			y = amplitude * sin(float(x - 30) / 12.0) + 0.09 * sin(float(x) / 2.4)
		points.append([float(x), y])
	_profile(points)

func _mountain_road(offset: float) -> void:
	# Elevation is positive down. The main road includes a low valley bypass.
	_profile([[offset - 20, 0], [offset + 35, 0], [offset + 65, -17.3], [offset + 75, -17.3], [offset + 88, -14], [offset + 93, -14.3], [offset + 98, -13.8], [offset + 105, -14.2], [offset + 120, -14]], 0.9)
	_profile([[offset + 120, -14], [offset + 144, -10]], 0.35)
	_profile([[offset + 144, -10], [offset + 152, -10], [offset + 152, -10.4], [offset + 165, -10.4]], 0.9)
	_profile([[offset + 165, -10.4], [offset + 188, -8]], 0.1)
	_profile([[offset + 188, -8], [offset + 201, -8]], 0.9)
	# One-metre gap: speed can bridge onto the upper shortcut; the lower route is continuous below.
	_profile([[offset + 202, -8], [offset + 218, -16], [offset + 270, -16], [offset + 290, -7]], 0.9, true)
	_profile([[offset + 201, -8], [offset + 217, 1], [offset + 235, 3], [offset + 246, 1], [offset + 257, 3], [offset + 271, 0], [offset + 290, -7], [offset + 301, -7], [offset + 301, -7.4], [offset + 320, -7.4]], 0.9)
	_profile([[offset + 321, -7.4], [offset + 334, -5.0], [offset + 355, -5], [offset + 370, 0], [offset + 485, 0]], 0.9)
	_solid(Rect2(Vector2(offset + 338, -10.2), Vector2(16, 3.0)))
	_label(offset + 122, "GRAVEL · friction 0.35")
	_label(offset + 167, "ICE · friction 0.10")
	_label(offset + 203, "FORK · upper gap shortcut / lower valley")
	_label(offset + 339, "LOW PASSAGE · 2.2 m clearance")

func _loading_dock(x: float, ramp_x: float) -> void:
	var y := _height_metres(x)
	_solid(Rect2(Vector2(x, y - dock_height_metres), Vector2(3.4, 0.24)))
	# The raised platform has open space beneath it and a separate short approach ramp.
	_profile([[x + 3.4, y - dock_height_metres], [ramp_x, y - dock_height_metres], [ramp_x + 5.0, y]], 0.75, true)
	_label(x, "LOADING DOCK")

func _profile(values: Array, friction: float = 0.9, deck := false) -> void:
	var points := PackedVector2Array()
	for value in values:
		points.append(Vector2(float(value[0]) * SCALE, 420.0 + float(value[1]) * SCALE))
	profiles.append({"points": points, "friction": friction, "deck": deck})

func _solid(metre_rect: Rect2) -> void:
	solid_rects.append(Rect2(Vector2(metre_rect.position.x * SCALE, 420.0 + metre_rect.position.y * SCALE), metre_rect.size * SCALE))

func _label(x: float, text: String) -> void:
	route_labels.append({"x": x * SCALE, "text": text})

func _build_colliders() -> void:
	for profile in profiles:
		var body := StaticBody2D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var material := PhysicsMaterial.new()
		material.friction = float(profile.friction)
		# Rough uses the lower coefficient so wood cargo/tires cannot erase ice or gravel.
		material.rough = true
		body.physics_material_override = material
		add_child(body)
		var points: PackedVector2Array = profile.points
		for i in range(points.size() - 1):
			var segment := SegmentShape2D.new()
			segment.a = points[i]
			segment.b = points[i + 1]
			var collider := CollisionShape2D.new()
			collider.shape = segment
			body.add_child(collider)
	for rectangle in solid_rects:
		var body := StaticBody2D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var shape := RectangleShape2D.new()
		shape.size = rectangle.size
		var collider := CollisionShape2D.new()
		collider.position = rectangle.get_center()
		collider.shape = shape
		body.add_child(collider)
		add_child(body)

func _spawn_objects() -> void:
	if mission_id in [2, 4, 5]:
		var dock := 290.0 if mission_id == 5 else 11.0
		var count := 5 if mission_id == 2 else 3
		var floor_y := _height_metres(dock) - dock_height_metres
		for i in count:
			_add_object("box", "cargo", Vector2(dock + 0.5 + float(i % 3) * 0.74, floor_y - 0.31 - float(i / 3) * 0.64))
	if mission_id == 3:
		var positions := [Vector2(48, 0), Vector2(66, 0.7), Vector2(95.4, 0), Vector2(155, -1.333), Vector2(228, 0.8), Vector2(264.3, 0), Vector2(318, -4), Vector2(375, 0)]
		var kinds := ["rock", "crate", "barrel", "log", "rock", "crate", "barrel", "log"]
		for i in positions.size():
			var p: Vector2 = positions[i]
			p.y -= 0.35
			_add_object(kinds[i], "collectible", p)
	if mission_id == 5:
		var kinds := ["rock", "barrel", "crate", "log", "rock"]
		for i in kinds.size():
			_add_object(kinds[i], "collectible", Vector2(345.0 + i * 20.0, -0.4))
	if mission_id in [4, 5]:
		var offset := 460.0 if mission_id == 5 else 0.0
		for x in [83.0, 107.0, 275.0, 330.0]:
			_add_object("rock", "obstacle", Vector2(offset + x, _height_metres(offset + x) - 0.35))

func _add_object(kind: String, category: String, metre_position: Vector2) -> void:
	var object = Cargo.create(kind, category)
	object.position = Vector2(metre_position.x * SCALE, 420.0 + metre_position.y * SCALE)
	add_child(object)
	objects.append(object)

func _add_delivery_zone() -> void:
	cargo_zone = Zone.new()
	zone = cargo_zone
	var x := start_x + length_metres * SCALE
	var floor_y := height_at(x)
	cargo_zone.position = Vector2(x, floor_y)
	cargo_zone.rectangle = Rect2(Vector2(-400, -220), Vector2(1000, 240))
	cargo_zone.objects = objects
	add_child(cargo_zone)

func height_at(x: float) -> float:
	# Main-route spawn/floor query takes the lowest surface at a fork.
	var result := -INF
	for profile in profiles:
		var points: PackedVector2Array = profile.points
		for i in range(points.size() - 1):
			var a := points[i]
			var b := points[i + 1]
			if x >= minf(a.x, b.x) and x <= maxf(a.x, b.x) and absf(b.x - a.x) > 0.001:
				result = maxf(result, lerpf(a.y, b.y, (x - a.x) / (b.x - a.x)))
	return result if is_finite(result) else 420.0

func _height_metres(x: float) -> float:
	return (height_at(x * SCALE) - 420.0) / SCALE

func spawn_position(design: Dictionary, x: float = 200.0) -> Vector2:
	var bounds: Rect2 = VehicleDesign.stats(design).bounds
	var left := x + bounds.position.x * SCALE
	var right := x + bounds.end.x * SCALE
	var highest := INF
	# Cover the entire bounding box, including narrow terrain peaks between its ends.
	for sample in range(int(floor(left / 5.0)), int(ceil(right / 5.0)) + 1):
		highest = minf(highest, height_at(float(sample) * 5.0))
	for profile in profiles:
		for point in profile.points:
			if point.x >= left and point.x <= right:
				highest = minf(highest, point.y)
	for rectangle in solid_rects:
		if rectangle.end.x >= left and rectangle.position.x <= right:
			highest = minf(highest, rectangle.position.y)
	for object in objects:
		var rectangle: Rect2 = object.bounds_pixels()
		if rectangle.end.x >= left and rectangle.position.x <= right:
			highest = minf(highest, rectangle.position.y)
	if not is_finite(highest):
		highest = 420.0
	return Vector2(x, highest - bounds.end.y * SCALE - 4.0)

func update_progress(player_x: float, elapsed: float) -> void:
	if mission_id != 5 or gate_passed or gate_failed:
		return
	if elapsed > gate_deadline:
		gate_failed = true
	elif player_x >= gate_x:
		gate_passed = true

func _draw() -> void:
	# Solid earth under every route profile so terrain reads as ground, not wires.
	for profile in profiles:
		var points: PackedVector2Array = profile.points
		if points.size() < 2:
			continue
		var fill := points.duplicate()
		if profile.get("deck", false):
			# Bridges and ramps are thin decks: open space underneath stays visible (and is real).
			for i in range(points.size() - 1, -1, -1):
				fill.append(points[i] + Vector2(0, 14))
			if not Geometry2D.triangulate_polygon(fill).is_empty():
				draw_colored_polygon(fill, Color("3b4f5c"))
			continue
		fill.append(Vector2(points[points.size() - 1].x, 420.0 + 40.0 * SCALE))
		fill.append(Vector2(points[0].x, 420.0 + 40.0 * SCALE))
		if Geometry2D.triangulate_polygon(fill).is_empty():
			continue
		draw_colored_polygon(fill, Color("2a2622"))
		draw_polyline(points, Color("4a5b3f"), 16.0)
	# Delivery zone marker: a settlement flag and a tinted pad.
	if cargo_zone != null:
		var zone_rect: Rect2 = cargo_zone.rectangle
		var origin: Vector2 = cargo_zone.position
		draw_rect(Rect2(origin + zone_rect.position, zone_rect.size), Color(0.35, 0.85, 0.6, 0.10))
		var pole := origin + Vector2(zone_rect.position.x + 30.0, 0.0)
		draw_line(pole, pole + Vector2(0, -260), Color("d8e2e6"), 4.0)
		draw_colored_polygon(PackedVector2Array([pole + Vector2(0, -260), pole + Vector2(90, -235), pole + Vector2(0, -210)]), Color("5fd39a"))
		draw_string(ThemeDB.fallback_font, pole + Vector2(12, -280), "DELIVERY", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color("5fd39a"))
	for profile in profiles:
		var color := Color("7a9eab")
		if float(profile.friction) <= 0.11:
			color = Color("8cd5e3")
		elif float(profile.friction) <= 0.36:
			color = Color("a6987d")
		draw_polyline(profile.points, color, 4.0, true)
	for rectangle in solid_rects:
		draw_rect(rectangle, Color("233d4a"))
		draw_rect(rectangle, Color("7a9eab"), false, 2.0)
	for label in route_labels:
		var p := Vector2(float(label.x), height_at(float(label.x)) - 115.0)
		draw_string(ThemeDB.fallback_font, p, label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("8ea8b5"))
	if gate_x > 0.0:
		var p := Vector2(gate_x, height_at(gate_x))
		draw_line(p, p + Vector2(0, -220), Color("f3c779"), 4.0)
