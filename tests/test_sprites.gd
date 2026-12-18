extends SceneTree
## Placeholder sprites test: every sprite the game asks for exists.
## Run: godot --headless --path . -s tests/test_sprites.gd
##  1. Each unit kind and weapon class has a world sprite and a portrait;
##     troop sprites and portraits have a team band.
##  2. Every building in the build menu has an emblem; every resource has
##     a world sprite and an icon.
##  3. Tiles, terrain and UI icons are there.

var _failures: PackedStringArray = []


func _initialize() -> void:
	for weapon in Equipment.Weapon.values():
		var unit := Unit.new()
		unit.weapon = weapon
		_has(Sprites.unit_sprite(unit))
		_has(Sprites.portrait_of(unit))
		_check(Sprites.team_texture(Sprites.portrait_of(unit)) != null, "portrait team band, weapon %d" % weapon)
		var icon := Sprites.weapon_icon(weapon)
		if icon != "":
			_has(icon)
		unit.mounted = true
		_has(Sprites.unit_sprite(unit))
		_check(Sprites.team_texture(Sprites.unit_sprite(unit)) != null, "rider team band")
		unit.free()
	for unit: Unit in [Worker.new(), Cart.new(), Horse.new()]:
		_has(Sprites.unit_sprite(unit))
		_has(Sprites.portrait_of(unit))
		unit.free()
	_check(Sprites.team_texture("units/worker") != null, "worker team band")
	for species in Animal.NAMES.size():
		_has("units/" + Animal.NAMES[species].to_lower())
		_has("resources/%s_carcass" % Animal.NAMES[species].to_lower())
	for entry: Dictionary in BuildingTypes.LIST:
		if not entry.get("wall", false):
			_check(Sprites.emblem_of(entry["name"]) != "", "%s has an emblem" % entry["name"])
	for name: String in Camp.NAMES:
		_check(Sprites.emblem_of(name) != "", "%s has an emblem" % name)
	for path in ResourceNode.SPRITES:
		_has(path)
	for type in ResourceNode.TYPE_NAMES.size():
		_has(Sprites.resource_icon(type))
	for path: String in ["resources/goods_pile", "tiles/wood_wall", "tiles/wood_door", "tiles/wood_floor",
			"tiles/stone_wall", "tiles/stone_door", "terrain/grass", "icons/population", "icons/armour",
			"icons/shield", "icons/build", "icons/demolish", "icons/door", "icons/rally"]:
		_has(path)
	if _failures.is_empty():
		print("test_sprites: OK")
		quit(0)
	else:
		print("test_sprites: FAIL: " + "; ".join(_failures))
		quit(1)


func _has(path: String) -> void:
	_check(Sprites.texture(path) != null, "missing sprite " + path)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
