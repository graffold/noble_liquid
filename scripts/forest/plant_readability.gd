# plant_readability.gd — how you tell which forest plants you can use, without reading:
#
#   CAN pick / dig now  — a gold edge round the plant, and a basket (or a trowel)
#                         floating over it as you come near; the pointer turns into a hand
#   a crop, NOT now     — no edge, no basket (out of season, picked bare, grown back later);
#                         its name + when it fruits show in grey when you're close
#   just scenery        — muted colours; never an edge, a basket or a name
#
# Used by forage_art.gd, forest_plant_patch.gd and hidden_patch.gd.
class_name PlantReadability
extends RefCounted

const TILE := 40.0                 # Trails.WEAR_CELL — one forest tile
const CLOSE_TILES := 1.75          # ~1.5–2 tiles
const CLOSE_RANGE := TILE * CLOSE_TILES
const MID_RANGE := TILE * 6.0      # the basket shows from here
const CLICK_RANGE := 110.0         # near enough to pick with a click
const BG_MUTE := Color(0.70, 0.76, 0.80)   # cooler, quieter decorative wash
const POLLEN := Color(1.0, 0.96, 0.72, 0.85)
const READY_TEXT := Color(1.0, 0.86, 0.42)
const RESTING_TEXT := Color(0.74, 0.74, 0.70)
const ICONS := {"pick": "icon_pick_ripe", "dig": "icon_dig_ripe"}
const Sprites := preload("res://scripts/forest/forage_sprites.gd")

static var _hovered: Object = null
static var _told := false

static func mute_bg(mod: Color) -> Color:
	return Color(mod.r * BG_MUTE.r, mod.g * BG_MUTE.g, mod.b * BG_MUTE.b, mod.a)

static func player_pos(from: Node) -> Vector2:
	if from == null or from.get_tree() == null:
		return Vector2.INF
	var pl = from.get_tree().get_first_node_in_group("player")
	if pl is Node2D:
		return (pl as Node2D).global_position
	return Vector2.INF

static func dist_to_player(from: Node2D) -> float:
	var pp := player_pos(from)
	if pp == Vector2.INF or from == null:
		return INF
	return from.global_position.distance_to(pp)

## Only plants near the player move; the rest look the same every frame, so they don't
## need redrawing (there are 250+ of them in the forest).
static func animates(from: Node2D) -> bool:
	return dist_to_player(from) <= MID_RANGE + TILE

## How strong the gold edge is: steady from afar, a slow pulse up close, full under the pointer.
static func edge_strength(ready: bool, dist: float, t: float, hover: bool = false) -> float:
	if not ready:
		return 0.0
	if hover:
		return 1.0
	return 0.8 + 0.2 * sin(t * 4.2) if dist <= CLOSE_RANGE else 0.8

## The pointer is a hand over something you can use.
static func set_hover(who: Object, on: bool) -> void:
	if on:
		_hovered = who
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	elif _hovered == who:
		_hovered = null
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)

## The signs hang on their own node, so no tree or tree shadow covers them.
static func cue_layer(host: Node2D, paint: Callable) -> Node2D:
	var n := Node2D.new()
	n.name = "Cues"
	n.z_index = 6
	n.draw.connect(paint)
	host.add_child(n)
	return n

## Over a plant you can use: motes round it, and the basket / trowel above it.
## `top` = how tall the plant is (px); `icon_off` = its [E] prompt is up instead.
static func draw_cues(ci: CanvasItem, dist: float, t: float, seed_i: int, top: float, icon: String, icon_off: bool) -> void:
	if ci == null or dist > MID_RANGE:
		return
	for k in 4:   # most of the time only one or two are lit
		var phase := t * (1.1 + 0.17 * float(k)) + float((seed_i + k * 13) % 17) * 0.37
		if fmod(phase, 2.4) > 0.55:
			continue
		var a := TAU * float((seed_i + k * 7) % 11) / 11.0 + t * 0.4
		ci.draw_circle(Vector2(0, -top * 0.5) + Vector2.from_angle(a) * (top * 0.5 + 4.0), 1.0 + 0.5 * float(k % 2), POLLEN)
	if not icon_off:
		Sprites.draw(ci, ICONS[icon], Vector2(0, -top - 22.0 + sin(t * 2.6) * 2.0))

## Said once a session, the first time you come up to a plant you can use.
static func tell_once(from: Node) -> void:
	if _told:
		return
	var gm = from.get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		_told = true
		gm.show_toast("Gold edge + basket = you can pick it. No gold edge = not now, or just scenery.", 4.0)
