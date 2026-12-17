class_name BuildingTypes
## What can be built: name, scene, size in cells, and (camps) the resource
## it takes. Everything is free for now. The index is the id sent over the
## network, so only append to this list.

const CAMP_SCENE := preload("res://scenes/buildings/camp.tscn")
const STORAGE_SCENE := preload("res://scenes/buildings/storage.tscn")
const CAMP_SIZE := Vector2i(4, 4)
const STORAGE_SIZE := Vector2i(6, 6)

const LIST := [
	{"name": "Lumber camp", "scene": CAMP_SCENE, "size": CAMP_SIZE, "accepts": ResourceNode.Type.WOOD},
	{"name": "Quarry", "scene": CAMP_SCENE, "size": CAMP_SIZE, "accepts": ResourceNode.Type.STONE},
	{"name": "Mine", "scene": CAMP_SCENE, "size": CAMP_SIZE, "accepts": ResourceNode.Type.METAL},
	{"name": "Food gatherer", "scene": CAMP_SCENE, "size": CAMP_SIZE, "accepts": ResourceNode.Type.FOOD},
	{"name": "Storage", "scene": STORAGE_SCENE, "size": STORAGE_SIZE, "accepts": -1},
]


static func size_of(id: int) -> Vector2i:
	return LIST[id]["size"]


## Server only: a blueprint of building `id`, not yet in the tree.
static func instantiate(id: int, origin: Vector2i, peer_id: int, team: int) -> Building:
	var entry: Dictionary = LIST[id]
	var building: Building = (entry["scene"] as PackedScene).instantiate()
	building.owner_peer = peer_id
	building.team = team
	building.size_cells = entry["size"]
	building.position = Vector2(origin) * NavGrid.CELL
	building.start_complete = false
	if building is Camp:
		(building as Camp).accepts = entry["accepts"]
	return building
