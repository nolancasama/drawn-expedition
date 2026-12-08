extends Node
## One campaign vehicle; completed attempts append history without changing it.

const Design = preload("res://vehicle/vehicle_design.gd")
const SAVE_PATH := "user://save.json"
var data: Dictionary = {}

func _ready() -> void:
	load_save()

func _default() -> Dictionary:
	# Schema 3 adds the 3D vehicle (design3d) and its history. The 2D design stays for the
	# classic campaign until the 3D campaign reaches parity.
	return {"schema_version": 3, "design": Design.starter(), "unlocked_missions": [1], "best_results": {}, "history": [], "lab_results": {},
		"design3d": Design3D.starter(), "history3d": []}

func _design3d_schema(value: Variant) -> bool:
	if not value is Dictionary or value.get("format") != Design3D.FORMAT or not value.get("components") is Array or not value.get("wheels") is Array or not value.get("engine") is Dictionary:
		return false
	for component in value.components:
		if not component is Dictionary or not component.get("id") is String or not component.get("outer") is Array:
			return false
		for key in ["width", "z", "yaw", "wall"]:
			if not _number(component.get(key)):
				return false
		for vertex in component.outer:
			if not _position(vertex):
				return false
	for wheel in value.wheels:
		if not wheel is Dictionary or not wheel.get("id") is String:
			return false
		for key in ["x", "y", "z", "radius", "width", "stiffness", "damping", "travel"]:
			if not _number(wheel.get(key)):
				return false
	return true

func set_design3d(design: Dictionary) -> void:
	data.design3d = Design3D.clone(design)
	save()

## A complete, reloadable snapshot of the 3D vehicle (drawings, parts, settings, stats).
func add_snapshot3d(label: String, design: Dictionary, stats: Dictionary, result: Dictionary = {}) -> void:
	var summary := {"mass": stats.get("mass", 0.0), "power": stats.get("power", 0.0), "cd": stats.get("cd", 0.0),
		"frontal_area": stats.get("frontal_area", 0.0), "top_speed": stats.get("top_speed", 0.0)}
	data.history3d.append({"label": label, "design": Design3D.clone(design), "stats": summary, "result": result.duplicate(true),
		"timestamp": Time.get_datetime_string_from_system(true)})
	save()

func load_snapshot3d(index: int) -> bool:
	if index < 0 or index >= data.history3d.size():
		return false
	data.design3d = Design3D.clone(data.history3d[index].design)
	save()
	return true

func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

func _position(value: Variant) -> bool:
	return value is Array and value.size() == 2 and _number(value[0]) and _number(value[1])

func _design_schema(value: Variant) -> bool:
	# Invalid construction drafts are legitimate saves. Check types, not drivability.
	if not value is Dictionary or not value.get("name") is String or not value.get("color") is String or not value.get("parts") is Array:
		return false
	for part in value.parts:
		if not part is Dictionary:
			return false
		match part.get("kind", ""):
			"shape":
				if not part.get("points") is Array or not part.get("material") is String:
					return false
				for vertex in part.points:
					if not _position(vertex):
						return false
			"wheel":
				if not _position(part.get("position")) or not _number(part.get("radius")) or not part.get("material") is String or not part.get("driven") is bool:
					return false
				for key in ["stiffness", "damping", "travel"]:
					if part.has(key) and not _number(part[key]):
						return false
			"engine":
				if not _position(part.get("position")):
					return false
				for key in ["max_power", "max_torque", "mass"]:
					if not _number(part.get(key)):
						return false
			"hinge", "powered_hinge", "spring":
				if not _position(part.get("position")):
					return false
				for key in ["shape_a", "shape_b"]:
					if not _number(part.get(key)) or float(part[key]) != floorf(float(part[key])):
						return false
				if part.kind == "spring" and not _position(part.get("end")):
					return false
				for key in ["max_torque", "angular_speed", "key_pair", "lower_angle", "upper_angle", "stiffness", "damping", "rest_length"]:
					if part.has(key) and not _number(part[key]):
						return false
				if part.has("limits_enabled") and not part.limits_enabled is bool:
					return false
			_:
				return false
	return true

func load_save(path: String = SAVE_PATH) -> bool:
	data = _default()
	if not FileAccess.file_exists(path):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or not _design_schema(parsed.get("design")):
		return false
	data.design = parsed.design
	if _design3d_schema(parsed.get("design3d")):
		data.design3d = parsed.design3d
	else:
		data.design3d = Design3D.from_2d(data.design)
	if parsed.get("history3d") is Array:
		for snapshot in parsed.history3d:
			if snapshot is Dictionary and _design3d_schema(snapshot.get("design")) and snapshot.get("label") is String:
				data.history3d.append(snapshot)
	if parsed.get("unlocked_missions") is Array:
		for mission in parsed.unlocked_missions:
			if _number(mission) and int(mission) in range(1, 6) and not data.unlocked_missions.has(int(mission)):
				data.unlocked_missions.append(int(mission))
	if parsed.get("best_results") is Dictionary:
		for key in parsed.best_results:
			if parsed.best_results[key] is Dictionary:
				data.best_results[key] = parsed.best_results[key]
	if parsed.get("history") is Array:
		for snapshot in parsed.history:
			if snapshot is Dictionary and _design_schema(snapshot.get("design")) and snapshot.get("stats") is Dictionary and snapshot.get("result") is Dictionary and snapshot.get("timestamp") is String:
				data.history.append(snapshot)
	if parsed.get("lab_results") is Dictionary:
		for mode in parsed.lab_results:
			var entry: Variant = parsed.lab_results[mode]
			if entry is Dictionary and entry.get("current") is Dictionary and entry.get("previous") is Dictionary:
				data.lab_results[mode] = entry
	return true

func save(path: String = SAVE_PATH) -> bool:
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write campaign save: " + error_string(FileAccess.get_open_error()))
		return false
	file.store_string(JSON.stringify(data, "\t", true, true))
	file.flush()
	file.close()
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(path))
	if err != OK:
		push_error("Cannot replace campaign save: " + error_string(err))
	return err == OK

func set_design(design: Dictionary) -> void:
	data.design = Design.clone(design)
	save()

func _serial_stats(values: Dictionary) -> Dictionary:
	var result := values.duplicate(true)
	for key in result.keys():
		if result[key] is Vector2:
			result[key] = [result[key].x, result[key].y]
		elif result[key] is Rect2:
			result.erase(key)
	return result

func complete_mission(result: Dictionary, path: String = SAVE_PATH) -> void:
	var mission := int(result.get("mission", 1))
	var key := str(mission)
	var previous: Dictionary = data.best_results.get(key, {})
	if previous.is_empty() or (bool(result.get("won", false)) and not bool(previous.get("won", false))) or (bool(result.get("won", false)) == bool(previous.get("won", false)) and float(result.get("time", INF)) < float(previous.get("time", INF))):
		data.best_results[key] = result.duplicate(true)
	var completed := bool(result.get("complete", result.get("won", false)))
	if completed and mission < 5 and not data.unlocked_missions.has(mission + 1):
		data.unlocked_missions.append(mission + 1)
	# The vehicle timeline records completed missions only; failed attempts live in best_results.
	if not completed:
		save(path)
		return
	data.history.append({"design": Design.clone(data.design), "stats": _serial_stats(Design.stats(data.design)), "mission": mission, "result": result.duplicate(true), "lab_results": data.lab_results.duplicate(true), "timestamp": Time.get_datetime_string_from_system(true)})
	save(path)

func load_snapshot(index: int) -> bool:
	if index < 0 or index >= data.history.size():
		return false
	data.design = Design.clone(data.history[index].design)
	save()
	return true

func record_lab(mode: String, result: Dictionary) -> void:
	var entry: Dictionary = data.lab_results.get(mode, {})
	var same_version := JSON.stringify(entry.get("design", {}), "", true, true) == JSON.stringify(data.design, "", true, true)
	var previous: Dictionary = entry.get("previous" if same_version else "current", {}).duplicate(true)
	data.lab_results[mode] = {"current": result.duplicate(true), "previous": previous, "design": Design.clone(data.design), "timestamp": Time.get_datetime_string_from_system(true)}
	save()
