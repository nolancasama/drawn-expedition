extends Area2D
## COM must remain inside at less than 0.5 m/s for a full second.
var rectangle := Rect2(Vector2(-250, -180), Vector2(500, 200))
var objects: Array = []
var resting_seconds: Dictionary = {}
var resting_objects: Array = []

func _ready() -> void:
	collision_layer = 0
	collision_mask = 4
	monitoring = true
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rectangle.size
	collision.shape = shape
	collision.position = rectangle.get_center()
	add_child(collision)
	queue_redraw()

func _physics_process(delta: float) -> void:
	update_resting(delta)

func update_resting(delta: float) -> void:
	resting_objects.clear()
	for object in objects:
		if not is_instance_valid(object):
			continue
		var inside := rectangle.has_point(to_local(object.to_global(object.center_of_mass)))
		var slow: bool = object.linear_velocity.length() < 0.5 * 50.0
		var seconds := float(resting_seconds.get(object.get_instance_id(), 0.0))
		seconds = seconds + delta if inside and slow else 0.0
		resting_seconds[object.get_instance_id()] = seconds
		if seconds >= 1.0:
			resting_objects.append(object)

func count(category: String = "") -> int:
	var total := 0
	for object in resting_objects:
		if category.is_empty() or object.cargo_category == category:
			total += 1
	return total

func delivered_objects() -> Array:
	return resting_objects.duplicate()

func _draw() -> void:
	draw_rect(rectangle, Color(0.34, 0.84, 0.69, 0.12))
	draw_rect(rectangle, Color("58d6ad"), false, 2.0)
	draw_string(ThemeDB.fallback_font, rectangle.position + Vector2(8, -12), "DELIVERY · stop cargo here", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("80d6bd"))
