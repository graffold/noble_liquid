# keg_pallet_station.gd — Keg Pallet Loading Zone
#
# Attach to a StaticBody2D in the scene (same area as the Bottler / Can Line).
#
# How it works:
#   1. Player forklifts a pallet of empty 1/2 BBL or 1/6 BBL kegs into this zone.
#   2. The station detects the pallet, snaps it into position, and rotates kegs 90°
#      (lying on their side) for the loading-zone look.
#   3. All available KegCouplers on any BBT parts pathway are auto-attached to the
#      first batch of empty kegs (up to coupler count).
#   4. Player opens BBT menu → "Fill Pallet Batch (N kegs)" → all batch kegs fill at once.
#   5. Player walks to this zone, presses E (or clicks) → "Switch Keg Couplers".
#   6. Couplers detach from full kegs and attach to the next batch of empties.
#   7. Repeat until all kegs on the pallet are full.
#
# Batch example:  6 couplers + 1/2 BBL pallet (8 kegs)
#   Fill 1: couplers → kegs 1-6  (fill 6)
#   Switch → couplers → kegs 7-8 (fill 2)
#   Switch → "All kegs filled!" alert, pallet cargo updated to kegs_half_full.
extends StaticBody2D
class_name KegPalletStation

signal batch_switched(batch_size: int, remaining_empty: int)
signal pallet_complete(pallet: Pallet)

# ── Config ────────────────────────────────────────────────────────────────────
@export var station_name: String = "Keg Loading Zone"

# ── Pallet slot ───────────────────────────────────────────────────────────────
var _slot_zone:   Area2D           = null
var _slot_marker: PalletSlotMarker = null

# ── Loaded pallet state ───────────────────────────────────────────────────────
var _loaded_pallet: Pallet = null     # pallet currently in the slot
var _pallet_kegs:   Array  = []       # all BeerKeg nodes on the pallet
var _empty_queue:   Array  = []       # kegs still waiting to be filled (in order)
var _active_batch:  Array  = []       # kegs currently coupled to couplers

# ── Player proximity ──────────────────────────────────────────────────────────
var _area:          Area2D = null
var _player_inside: bool   = false

# ── Floating world button (like DE filter push-out) ───────────────────────────
var _world_btn: Button = null


# ─────────────────────────────────────────────────────────────────────────────
# Lifecycle
# ─────────────────────────────────────────────────────────────────────────────

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("keg_pallet_stations")
	_create_slot_zone()
	_create_proximity_area()
	# Empty zone is walkable — disable body collision until a pallet is loaded.
	_set_body_collision(false)


## Enable or disable the StaticBody2D collision so empty zones are walkable.
func _set_body_collision(enabled: bool) -> void:
	var col := get_node_or_null("Col") as CollisionShape2D
	if col:
		col.disabled = not enabled


# ─────────────────────────────────────────────────────────────────────────────
# Pallet Slot Zone
# ─────────────────────────────────────────────────────────────────────────────

func _create_slot_zone() -> void:
	_slot_zone = Area2D.new()
	_slot_zone.name            = "KegSlotZone"
	_slot_zone.collision_layer = 0
	_slot_zone.collision_mask  = 4   # pallet physics layer
	var col   := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(_SLOT_W, _SLOT_D)
	col.shape  = shape
	_slot_zone.add_child(col)
	add_child.call_deferred(_slot_zone)

	_slot_marker            = PalletSlotMarker.new()
	_slot_marker.name       = "KegSlotMarker"
	_slot_marker.label_text = "KEGS"
	_slot_marker.tint       = Color(0.4, 0.75, 0.4)
	add_child.call_deferred(_slot_marker)

	_slot_zone.body_entered.connect(_on_slot_body_entered)
	_slot_zone.body_exited.connect(_on_slot_body_exited)


func _on_slot_body_entered(_body: Node) -> void:
	pass  # snap is handled by _physics_process group scan


func _on_slot_body_exited(body: Node) -> void:
	# Backup unload when body_exited fires after pallet is moved away
	if body == _loaded_pallet:
		_unload_pallet()


# ─────────────────────────────────────────────────────────────────────────────
# Snap logic  (mirrors packaging_line.gd _try_snap_slot / _overlap_at)
#
# WHY group-scan instead of Area2D body_entered:
#   The pallet jack / forklift disables pallet collision while dragging, so
#   body_entered never fires until AFTER the snap frame.  Scanning the
#   "pallets" group with direct Rect2 math has no timing dependency.
# ─────────────────────────────────────────────────────────────────────────────

const _SNAP_THRESHOLD : float = 0.45
const _SLOT_W         : float = 112.0
const _SLOT_D         : float = 128.0

# ── Auto-orientation ──────────────────────────────────────────────────────────
# The zone's LONG axis always runs ALONG the tank edge it's welded to; its SHORT
# axis pokes away from the tank. So a south/north zone lies wide (kegs east-west)
# and an east/west zone stands tall (kegs north-south). The marker, footprint,
# snapped pallet and a "Kegs ↔ / ↕" label all follow from the front_dir.
const _ZONE_LONG  : float = 120.0   # extent parallel to the tank face
const _ZONE_SHORT : float = 92.0    # extent poking away from the tank face
const _SLOT_PAD   : float = 16.0    # snap zone grows a little past the visible pad

## Current applied orientation ("" until first applied) and the matching pallet
## rotation (kegs lie along the LONG axis).
var _orient_dir: String = ""
var _pallet_target_deg: float = 0.0
## Live slot footprint (oriented). Filled by _apply_orientation.
var _label_t: float = 0.0
var _auto_t: float = 0.0
var _slot_w: float = _SLOT_W
var _slot_h: float = _SLOT_D

func _physics_process(_delta: float) -> void:
	# ── Weld to the linked BBT's front side ──────────────────────────────
	# The station is a single fixed point on the tank's front. Following every
	# frame means it rides along when the tank is moved AND swings to the new
	# side when the tank's facing (front_dir) is rotated — no extra plumbing.
	_seat_to_bbt()

	# ── Loaded pallet: check if it was picked back up ────────────────────
	if _loaded_pallet != null and is_instance_valid(_loaded_pallet):
		if _loaded_pallet.is_being_moved:
			_unload_pallet()
			return
		# Keep it perfectly centred + oriented every frame (carries the kegs too, so
		# a docked pallet rides along when the tank moves or its front is rotated).
		var target_rot: float = deg_to_rad(_pallet_target_deg)
		if _loaded_pallet.global_position.distance_to(global_position) > 0.5 \
				or absf(_loaded_pallet.rotation - target_rot) > 0.01:
			_place_pallet(_pallet_target_deg)
		# Lazy batch assignment: pallet was placed before keg couplers were
		# attached to the BBT.  Once couplers appear, assign and fill the
		# first batch automatically so the player doesn't have to re-dock.
		# AUTO KEGGING (user 12-18: "once keg coupler(s) are on the tank start
		# filling a keg on the pallet … that's how brewers keg"): nobody takes kegs
		# off the pallet. Couplers clamp onto the first empties, and the moment a
		# batch is full they move to the next ones on their own, until the whole
		# pallet is full. Checked twice a second (the coupler search walks the BBT's
		# parts pathway).
		_auto_t -= _delta
		if _auto_t <= 0.0:
			_auto_t = 0.5
			if _active_batch.is_empty() and not _empty_queue.is_empty():
				if not _find_all_couplers().is_empty():
					_assign_next_batch()
					_auto_fill_active_batch()
			elif is_batch_full():
				switch_couplers()        # next empties — or, none left, the pallet's done
			else:
				_auto_fill_active_batch()   # BBT just got ready (carbonated) → start them
		# Live kegging readout on the pallet label (rate + time left), 4×/s.
		_label_t -= _delta
		if _label_t <= 0.0:
			_label_t = 0.25
			_refresh_pallet_label()
		_update_world_btn()
		return
	elif _loaded_pallet != null and not is_instance_valid(_loaded_pallet):
		_unload_pallet()   # also calls _hide_world_btn()
		return

	# ── Scan all pallets for one overlapping this slot ───────────────────
	for node in get_tree().get_nodes_in_group("pallets"):
		var pallet := node as Pallet
		if pallet == null or pallet.is_being_moved:
			continue
		if not _is_keg_pallet(pallet):
			continue
		if _overlap_at(pallet) < _SNAP_THRESHOLD:
			continue
		# Snap it in
		pallet.sync_to_physics = false
		_load_pallet(pallet)
		break


## How well the pallet is seated in this slot — 1.0 when fully overlapping.
## Divides by the SMALLER footprint so a centered pallet reads as fully seated
## even when the pallet is bigger than the slot zone (otherwise a large pallet
## could never reach the snap threshold and would refuse to register).
func _overlap_at(pallet: Pallet) -> float:
	var pw : float = pallet._pw()
	var pd : float = pallet._pd()
	var pr := Rect2(pallet.global_position - Vector2(pw, pd) * 0.5, Vector2(pw, pd))
	var zr := Rect2(global_position - Vector2(_slot_w, _slot_h) * 0.5,
					Vector2(_slot_w, _slot_h))
	if not pr.intersects(zr):
		return 0.0
	var inter := pr.intersection(zr)
	var denom: float = minf(pw * pd, _slot_w * _slot_h)
	return (inter.size.x * inter.size.y) / denom if denom > 0.0 else 0.0


## Returns true if this pallet holds empty 1/2 BBL or 1/6 BBL kegs.
func _is_keg_pallet(pallet: Pallet) -> bool:
	return pallet.cargo_var in ["kegs_half_empty", "kegs_sixth_empty"]


# ─────────────────────────────────────────────────────────────────────────────
# Pallet Loading / Unloading
# ─────────────────────────────────────────────────────────────────────────────

func _load_pallet(pallet: Pallet) -> void:
	_loaded_pallet = pallet
	_last_lbl = "\u0001"
	# Snap pallet center to slot center
	pallet.global_position = global_position
	_slot_marker.set_occupied(true)
	# NOTE: the snapped pallet is itself a solid body, so it already blocks the
	# player. The station must NOT add its own (larger) collision on top — that
	# walled off space around the pallet and wedged the player between the pallet
	# and the BBT. The zone stays walkable; only the pallet stops you.
	_set_body_collision(false)

	# Collect BeerKeg nodes riding this pallet
	_pallet_kegs.clear()
	_empty_queue.clear()
	_active_batch.clear()

	for cargo_node in pallet.cargo_nodes:
		if is_instance_valid(cargo_node) and cargo_node is BeerKeg:
			var keg := cargo_node as BeerKeg
			_pallet_kegs.append(keg)
			if keg.can_receive():
				_empty_queue.append(keg)

	# Seat the pallet + kegs into the zone's current orientation (kegs lie on their
	# side, turned to run along the tank edge — east-west or north-south).
	_place_pallet(_pallet_target_deg)

	# Auto-assign couplers (one batch = coupler count) and fill that batch.
	# Remaining kegs wait — player presses E → "Switch Keg Couplers" each round.
	_refresh_pallet_label()   # reset to default on snap-in
	_assign_next_batch()
	_auto_fill_active_batch()

	print("[KegPalletStation] Loaded %s pallet — %d empty kegs, %d in first batch." % [
		_get_keg_size_label(), _empty_queue.size() + _active_batch.size(), _active_batch.size()])


func _unload_pallet() -> void:
	_detach_all_couplers()
	if _loaded_pallet != null and is_instance_valid(_loaded_pallet) and _is_keg_pallet(_loaded_pallet):
		_loaded_pallet._refresh_label()   # drop the live "Kegging…" readout as it leaves
	_last_lbl = "\u0001"
	_set_kegs_rotation(false)
	_loaded_pallet = null
	_pallet_kegs.clear()
	_empty_queue.clear()
	_active_batch.clear()
	_slot_marker.set_occupied(false)
	_set_body_collision(false)  # zone is empty again — player can walk through
	_hide_world_btn()
	print("[KegPalletStation] Pallet removed from loading zone.")


# ─────────────────────────────────────────────────────────────────────────────
# Front-side welding  (station is locked to the tank's front, whichever way it faces)
# ─────────────────────────────────────────────────────────────────────────────

## Snap this station to the front side of its linked BBT (based on the tank's
## front_dir). No-op while the station is being dragged as part of a tank move.
func _seat_to_bbt() -> void:
	var bbt := _find_linked_bbt()
	if bbt == null or not is_instance_valid(bbt):
		return
	var dir_v = bbt.get("front_dir")
	var dir: String = str(dir_v) if dir_v != null else "south"
	if dir != _orient_dir:
		_apply_orientation(dir)
	var target: Vector2 = (bbt as Node2D).global_position + _front_offset(bbt, dir)
	if global_position.distance_to(target) > 0.5:
		global_position = target


## True when the zone lies WIDE (kegs run east-west) — i.e. it's on the tank's
## south or north face. East/west faces stand the zone TALL (kegs run north-south).
static func _dir_is_horizontal(dir: String) -> bool:
	return dir == "south" or dir == "north"


## The zone's outer footprint for a facing: LONG axis parallel to the tank face,
## SHORT axis poking away from it.
func _zone_extents(dir: String) -> Vector2:
	if _dir_is_horizontal(dir):
		return Vector2(_ZONE_LONG, _ZONE_SHORT)   # wide
	return Vector2(_ZONE_SHORT, _ZONE_LONG)        # tall


## Local offset from a BBT's centre to its keg loading zone, per facing. The zone
## always presents its SHORT side to the tank, so it hugs the same distance on any
## face. Matches the hand-placed south layout in main.tscn.
func _front_offset(bbt: Node2D, dir: String) -> Vector2:
	# A rendered BBT (12-14): the zone sits off its FEET (floor footprint), not off
	# the drawn body, which now stands much taller than the old box.
	if bbt.has_method("uses_art") and bbt.uses_art():
		var fy: float = float(bbt.get("_feet_local_y"))
		var fw: float = VesselSilhouette.footprint_size_px(float(bbt.get("footprint_tiles"))) * 0.5
		var fd: float = bbt._rig.floor_depth() * 0.5
		var pk: float = _ZONE_SHORT * 0.5 + 14.0
		match dir:
			"north": return Vector2(0.0, fy - fd - pk)
			"east":  return Vector2(fw + pk, fy)
			"west":  return Vector2(-(fw + pk), fy)
			_:       return Vector2(0.0, fy + fd + pk)
	var visual := bbt.get_node_or_null("Visual") as ColorRect
	var bbt_hw: float = (visual.size.x / 2.0 if visual else 30.0)
	var bbt_hh: float = (visual.size.y / 2.0 if visual else 40.0)
	const GAP: float = 14.0
	var poke: float = _ZONE_SHORT * 0.5 + GAP
	match dir:
		"north": return Vector2(0.0, -(bbt_hh + poke))
		"east":  return Vector2(bbt_hw + poke, 0.0)
		"west":  return Vector2(-(bbt_hw + poke), 0.0)
		_:       return Vector2(0.0, bbt_hh + poke)  # south / default


## Re-orient the visible pad, collision, snap zone, slot marker and "Kegs ↔ / ↕"
## label to the given facing, and re-lay any docked pallet to match.
func _apply_orientation(dir: String) -> void:
	_orient_dir = dir
	var horizontal := _dir_is_horizontal(dir)
	var ext := _zone_extents(dir)
	_pallet_target_deg = 90.0 if horizontal else 0.0   # pallet long-axis along the edge

	# Visible green pad (ColorRect "Visual").
	var vis := get_node_or_null("Visual") as ColorRect
	if vis != null:
		vis.offset_left = -ext.x * 0.5; vis.offset_right = ext.x * 0.5
		vis.offset_top  = -ext.y * 0.5; vis.offset_bottom = ext.y * 0.5

	# Body collision (empties are walkable; this is only solid under a pallet).
	var col := get_node_or_null("Col") as CollisionShape2D
	if col != null and col.shape is RectangleShape2D:
		(col.shape as RectangleShape2D).size = ext

	# Snap zone (a little larger than the pad so a roughly-parked pallet catches).
	_slot_w = ext.x + _SLOT_PAD
	_slot_h = ext.y + _SLOT_PAD
	if _slot_zone != null:
		var szc := _slot_zone.get_child(0) as CollisionShape2D
		if szc != null and szc.shape is RectangleShape2D:
			(szc.shape as RectangleShape2D).size = Vector2(_slot_w, _slot_h)

	# Slot marker turns to show which way the pallet lands.
	if _slot_marker != null:
		_slot_marker.rotation_degrees = 90.0 if horizontal else 0.0

	# Plain-language cue below the pad — arrows never rotate, so they stay readable.
	_update_orient_label(horizontal, ext)

	# Re-seat a docked pallet into the new orientation.
	if _loaded_pallet != null and is_instance_valid(_loaded_pallet):
		_place_pallet(_pallet_target_deg)


## Show / update the "Kegs ↔" (wide) or "Kegs ↕" (tall) hint under the pad.
func _update_orient_label(horizontal: bool, ext: Vector2) -> void:
	var lbl := get_node_or_null("OrientHint") as Label
	if lbl == null:
		lbl = Label.new()
		lbl.name = "OrientHint"
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", Color(0.75, 0.95, 0.75))
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(lbl)
	lbl.text = "Kegs ↔" if horizontal else "Kegs ↕"
	lbl.offset_left = -60.0; lbl.offset_right = 60.0
	lbl.offset_top = ext.y * 0.5 + 3.0; lbl.offset_bottom = ext.y * 0.5 + 19.0


## Place the docked pallet at the zone centre with rotation `rot_deg`, carrying its
## kegs rigidly (they don't self-follow a still pallet, so the station moves them).
func _place_pallet(rot_deg: float) -> void:
	if _loaded_pallet == null or not is_instance_valid(_loaded_pallet):
		return
	var rot := deg_to_rad(rot_deg)
	_loaded_pallet.global_position = global_position
	_loaded_pallet.rotation        = rot
	for keg in _pallet_kegs:
		if not is_instance_valid(keg):
			continue
		var k := keg as BeerKeg
		k.global_position = global_position + k.pallet_offset.rotated(rot)
		k.rotation        = rot + deg_to_rad(90.0)   # kegs lie on their side, turned with the rack


# ─────────────────────────────────────────────────────────────────────────────
# Factory — one station per BBT, welded to the front
# ─────────────────────────────────────────────────────────────────────────────

## Guarantee `bbt` owns exactly one keg loading zone. Adopts an existing linked or
## nearby scene-placed station if one exists; otherwise spawns a fresh one. Called
## from BrightTank._ready (so hand-placed, bought, and loaded tanks all get one).
static func ensure_for(bbt: Node2D) -> Node:
	if bbt == null or not is_instance_valid(bbt):
		return null
	var tree := bbt.get_tree()
	if tree == null:
		return null
	# Already linked to this tank by name?
	for s in tree.get_nodes_in_group("keg_pallet_stations"):
		if is_instance_valid(s) and s.has_meta("linked_bbt") and s.get_meta("linked_bbt") == bbt.name:
			return s
	# Adopt the nearest UNLINKED station (e.g. the hand-placed KegPalletStation1/2).
	var best: Node = null
	var best_d: float = 260.0
	for s in tree.get_nodes_in_group("keg_pallet_stations"):
		if not is_instance_valid(s) or s.has_meta("linked_bbt"):
			continue
		var d: float = bbt.global_position.distance_to((s as Node2D).global_position)
		if d < best_d:
			best_d = d
			best = s
	if best != null:
		best.set_meta("linked_bbt", bbt.name)
		return best
	return spawn_for(bbt)


## Build a brand-new keg loading zone welded to `bbt`'s front and add it to the
## brewery. The per-frame _seat_to_bbt() places it correctly on the next frame.
static func spawn_for(bbt: Node2D) -> Node:
	var kps_script = load("res://scripts/brewing/keg_pallet_station.gd")
	if kps_script == null:
		return null
	const ST_HW: float = 55.0
	const ST_HH: float = 45.0

	var station := StaticBody2D.new()
	station.set_script(kps_script)
	station.name = "KegZone_%s" % bbt.name
	station.set("station_name", "Keg Loading Zone (%s)" % bbt.name)
	station.set_meta("linked_bbt", bbt.name)

	var vis := ColorRect.new()
	vis.name = "Visual"
	vis.offset_left = -ST_HW; vis.offset_top = -ST_HH
	vis.offset_right = ST_HW; vis.offset_bottom = ST_HH
	vis.color = Color(0.22, 0.38, 0.22, 0.9)
	station.add_child(vis)

	var col := CollisionShape2D.new()
	col.name = "Col"
	var shape := RectangleShape2D.new()
	shape.size = Vector2(ST_HW * 2.0, ST_HH * 2.0)
	col.shape = shape
	station.add_child(col)

	var lbl := Label.new()
	lbl.name = "StationLabel"
	lbl.text = "Keg Zone"
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.offset_left = -50.0; lbl.offset_top = ST_HH + 4.0
	lbl.offset_right = 50.0; lbl.offset_bottom = ST_HH + 18.0
	station.add_child(lbl)

	var tree := bbt.get_tree()
	var brewery: Node = null
	if tree != null and tree.current_scene != null:
		brewery = tree.current_scene.get_node_or_null("World/Brewery")
		if brewery == null:
			brewery = tree.current_scene
	if brewery != null:
		brewery.add_child(station)
		station.global_position = bbt.global_position
	return station


# ─────────────────────────────────────────────────────────────────────────────
# Coupler Management
# ─────────────────────────────────────────────────────────────────────────────

## Find the BrightTank node this station is linked to (via "linked_bbt" meta).
## Falls back to the closest bright tank within 300 px so fill works even when
## the meta name doesn't match (e.g. tank was renamed after zone was placed).
func _find_linked_bbt() -> Node:
	if has_meta("linked_bbt"):
		var bbt_name: String = get_meta("linked_bbt")
		for bbt in get_tree().get_nodes_in_group("bright_tanks"):
			if is_instance_valid(bbt) and bbt.name == bbt_name:
				return bbt
	# Proximity fallback — always finds the right tank in a single/dual-BBT setup
	var closest: Node      = null
	var closest_d: float   = 300.0
	for bbt in get_tree().get_nodes_in_group("bright_tanks"):
		if not is_instance_valid(bbt):
			continue
		var d: float = global_position.distance_to((bbt as Node2D).global_position)
		if d < closest_d:
			closest_d = d
			closest   = bbt
	return closest


## Find the BrightTankInteraction child on the linked BBT.
func _find_linked_bbt_interaction() -> Node:
	var bbt := _find_linked_bbt()
	if bbt == null:
		return null
	for child in bbt.get_children():
		if child.has_method("get_keg_couplers"):
			return child
	return null


## Return KegCouplers scoped to the linked BBT's parts pathway.
## Falls back to a global scene scan if no BBT is linked (single-tank setups).
func _find_all_couplers() -> Array:
	var interaction := _find_linked_bbt_interaction()
	if interaction != null:
		return interaction.get_keg_couplers()
	# Fallback: scan all connectable_parts globally
	var couplers: Array = []
	for part in get_tree().get_nodes_in_group("connectable_parts"):
		if is_instance_valid(part) and part is KegCoupler:
			couplers.append(part as KegCoupler)
	return couplers


## Assign free couplers to the next batch of empty kegs from the queue.
func _assign_next_batch() -> void:
	_active_batch.clear()
	var all_couplers := _find_all_couplers()

	# Free any coupler pointing at a full pallet keg from a prior batch
	for coupler in all_couplers:
		if coupler.attached_keg == null:
			continue
		if coupler.attached_keg in _pallet_kegs:
			var k := coupler.attached_keg as BeerKeg
			if k.state == BeerKeg.KegState.FULL:
				coupler.detach_from_keg()

	# Collect free couplers
	var free_couplers: Array = []
	for coupler in all_couplers:
		if coupler.attached_keg == null:
			free_couplers.append(coupler)

	# Assign to first N empties
	var batch_size := mini(free_couplers.size(), _empty_queue.size())
	for i in range(batch_size):
		(free_couplers[i] as KegCoupler).attach_to_keg(_empty_queue[i])
		_active_batch.append(_empty_queue[i])

	# Remove assigned kegs from the waiting queue
	for keg in _active_batch:
		_empty_queue.erase(keg)


## Player action: move couplers off full kegs and onto the next empty batch.
## One batch = number of couplers on the BBT.
func switch_couplers() -> void:
	if _loaded_pallet == null:
		return

	_detach_batch_couplers()

	if _empty_queue.is_empty():
		if not _active_batch.is_empty():
			_detach_all_couplers()       # release every coupler clamped on this pallet
			_active_batch.clear()        # couplers are off — finish ONCE (auto kegging re-checks)
			_finalize_pallet()
		return

	_assign_next_batch()
	_auto_fill_active_batch()
	emit_signal("batch_switched", _active_batch.size(), _empty_queue.size())
	print("[KegPalletStation] Switched — %d kegs in new batch, %d queued." % [
		_active_batch.size(), _empty_queue.size()])


func _detach_batch_couplers() -> void:
	var all_couplers := _find_all_couplers()
	for coupler in all_couplers:
		if coupler.attached_keg != null and coupler.attached_keg in _active_batch:
			coupler.detach_from_keg()


func _detach_all_couplers() -> void:
	var all_couplers := _find_all_couplers()
	for coupler in all_couplers:
		if coupler.attached_keg != null and coupler.attached_keg in _pallet_kegs:
			coupler.detach_from_keg()


## Auto-fill the current active batch from the linked BBT.
## Mirrors _do_keg_batch_fill in bright_tank_interaction.gd.
## Silently skips if the BBT has no beer yet (player can still use BBT menu).
func _auto_fill_active_batch() -> void:
	if _active_batch.is_empty():
		return
	var bbt := _find_linked_bbt()
	if bbt == null:
		return
	if not bbt.has_method("is_ready_to_package") or not bbt.is_ready_to_package():
		return   # flat / still carbonating / empty — kegs wait (the BBT fills them once ready)

	var tm := get_node_or_null("/root/TimeManager")
	var fill_date: String = tm.formatted_date() if tm and tm.has_method("formatted_date") else ""
	var quality: float    = bbt.quality_result.total_score if bbt.quality_result != null else 0.0
	var ttb: float        = bbt.batch_data.get("true_to_brand", 0.0) \
								if bbt.batch_data is Dictionary else 0.0

	var kegs_filled: int = 0
	for keg in _active_batch:
		if not is_instance_valid(keg):
			continue
		var beer_keg := keg as BeerKeg
		if not beer_keg.can_receive():
			continue
		if bbt.pints_remaining <= 0.0:
			break
		var pints_filled: float = beer_keg.fill_with_beer(
			bbt.batch_data, bbt.pints_remaining, fill_date, quality, ttb, false, bbt)
		if pints_filled > 0.0:
			bbt.pints_remaining -= pints_filled
			kegs_filled += 1
			if bbt.pints_remaining <= 0.0:
				bbt.pints_remaining = 0.0
				bbt.state = BrightTank.BrightTankState.KICKED

	if kegs_filled > 0:
		_refresh_pallet_label()
		print("[KegPalletStation] Auto-filled %d keg(s) from %s — %.1f pints remaining." % [
			kegs_filled, bbt.name, bbt.pints_remaining])


## All kegs are full — update pallet cargo type and emit signal.
func _finalize_pallet() -> void:
	if _loaded_pallet == null:
		return
	var filled_count: int = 0
	for keg in _pallet_kegs:
		if is_instance_valid(keg) and (keg as BeerKeg).state == BeerKeg.KegState.FULL:
			filled_count += 1

	var full_var: String = "kegs_half_full" if _loaded_pallet.cargo_var == "kegs_half_empty" \
							else "kegs_sixth_full"
	_loaded_pallet.cargo_var = full_var
	_loaded_pallet.cargo_qty = filled_count
	_refresh_pallet_label()   # will show "N full / N 1/6 BBL"

	emit_signal("pallet_complete", _loaded_pallet)
	_show_fill_popup(filled_count, false, true)
	print("[KegPalletStation] Pallet complete — %d/%d kegs filled, cargo → %s." % [
		filled_count, _pallet_kegs.size(), full_var])


# ─────────────────────────────────────────────────────────────────────────────
# Keg Rotation
# ─────────────────────────────────────────────────────────────────────────────

## Rotate kegs 90 degrees to show them lying on their side in the loading zone.
## Restores upright (0°) when pallet is removed.
func _set_kegs_rotation(rotated: bool) -> void:
	for keg in _pallet_kegs:
		if not is_instance_valid(keg):
			continue
		keg.rotation_degrees = 90.0 if rotated else 0.0


# ─────────────────────────────────────────────────────────────────────────────
# Public API  (queried by BrightTankInteraction for batch fill)
# ─────────────────────────────────────────────────────────────────────────────

## True if a pallet is loaded and has at least one empty keg in the active batch.
func has_active_batch() -> bool:
	if _loaded_pallet == null or _active_batch.is_empty():
		return false
	for keg in _active_batch:
		if is_instance_valid(keg) and (keg as BeerKeg).can_receive():
			return true
	return false


## Returns the kegs currently assigned to couplers (the current batch).
func get_active_batch() -> Array:
	return _active_batch.duplicate()


## True when every keg in the current batch is full (Switch Couplers is now valid).
func is_batch_full() -> bool:
	if _active_batch.is_empty():
		return false
	for keg in _active_batch:
		if is_instance_valid(keg) and (keg as BeerKeg).state != BeerKeg.KegState.FULL:
			return false
	return true


func get_remaining_empty_count() -> int:
	return _empty_queue.size()


func get_status_summary() -> Dictionary:
	var filled: int = 0
	for keg in _pallet_kegs:
		if is_instance_valid(keg) and (keg as BeerKeg).state == BeerKeg.KegState.FULL:
			filled += 1
	return {
		"has_pallet":    _loaded_pallet != null,
		"keg_size":      _get_keg_size_label(),
		"total":         _pallet_kegs.size(),
		"filled":        filled,
		"in_batch":      _active_batch.size(),
		"queued":        _empty_queue.size(),
		"batch_full":    is_batch_full(),
		"coupler_count": _find_all_couplers().size(),
	}


# ─────────────────────────────────────────────────────────────────────────────
# Player Proximity / Interaction
# ─────────────────────────────────────────────────────────────────────────────

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name            = "KegStationInteractArea"
	_area.input_pickable  = true
	_area.collision_layer = 0
	_area.collision_mask  = 1
	var col   := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(200, 160)
	col.shape  = shape
	_area.add_child(col)
	add_child.call_deferred(_area)

	_area.body_entered.connect(func(b: Node) -> void:
		if b is CharacterBody2D:
			_player_inside = true
			var vim := get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, self, station_name)
	)
	_area.body_exited.connect(func(b: Node) -> void:
		if b is CharacterBody2D:
			_player_inside = false
			var vim := get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self)
	)
	_area.input_event.connect(_on_area_input_event)


func _on_area_input_event(_viewport: Viewport, event: InputEvent, _shape_idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _any_menu_open():
			_open_station_menu()


## Called by VesselInteractionManager on E key press.
## With a pallet loaded → kegging menu. Otherwise the kegging zone acts as the
## BBT's south side: open the linked BBT's menu so you can reach the tank from
## here instead of walking around to it.
func interact_from_manager() -> void:
	if _any_menu_open():
		return
	if _loaded_pallet != null and is_instance_valid(_loaded_pallet):
		_open_station_menu()
		return
	var bbt_inter := _find_linked_bbt_interaction()
	if bbt_inter and bbt_inter.has_method("interact_from_manager"):
		bbt_inter.interact_from_manager()
	else:
		_open_station_menu()


# ─────────────────────────────────────────────────────────────────────────────
# Station Menu
# ─────────────────────────────────────────────────────────────────────────────

func _open_station_menu() -> void:
	if _any_menu_open():
		return

	var layer := CanvasLayer.new()
	layer.name         = "KegStationMenu"
	layer.layer        = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms := get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color         = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter  = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(400, 320)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -200
	panel.offset_top    = -160
	panel.offset_right  = 200
	panel.offset_bottom = 160
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = station_name
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Status block
	var s      := get_status_summary()
	var status := Label.new()
	if not s["has_pallet"]:
		status.text = "No pallet loaded.\nForklift a 1/2 BBL or 1/6 BBL keg pallet here."
	else:
		status.text = "%s pallet — %d kegs total\n%d filled  ·  %d filling now  ·  %d queued  ·  %d coupler(s)" % [
			s["keg_size"], s["total"], s["filled"], s["in_batch"], s["queued"], s["coupler_count"]]
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode        = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(status)

	vbox.add_child(HSeparator.new())

	# Switch Keg Couplers button
	# Enabled when: current batch is all full (ready to switch), OR no batch
	# was assigned yet (pallet placed before couplers) but couplers now exist.
	var batch_done:       bool = s["batch_full"]
	var no_batch_yet:     bool = s["in_batch"] == 0 and s["queued"] > 0 and s["coupler_count"] > 0
	var can_switch:       bool = s["has_pallet"] and (batch_done or no_batch_yet)

	var switch_btn := Button.new()
	switch_btn.text                = "Switch Keg Couplers"
	switch_btn.custom_minimum_size = Vector2(0, 44)
	switch_btn.disabled            = not can_switch

	if not s["has_pallet"]:
		switch_btn.tooltip_text = "No pallet loaded"
	elif s["coupler_count"] == 0:
		switch_btn.tooltip_text = "Attach Keg Couplers to the BBT parts pathway first"
	elif not batch_done and not no_batch_yet:
		switch_btn.tooltip_text = "Wait for the current batch to finish filling"
	elif s["queued"] == 0:
		switch_btn.tooltip_text = "All kegs filled — click to finalise the pallet"
	else:
		switch_btn.tooltip_text = "Move couplers to next %d empty keg(s)" % s["queued"]

	switch_btn.pressed.connect(func() -> void:
		_close_menu(layer)
		switch_couplers()
	)
	vbox.add_child(switch_btn)

	# Hint
	var hint := Label.new()
	if s["has_pallet"] and batch_done and s["queued"] > 0:
		hint.text = "Current batch is full — switch to fill the next %d keg(s)." % s["queued"]
		hint.add_theme_color_override("font_color", Color(0.4, 0.85, 0.45))
	elif s["has_pallet"] and batch_done and s["queued"] == 0:
		hint.text = "All kegs filled! Press Switch to mark the pallet done."
		hint.add_theme_color_override("font_color", Color(0.4, 0.85, 0.45))
	else:
		hint.text = "Fill kegs via the BBT menu, then return here to switch."
		hint.add_theme_color_override("font_color", Color(0.55, 0.52, 0.45))
	hint.add_theme_font_size_override("font_size", 11)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode        = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	var close_btn := Button.new()
	close_btn.text                = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func() -> void: _close_menu(layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)


func _close_menu(layer: CanvasLayer) -> void:
	var ms := get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()


# ─────────────────────────────────────────────────────────────────────────────
# Fill Result Popup  (replaces HUD alert — doesn't clash with brewing HUD)
# ─────────────────────────────────────────────────────────────────────────────

## Show a small popup panel telling the player what just happened.
## more_left  = true  →  there are still empty kegs on the pallet
## pallet_done = true →  entire pallet is finished
func _show_fill_popup(kegs_filled: int, more_left: bool, pallet_done: bool = false) -> void:
	# Dismiss any previous fill popup
	var old := get_tree().current_scene.get_node_or_null("KegFillPopup")
	if old:
		old.queue_free()

	var layer := CanvasLayer.new()
	layer.name         = "KegFillPopup"
	layer.layer        = 88
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	# Dim background — lighter than a full menu so it feels like a toast, not a blocker
	var bg := ColorRect.new()
	bg.color         = Color(0.0, 0.0, 0.0, 0.55)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter  = Control.MOUSE_FILTER_IGNORE   # click-through — player can still move
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 0)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -160
	panel.offset_right  = 160
	panel.offset_top    = -80
	panel.offset_bottom = 80
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	if pallet_done:
		title.text = "Pallet Complete!"
	else:
		title.text = "Kegs Filled!"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.3, 0.95, 0.45))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	vbox.add_child(HSeparator.new())

	# Body text
	var body := Label.new()
	if pallet_done:
		body.text = "%d keg(s) filled.\nPallet is ready to move." % kegs_filled
	elif more_left:
		body.text = "%d keg(s) filled.\nPress E → Switch Keg Couplers\nto move couplers to the next batch." % kegs_filled
	else:
		body.text = "%d keg(s) filled.\nAll kegs done!\nPress E → Switch Keg Couplers to finalise." % kegs_filled
	body.add_theme_font_size_override("font_size", 13)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode         = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(body)

	vbox.add_child(HSeparator.new())

	var close_btn := Button.new()
	close_btn.text                = "Got It"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func() -> void: layer.queue_free())
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)


# ─────────────────────────────────────────────────────────────────────────────
# Helpers
# ─────────────────────────────────────────────────────────────────────────────

func _get_keg_size_label() -> String:
	if _loaded_pallet == null:
		return "—"
	return "1/2 BBL" if _loaded_pallet.cargo_var == "kegs_half_empty" else "1/6 BBL"


## Update the pallet's floating label to show "X full / Y total".
## Called after every batch fill so the player can see progress at a glance.
func _refresh_pallet_label() -> void:
	if _loaded_pallet == null or not is_instance_valid(_loaded_pallet):
		return
	var total: int  = _pallet_kegs.size()
	var filled: int = 0
	var filling: int = 0
	var rate: float = 0.0
	var secs_left: float = 0.0
	for keg in _pallet_kegs:
		if not is_instance_valid(keg):
			continue
		var bk := keg as BeerKeg
		if bk.state == BeerKeg.KegState.FULL:
			filled += 1
		elif bk.state == BeerKeg.KegState.FILLING:
			filling += 1
			rate = maxf(rate, bk.fill_rate_pints_per_sec())
			secs_left = maxf(secs_left, bk.fill_seconds_left())
	if filling > 0:
		# user 12-17: "show the filling rate in the kegs being filled"
		_set_lbl("Kegging %d × %s · %.1f pt/s each · %ds left\n%d full / %d" % [
			filling, _get_keg_size_label(), rate, int(ceil(secs_left)), filled, total])
		return
	if filled == 0:
		if not _active_batch.is_empty():
			var bbt := _find_linked_bbt()
			if bbt != null and bbt.has_method("is_ready_to_package") and not bbt.is_ready_to_package():
				var why: String = "BBT beer is flat — carbonate it" if bbt.get("state") == 1 and not bbt.is_carbonated else "waiting on the BBT"
				_set_lbl("%d coupled · %s" % [_active_batch.size(), why])
				return
		elif not _empty_queue.is_empty() and _find_all_couplers().is_empty():
			_set_lbl("%d empty · no keg couplers on the BBT" % _empty_queue.size())
			return
		_set_lbl("")   # back to default "N 1/6 BBL" style
	else:
		var size_lbl: String = _get_keg_size_label()
		_set_lbl("%d full / %d %s" % [filled, total, size_lbl])


var _last_lbl: String = "\u0001"

## Only touch the pallet label when the text actually changes ("" = its default).
func _set_lbl(t: String) -> void:
	if t == _last_lbl or _loaded_pallet == null or not is_instance_valid(_loaded_pallet):
		return
	_last_lbl = t
	if t == "":
		_loaded_pallet._refresh_label()
	else:
		_loaded_pallet.set_label_text(t)

# ─────────────────────────────────────────────────────────────────────────────
# Floating World Button  (like DE-filter push-out — sits above the pallet)
# ─────────────────────────────────────────────────────────────────────────────

## Called every physics frame while a pallet is loaded.
## Shows the button when the player needs to move couplers; hides it otherwise.
func _update_world_btn() -> void:
	# Auto kegging moves the couplers itself now (user 12-18) — no button to press.
	_hide_world_btn()

func _show_world_btn(lbl: String) -> void:
	if _world_btn != null and is_instance_valid(_world_btn):
		# Already visible — just update text and position
		_world_btn.text            = lbl
		_world_btn.global_position = global_position + Vector2(-100, -72)
		return

	_world_btn = Button.new()
	_world_btn.text = lbl
	_world_btn.custom_minimum_size = Vector2(200, 48)
	_world_btn.add_theme_font_size_override("font_size", 13)
	_world_btn.add_theme_color_override("font_color", Color(0.95, 0.95, 0.85))

	# Steel-blue brewery style (distinct from the green hose button)
	var sn := StyleBoxFlat.new()
	sn.bg_color = Color(0.10, 0.22, 0.35, 0.92)
	for c: String in ["corner_radius_top_left","corner_radius_top_right",
					   "corner_radius_bottom_left","corner_radius_bottom_right"]:
		sn.set(c, 6)
	for bw: String in ["border_width_top","border_width_bottom",
						"border_width_left","border_width_right"]:
		sn.set(bw, 2)
	sn.border_color = Color(0.35, 0.65, 0.90, 0.85)
	for mg: String in ["content_margin_left","content_margin_right"]:
		sn.set(mg, 12)
	for mg: String in ["content_margin_top","content_margin_bottom"]:
		sn.set(mg, 8)
	_world_btn.add_theme_stylebox_override("normal", sn)

	var sh := sn.duplicate() as StyleBoxFlat
	sh.bg_color    = Color(0.15, 0.32, 0.48, 0.95)
	sh.border_color = Color(0.45, 0.80, 1.00, 0.90)
	_world_btn.add_theme_stylebox_override("hover", sh)

	var sp := sn.duplicate() as StyleBoxFlat
	sp.bg_color = Color(0.20, 0.40, 0.55, 0.95)
	_world_btn.add_theme_stylebox_override("pressed", sp)

	_world_btn.pressed.connect(func() -> void:
		switch_couplers()
	)
	_world_btn.z_index = 10
	get_tree().current_scene.add_child(_world_btn)
	_world_btn.global_position = global_position + Vector2(-100, -72)


func _hide_world_btn() -> void:
	if _world_btn != null and is_instance_valid(_world_btn):
		_world_btn.queue_free()
	_world_btn = null


func _any_menu_open() -> bool:
	var ms := get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene := get_tree().current_scene
	if scene == null:
		return false
	for mn: String in ["KegStationMenu", "BrightTankMenu", "FermentorMenu",
			"BbtCipPopup", "CipPopup", "PackagingLineMenu", "BeerKegMenu",
			"HoseValvePicker", "BbtHoseValvePicker", "PartsConnectionMenu",
			"PartsBuilder3D", "ValveManagerPopup", "ComputerMenu"]:
		var node := scene.find_child(mn, true, false)
		if node != null and not node.is_queued_for_deletion():
			return true
	return false
