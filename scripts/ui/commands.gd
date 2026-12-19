class_name Commands
## What the command card offers for the current selection: a page of up to
## 12 entries on a 4 x 3 grid. An entry either runs an action or opens a
## category (a page of its own); see CommandCard for keys and buttons.
##
## An entry is a Dictionary:
##   slot      grid slot, 0..11 (row by row: Q W E R / A S D F / Z X C V)
##   name      button text
##   icon      sprite path for Sprites.texture, or ""
##   tip       tooltip
##   action    Callable to run (absent for a category)
##   page      Array of entries (a category; absent for an action)
##   disabled  greyed out, does nothing
##   active    highlighted (the current choice)
##   home      after the action, go back to the top page
##
## Local only: actions send the same requests the old menus sent.

const ECONOMY: Array[String] = ["Lumber camp", "Quarry", "Mine", "Food gatherer",
		"Storage", "House", "Tannery", "Church"]
## Military buildings on the top row; walls on the bottom row.
const MILITARY: Array[String] = ["Barracks", "Stable", "Forge", "Armoury"]
const WALL_SLOT := 8
const STOP_SLOT := 9
const CANCEL_SLOT := 10
## Forge order "Auto" slot; the item categories follow it.
const FORGE_KIND_NAMES: Array[String] = ["Weapons", "Armour", "Shields"]
const LOADOUT_NAMES: Array[String] = ["Weapon", "Armour", "Shield"]


## The top page for our selected units (preferred) or our selected
## building: {title, entries, footer, context}. `context` names what the
## page was built for, so the card can close categories when it changes.
static func top(game: Node, units: Array[Unit], building: Building) -> Dictionary:
	if not units.is_empty():
		return _units_page(game, units)
	if building != null:
		return _building_page(game, building)
	return {"title": "", "entries": [], "footer": "", "context": ""}


static func entry(slot: int, name: String, icon: String, tip: String, action: Callable,
		disabled := false, active := false) -> Dictionary:
	return {"slot": slot, "name": name, "icon": icon, "tip": tip, "action": action,
		"disabled": disabled, "active": active}


static func category(slot: int, name: String, icon: String, tip: String, page: Array) -> Dictionary:
	return {"slot": slot, "name": name, "icon": icon, "tip": tip, "page": page}


# --- Units ---

static func _units_page(game: Node, units: Array[Unit]) -> Dictionary:
	var names := PackedStringArray()
	var kinds := PackedStringArray()
	var has_worker := false
	var carts: Array[Cart] = []
	for unit in units:
		names.append(unit.name)
		var kind := UnitKinds.name_of(unit)
		if not kind in kinds:
			kinds.append(kind)
		has_worker = has_worker or unit is Worker
		if unit is Cart:
			carts.append(unit as Cart)
	var entries: Array = []
	if has_worker:
		entries.append(category(0, "Economy", "icons/build", "Economy buildings", _build_entries(game, ECONOMY, 0)))
		var military := _build_entries(game, MILITARY, 0)
		military.append(_build_entry(game, BuildingTypes.id_of("Stone wall"), WALL_SLOT))
		entries.append(category(1, "Military", Sprites.emblem_of("Barracks"), "Military buildings and walls", military))
	var footer := ""
	if carts.size() == units.size():
		entries.append_array(_cart_entries(game, carts, names))
		footer = route_text(carts)
	entries.append(entry(STOP_SLOT, "Stop", "", "Stop: drop every order", func() -> void:
		game.request_stop.rpc_id(1, names)))
	var title := kinds[0] if units.size() == 1 else "%d selected" % units.size()
	return {"title": title, "entries": entries, "footer": footer, "context": "units " + " ".join(kinds)}


static func _build_entries(game: Node, building_names: Array[String], first_slot: int) -> Array:
	var entries: Array = []
	for index in building_names.size():
		entries.append(_build_entry(game, BuildingTypes.id_of(building_names[index]), first_slot + index))
	return entries


static func _build_entry(game: Node, id: int, slot: int) -> Dictionary:
	var info: Dictionary = BuildingTypes.LIST[id]
	var size: Vector2i = info["size"]
	var tip := "%s (%dx%d)\nCost: %s" % [info["name"], size.x, size.y, Prices.text(Prices.of_building(id))]
	if BuildingTypes.is_wall(id):
		tip += "\nDrag to draw the wall."
	else:
		tip += "\nQ / E turn the door. Shift+click places more."
	var built := entry(slot, info["name"], Sprites.emblem_of(info["name"]), tip, game.start_placing.bind(id))
	built["home"] = true
	return built


static func _cart_entries(game: Node, carts: Array[Cart], names: PackedStringArray) -> Array:
	var first := carts[0]
	var jobs: Array = []
	for job in Cart.JOB_NAMES.size():
		jobs.append(entry(job, Cart.JOB_NAMES[job], "", "Carts do: %s" % Cart.JOB_NAMES[job],
				func() -> void: game.request_cart_orders.rpc_id(1, names, job, first.goods),
				false, first.job == job))
	var goods: Array = [entry(0, "All goods", "", "Haul every kind of goods",
			func() -> void: game.request_cart_orders.rpc_id(1, names, first.job, Cart.ALL_GOODS),
			false, first.goods == Cart.ALL_GOODS)]
	for type in ResourceNode.TYPE_NAMES.size():
		goods.append(entry(type + 1, ResourceNode.TYPE_NAMES[type], Sprites.resource_icon(type),
				"Haul only %s" % ResourceNode.TYPE_NAMES[type].to_lower(),
				func() -> void: game.request_cart_orders.rpc_id(1, names, first.job, type),
				false, first.goods == type))
	return [
		category(0, "Jobs", "", "Which jobs the carts do", jobs),
		category(1, "Goods", "", "Which goods the carts haul", goods),
		entry(2, "Clear route", "", "Back to all our camps and forges.\nCtrl+right-click own camps or forges to set a route.",
				func() -> void: game.request_cart_route.rpc_id(1, names, ""), first.route.is_empty()),
	]


## "Route: all our camps and forges" or "Route: 2 buildings".
static func route_text(carts: Array[Cart]) -> String:
	if carts.is_empty() or carts[0].route.is_empty():
		return "Route: all our camps and forges"
	var stops := carts[0].route.size()
	return "Route: %d building%s" % [stops, "" if stops == 1 else "s"]


# --- Buildings ---

static func _building_page(game: Node, building: Building) -> Dictionary:
	var entries: Array = []
	var title := BuildingPanel.title_of(building)
	if not building.is_complete:
		var cancel := entry(CANCEL_SLOT, "Cancel", "icons/demolish", "Cancel this blueprint (C)", game.cancel_selected_building)
		cancel["home"] = true
		entries.append(cancel)
	elif building is StoneWall:
		var wall := building as StoneWall
		entries.append(entry(0, "Door", "icons/door", "Turn this block into a door your units can use.",
				game.add_keep_door, wall.is_door_block(wall.selected_block)))
	elif building is Storage:
		var storage := building as Storage
		entries.append(entry(0, "Buy cart", "", "Buy another cart: %s (%d / %d)"
				% [Prices.text(Prices.of_cart()), storage.cart_count, Storage.MAX_CARTS],
				func() -> void: game.request_buy_cart.rpc_id(1, storage.name), not storage.can_buy_cart()))
	elif building is Barracks:
		entries.append_array(_loadout_entries(game, building as Barracks))
	elif building is Forge:
		entries.append_array(_forge_entries(game, building as Forge))
	elif building is Church:
		entries.append_array(_research_entries(game, building as Church))
	return {"title": title, "entries": entries, "footer": "", "context": "building %s %s" % [building.name, building.is_complete]}


## Weapon / Armour / Shield categories: what new troops fetch from an armoury.
static func _loadout_entries(game: Node, barracks: Barracks) -> Array:
	var lists: Array = [Equipment.WEAPON_NAMES, Equipment.ARMOR_NAMES, Equipment.SHIELD_NAMES]
	var icons: Array[String] = ["icons/sword", "icons/armour", "icons/shield"]
	var entries: Array = []
	for kind in lists.size():
		var names: Array[String] = lists[kind]
		var page: Array = []
		for value in names.size():
			var icon := Sprites.weapon_icon(value) if kind == 0 and value != Equipment.Weapon.NONE else ""
			page.append(entry(value, names[value], icon, "New troops fetch: %s" % names[value],
					func() -> void: _set_loadout(game, barracks, kind, value),
					false, barracks.gear_loadout[kind] == value))
		entries.append(category(kind, LOADOUT_NAMES[kind], icons[kind],
				"%s: %s" % [LOADOUT_NAMES[kind], names[barracks.gear_loadout[kind]]], page))
	return entries


## Sends the barracks' loadout with one slot changed. A two-handed weapon
## drops the shield, and a shield drops a two-handed weapon.
static func _set_loadout(game: Node, barracks: Barracks, kind: int, value: int) -> void:
	var values := barracks.wanted()
	values[kind] = value
	if not Equipment.is_valid(values[0], values[1], values[2]):
		values[0 if kind == 2 else 2] = 0
	game.request_loadout.rpc_id(1, barracks.name, values[0], values[1], values[2])


## Auto, then one category per kind of gear; locked tiers greyed out.
static func _forge_entries(game: Node, forge: Forge) -> Array:
	var entries: Array = [entry(0, "Auto", "", "Make whatever the armouries lack most",
			func() -> void: game.request_forge_order.rpc_id(1, forge.name, Forge.AUTO),
			false, forge.order == Forge.AUTO)]
	var pages: Array = [[], [], []]
	for item in Gear.count():
		var kind := Gear.kind(item)
		var locked: bool = Gear.tier(item) > game.my_gear_tier(Gear.track(item))
		var icon := Sprites.weapon_icon(Gear.value(item)) if kind == Gear.Kind.WEAPON else ""
		var tip := "%s (tier %d)\nUses: %s, %.0f s%s" % [Gear.name_of(item), Gear.tier(item),
				Prices.text(Gear.cost(item)), Gear.time(item), "\nResearch it in a church first" if locked else ""]
		pages[kind].append(entry(pages[kind].size(), Gear.name_of(item), icon, tip,
				func() -> void: game.request_forge_order.rpc_id(1, forge.name, item),
				locked, forge.order == item))
	for kind in pages.size():
		if not (pages[kind] as Array).is_empty():
			entries.append(category(kind + 1, FORGE_KIND_NAMES[kind], "", "Make %s" % FORGE_KIND_NAMES[kind].to_lower(), pages[kind]))
	return entries


## One button per topic, always in the same slot; only the next step of
## each track can start, and only while the church is idle and working.
static func _research_entries(game: Node, church: Church) -> Array:
	var tiers: PackedInt32Array = game.my_tiers()
	var busy := church.researching != Research.NONE or not church.is_working()
	var entries: Array = []
	for topic in Research.TOPICS.size():
		var done := tiers[Research.track(topic)] >= Research.tier(topic)
		var tip := "%s: %s, %.0f s" % [Research.name_of(topic), Prices.text(Research.cost(topic)),
				Research.time(topic) * DebugSettings.timer_scale]
		if done:
			tip += "\nAlready researched"
		entries.append(entry(topic, Research.name_of(topic), "", tip,
				func() -> void: game.request_research.rpc_id(1, church.name, topic),
				busy or not Research.is_next(topic, tiers), church.researching == topic or done))
	return entries
