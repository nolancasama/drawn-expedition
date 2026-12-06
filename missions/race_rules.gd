class_name RaceRules
extends RefCounted

const LENGTH_METRES := 800.0
const PREVIEWS := [
	"The Race — 800 m of road. Outrun a fixed-design rival with fair physics.",
	"Supply Delivery — build a way to carry five loose boxes. Phase B.",
	"Roadside Collection — gather scattered cargo with your own invention. Phase B.",
	"Mountain Expedition — climbs, low grip, rocks and narrow passages. Phase B.",
	"Combined Expedition — one continuous engineering challenge. Phase B."
]

static func opponent_design() -> Dictionary:
	var design: Dictionary = VehicleDesign.starter()
	design["name"] = "Workshop rival"
	design["color"] = "8199caff"
	for part in design.parts:
		if part.kind == "engine":
			part.max_power *= 1.08
			part.max_torque *= 1.06
	return design

static func result(player_time: float, opponent_time: float) -> Dictionary:
	return {"mission": 1, "won": player_time <= opponent_time, "time": player_time,
		"opponent_time": opponent_time, "margin": opponent_time - player_time}
