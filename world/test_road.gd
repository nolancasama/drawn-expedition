extends Node2D
## Continuous fixed road. Rendering and colliders share exactly the same profile.
var flat := false
## Lab incline: grade rises linearly (0.2 % per metre) after 10 m, so the climb limit is measurable.
var incline := false
var road_points := PackedVector2Array()
var end_x := 120100
var objects: Array = []

func height_at(x: float) -> float:
	if incline:
		var d := maxf(0.0, (x - 700.0) / 50.0)
		return 420.0 - 50.0 * 0.001 * d * d
	if flat:
		return 420.0
	return 420.0 - 20.0 * sin(maxf(0.0, x - 1800.0) / 2400.0) - 12.0 * sin(maxf(0.0, x - 5000.0) / 1300.0)

## Same spawn contract as mission levels: rest the design's bounding box just above the road.
func spawn_position(design: Dictionary, x: float = 200.0) -> Vector2:
	var bounds: Rect2 = VehicleDesign.stats(design).bounds
	var highest := INF
	for sample in range(int(floor((x + bounds.position.x * 50.0) / 5.0)), int(ceil((x + bounds.end.x * 50.0) / 5.0)) + 1):
		highest = minf(highest, height_at(float(sample) * 5.0))
	return Vector2(x, highest - bounds.end.y * 50.0 - 4.0)

func _ready() -> void:
	end_x = 20100 if incline else (500100 if flat else 120100)
	var ground := StaticBody2D.new()
	ground.collision_layer = 1
	ground.collision_mask = 0
	var material := PhysicsMaterial.new()
	material.friction = 0.9
	ground.physics_material_override = material
	add_child(ground)
	var segment_length := end_x + 2000 if flat and not incline else 100
	for x in range(-2000, end_x + 1, segment_length):
		road_points.append(Vector2(x, height_at(x)))
	for i in range(road_points.size() - 1):
		var shape := SegmentShape2D.new()
		shape.a = road_points[i]
		shape.b = road_points[i + 1]
		var collider := CollisionShape2D.new()
		collider.shape = shape
		ground.add_child(collider)
	queue_redraw()

func _draw() -> void:
	if road_points.is_empty():
		return
	var fill := road_points.duplicate()
	fill.append(Vector2(end_x, 4000))
	fill.append(Vector2(-2000, 4000))
	draw_colored_polygon(fill, Color("2a2622"))
	draw_polyline(road_points, Color("4a5b3f"), 16.0)
	draw_polyline(road_points, Color("7a9eab"), 4.0, true)
	for x in range(-1500, end_x, 500):
		var y := height_at(x)
		draw_line(Vector2(x, y + 12), Vector2(x + 60, y + 12), Color("355361"), 3)
		if x >= 0 and x % 5000 == 0:
			draw_string(ThemeDB.fallback_font, Vector2(x, y + 55), "%d m" % (x / 50), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("8ea8b5"))
