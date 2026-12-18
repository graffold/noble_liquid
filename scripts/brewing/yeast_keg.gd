# yeast_keg.gd — Dedicated yeast storage vessel (Yeast Keg)
# A small, portable vessel the player connects via hose to a fermentor's
# bottom cone to collect harvested yeast.
#
# Players start with one Yeast Keg.  They can buy more kegs, and later
# upgrade to a Yeast Storage Tank (larger capacity, better preservation).
#
# Attach to a StaticBody2D in the cellar scene.
extends StaticBody2D
class_name YeastKeg

signal yeast_received(keg)
signal yeast_removed(keg)

enum KegState { EMPTY, RECEIVING, FULL, PITCHING }

@export var keg_id: int = 0
@export var capacity_gallons: float = 5.0   # standard Corny keg = 5 gal
@export var is_clean: bool = true

var state: int = KegState.EMPTY
var stored_batch: YeastBatch = null   # The yeast batch currently in this keg

## Carry state
var is_being_carried: bool = false
var _carrier: CharacterBody2D = null  # Player carrying this keg
var _carry_offset: Vector2 = Vector2(18, 0)  # Offset from player center

const COLOR_CLEAN := Color(0.78, 0.68, 0.28, 1)      # yellow-gold (clean yeast keg)
const COLOR_DIRTY := Color(0.55, 0.48, 0.22, 1)      # darker gold (dirty)
const COLOR_FULL  := Color(0.82, 0.72, 0.35, 1)      # bright gold (yeast inside)
const COLOR_RECEIVING := Color(0.75, 0.65, 0.30, 1)  # mid gold (filling)

# ─── Look ────────────────────────────────────────────────────────────────────
# A yeast keg is drawn as a CORNY keg so it reads as "a keg, but not a beer keg":
#   • black rubber boots top + bottom (beer kegs are all-steel)
#   • a safety-gold YEAST band with a budding-yeast-cell badge
#   • a sight glass down the right side showing the creamy slurry level
#   • two ball-lock posts (blue gas-in, gold liquid-out) + a red relief valve
# The "Visual" ColorRect stays as the invisible hit/snap rect (couplers, clicks).
const STEEL       := Color(0.74, 0.77, 0.81)
const STEEL_LIGHT := Color(0.90, 0.92, 0.95)
const STEEL_DARK  := Color(0.50, 0.53, 0.58)
const RUBBER      := Color(0.12, 0.12, 0.14)
const BAND_GOLD   := Color(0.98, 0.78, 0.16)
const SLURRY      := Color(0.93, 0.84, 0.60)
const GLASS_EMPTY := Color(0.20, 0.26, 0.30)
const POST_GAS    := Color(0.30, 0.55, 0.95)
const POST_LIQ    := Color(0.98, 0.78, 0.16)
const PRV_RED     := Color(0.90, 0.22, 0.20)
const GLOW_FULL   := Color(0.30, 0.95, 0.40, 0.85)
const GRIME       := Color(0.45, 0.36, 0.20, 0.55)

func _ready() -> void:
	add_to_group("yeast_kegs")
	_update_visual()

func _update_visual() -> void:
	var visual = get_node_or_null("Visual") as ColorRect
	if visual != null:
		visual.color = Color(0, 0, 0, 0)   # art is drawn in _draw()
	var old_outline = get_node_or_null("KegOutline")
	if old_outline != null:
		old_outline.queue_free()
	queue_redraw()

## Slurry level 0..1 shown in the sight glass.
func _slurry_level() -> float:
	match state:
		KegState.FULL:      return 0.85
		KegState.RECEIVING: return 0.45
		KegState.PITCHING:  return 0.30
	return 0.0

func _rounded(r: Rect2, col: Color, radius: int, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	if bw > 0:
		sb.border_color = border
		sb.set_border_width_all(bw)
	sb.anti_aliasing = true
	draw_style_box(sb, r)

func _draw() -> void:
	# Stand bottom-down on screen in the turned taproom view too (user 12-08: the walk-in
	# stays turned while the taproom is open), like every other keg.
	_drawn_rot = _screen_upright()
	if absf(_drawn_rot) > 0.001:
		draw_set_transform(Vector2.ZERO, _drawn_rot)
	var has_yeast: bool = state == KegState.FULL or state == KegState.PITCHING
	var ink := Color(0.08, 0.09, 0.11)
	# Green glow ring when the keg holds yeast.
	if has_yeast:
		_rounded(Rect2(-11, -21, 22, 42), Color(0, 0, 0, 0), 6, GLOW_FULL, 2)
	# Ball-lock posts + relief valve on the lid.
	draw_rect(Rect2(-6, -21, 3, 3), POST_GAS)
	draw_rect(Rect2(3, -21, 3, 3), POST_LIQ)
	draw_circle(Vector2(0, -19.5), 1.6, PRV_RED)
	# Top rubber boot with a carry-handle slot.
	_rounded(Rect2(-8, -18, 16, 6), RUBBER, 2)
	draw_rect(Rect2(-4, -16.5, 8, 2), Color(0.30, 0.30, 0.34))
	# Steel body with highlight/shadow stripes.
	_rounded(Rect2(-8, -12, 16, 25), STEEL, 2, ink, 1)
	draw_rect(Rect2(-6, -11, 2, 23), STEEL_LIGHT)
	draw_rect(Rect2(5, -11, 2, 23), STEEL_DARK)
	# Sight glass down the right side, showing the slurry.
	var glass := Rect2(2, -9, 3, 18)
	draw_rect(glass, GLASS_EMPTY)
	var lvl := _slurry_level()
	if lvl > 0.0:
		var h := glass.size.y * lvl
		draw_rect(Rect2(glass.position.x, glass.end.y - h, glass.size.x, h), SLURRY)
	draw_rect(glass, ink, false, 1.0)
	# Gold YEAST band with a budding-yeast-cell badge.
	draw_rect(Rect2(-8, -2, 16, 6), BAND_GOLD)
	draw_rect(Rect2(-8, -2, 16, 6), ink, false, 1.0)
	draw_circle(Vector2(-2.5, 1), 2.2, SLURRY)
	draw_circle(Vector2(0.3, -0.6), 1.2, SLURRY)
	draw_arc(Vector2(-2.5, 1), 2.2, 0, TAU, 12, ink, 0.8)
	# Bottom rubber boot.
	_rounded(Rect2(-9, 13, 18, 5), RUBBER, 2)
	# Dirty kegs get grime specks.
	if not is_clean and not has_yeast:
		for p in [Vector2(-4, -8), Vector2(1, 8), Vector2(-5, 6), Vector2(4, -4)]:
			draw_circle(p, 1.3, GRIME)

# ─── Carry System ────────────────────────────────────────────────────────────

func _physics_process(_delta: float) -> void:
	if is_being_carried and _carrier:
		global_position = _carrier.global_position + _carry_offset
	if absf(_screen_upright() - _drawn_rot) > 0.001:
		queue_redraw()

var _drawn_rot: float = 0.0

func _screen_upright() -> float:
	return -get_global_transform_with_canvas().get_rotation()

## Pick up this keg — player carries it.
func pickup(player: CharacterBody2D) -> void:
	# Detach from any keg coupler first
	_detach_from_coupler()

	is_being_carried = true
	_carrier = player
	player.is_carrying_keg = true
	player.carried_keg = self
	# Slow the player: empty = normal speed, full = hose-drag speed
	if state == KegState.FULL:
		player.speed_modifier = 0.25
	# else: normal speed, don't change modifier
	# Disable collision so keg doesn't block movement
	var col_node = get_node_or_null("Col")
	if col_node:
		col_node.set_deferred("disabled", true)
	print("[YeastKeg] Keg #%d picked up (state: %s)" % [keg_id, "full" if state == KegState.FULL else "empty"])

## If attached to a keg coupler, detach.
func _detach_from_coupler() -> void:
	var parts = get_tree().get_nodes_in_group("connectable_parts")
	for part in parts:
		if not is_instance_valid(part):
			continue
		if part is KegCoupler and (part as KegCoupler).attached_keg == self:
			(part as KegCoupler).detach_from_keg()
			break

## How close (px) the keg must be to a coupler to auto-snap
const KEG_SNAP_DISTANCE: float = 60.0

## Put the keg down at the player's current position.
## If a KegCoupler is nearby, visually snap the keg into it.
func putdown() -> void:
	if _carrier:
		_carrier.speed_modifier = 1.0
		_carrier.is_carrying_keg = false
		_carrier.carried_keg = null
	is_being_carried = false
	_carrier = null
	# Re-enable collision
	var col_node = get_node_or_null("Col")
	if col_node:
		col_node.set_deferred("disabled", false)

	# Try to auto-snap to a nearby keg coupler
	call_deferred("_try_snap_to_coupler")

	print("[YeastKeg] Keg #%d put down at %s" % [keg_id, global_position])

## Check for a KegCoupler within snap distance and snap onto it.
func _try_snap_to_coupler() -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return

	var best_coupler: Node = null
	var best_dist: float = KEG_SNAP_DISTANCE

	# Scan all connectable parts for keg couplers
	var parts = get_tree().get_nodes_in_group("connectable_parts")
	for part in parts:
		if not is_instance_valid(part):
			continue
		if not (part is KegCoupler):
			continue
		var coupler = part as KegCoupler
		if coupler.attached_keg != null:
			continue  # already has a keg

		var dist = global_position.distance_to(coupler.global_position)
		if dist < best_dist:
			best_dist = dist
			best_coupler = coupler

	if best_coupler == null:
		return

	var coupler = best_coupler as KegCoupler
	# Snap keg below the coupler head
	# Coupler center is at coupler.global_position; keg sits below it
	var keg_visual = get_node_or_null("Visual") as ColorRect
	var keg_half_h: float = 15.0  # approximate half-height of keg visual
	if keg_visual:
		keg_half_h = keg_visual.size.y / 2.0

	# Position keg so its top aligns with the coupler's bottom
	global_position = Vector2(
		coupler.global_position.x,
		coupler.global_position.y + coupler.COUPLER_HEIGHT / 2.0 + keg_half_h + 2.0
	)

	# Register the connection
	coupler.attach_to_keg(self)
	print("[YeastKeg] Keg #%d snapped to coupler %s!" % [keg_id, coupler.name])

# ─── Public API ──────────────────────────────────────────────────────────────

## Returns true if this keg can receive yeast right now.
func can_receive() -> bool:
	return state == KegState.EMPTY and is_clean

## Begin receiving yeast (called when hose is connected and waste-out starts).
func begin_receiving() -> void:
	state = KegState.RECEIVING
	_update_visual()

## Store a harvested yeast batch in this keg.
## Called after the waste-out minigame completes successfully.
func store_yeast(batch: YeastBatch) -> void:
	stored_batch = batch
	state = KegState.FULL
	is_clean = false
	_update_visual()
	yeast_received.emit(self)
	print("[YeastKeg] Keg #%d received %s Gen %d (%.0f%% viable, %.0f B cells)" % [
		keg_id, batch.yeast_name, batch.generation,
		batch.viability * 100.0, batch.cell_count_billions])

## Remove the yeast batch (for pitching into a fermentor).
## Returns the batch and empties the keg.
func remove_yeast() -> YeastBatch:
	var batch = stored_batch
	stored_batch = null
	state = KegState.EMPTY
	_update_visual()
	yeast_removed.emit(self)
	print("[YeastKeg] Keg #%d emptied" % keg_id)
	return batch

## Clean the keg after use.
func clean() -> void:
	state = KegState.EMPTY
	stored_batch = null
	is_clean = true
	_update_visual()

## Get a display-friendly status string.
func get_status_text() -> String:
	match state:
		KegState.EMPTY:
			return "Empty — Clean" if is_clean else "Empty — Dirty"
		KegState.RECEIVING:
			return "Receiving yeast..."
		KegState.FULL:
			if stored_batch:
				return "%s Gen %d — %.0f%% viable" % [
					stored_batch.yeast_name, stored_batch.generation,
					stored_batch.viability * 100.0]
			return "Full (unknown yeast)"
		KegState.PITCHING:
			return "Pitching..."
	return "Unknown"

## Tick one game day — delegates to the stored yeast batch for viability decay.
func tick_day() -> void:
	if stored_batch and not stored_batch.was_pitched:
		stored_batch.tick_day()
		if stored_batch.is_expired:
			print("[YeastKeg] Keg #%d: yeast expired! Viability too low." % keg_id)


# ─── Save / Load ─────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	var data := {
		"keg_id": keg_id,
		"state": state,
		"is_clean": is_clean,
		"position_x": global_position.x,
		"position_y": global_position.y,
	}
	if stored_batch != null:
		data["batch"] = stored_batch.to_dict()
	return data

func load_save_data(data: Dictionary) -> void:
	state    = int(data.get("state", KegState.EMPTY))
	is_clean = data.get("is_clean", true)
	global_position = Vector2(
		data.get("position_x", global_position.x),
		data.get("position_y", global_position.y)
	)
	if data.has("batch"):
		stored_batch = YeastBatch.from_dict(data["batch"])
	else:
		stored_batch = null
