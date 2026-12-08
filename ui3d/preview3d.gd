extends SubViewportContainer
## Live 3D preview of the design in its own world: drag to orbit, wheel to zoom.

var viewport: SubViewport
var camera: Camera3D
var holder: Node3D
var yaw := -0.7
var pitch := 0.35
var distance := 7.0
var focus := Vector3(0.0, 0.8, 0.0)
var auto_rotate := false
var show_collision := false
var show_com := true
var _dragging := false
var _framed := false

func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.handle_input_locally = false
	add_child(viewport)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("15232f")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("9fb6c4")
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	viewport.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, 150.0, 0.0)
	fill.light_energy = 0.35
	viewport.add_child(fill)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	floor_mesh.mesh = plane
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color("22323d")
	floor_material.roughness = 1.0
	floor_mesh.material_override = floor_material
	floor_mesh.name = "Floor"
	viewport.add_child(floor_mesh)
	camera = Camera3D.new()
	camera.fov = 40.0
	viewport.add_child(camera)
	holder = Node3D.new()
	viewport.add_child(holder)
	_place_camera()

func show_design(design: Dictionary, cache: GeometryCache, stats: Dictionary, reframe: bool = false) -> void:
	for child in holder.get_children():
		holder.remove_child(child)
		child.queue_free()
	holder.add_child(Vehicle3D.build_visual(design, cache))
	if show_collision:
		var overlay := Vehicle3D.build_collision_overlay(design, cache)
		holder.add_child(overlay)
	if show_com and stats.has("com"):
		var marker := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.08
		sphere.height = 0.16
		marker.mesh = sphere
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("ffd25a")
		material.no_depth_test = true
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		marker.material_override = material
		marker.position = stats.com
		holder.add_child(marker)
	var ground := INF
	for w in design.wheels:
		ground = minf(ground, float(w.y) - float(w.radius))
	if not is_finite(ground) and stats.has("bounds"):
		ground = stats.bounds.position.y
	viewport.get_node("Floor").position.y = ground if is_finite(ground) else 0.0
	if (reframe or not _framed) and stats.has("bounds") and stats.bounds.size.length() > 0.1:
		_framed = true
		var b: AABB = stats.bounds
		focus = b.get_center()
		distance = clampf(b.size.length() * 1.6, 3.0, 40.0)
	_place_camera()

func _place_camera() -> void:
	if camera == null:
		return
	var offset := Vector3(cos(pitch) * cos(yaw), sin(pitch), cos(pitch) * sin(yaw)) * distance
	camera.position = focus + offset
	camera.look_at(focus, Vector3.UP)

func _process(delta: float) -> void:
	if auto_rotate and not _dragging:
		yaw += delta * 0.3
		_place_camera()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(1.5, distance / 1.1)
			_place_camera()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(80.0, distance * 1.1)
			_place_camera()
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		yaw += event.relative.x * 0.008
		pitch = clampf(pitch + event.relative.y * 0.006, -0.2, 1.45)
		_place_camera()
		accept_event()
