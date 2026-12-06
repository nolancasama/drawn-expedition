class_name MissionDefinition
extends RefCounted
## Campaign data and objective policies, consumed by the generic drive session.
const Level = preload("res://world/mission_level.gd")
const RaceRoad = preload("res://world/test_road.gd")
var id := 1
var title := "The Race"
var briefing := ""
## One-line card text for the campaign map; the full briefing is the tooltip.
var summary := ""
var level_builder: Callable
var objective_evaluator: Callable
var rating_fields := PackedStringArray(["time", "delivered", "vehicle_mass"])

static func get_mission(mission_id: int) -> MissionDefinition:
	var definition := MissionDefinition.new()
	definition.id = clampi(mission_id, 1, 5)
	definition.title = ["The Race", "Supply Delivery", "Roadside Collection", "Mountain Expedition", "Combined Expedition"][definition.id - 1]
	definition.briefing = [
		"Outrun a fixed-design rival over 800 m. Keep your vehicle for the next expedition.",
		"Deliver all five loose 40 kg boxes from the raised loading dock to the settlement, 600 m away. A short ramp provides another approach. Six minutes; dropped boxes remain where they fall. Hinges and springs unlock on completion.",
		"Recover at least six of eight rocks, barrels, logs and light crates scattered along 500 m of road. Look in dips, against walls and on slopes. Bring them to rest in the delivery pit. Powered hinges are available; any physical solution is valid.",
		"Load three boxes, then cross 440 m of steep climbs, gravel, ice, one-metre gaps, rocks and steps. Choose the upper gap shortcut or lower valley. Fit through the 2.2 m overhang and deliver at least two boxes.",
		"One continuous 900 m expedition: reach the 220 m time gate within 24 seconds, load three boxes, collect at least three of five roadside objects, cross the mountain and low passage, then deliver all three boxes plus three objects. Workshop access requires a restart."
	][definition.id - 1]
	definition.summary = [
		"Win an 800 m race against a fixed-design rival.",
		"Carry five loose 40 kg boxes 600 m to the settlement.",
		"Gather six of eight scattered objects into the pit.",
		"Haul cargo over climbs, ice, gaps and a low overhang.",
		"Everything at once: one vehicle, no workshop stops."
	][definition.id - 1]
	definition.level_builder = func() -> Node2D:
		if definition.id == 1:
			return RaceRoad.new()
		var level := Level.new()
		level.mission_id = definition.id
		return level
	definition.objective_evaluator = definition.evaluate
	return definition

func create_level() -> Node2D:
	return level_builder.call()

func evaluate(level: Node2D, elapsed: float, race_state: Dictionary = {}) -> Dictionary:
	if id == 1:
		return _evaluate_race(elapsed, race_state)
	var cargo: int = level.cargo_zone.count("cargo") if level.cargo_zone != null else 0
	var collected: int = level.cargo_zone.count("collectible") if level.cargo_zone != null else 0
	var checklist := PackedStringArray()
	var done := false
	var failed := elapsed > float(level.time_limit)
	match id:
		2:
			done = cargo >= 5
			checklist.append("%s Supply boxes resting in settlement: %d / 5" % [_mark(done), cargo])
		3:
			done = collected >= 6
			checklist.append("%s Objects resting in delivery pit: %d / 8 (need 6)" % [_mark(done), collected])
		4:
			done = cargo >= 2
			checklist.append("%s Mountain cargo delivered: %d / 3 (need 2)" % [_mark(done), cargo])
		5:
			failed = failed or level.gate_failed
			done = level.gate_passed and cargo >= 3 and collected >= 3
			checklist.append("%s Reach 220 m gate by 24 s" % _mark(level.gate_passed))
			checklist.append("%s Deliver cargo boxes: %d / 3" % [_mark(cargo >= 3), cargo])
			checklist.append("%s Deliver roadside objects: %d / 5 (need 3)" % [_mark(collected >= 3), collected])
	checklist.append("Time remaining: %.0f s" % maxf(0.0, float(level.time_limit) - elapsed))
	return {"finished": done or failed, "complete": done and not failed, "failed": failed, "checklist": checklist, "delivered": cargo + collected, "cargo_delivered": cargo, "collected": collected}

func _evaluate_race(elapsed: float, state: Dictionary) -> Dictionary:
	var player := float(state.get("player_time", -1.0))
	var rival := float(state.get("rival_time", -1.0))
	var crossed := player >= 0.0 and rival >= 0.0
	var timeout := elapsed > 180.0 and not crossed
	var result: Dictionary = RaceRules.result(player, rival) if crossed else {"mission": 1, "won": false, "time": elapsed, "margin": 0.0}
	var won := bool(result.won) and crossed
	result.merge({"finished": crossed or timeout, "complete": won, "failed": (crossed and not won) or timeout, "timeout": timeout, "checklist": PackedStringArray(["%s Finish ahead of the rival over 800 m" % _mark(won)]), "delivered": 0, "cargo_delivered": 0, "collected": 0})
	return result

func _mark(done: bool) -> String:
	return "[done]" if done else "[ ]"
