class_name GeometryCache
extends RefCounted
## Converts components through the shared draw-to-3d module (DrawTo3DProfile) and
## caches results by the exact request, so editing one component regenerates only
## that component. Also remembers each component's last valid result.

const Profile = preload("res://addons/draw_to_3d/profile_builder.gd")
const Adapter = preload("res://addons/draw_to_3d/godot_adapter.gd")
const MAX_ENTRIES := 256

var _results := {}        # request key -> result
var _meshes := {}         # request key -> ArrayMesh
var _order: Array = []
var last_valid := {}      # component id -> result
var conversions := 0      # how many real conversions ran (for tests and the stats panel)
var last_ms := 0.0

static func key_for(component: Dictionary) -> String:
	return JSON.stringify(Design3D.profile_request(component), "", true, true)

func get_result(component: Dictionary) -> Dictionary:
	var key := key_for(component)
	if _results.has(key):
		var cached: Dictionary = _results[key]
		if cached.ok:
			last_valid[component.id] = cached
		return cached
	var started := Time.get_ticks_usec()
	var result: Dictionary = Profile.build(Design3D.profile_request(component))
	last_ms = (Time.get_ticks_usec() - started) / 1000.0
	conversions += 1
	_results[key] = result
	_order.append(key)
	if _order.size() > MAX_ENTRIES:
		var old: String = _order.pop_front()
		_results.erase(old)
		_meshes.erase(old)
	if result.ok:
		last_valid[component.id] = result
	return result

## Mesh for display: the current result if valid, else the last valid one (or null).
func get_mesh(component: Dictionary) -> ArrayMesh:
	var result := get_result(component)
	var key := key_for(component)
	if not result.ok:
		var fallback: Dictionary = last_valid.get(component.id, {})
		return Adapter.to_array_mesh(fallback) if not fallback.is_empty() else null
	if not _meshes.has(key):
		_meshes[key] = Adapter.to_array_mesh(result)
	return _meshes[key]

func first_error(component: Dictionary) -> String:
	for d in get_result(component).get("diagnostics", []):
		if d.severity == "error":
			return "%s%s" % [d.message, "" if not d.has("suggestion") else " " + str(d.suggestion)]
	return ""
