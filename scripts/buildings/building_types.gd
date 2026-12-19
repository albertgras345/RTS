class_name BuildingTypes
## What can be built: name, scene, size in cells, and (camps) the resource
## it takes; producers also say what they make (see Producer); walls are
## dragged ("wall"). Everything is free for now. The index is the id sent over the
## network, so only append to this list.

const CAMP_SCENE := preload("res://scenes/buildings/camp.tscn")
const STORAGE_SCENE := preload("res://scenes/buildings/storage.tscn")
const HOUSE_SCENE := preload("res://scenes/buildings/house.tscn")
const WORKER_SCENE := preload("res://scenes/units/worker.tscn")
const BARRACKS_SCENE := preload("res://scenes/buildings/barracks.tscn")
const TROOP_SCENE := preload("res://scenes/units/unit.tscn")
const STABLE_SCENE := preload("res://scenes/buildings/stable.tscn")
const STONE_WALL_SCENE := preload("res://scenes/buildings/stone_wall.tscn")
const CHURCH_SCENE := preload("res://scenes/buildings/church.tscn")
const FORGE_SCENE := preload("res://scenes/buildings/forge.tscn")
const ARMOURY_SCENE := preload("res://scenes/buildings/armoury.tscn")
const TANNERY_SCENE := preload("res://scenes/buildings/tannery.tscn")
## Sizes in cells: always whole wall blocks (Building.WALL_BLOCK).
const CAMP_SIZE := Vector2i(8, 8)
const STORAGE_SIZE := Vector2i(12, 12)

const LIST := [
	{"name": "Lumber camp", "scene": CAMP_SCENE, "size": CAMP_SIZE, "accepts": ResourceNode.Type.WOOD},
	{"name": "Quarry", "scene": CAMP_SCENE, "size": CAMP_SIZE, "accepts": ResourceNode.Type.STONE},
	{"name": "Mine", "scene": CAMP_SCENE, "size": CAMP_SIZE, "accepts": ResourceNode.Type.METAL},
	{"name": "Food gatherer", "scene": CAMP_SCENE, "size": CAMP_SIZE, "accepts": ResourceNode.Type.FOOD},
	{"name": "Storage", "scene": STORAGE_SCENE, "size": STORAGE_SIZE, "accepts": -1},
	# 2 villagers 4 s after it is finished; a dead one comes back after 15 s.
	{"name": "House", "scene": HOUSE_SCENE, "size": Vector2i(8, 8), "accepts": -1,
		"unit_scene": WORKER_SCENE,
		"slots": 2, "first_delay": 4.0, "respawn_delay": 15.0},
	# 5 troops 4 s after it is finished; each one that dies is replaced
	# after 10 s.
	{"name": "Barracks", "scene": BARRACKS_SCENE, "size": Vector2i(12, 12), "accepts": -1,
		"unit_scene": TROOP_SCENE, "troops": true,
		"slots": 5, "first_delay": 4.0, "respawn_delay": 10.0,
		# Troops come out with nothing (fists); equipping them comes later.
		"loadouts": [[Equipment.Weapon.NONE, Equipment.Armor.NONE, Equipment.Shield.NONE]]},
	# One horse every 8 s while it has fewer than 5 riderless horses.
	{"name": "Stable", "scene": STABLE_SCENE, "size": Vector2i(12, 12), "accepts": -1},
	# Research (church) and gear (forge, see Forge).
	{"name": "Church", "scene": CHURCH_SCENE, "size": Vector2i(12, 12), "accepts": -1},
	{"name": "Forge", "scene": FORGE_SCENE, "size": Vector2i(10, 10), "accepts": -1},
	# Dragged out to any length (see StoneWall); "size" is the ghost before
	# the drag. A ring of them makes a keep.
	{"name": "Stone wall", "scene": STONE_WALL_SCENE, "accepts": -1, "wall": true,
		"size": Vector2i(StoneWall.DEFAULT_BLOCKS * StoneWall.BLOCK, StoneWall.THICKNESS)},
	# Holds the forge's gear until troops pick it up.
	{"name": "Armoury", "scene": ARMOURY_SCENE, "size": Vector2i(10, 10), "accepts": -1},
	# Carts bring it carcasses; it slowly turns them into food (and metal
	# from wolves). See Tannery.
	{"name": "Tannery", "scene": TANNERY_SCENE, "size": Vector2i(10, 10), "accepts": Camp.NONE},
]


## Id of the type called `building_name`, or -1.
static func id_of(building_name: String) -> int:
	for id in LIST.size():
		if LIST[id]["name"] == building_name:
			return id
	return -1


static func size_of(id: int) -> Vector2i:
	return LIST[id]["size"]


## Id of the stone wall type.
static func wall_id() -> int:
	for id in LIST.size():
		if is_wall(id):
			return id
	return -1


## True for types placed by dragging a line (stone walls).
static func is_wall(id: int) -> bool:
	return id >= 0 and id < LIST.size() and LIST[id].get("wall", false)


## Server only: a blueprint of building `id`, not yet in the tree. `size`
## is only used by walls (their dragged footprint).
static func instantiate(id: int, origin: Vector2i, peer_id: int, team: int, size := Vector2i.ZERO) -> Building:
	var entry: Dictionary = LIST[id]
	var building: Building = (entry["scene"] as PackedScene).instantiate()
	building.owner_peer = peer_id
	building.team = team
	building.size_cells = size if is_wall(id) and size != Vector2i.ZERO else entry["size"]
	building.position = Vector2(origin) * NavGrid.CELL
	building.start_complete = false
	building.type_id = id
	if building is Camp:
		(building as Camp).accepts = entry["accepts"]
	if building is Producer:
		(building as Producer).setup(entry)
	return building
