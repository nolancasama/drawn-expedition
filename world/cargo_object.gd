extends RigidBody2D
## Cargo has no relationship to vehicle parts: only contact, gravity and friction.
const SCALE := 50.0
var object_kind := "box"
var cargo_category := "cargo"
var outline := PackedVector2Array()
var radius := 0.0

static func create(kind: String = "box", category: String = "cargo") -> RigidBody2D:
	var object = load("res://world/cargo_object.gd").new()
	object.object_kind = kind
	object.cargo_category = category
	object.configure()
	return object

func configure() -> void:
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
	linear_damp = 0.02
	angular_damp = 0.04
	var material := PhysicsMaterial.new()
	material.friction = 0.65
	material.bounce = 0.0
	physics_material_override = material
	var collider := CollisionShape2D.new()
	match object_kind:
		"barrel":
			mass = 30.0
			radius = 0.34 * SCALE
			var circle := CircleShape2D.new()
			circle.radius = radius
			collider.shape = circle
		"rock":
			mass = 20.0
			material.friction = 0.8
			outline = PackedVector2Array([Vector2(-0.34, 0.2), Vector2(-0.27, -0.24), Vector2(0.04, -0.32), Vector2(0.32, -0.08), Vector2(0.28, 0.26)])
		"log":
			mass = 60.0
			outline = _rectangle(Vector2(1.8, 0.32))
		"crate":
			mass = 10.0
			outline = _rectangle(Vector2(0.45, 0.45))
		_:
			mass = 40.0
			outline = _rectangle(Vector2(0.6, 0.6))
	if not outline.is_empty():
		for i in outline.size():
			outline[i] *= SCALE
		center_of_mass_mode = RigidBody2D.CENTER_OF_MASS_MODE_CUSTOM
		center_of_mass = VehicleDesign.centroid(outline)
		var shape := ConvexPolygonShape2D.new()
		shape.points = outline
		collider.shape = shape
	add_child(collider)

func _rectangle(size: Vector2) -> PackedVector2Array:
	var half := size * 0.5
	return PackedVector2Array([Vector2(-half.x, -half.y), Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])

func world_com() -> Vector2:
	return to_global(center_of_mass)

func bounds_pixels() -> Rect2:
	if radius > 0.0:
		return Rect2(global_position - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)
	var bounds := Rect2(to_global(outline[0]), Vector2.ZERO)
	for point in outline:
		bounds = bounds.expand(to_global(point))
	return bounds

func _draw() -> void:
	var fill := Color("a78858") if object_kind != "rock" else Color("7c8890")
	if radius > 0.0:
		draw_circle(Vector2.ZERO, radius, fill)
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 28, Color("e2d4a9"), 1.5, true)
		draw_line(Vector2(-radius, 0), Vector2(radius, 0), Color("574f48"), 2.0)
	else:
		draw_colored_polygon(outline, fill)
		var edge := outline.duplicate()
		edge.append(edge[0])
		draw_polyline(edge, Color("e2d4a9"), 1.5, true)
		if object_kind in ["box", "crate"]:
			draw_line(outline[0], outline[2], Color("695b42"), 1.2)
			draw_line(outline[1], outline[3], Color("695b42"), 1.2)
