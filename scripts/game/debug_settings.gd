class_name DebugSettings
## Testing switches, changed from the F1 debug menu (DebugMenu). The server's
## values are the ones that count; the menu copies them to every peer so
## each screen shows the same. Only debug builds (the editor) accept changes.

## Buildings, carts and units cost nothing (Prices are not charged).
static var free_buildings := false
## Upgrades (church research) cost nothing.
static var free_upgrades := false
## Population caps are ignored.
static var no_pop_cap := false
## Multiplies build and production times (block building, house, barracks,
## stable and cart timers). 0.1 = ten times faster.
static var timer_scale := 1.0
## Engine.time_scale on every peer: the whole game runs faster or slower.
static var game_speed := 1.0


## What a new match starts with (Reset settings).
const DEFAULTS := {
	"free_buildings": false, "free_upgrades": false,
	"no_pop_cap": false, "timer_scale": 1.0, "game_speed": 1.0,
}


static func to_dict() -> Dictionary:
	return {
		"free_buildings": free_buildings, "free_upgrades": free_upgrades,
		"no_pop_cap": no_pop_cap, "timer_scale": timer_scale, "game_speed": game_speed,
	}


## Applies the known keys of `values`; ignores anything else. Returns true
## if something changed.
static func apply(values: Dictionary) -> bool:
	var before := to_dict()
	if values.get("free_buildings") is bool:
		free_buildings = values["free_buildings"]
	if values.get("free_upgrades") is bool:
		free_upgrades = values["free_upgrades"]
	if values.get("no_pop_cap") is bool:
		no_pop_cap = values["no_pop_cap"]
	if values.get("timer_scale") is float:
		timer_scale = clampf(values["timer_scale"], 0.05, 4.0)
	if values.get("game_speed") is float and values["game_speed"] != game_speed:
		game_speed = clampf(values["game_speed"], 0.25, 4.0)
		Engine.time_scale = game_speed
	return to_dict() != before


## Back to the defaults (new test runs start clean).
static func reset() -> void:
	apply(DEFAULTS)
