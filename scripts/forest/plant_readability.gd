# plant_readability.gd — 3-layer Stardew-style cues so interactive forest plants
# read apart from decorative background foliage, without floating text.
#
# Layer 1 (always): muted / cooler background foliage vs crisp outlined, colour-
#   popped interactive plants.
# Layer 2 (mid-range): occasional 2–3 px idle shimmer / pollen motes.
# Layer 3 (close, ~1.5–2 tiles): gentle bounce/glow + a tiny hand/sickle icon.
class_name PlantReadability
extends RefCounted

const TILE := 40.0                 # Trails.WEAR_CELL — one forest tile
const CLOSE_TILES := 1.75          # ~1.5–2 tiles
const CLOSE_RANGE := TILE * CLOSE_TILES
const MID_RANGE := TILE * 6.0      # shimmer kicks in before the close cue
const BG_MUTE := Color(0.70, 0.76, 0.80)   # cooler, quieter decorative wash
const OUTLINE := Color(0.08, 0.12, 0.06, 0.92)
const POP := Color(1.12, 1.18, 0.96)
const GLOW := Color(1.0, 0.94, 0.55, 0.55)
const POLLEN := Color(1.0, 0.96, 0.72, 0.85)

static func mute_bg(mod: Color) -> Color:
	return Color(mod.r * BG_MUTE.r, mod.g * BG_MUTE.g, mod.b * BG_MUTE.b, mod.a)

static func pop_color(mod: Color) -> Color:
	return Color(minf(mod.r * POP.r, 1.0), minf(mod.g * POP.g, 1.0), minf(mod.b * POP.b, 1.0), mod.a)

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

## Only plants near the player shimmer / bounce; the rest look the same every frame,
## so they don't need redrawing (there are 250+ of them in the forest).
static func animates(from: Node2D) -> bool:
	return dist_to_player(from) <= MID_RANGE + TILE

## Draw the three cue layers around an interactive plant at local origin.
static func draw_cues(ci: CanvasItem, dist: float, t: float, seed_i: int, bounce: float = 0.0) -> void:
	if ci == null:
		return
	# Layer 1 — crisp outline ring so the plant pops off muted ground cover.
	ci.draw_arc(Vector2(0, bounce), 16.0, 0.0, TAU, 22, OUTLINE, 2.0, true)
	if dist <= MID_RANGE:
		_draw_pollen(ci, t, seed_i, bounce)
	if dist <= CLOSE_RANGE:
		_draw_close(ci, t, bounce)

static func _draw_pollen(ci: CanvasItem, t: float, seed_i: int, bounce: float) -> void:
	# Occasional 2–3 px motes; most of the time only one or two are lit.
	for k in 4:
		var phase := t * (1.1 + 0.17 * float(k)) + float((seed_i + k * 13) % 17) * 0.37
		if fmod(phase, 2.4) > 0.55:
			continue
		var a := TAU * float((seed_i + k * 7) % 11) / 11.0 + t * 0.4
		var r := 10.0 + float(k) * 2.2
		var p := Vector2.from_angle(a) * r + Vector2(0, bounce - 4.0)
		var sz := 2.0 + float(k % 2)   # 2–3 px
		ci.draw_circle(p, sz * 0.5, POLLEN)

static func _draw_close(ci: CanvasItem, t: float, bounce: float) -> void:
	var pulse := 0.55 + 0.45 * sin(t * 4.2)
	ci.draw_circle(Vector2(0, bounce), 18.0 + pulse * 2.0, Color(GLOW, 0.18 + 0.12 * pulse))
	# tiny floating hand / sickle icon above the plant
	var icon := Vector2(0, -26.0 + bounce - pulse * 2.0)
	_draw_hand_sickle(ci, icon)

static func _draw_hand_sickle(ci: CanvasItem, at: Vector2) -> void:
	# palm
	ci.draw_circle(at + Vector2(-3, 1), 3.2, Color(0.96, 0.86, 0.62))
	ci.draw_rect(Rect2(at + Vector2(-5.2, 1.0), Vector2(4.4, 5.0)), Color(0.96, 0.86, 0.62))
	# sickle blade
	ci.draw_arc(at + Vector2(4.0, -1.0), 5.0, -2.4, 0.6, 10, Color(0.82, 0.84, 0.88), 1.6, true)
	ci.draw_line(at + Vector2(2.2, 3.4), at + Vector2(4.6, 6.2), Color(0.55, 0.38, 0.2), 1.6)
