class_name StoneWall
extends Building
## A straight stone wall, THICKNESS cells thick, dragged out to any length
## up to MAX_LENGTH. Thick so a wall line is hard to break, and stronger
## than a building's wall. Unlike other buildings it has no inside and no
## door of its own.
##
## Walls of the same player may touch each other. When they close a ring,
## the area inside becomes a keep (see Keeps): other buildings can be built
## in it, and clicking one of its walls offers a "Door" button that turns a
## DOOR_WIDTH-wide stretch of that wall into a keep door (both rows).
##
## Blocks are listed row by row: index i and i + length() are the two cells
## of one cross-section. A cross-section is always built as one: a worker
## works the cell on its own side and the other cell rises with it, so the
## last stretch of a ring can be finished from outside.

const THICKNESS := 2
const MIN_LENGTH := 2
const MAX_LENGTH := 24
## Length used for the ghost before the drag starts.
const DEFAULT_LENGTH := 4
const STONE_HP := 600
const KEEP_DOOR_HP := 300
## Cross-sections a keep door takes. Wide, so troops pour through.
const DOOR_WIDTH := 2
const STONE_COLOUR := Color("a39d93")

## 1 where the block is part of a keep door, same order as blocks().
## Replicated.
@export var door_cells := PackedByteArray():
	set(value):
		door_cells = value
		_sync_nav(PackedByteArray())  # Doors change who can pass.
		queue_redraw()


func _ready() -> void:
	if door_cells.size() != size_cells.x * size_cells.y:
		var none := PackedByteArray()
		none.resize(size_cells.x * size_cells.y)
		door_cells = none
	super._ready()


## Footprint of a wall dragged from cell `from` to cell `to`: straight along
## the longer axis, THICKNESS thick (rightwards / downwards from `from`),
## MIN_LENGTH..MAX_LENGTH long.
static func drag_rect(from: Vector2i, to: Vector2i) -> Rect2i:
	var d := to - from
	if absi(d.x) >= absi(d.y):
		var length := clampi(absi(d.x) + 1, MIN_LENGTH, MAX_LENGTH)
		var x := from.x if d.x >= 0 else from.x - length + 1
		return Rect2i(x, from.y, length, THICKNESS)
	var length := clampi(absi(d.y) + 1, MIN_LENGTH, MAX_LENGTH)
	var y := from.y if d.y >= 0 else from.y - length + 1
	return Rect2i(from.x, y, THICKNESS, length)


## Shortens `rect` at either end while that end overlaps one of `taken`
## (our walls), so a drag that starts or ends on a wall joins it instead of
## being refused. Returns an empty rect if nothing is left.
static func trim(rect: Rect2i, taken: Array[Rect2i]) -> Rect2i:
	var step := Vector2i(1, 0) if rect.size.x >= rect.size.y else Vector2i(0, 1)
	var section := Vector2i(1, THICKNESS) if step.x == 1 else Vector2i(THICKNESS, 1)
	while _length_of(rect) > 0 and _hits(Rect2i(rect.position, section), taken):
		rect = Rect2i(rect.position + step, rect.size - step)
	while _length_of(rect) > 0 and _hits(Rect2i(rect.end - section, section), taken):
		rect = Rect2i(rect.position, rect.size - step)
	return rect if _length_of(rect) >= MIN_LENGTH else Rect2i()


## True if `size` is a valid wall footprint.
static func is_valid_size(size: Vector2i) -> bool:
	var length := maxi(size.x, size.y)
	return mini(size.x, size.y) == THICKNESS and length >= MIN_LENGTH and length <= MAX_LENGTH


static func _length_of(rect: Rect2i) -> int:
	return maxi(rect.size.x, rect.size.y) if mini(rect.size.x, rect.size.y) > 0 else 0


static func _hits(rect: Rect2i, taken: Array[Rect2i]) -> bool:
	for other in taken:
		if other.intersects(rect):
			return true
	return false


func is_horizontal() -> bool:
	return size_cells.x >= size_cells.y


## Number of cross-sections.
func length() -> int:
	return maxi(size_cells.x, size_cells.y)


## The other cell of block `index`'s cross-section.
func partner_of(index: int) -> int:
	return (index + length()) % (length() * THICKNESS)


func is_door(index: int) -> bool:
	return index >= 0 and index < door_cells.size() and door_cells[index] == 1


func max_hp_of(index: int) -> int:
	return KEEP_DOOR_HP if is_door(index) else STONE_HP


func has_door() -> bool:
	return door_cells.has(1)


## Cross-section under `point` (clamped to the wall).
func section_at(point: Vector2) -> int:
	var offset := NavGrid.cell_of(point) - origin_cell()
	return clampi(offset.x if is_horizontal() else offset.y, 0, length() - 1)


## First cross-section of the door a click at `point` would make, or -1 if
## the wall is too short or a door is already there.
func door_start_at(point: Vector2) -> int:
	if length() < DOOR_WIDTH:
		return -1
	var start := clampi(section_at(point) - (DOOR_WIDTH - 1) / 2, 0, length() - DOOR_WIDTH)
	for k in range(start, start + DOOR_WIDTH):
		if is_door(k):
			return -1
	return start


## Server only: turns DOOR_WIDTH cross-sections around `point` into a keep
## door. Its blocks keep their state (a broken block stays broken) but
## never hold more than a door's hp. Returns false if no door fits there.
func add_door_at(point: Vector2) -> bool:
	var start := door_start_at(point)
	if start == -1:
		return false
	var doors := door_cells.duplicate()
	var hp := block_hp.duplicate()
	for k in range(start, start + DOOR_WIDTH):
		for i: int in [k, k + length()]:
			doors[i] = 1
			hp[i] = mini(hp[i], KEEP_DOOR_HP)
	block_hp = hp
	door_cells = doors
	return true


## A cross-section is unfinished while either of its cells is down or
## damaged; the worker gets the cell nearest to it.
func next_block_to_work(from: Vector2) -> int:
	var best := -1
	var best_dist := INF
	for i in mini(blocks().size(), standing.size()):
		if _is_done(i) and _is_done(partner_of(i)):
			continue
		var dist := from.distance_squared_to(block_centre(i))
		if dist < best_dist:
			best = i
			best_dist = dist
	return best


## Work on one cell goes to its whole cross-section.
func work_block(index: int, amount: int) -> bool:
	var here := super.work_block(index, amount)
	var there := super.work_block(partner_of(index), amount)
	return here and there


func _is_done(index: int) -> bool:
	return standing[index] == 1 and block_hp[index] >= max_hp_of(index)


func _build_block_list() -> void:
	_blocks.clear()
	var o := origin_cell()
	for row in THICKNESS:
		for k in length():
			_blocks.append(o + (Vector2i(k, row) if is_horizontal() else Vector2i(row, k)))
	_door_index = -1


func label() -> String:
	return "Stone wall"


## Placeholder art: plain blocks (doors darker, with a bar), rubble where a
## block fell, an outline for blueprint blocks.
func _draw() -> void:
	var cell := NavGrid.CELL
	var team_colour := Unit.TEAM_COLOURS[team % Unit.TEAM_COLOURS.size()]
	var o := origin_cell()
	for i in blocks().size():
		var rect := Rect2(Vector2(blocks()[i] - o) * cell, Vector2(cell, cell))
		var hp := block_hp[i] if i < block_hp.size() else 0
		var max_hp := max_hp_of(i)
		var colour := DOOR_COLOUR if is_door(i) else STONE_COLOUR
		if not is_block_standing(i):
			if is_complete:
				for p: Vector2 in [Vector2(6, 8), Vector2(15, 5), Vector2(10, 16), Vector2(18, 17)]:
					draw_circle(rect.position + p, 2.5, STONE_COLOUR.darkened(0.4))
			else:
				draw_rect(rect.grow(-2), Color(team_colour, 0.5), false, 1.0)
			if hp > 0:
				var fill := rect.size.y * hp / max_hp
				draw_rect(Rect2(rect.position + Vector2(1, rect.size.y - fill), Vector2(rect.size.x - 2, fill)),
						Color(colour, 0.7))
			continue
		draw_rect(rect, colour)
		draw_rect(rect, colour.darkened(0.25), false, 1.0)
		if is_door(i):
			var across := Vector2(0, 8) if is_horizontal() else Vector2(8, 0)
			draw_line(rect.get_center() - across, rect.get_center() + across, Color("4f361f"), 2.0)
		if hp < max_hp:
			var ratio := float(hp) / max_hp
			draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2((cell - 4) * ratio, 3)),
					Color("e0604f") if ratio < 0.35 else Color("e0c84f"))
	var whole := Rect2(Vector2.ZERO, Vector2(size_cells) * cell)
	draw_rect(whole, team_colour.darkened(0.2), false, 2.0)
	if selected:
		draw_rect(whole.grow(3.0), Color.WHITE, false, 2.0)
	if demolish_progress > 0.0:
		draw_rect(Rect2(whole.position + Vector2(0, -10), Vector2(whole.size.x * demolish_progress, 5)), Color("e0604f"))
