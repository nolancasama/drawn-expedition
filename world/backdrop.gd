extends CanvasLayer
## Screen-space parallax backdrop: sky gradient, sun, distant ranges, hills and roadside posts.
## Purely decorative; it never touches physics. The drive session feeds it the camera each frame.

var camera: Camera2D
var ground_y := 420.0
var theme_name := "plains"   # plains | mountain
var view: Control

const PALETTES := {
	"plains": {"sky_top": Color("0d1b2a"), "sky_bottom": Color("e59a5c"), "sun": Color("ffd59a"), "far": Color("3a4a63"), "mid": Color("2a3a4f"), "near": Color("1d2b3a")},
	"mountain": {"sky_top": Color("0b1626"), "sky_bottom": Color("8fb3c9"), "sun": Color("fff1cf"), "far": Color("51657e"), "mid": Color("34475e"), "near": Color("223244")},
}

func _ready() -> void:
	layer = -10
	view = Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.draw.connect(_paint)
	add_child(view)

func _process(_delta: float) -> void:
	view.queue_redraw()

func _ridge(x: float, seed: float, amplitude: float, wavelength: float) -> float:
	return amplitude * (0.55 * sin(x / wavelength + seed) + 0.3 * sin(x / (wavelength * 0.43) + seed * 2.1) + 0.15 * sin(x / (wavelength * 0.17) + seed * 3.7))

func _paint() -> void:
	var size := view.size
	var palette: Dictionary = PALETTES.get(theme_name, PALETTES.plains)
	var cam_pos := camera.get_screen_center_position() if camera != null else Vector2.ZERO
	var zoom := camera.zoom.x if camera != null else 1.0
	# Sky: vertical gradient in a few bands (cheap, no shader needed).
	var stops := [0.0, 0.45, 0.75, 1.0]
	for i in stops.size() - 1:
		var y0: float = size.y * stops[i]
		var y1: float = size.y * stops[i + 1]
		var c0: Color = palette.sky_top.lerp(palette.sky_bottom, pow(stops[i], 1.6))
		var c1: Color = palette.sky_top.lerp(palette.sky_bottom, pow(stops[i + 1], 1.6))
		view.draw_polygon(PackedVector2Array([Vector2(0, y0), Vector2(size.x, y0), Vector2(size.x, y1), Vector2(0, y1)]), PackedColorArray([c0, c0, c1, c1]))
	# Where the ground line sits on screen, damped so the horizon moves gently.
	var horizon := size.y * 0.5 + (ground_y - cam_pos.y) * zoom * 0.25
	horizon = clampf(horizon, size.y * 0.35, size.y * 0.95)
	view.draw_circle(Vector2(size.x * 0.78, horizon - size.y * 0.32), 46.0, Color(palette.sun, 0.85))
	view.draw_circle(Vector2(size.x * 0.78, horizon - size.y * 0.32), 70.0, Color(palette.sun, 0.12))
	_layer(size, cam_pos.x, horizon, 0.05, 0.0, 170.0, 520.0, palette.far, 1.3)
	_layer(size, cam_pos.x, horizon + 30.0, 0.15, 4.0, 90.0, 300.0, palette.mid, 2.2)
	_layer(size, cam_pos.x, horizon + 60.0, 0.35, 9.0, 45.0, 160.0, palette.near, 3.1)
	# Roadside posts every 25 m at 0.6 parallax give a sense of speed without clutter.
	var factor := 0.6
	var spacing := 25.0 * 50.0 * factor * zoom
	if spacing > 12.0:
		var offset := fposmod(-cam_pos.x * factor * zoom, spacing)
		var x := offset - spacing
		while x < size.x + spacing:
			var base := horizon + 92.0
			view.draw_line(Vector2(x, base), Vector2(x, base - 26.0), Color(palette.near.darkened(0.3), 0.9), 3.0)
			view.draw_rect(Rect2(x - 5.0, base - 30.0, 10.0, 6.0), Color("c96f4a"))
			x += spacing

func _layer(size: Vector2, cam_x: float, base_y: float, factor: float, seed: float, amplitude: float, wavelength: float, color: Color, peaks: float) -> void:
	var points := PackedVector2Array()
	var step := 16.0
	var x := 0.0
	while x <= size.x + step:
		var world_x := x + cam_x * factor
		var ridge := _ridge(world_x, seed, amplitude, wavelength)
		ridge -= absf(_ridge(world_x * 1.7, seed + 1.0, amplitude * 0.25, wavelength / peaks))
		points.append(Vector2(x, minf(base_y - amplitude * 0.6 + ridge, size.y + 5.0)))
		x += step
	points.append(Vector2(size.x + step, size.y + 10.0))
	points.append(Vector2(0.0, size.y + 10.0))
	view.draw_colored_polygon(points, color)
