class_name King
extends Unit
## The player's king: a troop who must survive. When he dies his player has
## lost (Game.defeat). Tougher than a troop, drawn with a crown, and he
## doesn't count towards the troop cap. Each player starts with one.
## His look (crown, cape, name: KingLook) is the player's choice, set by the
## server and replicated; it changes nothing in a fight.

const KING_HP := 200
## Every king's gear, the same for all players.
const WEAPON := Equipment.Weapon.SWORD
const ARMOR := Equipment.Armor.MAIL
const SHIELD := Equipment.Shield.ROUND

var crown := KingLook.Crown.SPIKED:
	set(value):
		crown = value
		queue_redraw()
var crown_metal := KingLook.Metal.GOLD:
	set(value):
		crown_metal = value
		queue_redraw()
var cape := KingLook.Cape.NONE:
	set(value):
		cape = value
		queue_redraw()
var king_name := ""


func max_hp() -> int:
	return KING_HP


## Server only: dress the king as `new_look` says.
func apply_look(new_look: KingLook) -> void:
	crown = new_look.crown
	crown_metal = new_look.metal
	cape = new_look.cape
	king_name = new_look.king_name


func look() -> KingLook:
	var out := KingLook.new()
	out.crown = crown
	out.metal = crown_metal
	out.cape = cape
	out.king_name = king_name
	return out


## What to call him: his name, or just "King".
func title() -> String:
	return king_name if not king_name.is_empty() else "King"


func _draw_under() -> void:
	KingLook.draw_cape(self, Vector2.ZERO, 1.0, radius(), cape)


## Armour ring and shield as any troop, plus the crown on top.
func _draw_extra() -> void:
	super()
	KingLook.draw_crown(self, Vector2(0, -radius()), 1.0, crown, crown_metal)


## Draws a king wearing `look` exactly as a match shows him (the unit
## designer's preview).
static func draw_king(canvas: CanvasItem, at: Vector2, zoom: float, look_: KingLook, team_colour: Color) -> void:
	draw_spot(canvas, at, zoom, RADIUS, team_colour)
	KingLook.draw_cape(canvas, at, zoom, RADIUS, look_.cape)
	Sprites.draw_centred(canvas, Sprites.troop_sprite(WEAPON), at, 0.0, team_colour, zoom)
	draw_gear(canvas, at, zoom, RADIUS, ARMOR, SHIELD, 0.0, team_colour)
	KingLook.draw_crown(canvas, at + Vector2(0, -RADIUS) * zoom, zoom, look_.crown, look_.metal)
