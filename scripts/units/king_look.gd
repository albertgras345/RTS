class_name KingLook
extends RefCounted
## How a player's king looks: crown shape and metal, cape and name. Purely
## cosmetic: every king fights the same. Chosen in the unit designer, saved on
## this computer, and sent to the server when a match starts (Game), which
## puts it on the player's king for everyone to see.

enum Crown { SPIKED, JEWELLED, CIRCLET, HELM }
enum Metal { GOLD, SILVER, BRONZE, IRON }
enum Cape { NONE, RED, BLUE, GREEN, PURPLE, BLACK, WHITE }

const CROWN_NAMES := {
	Crown.SPIKED: "Spiked", Crown.JEWELLED: "Jewelled", Crown.CIRCLET: "Circlet", Crown.HELM: "Helm",
}
const METAL_NAMES := {Metal.GOLD: "Gold", Metal.SILVER: "Silver", Metal.BRONZE: "Bronze", Metal.IRON: "Iron"}
## [fill, outline]
const METAL_COLOURS := {
	Metal.GOLD: [Color("f2c94c"), Color("6b4e12")],
	Metal.SILVER: [Color("d6dbe0"), Color("5b6068")],
	Metal.BRONZE: [Color("c8874a"), Color("5a3a1c")],
	Metal.IRON: [Color("767c84"), Color("2b2e33")],
}
const CAPE_NAMES := {
	Cape.NONE: "No cape", Cape.RED: "Red", Cape.BLUE: "Blue", Cape.GREEN: "Green",
	Cape.PURPLE: "Purple", Cape.BLACK: "Black", Cape.WHITE: "White",
}
const CAPE_COLOURS := {
	Cape.RED: Color("b8312f"), Cape.BLUE: Color("2f5fb8"), Cape.GREEN: Color("2f8f4a"),
	Cape.PURPLE: Color("7a3fa0"), Cape.BLACK: Color("26231f"), Cape.WHITE: Color("e8e4da"),
}
const JEWEL_COLOUR := Color("d1344b")
const HELM_COLOUR := Color("9aa1a8")
const MAX_NAME_LENGTH := 24
const SAVE_PATH := "user://king.json"
const FILE_VERSION := 1

var crown := Crown.SPIKED
var metal := Metal.GOLD
var cape := Cape.NONE
## Shown in the unit panel instead of "King". Empty: just "King".
var king_name := ""


func copy() -> KingLook:
	return from_dict(to_dict())


func equals(other: KingLook) -> bool:
	return to_dict() == other.to_dict()


## Items by name, so adding options never breaks a saved look.
func to_dict() -> Dictionary:
	return {
		"crown": Crown.find_key(crown), "metal": Metal.find_key(metal),
		"cape": Cape.find_key(cape), "name": king_name,
	}


## Never fails: anything unknown or missing keeps its default, and the name
## is cleaned (see clean_name). The server runs this on what players send.
static func from_dict(data: Variant) -> KingLook:
	var look := KingLook.new()
	if not data is Dictionary:
		return look
	look.crown = _enum_value(Crown, data.get("crown"), look.crown) as Crown
	look.metal = _enum_value(Metal, data.get("metal"), look.metal) as Metal
	look.cape = _enum_value(Cape, data.get("cape"), look.cape) as Cape
	look.king_name = clean_name(data.get("name"))
	return look


## One line of printable text, trimmed, at most MAX_NAME_LENGTH long.
static func clean_name(value: Variant) -> String:
	if not value is String:
		return ""
	var out := ""
	for c in (value as String):
		if c.unicode_at(0) >= 32 and c.unicode_at(0) != 127:
			out += c
	return out.strip_edges().left(MAX_NAME_LENGTH).strip_edges()


static func _enum_value(names: Dictionary, value: Variant, fallback: int) -> int:
	if value is String and names.has(value):
		return names[value]
	return fallback


static func load_saved(path := SAVE_PATH) -> KingLook:
	if not FileAccess.file_exists(path):
		return KingLook.new()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_warning("King look file %s is unreadable; using the default look." % path)
		return KingLook.new()
	return from_dict(data.get("king"))


func save(path := SAVE_PATH) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"version": FILE_VERSION, "king": to_dict()}, "\t"))
	file.close()
	return OK


# --- Drawing (shared by the King in a match and the designer) ---

## The cape, drawn under the king's sprite. `r` is the king's radius.
static func draw_cape(canvas: CanvasItem, at: Vector2, zoom: float, r: float, cape_: Cape) -> void:
	if cape_ == Cape.NONE:
		return
	var colour: Color = CAPE_COLOURS[cape_]
	var points := PackedVector2Array([
		Vector2(-r * 0.6, -r * 0.4), Vector2(r * 0.6, -r * 0.4), Vector2(r * 1.15, r * 1.2),
		Vector2(r * 0.4, r * 1.4), Vector2(-r * 0.4, r * 1.4), Vector2(-r * 1.15, r * 1.2),
	])
	for i in points.size():
		points[i] = at + points[i] * zoom
	canvas.draw_colored_polygon(points, colour)
	points.append(points[0])
	canvas.draw_polyline(points, colour.darkened(0.5), 1.0 * zoom)


## The crown, drawn on top of the king, centred on `at` (the top of his head).
static func draw_crown(canvas: CanvasItem, at: Vector2, zoom: float, crown_: Crown, metal_: Metal) -> void:
	var fill: Color = METAL_COLOURS[metal_][0]
	var outline: Color = METAL_COLOURS[metal_][1]
	match crown_:
		Crown.SPIKED:
			_shape(canvas, at, zoom, [Vector2(-6, 2), Vector2(-6, -3), Vector2(-3, 0), Vector2(0, -5),
					Vector2(3, 0), Vector2(6, -3), Vector2(6, 2)], fill, outline)
		Crown.JEWELLED:
			_shape(canvas, at, zoom, [Vector2(-6, 2), Vector2(-6, -2), Vector2(-4.5, -4), Vector2(-3, -2),
					Vector2(-1.5, -2), Vector2(0, -5), Vector2(1.5, -2), Vector2(3, -2), Vector2(4.5, -4),
					Vector2(6, -2), Vector2(6, 2)], fill, outline)
			for x in [-3.5, 0.0, 3.5]:
				canvas.draw_circle(at + Vector2(x, 0) * zoom, 1.1 * zoom, JEWEL_COLOUR)
		Crown.CIRCLET:
			_shape(canvas, at, zoom, [Vector2(-6, 1.5), Vector2(-6, -0.5), Vector2(-1.5, -0.5),
					Vector2(0, -3.5), Vector2(1.5, -0.5), Vector2(6, -0.5), Vector2(6, 1.5)], fill, outline)
			canvas.draw_circle(at + Vector2(0, -1.2) * zoom, 0.9 * zoom, JEWEL_COLOUR)
		Crown.HELM:
			var dome: Array[Vector2] = []
			for i in 9:
				dome.append(Vector2.from_angle(PI + PI * i / 8.0) * 6.5 + Vector2(0, 2))
			_shape(canvas, at, zoom, dome, HELM_COLOUR, HELM_COLOUR.darkened(0.6))
			_shape(canvas, at, zoom, [Vector2(-6.5, 2.5), Vector2(-6.5, -0.5), Vector2(-4, -0.5), Vector2(-2.5, -3),
					Vector2(-1, -0.5), Vector2(1, -0.5), Vector2(2.5, -3), Vector2(4, -0.5), Vector2(6.5, -0.5),
					Vector2(6.5, 2.5)], fill, outline)


static func _shape(canvas: CanvasItem, at: Vector2, zoom: float, local: Array, fill: Color, outline: Color) -> void:
	var points := PackedVector2Array()
	for p: Vector2 in local:
		points.append(at + p * zoom)
	canvas.draw_colored_polygon(points, fill)
	points.append(points[0])
	canvas.draw_polyline(points, outline, maxf(1.0, zoom * 0.8))
