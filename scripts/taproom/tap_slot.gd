# tap_slot.gd
#
# Attach to an Area2D placed directly beneath a tap handle in the taproom.
# When the player drops a keg here, it auto-connects to this tap.
#
# HOW TO SET UP IN GODOT:
#   1. Inside your TapHandle node, add a child Area2D. Name it "TapSlot".
#   2. Attach this script to it.
#   3. Add a CollisionShape2D child (RectangleShape2D ~32x24px — keg footprint).
#   4. Add a Sprite2D or ColorRect child named "SlotVisual" (optional highlight).
#   5. This node emits "keg_connected" and "keg_removed" signals, which
#      tap_handle_taproom.gd (the parent) listens to.
#
# PLAYER FLOW:
#   - Player picks up a keg from cold storage (see keg_item.gd).
#   - Player walks to this tap and presses [E].
#   - If they're carrying a keg and are near this slot, the keg snaps in.
#   - Tapping the slot again with no keg does nothing.
#   - To remove: player presses [E] while slot is filled and not actively pouring.

extends Area2D

## Emitted when a keg is successfully connected to this slot.
signal keg_connected(keg: Node)
## Emitted when the connected keg is removed.
signal keg_removed()

## The keg node currently connected, or null if empty.
var connected_keg: Node = null

## True while a pour is in progress (blocks keg removal).
var is_pouring: bool = false

## Visual hint for empty / filled state.
@onready var slot_visual: Node = get_node_or_null("SlotVisual")

var _player_nearby: bool = false
var _player_node:   Node  = null

func _ready() -> void:
	# Join the "tap_slot" group so kegs can find this slot to snap onto — BOTH the
	# putdown-snap (BeerKeg._try_snap_to_tap) and, crucially, the load-time re-snap
	# (SaveSystem._restore_kegs). Without this the group was empty, so an on-tap
	# keg loaded with is_on_tap=true but never re-connected to a slot → the tap
	# read "empty" after a save/reload even though the keg still had its beer.
	add_to_group("tap_slot")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_refresh_visual()

# NOTE: the slot no longer handles [E]/(A) itself. The parent TapHandle's _input
# does connect / pour / swap / pull. The slot used to ALSO react, and because a
# child gets input before its parent, standing dead-centre in front of a tap
# (where the back-bar slot sits, inside the pour zone) meant one press pulled the
# keg off here and the TapHandle immediately re-connected it — so nothing seemed
# to happen and you could only pour from the side. Keep this a no-op.
func _input(_event: InputEvent) -> void:
	pass

# ── Public API (called by tap_handle_taproom.gd via its InteractZone) ────────

## Connect a keg that the player is carrying. Player node passed explicitly.
## This is the primary connection path — driven by tap_handle_taproom._input().
func connect_keg_from_player(player: Node) -> bool:
	if connected_keg != null:
		return false   # already occupied
	# Support both keg_item (uses meta) and BeerKeg (uses .carried_keg property)
	var keg: Node = null
	if player.has_meta("carried_keg"):
		keg = player.get_meta("carried_keg")
	elif player.get("carried_keg") != null:
		keg = player.get("carried_keg")
	if keg == null:
		return false   # player not carrying anything
	_player_node = player
	_connect_keg(keg)
	return true

## Snap a keg that is ALREADY on the floor (not carried) onto this tap.
## Used by BeerKeg.putdown() in the brewery — same flow as the keg coupler.
func snap_loose_keg(keg: Node) -> bool:
	if connected_keg != null or keg == null:
		return false
	_player_node = null   # no player hand-off; the keg is already down
	_connect_keg(keg)
	return true

## Walk-in container bays (PatioKegBays): pour from a keg that STAYS where it is — in
## its bay, on its pallet. No move, no pallet detach, no is_on_tap (so it can still be
## picked up, and save/load leaves it on its pallet; the bay re-feeds it on load).
func feed_from_bay(keg: Node) -> void:
	if keg == null:
		return
	connected_keg = keg
	_player_node = null
	_refresh_visual()
	keg_connected.emit(keg)
	var tap := get_parent()
	if tap and tap.has_method("on_keg_connected_direct"):
		tap.on_keg_connected_direct(keg)

## Let go of a bay keg (it left the bay, or the next keg takes over).
func release_bay_keg() -> void:
	if connected_keg == null:
		return
	connected_keg = null
	_refresh_visual()
	keg_removed.emit()
	var tap := get_parent()
	if tap and tap.has_method("on_keg_removed_direct"):
		tap.on_keg_removed_direct()

## Disconnect the keg and give it back to player. Returns true on success.
func remove_keg_to_player(player: Node) -> bool:
	if connected_keg == null or is_pouring:
		return false
	_player_node = player
	_remove_keg()
	return true

## Pop the connected keg OFF onto the floor beside the tap — no player hand-off.
## Used to SWAP: when the player is carrying a fresh keg up to a tap that still
## holds a kicked (empty) keg, the empty one drops next to the tap to deal with
## later (carry off / clean), freeing the slot for the new keg. Returns the keg.
func eject_keg_to_floor() -> Node:
	if connected_keg == null or is_pouring:
		return null
	var keg = connected_keg
	connected_keg = null
	if keg.has_method("detach_from_tap_handle"):
		keg.detach_from_tap_handle()
	elif keg.has_method("set_slotted"):
		keg.set_slotted(false)
	if keg.has_method("set_on_tap"):
		keg.set_on_tap(false)
	# Back-wall taps: the kicked keg comes out of the cooler into the staff lane.
	var out_off := Vector2(0, 66) if get_parent().get("back_bar") == true else Vector2(-44, 34)
	keg.global_position = get_parent().global_position + out_off
	_refresh_visual()
	keg_removed.emit()
	var tap = get_parent()
	if tap and tap.has_method("on_keg_removed_direct"):
		tap.on_keg_removed_direct()
	return keg

# ── Connect ──────────────────────────────────────────────────────────────────

func _connect_keg(keg: Node) -> void:
	connected_keg = keg

	# BeerKeg (brewery) follows the player via its own _physics_process while
	# is_being_carried — call putdown() to stop that and re-enable its collision.
	# (keg_item / taproom kegs don't have putdown and don't need this.)
	if keg.has_method("putdown") and keg.get("is_being_carried") == true:
		keg.putdown()

	# Re-parent the keg OUT of the player's hands and into the scene ourselves.
	# (We must NOT call player.drop_keg() — that repositions the keg to the
	#  player's feet, yanking it back off the tap.)
	var scene_root := get_tree().current_scene
	var keg_parent := keg.get_parent()
	if keg_parent != null and keg_parent != scene_root:
		keg_parent.remove_child(keg)
		scene_root.add_child(keg)

	# Snap keg into THIS loading zone (the small Area2D left of the tap).
	keg.global_position = global_position

	# Lock keg in place — use tap-specific attach so the sprite stays visible on bar.
	if keg.has_method("attach_to_tap_handle"):
		keg.attach_to_tap_handle()
	elif keg.has_method("set_slotted"):
		keg.set_slotted(true)

	# BeerKeg: flag it on-tap so the VesselInteractionManager stops grabbing it.
	if keg.has_method("set_on_tap"):
		keg.set_on_tap(true)

	# A keg on a tap is no longer pallet cargo. Detach it from the pallet system
	# so the keg-storage manager can't pull it back to its home pallet across a
	# save/load (which was leaving the tap reading empty afterward). Clearing
	# home_pallet also makes the keg save with on_home_pallet=false, so load keeps
	# it pinned at the tap's saved position instead of snapping it to the pallet.
	# (keg_item taproom kegs have no home_pallet — these gets are null, so skipped.)
	if keg.get("home_pallet") != null:
		var hp = keg.get("home_pallet")
		if is_instance_valid(hp) and hp.get("cargo_nodes") is Array:
			(hp.cargo_nodes as Array).erase(keg)
		keg.set("home_pallet", null)
		keg.set("pallet_offset", Vector2.ZERO)
	if keg.has_meta("on_pallet"):
		keg.set_meta("on_pallet", false)

	# Clear the player's carry state directly — WITHOUT drop_keg (see note above).
	if _player_node:
		if _player_node.has_meta("carried_keg"):
			_player_node.remove_meta("carried_keg")
		_player_node.set("carried_keg", null)
		_player_node.set("is_carrying_keg", false)
		_player_node.set("speed_modifier", 1.0)

	_refresh_visual()
	keg_connected.emit(keg)

	# Recolor the tap handle DIRECTLY (don't rely only on the signal — that was
	# silently not updating the handle color). get_parent() is the TapHandle.
	var tap := get_parent()
	if tap and tap.has_method("on_keg_connected_direct"):
		tap.on_keg_connected_direct(keg)

	print("[TapSlot] Keg connected: %s" % (keg.get("beer_name") if keg.get("beer_name") != null else "?"))

# ── Remove ───────────────────────────────────────────────────────────────────

func _remove_keg() -> void:
	if connected_keg == null:
		return
	var keg = connected_keg
	connected_keg = null

	# Unlock keg from tap
	if keg.has_method("detach_from_tap_handle"):
		keg.detach_from_tap_handle()
	elif keg.has_method("set_slotted"):
		keg.set_slotted(false)
	if keg.has_method("set_on_tap"):
		keg.set_on_tap(false)

	# Give the keg back to the player to carry
	if _player_node and _player_node.has_method("pick_up_keg"):
		_player_node.pick_up_keg(keg)
	else:
		keg.global_position = get_parent().global_position + Vector2(-44, 15)

	_refresh_visual()
	keg_removed.emit()

	# Clear the tap handle color directly too (matches the connect path).
	var tap := get_parent()
	if tap and tap.has_method("on_keg_removed_direct"):
		tap.on_keg_removed_direct()

	print("[TapSlot] Keg removed.")

# ── Helpers ──────────────────────────────────────────────────────────────────

## Pints in one ounce — BeerKeg tracks pints, keg_item tracks oz.
const OZ_PER_PINT: float = 16.0

## Returns true if there is beer available to pour.
## Handles keg_item (current_volume_oz) AND BeerKeg (pints_in_keg).
func has_beer() -> bool:
	if connected_keg == null:
		return false
	if connected_keg.get("current_volume_oz") != null:
		return connected_keg.current_volume_oz > 0.0
	if connected_keg.get("pints_in_keg") != null:
		return connected_keg.pints_in_keg > 0.0
	return false

## Returns the beer name of the connected keg, or "" if empty.
## keg_item uses beer_name; BeerKeg stores it in batch_data.recipe_name.
func get_beer_name() -> String:
	if connected_keg == null:
		return ""
	if connected_keg.get("beer_name") != null and str(connected_keg.beer_name) != "":
		return connected_keg.beer_name
	var bd = connected_keg.get("batch_data")
	if bd is Dictionary and bd.has("recipe_name"):
		return str(bd["recipe_name"])
	return "Unknown"

## Draws a pint from the keg. Returns true on success.
## keg_item.draw_oz works in oz; BeerKeg works in pints_in_keg.
func draw_beer(oz: float) -> bool:
	if connected_keg == null:
		return false
	# keg_item path (oz-based)
	if connected_keg.has_method("draw_oz"):
		return connected_keg.draw_oz(oz)
	if connected_keg.get("current_volume_oz") != null:
		if connected_keg.current_volume_oz < oz:
			return false
		connected_keg.current_volume_oz -= oz
		return true
	# BeerKeg path (pints-based)
	if connected_keg.get("pints_in_keg") != null:
		var pints_needed: float = oz / OZ_PER_PINT
		if connected_keg.pints_in_keg < pints_needed:
			return false
		connected_keg.pints_in_keg -= pints_needed
		return true
	return false

## Beer left in the connected keg, in ounces (BeerKeg is pints, keg_item is oz).
func get_remaining_oz() -> float:
	if connected_keg == null:
		return 0.0
	if connected_keg.get("current_volume_oz") != null:
		return float(connected_keg.current_volume_oz)
	if connected_keg.get("pints_in_keg") != null:
		return float(connected_keg.pints_in_keg) * OZ_PER_PINT
	return 0.0

## Total capacity of the connected keg in ounces — differs by size (1/6 BBL ≈ 661
## oz / ~41 pints, 1/2 BBL ≈ 1984 oz / 124 pints). Handles BeerKeg (pints→oz) and
## the legacy keg_item (total_volume_oz). 0.0 if unknown.
func get_capacity_oz() -> float:
	if connected_keg == null:
		return 0.0
	if connected_keg.has_method("get_capacity_pints"):
		return float(connected_keg.get_capacity_pints()) * OZ_PER_PINT
	if connected_keg.get("total_volume_oz") != null:
		return float(connected_keg.total_volume_oz)
	return 0.0

func _refresh_visual() -> void:
	if slot_visual == null:
		return
	if slot_visual is ColorRect:
		slot_visual.color = Color(0.3, 0.7, 0.3, 0.5) if connected_keg != null else Color(0.5, 0.5, 0.5, 0.3)

# ── Proximity ────────────────────────────────────────────────────────────────

func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = true
		_player_node   = body

func _on_body_exited(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = false
		_player_node   = null
