# brewhouse_access.gd
# The elevated access structure for 3/4/5-vessel brewhouses:
#   mode "catwalk" → a long walkway across the top of a vessel ROW + a central
#                    staircase up to it.
#   mode "square"  → a big central deck between the four tanks of the 2×2 SQUARE
#                    layout (fills the middle) + a low, long staircase up the front.
#
# Z-ordering (square): the deck + steps draw at this node's z (0) so the player —
# who is later in the scene tree — renders ON them; the front tanks (z=10) still
# occlude her from the front, and the handrails are Line2D children at z=11 so
# they read in front of her. Configured by BrewhouseBuilder.
extends StaticBody2D
class_name BrewhouseAccess

const C_TREAD := Color(0.60, 0.63, 0.67)
const C_RISER := Color(0.46, 0.49, 0.53)
const C_PLAT  := Color(0.66, 0.69, 0.73)
const C_EDGE  := Color(0.34, 0.37, 0.41)
const C_RAIL  := Color(0.28, 0.30, 0.33)
const C_POST  := Color(0.30, 0.32, 0.36)

@export var mode: String = "square"
@export var span: float = 300.0       # catwalk width
@export var lift: float = 90.0        # catwalk platform height above the floor
@export var depth: float = 110.0      # square: front row this far below back row
@export var deck_hw: float = 96.0     # square: deck half-width
@export var stair_w: float = 46.0
@export var stair_dx: float = 0.0     # catwalk: staircase x-offset (into a tank gap)
var stair_dxs: Array = []             # catwalk: x-offset of a staircase in EVERY gap
const RAIL_H := 24.0
const SK := 10.0                       # oblique skew

func configure(cfg: Dictionary) -> void:
	mode = String(cfg.get("mode", "square"))
	span = float(cfg.get("span", 300.0))
	lift = float(cfg.get("lift", 90.0))
	depth = float(cfg.get("depth", 110.0))
	deck_hw = float(cfg.get("deck_hw", 96.0))
	stair_w = float(cfg.get("stair_w", 64.0))
	stair_dx = float(cfg.get("stair_dx", 0.0))
	stair_dxs = cfg.get("stair_dxs", [])
	for c in get_children():
		if c is Line2D or c is CollisionShape2D:
			c.queue_free()
	if mode == "square":
		z_index = 0                    # deck draws UNDER the player (she's later in the tree)
		_build_square_rails()
		_build_square_collision()
	else:
		z_index = int(cfg.get("z", 1))
		_build_catwalk_rails()
		_build_catwalk_collision()
	queue_redraw()

## Walkable keyhole for the catwalk: the player climbs the staircase gap (the only
## front opening) up onto the deck, and the back/side/front walls keep her on the
## walkway — mirrors the 2-vessel BrewhouseStairs. Node sits at the floor line, so
## the deck is `lift` above y=0 and the staircase spans y=0 → -lift at `stair_dx`.
func _build_catwalk_collision() -> void:
	var deck_y := -lift
	var hw := span * 0.5
	var th := 10.0
	# Shallow walkway — just deep enough to clear the tank-feet band so she can walk
	# the full LENGTH, without letting her wander too far north off the catwalk.
	var deck_depth := 60.0
	var back_y := deck_y - deck_depth
	# Back rail — stops her walking off the far side.
	_wall(0.0, back_y, 2.0 * hw + th, th)
	# Side walls, FULL height (back rail → floor), bound the two ENDS only — no
	# flight walls (those sit off-centre against the middle tank and walled off one
	# side) and no front guard (it pinned her). The open front lets her stride the
	# whole length; she reaches the deck by walking up through the tank gap.
	var side_mid := back_y * 0.5
	var side_h := absf(back_y)
	_wall(-hw, side_mid, th, side_h)
	_wall(hw, side_mid, th, side_h)

## A wall along the back rail + the two sides so the player can't walk off the
## platform (the front is left open for the staircase). Positioned at the back-row
## floor line so she's stopped there.
func _build_square_collision() -> void:
	var bk := _deck_back()
	var fr := _deck_front()
	var w := deck_hw
	var th := 10.0
	_wall(0.0, bk, 2.0 * w, th)                          # back rail — the top wall
	var mid := (bk + fr) * 0.5
	var sh := absf(fr - bk)
	_wall(-w, mid, th, sh)                                # left side
	_wall(w, mid, th, sh)                                 # right side

func _wall(cx: float, cy: float, w: float, h: float) -> void:
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(maxf(w, 2.0), maxf(h, 2.0))
	cs.shape = rs
	cs.position = Vector2(cx, cy)
	add_child(cs)

func _rail(a: Vector2, b: Vector2, z: int = 11) -> void:
	var ln := Line2D.new()
	ln.width = 2.0
	ln.default_color = C_RAIL
	ln.z_index = z                     # square: 11 (over player); catwalk: behind tanks
	ln.add_point(a)
	ln.add_point(b)
	add_child(ln)

# ── SQUARE (option A: full central deck) ─────────────────────────────────────
func _deck_back() -> float: return -(depth + 8.0)
func _deck_front() -> float: return -(depth * 0.40)

func _draw() -> void:
	if mode == "square":
		_draw_square()
	else:
		_draw_catwalk()

func _draw_square() -> void:
	var bk := _deck_back()
	var fr := _deck_front()
	var w := deck_hw
	# support posts down to the floor
	draw_line(Vector2(-w, fr), Vector2(-w, -4.0), C_POST, 3.0)
	draw_line(Vector2(w, fr), Vector2(w, -4.0), C_POST, 3.0)
	# deck surface (fills the whole centre) + front edge
	draw_colored_polygon(PackedVector2Array([
		Vector2(-w + SK, bk), Vector2(w + SK, bk), Vector2(w, fr), Vector2(-w, fr)]), C_PLAT)
	draw_colored_polygon(PackedVector2Array([
		Vector2(-w, fr), Vector2(w, fr), Vector2(w - 4.0, fr + 11.0), Vector2(-w + 4.0, fr + 11.0)]), C_EDGE)
	# low, long staircase up the front-centre
	var top := fr + 4.0
	var bot := 16.0                    # extends in front of the front-row feet
	var n := 10
	var hw := stair_w * 0.5
	for i in range(n):
		var t := float(i) / float(n)
		var sy := lerpf(bot, top, t)
		var sh := (bot - top) / float(n) + 2.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(-hw, sy - sh), Vector2(hw, sy - sh), Vector2(hw, sy), Vector2(-hw, sy)]),
			C_TREAD if i % 2 == 0 else C_RISER)

func _build_square_rails() -> void:
	var bk := _deck_back()
	var fr := _deck_front()
	var w := deck_hw
	# back rail + its posts
	_rail(Vector2(-w + SK, bk - RAIL_H), Vector2(w + SK, bk - RAIL_H))
	# side rails (back corner → front corner), skipping the front (stairs live there)
	_rail(Vector2(-w + SK, bk - RAIL_H), Vector2(-w, fr - RAIL_H))
	_rail(Vector2(w + SK, bk - RAIL_H), Vector2(w, fr - RAIL_H))
	# posts
	for p: Vector2 in [Vector2(-w + SK, bk), Vector2(w + SK, bk), Vector2(-w, fr), Vector2(w, fr)]:
		_rail(Vector2(p.x, p.y - RAIL_H), p)

# ── CATWALK (long walkway across a vessel ROW) ───────────────────────────────
func _draw_catwalk() -> void:
	var py := -lift
	var hw := span * 0.5
	draw_colored_polygon(PackedVector2Array([
		Vector2(-hw, py), Vector2(hw, py), Vector2(hw + SK, py - 14.0), Vector2(-hw + SK, py - 14.0)]), C_PLAT)
	draw_rect(Rect2(-hw, py, span, 6.0), C_EDGE)
	# A staircase down the front in EVERY gap between tanks (never on a tank), so the
	# player has visible steps wherever she walks up onto the catwalk.
	var gaps: Array = stair_dxs if not stair_dxs.is_empty() else [stair_dx]
	var top := py + 6.0
	var n := 8
	var shw := stair_w * 0.5
	for gx in gaps:
		var cx: float = float(gx)
		for i in range(n):
			var t := float(i) / float(n)
			var sy := lerpf(0.0, top, t)
			var sh := absf(top) / float(n) + 1.5
			draw_colored_polygon(PackedVector2Array([
				Vector2(cx - shw, sy - sh), Vector2(cx + shw, sy - sh),
				Vector2(cx + shw, sy), Vector2(cx - shw, sy)]),
				C_TREAD if i % 2 == 0 else C_RISER)

func _build_catwalk_rails() -> void:
	var py := -lift
	var hw := span * 0.5
	# Front catwalk: the guard rail draws OVER the player (z=11), like a real railing.
	_rail(Vector2(-hw + SK, py - 14.0 - RAIL_H), Vector2(hw + SK, py - 14.0 - RAIL_H), 11)
	for i in range(0, int(span), 48):
		_rail(Vector2(-hw + SK + i, py - 14.0 - RAIL_H), Vector2(-hw + SK + i, py - 14.0), 11)
