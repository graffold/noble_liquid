# placement_guides.gd — the line-up lines while you place a tank (user 12-28: "instead
# of snap in it shows a line that the player can line the new tank on, so player can
# choose the spacing and if they want it to be neat or not").
#
# Dashed line = there's a row (or column) of tanks here. It turns solid gold when the
# tank you're holding is lined up with it. Nothing is forced: put it anywhere you like.
# The measurements to the neighbours say whether you'll be able to walk through the gap.
# VesselMoveManager owns one of these during a tank move and calls show_for().
extends Node2D
class_name PlacementGuides

## How near a row you have to be before its line shows (px).
const SHOW_PX: float = 40.0
## Within this the tank counts as lined up, and lands exactly on the line.
const ON_LINE_PX: float = 4.0
## Neighbours further away than this aren't measured (px; 50 px = 3 ft).
const MEASURE_PX: float = 170.0

const GOLD := Color(1.0, 0.82, 0.30)
const FAINT := Color(1.0, 0.95, 0.80, 0.55)
const WALK := Color(0.55, 0.95, 0.60)
const TIGHT := Color(1.0, 0.66, 0.40)

var _foot := Rect2()
var _facing := ""
var _others: Array = []            # floor rects of the other tanks
var row: Dictionary = {}           # {at, off, from, to}  a line across (y = at)
var column: Dictionary = {}        # {at, off, from, to}  a line up and down (x = at)

func _init() -> void:
	name = "PlacementGuides"
	z_index = 101                  # over the tanks and the ghost

## `foot` = where the held tank's feet would be; `others` = the other tanks' floor rects.
func show_for(foot: Rect2, facing: String, others: Array) -> void:
	_foot = foot
	_facing = facing
	_others = others
	row = _best_line(foot, others, true, facing)
	column = _best_line(foot, others, false, facing)
	queue_redraw()

## How far to nudge the tank so it sits exactly on the lines it's touching (else zero).
static func settle(foot: Rect2, others: Array, facing: String) -> Vector2:
	var r := _best_line(foot, others, true, facing)
	var c := _best_line(foot, others, false, facing)
	return Vector2(
		float(c["off"]) if not c.is_empty() and absf(float(c["off"])) <= ON_LINE_PX else 0.0,
		float(r["off"]) if not r.is_empty() and absf(float(r["off"])) <= ON_LINE_PX else 0.0)

## Nearest line to follow. Across: fronts level with fronts, backs with backs
## (tanks of different sizes can only match one). Up and down: middles.
static func _best_line(foot: Rect2, others: Array, across: bool, facing: String) -> Dictionary:
	var marks := [1.0, 0.0] if across else [0.5]
	if across and facing == "north":
		marks = [0.0, 1.0]
	var best := {}
	for m in marks:
		for o in others:
			var at := _mark(o, m, across)
			var off := at - _mark(foot, m, across)
			if absf(off) > SHOW_PX:
				continue
			# a hair's difference shouldn't make the line hop from fronts to backs
			if best.is_empty() or absf(off) < absf(float(best["off"])) - 0.5:
				best = {"at": at, "off": off, "mark": m}
	if best.is_empty():
		return best
	var a := foot.position.x if across else foot.position.y
	var b := foot.end.x if across else foot.end.y
	for o in others:
		if absf(_mark(o, best["mark"], across) - float(best["at"])) <= ON_LINE_PX:
			a = minf(a, o.position.x if across else o.position.y)
			b = maxf(b, o.end.x if across else o.end.y)
	best["from"] = a - 60.0
	best["to"] = b + 60.0
	return best

static func _mark(r: Rect2, m: float, across: bool) -> float:
	return r.position.y + r.size.y * m if across else r.position.x + r.size.x * m

## Gaps to the closest tank on each side: [{from, to, gap, walk}] (world points).
static func gaps(foot: Rect2, others: Array) -> Array:
	var near := {}
	for o: Rect2 in others:
		var x0 := maxf(foot.position.x, o.position.x)
		var x1 := minf(foot.end.x, o.end.x)
		var y0 := maxf(foot.position.y, o.position.y)
		var y1 := minf(foot.end.y, o.end.y)
		if y1 > y0:                                  # beside it
			var y := (y0 + y1) * 0.5
			_closer(near, "left", o.end.x, foot.position.x, y, true)
			_closer(near, "right", foot.end.x, o.position.x, y, true)
		if x1 > x0:                                  # in front of / behind it
			var x := (x0 + x1) * 0.5
			_closer(near, "up", o.end.y, foot.position.y, x, false)
			_closer(near, "down", foot.end.y, o.position.y, x, false)
	return near.values()

static func _closer(near: Dictionary, side: String, a: float, b: float, at: float, across: bool) -> void:
	var gap := b - a
	if gap < 0.0 or gap > MEASURE_PX or (near.has(side) and float(near[side]["gap"]) <= gap):
		return
	near[side] = {"gap": gap, "walk": gap >= TankFloor.WALK_GAP_PX,
		"from": Vector2(a, at) if across else Vector2(at, a),
		"to": Vector2(b, at) if across else Vector2(at, b)}

func _draw() -> void:
	_draw_line_up(row, true)
	_draw_line_up(column, false)
	var font := ThemeDB.fallback_font
	for g in gaps(_foot, _others):
		if float(g["gap"]) < 3.0:
			continue
		var col := WALK if g["walk"] else TIGHT
		var a: Vector2 = g["from"]
		var b: Vector2 = g["to"]
		draw_line(a, b, col, 2.0)
		var side := (b - a).normalized().orthogonal() * 6.0
		draw_line(a - side, a + side, col, 2.0)
		draw_line(b - side, b + side, col, 2.0)
		var txt := "%.1f ft %s" % [float(g["gap"]) / TankFloor.PX_PER_FT, "walkway" if g["walk"] else "- too tight to walk"]
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var p := (a + b) * 0.5 + (Vector2(-w * 0.5, 20.0) if absf(b.x - a.x) > absf(b.y - a.y) else Vector2(10.0, 4.0))
		draw_rect(Rect2(p + Vector2(-4, -13), Vector2(w + 8, 18)), Color(0.08, 0.10, 0.14, 0.82))
		draw_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
	# Which side is the front.
	if _facing == "south" or _facing == "north":
		var s := 1.0 if _facing == "south" else -1.0
		var tip := Vector2(_foot.get_center().x, (_foot.end.y if s > 0.0 else _foot.position.y) + s * 16.0)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-9, -s * 12.0), tip + Vector2(9, -s * 12.0)]), GOLD)

func _draw_line_up(l: Dictionary, across: bool) -> void:
	if l.is_empty():
		return
	var on := absf(float(l["off"])) <= ON_LINE_PX
	var a := Vector2(l["from"], l["at"]) if across else Vector2(l["at"], l["from"])
	var b := Vector2(l["to"], l["at"]) if across else Vector2(l["at"], l["to"])
	if on:
		draw_line(a, b, Color(GOLD, 0.35), 7.0)
		draw_line(a, b, GOLD, 2.5)
	else:
		draw_dashed_line(a, b, FAINT, 2.0, 10.0)
