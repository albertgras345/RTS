class_name Sprites
## Placeholder sprites, sliced from one atlas into assets/sprites/<folder>/.
## A sprite with a team band also has a "<name>_team.png": the band alone in
## grey, drawn on top of the body and tinted with the team colour.
##
## Every helper draws on the CanvasItem it is given, from its _draw().

## World pixels per texture pixel for units and resources (their PNGs are
## stored at twice their size on screen, so they stay sharp zoomed in).
const WORLD_SCALE := 0.5

## Sprites face up (-y); a unit's `facing` 0 points along +x.
const FACING_OFFSET := PI / 2.0
## Seen from straight above, so they turn with the unit. People are drawn
## from the front and stay upright.
const TURNING: Array[String] = ["units/horse", "units/rider", "units/cart"]

static var _cache: Dictionary[String, Texture2D] = {}


## The texture at assets/sprites/<path>.png, or null if there is none.
static func texture(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var file := "res://assets/sprites/%s.png" % path
	var tex: Texture2D = load(file) if ResourceLoader.exists(file) else null
	_cache[path] = tex
	return tex


static func turns_with_facing(path: String) -> bool:
	return path in TURNING


## The team band of `path`, or null if it has none.
static func team_texture(path: String) -> Texture2D:
	return texture(path + "_team")


## Draws `path` centred on `at`, turned by `angle`, at WORLD_SCALE times
## `scale`. Its team band (if any) is tinted `team_colour`.
static func draw_centred(canvas: CanvasItem, path: String, at: Vector2, angle := 0.0,
		team_colour := Color.WHITE, scale := 1.0, modulate := Color.WHITE) -> void:
	var tex := texture(path)
	if tex == null:
		return
	var size := tex.get_size() * WORLD_SCALE * scale
	canvas.draw_set_transform(at, angle)
	canvas.draw_texture_rect(tex, Rect2(-size / 2.0, size), false, modulate)
	var band := team_texture(path)
	if band:
		canvas.draw_texture_rect(band, Rect2(-size / 2.0, size), false, team_colour * modulate)
	canvas.draw_set_transform(Vector2.ZERO, 0.0)


## Draws `path` stretched over `rect`, team band tinted `team_colour`.
static func draw_in_rect(canvas: CanvasItem, path: String, rect: Rect2,
		team_colour := Color.WHITE, modulate := Color.WHITE) -> void:
	var tex := texture(path)
	if tex == null:
		return
	canvas.draw_texture_rect(tex, rect, false, modulate)
	var band := team_texture(path)
	if band:
		canvas.draw_texture_rect(band, rect, false, team_colour * modulate)


## Draws `path` inside `rect` keeping its proportions, centred.
static func draw_fitted(canvas: CanvasItem, path: String, rect: Rect2,
		team_colour := Color.WHITE, modulate := Color.WHITE) -> void:
	var tex := texture(path)
	if tex == null:
		return
	var k := minf(rect.size.x / tex.get_width(), rect.size.y / tex.get_height())
	var size := tex.get_size() * k
	draw_in_rect(canvas, path, Rect2(rect.get_center() - size / 2.0, size), team_colour, modulate)


## The building's emblem icon, by its BuildingTypes name ("" if none).
static func emblem_of(building_name: String) -> String:
	var file := building_name.to_snake_case()
	return "emblems/" + file if texture("emblems/" + file) else ""


## Resource icon, by ResourceNode.Type.
static func resource_icon(type: int) -> String:
	return "icons/" + ResourceNode.TYPE_NAMES[type].to_lower()


## The world sprite of a unit: by kind, then by weapon class.
static func unit_sprite(unit: Unit) -> String:
	if unit is Worker:
		return "units/worker"
	if unit is Cart:
		return "units/cart"
	if unit is Horse:
		return "units/horse"
	if unit.mounted:
		return "units/rider"
	return troop_sprite(unit.weapon)


## The world sprite of a troop on foot carrying `weapon`.
static func troop_sprite(weapon: int) -> String:
	return "units/" + _troop_kind(weapon)


## The portrait of a unit (horses and carts use the closest one).
static func portrait_of(unit: Unit) -> String:
	if unit is Worker or unit is Cart:
		return "portraits/worker"
	if unit is Horse or unit.mounted:
		return "portraits/cavalry"
	var kind := _troop_kind(unit.weapon)
	return "portraits/" + ("worker" if kind == "troop" else kind)


## Weapon icon, by Equipment.Weapon ("" for none).
static func weapon_icon(weapon: int) -> String:
	var kind := _troop_kind(weapon)
	match kind:
		"swordsman":
			return "icons/sword"
		"spearman":
			return "icons/spear"
		"archer":
			return "icons/bow"
	return ""


static func _troop_kind(weapon: int) -> String:
	match weapon:
		Equipment.Weapon.SWORD, Equipment.Weapon.AXE, Equipment.Weapon.MACE:
			return "swordsman"
		Equipment.Weapon.SPEAR, Equipment.Weapon.HALBERD:
			return "spearman"
		Equipment.Weapon.BOW, Equipment.Weapon.CROSSBOW:
			return "archer"
	return "troop"
