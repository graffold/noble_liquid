# vessel_move_manager.gd
# Autoload singleton that handles moving vessels with a ghost preview.
#
# Flow:
#   1. Player selects "Move Tank" from vessel menu
#   2. We hide the real vessel, show a translucent ghost that follows the mouse
#   3. Ghost turns red if it overlaps another vessel, green if valid
#   4. Click to place — updates position, flags the day as no-brew
#   5. Right-click or Escape to cancel — vessel stays in original position
#
# Also tracks moved_vessel_today flag to prevent brewing after a move.
extends Node

signal vessel_moved(vessel_node: Node2D)

## True if a NON-tank vessel (e.g. the brewhouse itself) was moved today — its
## plumbing is disturbed, so brewing is blocked for the day. Moving an individual
## FV/BBT no longer sets this; those lock only the moved tank (see below).
var moved_vessel_today: bool = false

## Stable keys ("fmt:3", "bbt:2") of the FV/BBT tanks moved today. A moved tank is
## "unsettled" and can't be filled until tomorrow, but every OTHER tank — and
## brewing itself — is unaffected. Keyed by tank_id (not instance) so the lock
## survives leaving and re-entering the brewery scene. Reset each new day.
var _tanks_moved_today: Dictionary = {}

## True if the Can Line was moved today. Prevents canning until tomorrow.
var can_line_moved_today: bool = false

## True if the Bottler was moved today. Prevents bottling until tomorrow.
var bottle_line_moved_today: bool = false

## True while a move is in progress (ghost is visible).
var is_moving: bool = false

## The vessel node being moved.
var _moving_vessel: Node2D = null

## Placement bounds for the current move (defaults to the brewery floor; the
## sour warehouse passes its own room bounds).
var _floor_bounds: Rect2 = FLOOR_BOUNDS

## Why the last placement check failed (shown on the move hint for debugging).
var _reject_reason: String = ""

## Original position (for cancel).
var _original_pos: Vector2 = Vector2.ZERO
## Facing before the move (RotatableFixture), restored on cancel.
var _original_facing: String = ""

## True while the current move requires the vessel to end up flush against an
## exterior wall (e.g. Outside Transfer Panel — it punches through to the Sour
## Warehouse on the other side, so it can't sit out in the open floor).
var _wall_only: bool = false

## Real wall inner-face lines in the shared brewery/taproom room (see main.tscn
## WallTop/WallLeft/WallBotL). Only the 3 true exterior walls — the brewery/
## taproom split partway across the room isn't a real wall.
const WALL_TOP_Y: float = 20.0
const WALL_LEFT_X: float = 20.0
const WALL_BOT_Y: float = 1200.0
const WALL_TOUCH_TOLERANCE: float = 30.0

## Invisible sizing rect kept so placement math still has a Visual-sized handle.
## The player sees the full-mesh clone on `_ghost_root`, not this box.
var _ghost: ColorRect = null

## How many visual nodes the current ghost cloned (0 = fell back to the box).
var _ghost_visual_count: int = 0

## Saved visibility / collision while the real equipment is hidden for a move.
var _hidden_canvas: Dictionary = {}
var _disabled_shapes: Array = []

## The ghost label.
var _ghost_label: Label = null

## Translucent preview of the keg loading zone on the tank's front side (only for
## vessels that have a `front_dir`, i.e. BBTs). Rotated with the R key.
var _front_ghost: ColorRect = null

## Canvas layer for the ghost hint text.
var _hint_layer: CanvasLayer = null
var _hint_label: Label = null
var _guides: PlacementGuides = null    # line-up lines + gap sizes (tanks only)

## Collision check margin (extra pixels around the vessel rect for spacing).
const PLACEMENT_MARGIN: float = 10.0
## Tanks may stand nearly shell to shell.
const TANK_MARGIN: float = 4.0

## Ceiling height (ft) — the master constraint on how tall a horizontal-tank stack
## can grow (diameter+leg per tank). Standard brewery ceiling per the sizing spec.
const CEILING_FT: float = 20.0

## Horizontal tanks snap-stack at most 3 high: Bottom / Middle / Top.
const MAX_HORIZONTAL_STACK: int = 3
## How close (px) the cursor must come to a stack's snap spot for the tank to click on.
const STACK_SNAP_CATCH_PX: float = 48.0
var _snap_target: FermentorTank = null   # the stack top the ghost is snapped onto (null = free)
var _snap_player: AudioStreamPlayer = null

## Brewery floor area — TANKS/vessels can be placed anywhere inside this rect.
## Must match the SiteGrid default brewery footprint: 11 cols × 12 rows of 100px
## cells = x[0,1100] y[0,1200], inset for the perimeter walls. The old width (950 →
## right edge 980) cut off the rightmost ~120px of real floor. The cold room notch
## (top-right) is excluded separately by the cold-box check.
const FLOOR_BOUNDS := Rect2(30, 30, 1055, 1150)

## Enlarged brewery floor after outward expansion (brewery_build sets this to the
## union of FLOOR_BOUNDS + every usable expansion bay). Empty ⇒ no expansion yet.
var brewery_bounds_override: Rect2 = Rect2()

## The effective brewery placement rect (override if expansion has grown it).
func brewery_bounds() -> Rect2:
	if brewery_bounds_override.size != Vector2.ZERO:
		return brewery_bounds_override
	# Prefer the ACTUAL brewery floor from the grid (matches the real floor + any
	# expansions), inset for the perimeter walls. Fall back to the hard-coded rect.
	var sg = get_node_or_null("/root/SiteGrid")
	if sg != null and sg.has_method("brewery_floor_bounds"):
		var gb: Rect2 = sg.brewery_floor_bounds()
		if gb.size.x > 1.0 and gb.size.y > 1.0:
			return gb.grow(-18.0)
	return FLOOR_BOUNDS

## Full interior room (brewery + taproom) — used for MOVABLE FIXTURES (crafting
## benches, scales, desk, sink…), which are cosmetic and may sit anywhere in the
## room, including the right side against the south wall. Inner wall faces:
## left x≈20, right x≈2000, top y≈20, bottom y≈1200 (see main.tscn Wall* nodes).
const ROOM_BOUNDS := Rect2(20, 20, 1980, 1180)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Reset flag on new day
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed"):
		tm.day_changed.connect(_on_new_day)

func _on_new_day(_day: int, _month: int, _year: int) -> void:
	moved_vessel_today      = false
	can_line_moved_today    = false
	bottle_line_moved_today = false
	_tanks_moved_today.clear()

# ─── Per-tank move lock ──────────────────────────────────────────────────
# Moving an FV/BBT disturbs it — it can't be FILLED until it settles tomorrow.
# (Moving is only ever allowed on an empty tank, so "can't be used" reduces to
# "can't be filled": knockout into a moved FV, or an FV→BBT transfer into a
# moved BBT.)

## Stable lock key for an FV/BBT, or "" if the vessel isn't a lockable tank.
static func tank_lock_key(vessel: Node) -> String:
	if vessel == null:
		return ""
	if vessel.is_in_group("fermentor_tanks") and "tank_id" in vessel:
		return "fmt:%d" % int(vessel.tank_id)
	if vessel.is_in_group("bright_tanks") and "tank_id" in vessel:
		return "bbt:%d" % int(vessel.tank_id)
	return ""

## True if this specific FV/BBT was moved today (unsettled — can't be filled).
func is_vessel_locked_today(vessel: Node) -> bool:
	var k: String = tank_lock_key(vessel)
	return k != "" and _tanks_moved_today.has(k)

## Flag an FV/BBT as moved-today. Returns true if it was a lockable tank (so the
## caller knows whether to fall back to the day-wide brew lock instead).
func _lock_moved_tank(vessel: Node) -> bool:
	var k: String = tank_lock_key(vessel)
	if k == "":
		return false
	_tanks_moved_today[k] = true
	return true

# ─── Public API ─────────────────────────────────────────────────────────

## Unplug header / parts from `vessel` (and any tanks stacked on it).
func _disconnect_plumbing(vessel: Node) -> void:
	var hr = load("res://scripts/brewing/header_router.gd")
	var cut := 0
	var seen: Dictionary = {}
	var cur: Node = vessel
	while cur != null and is_instance_valid(cur) and not seen.has(cur):
		seen[cur] = true
		cut += int(hr.disconnect_equipment(cur))
		cur = cur.stack_above() if cur.has_method("stack_above") else null
	if cut > 0:
		print("[VesselMoveManager] %s moved — %d plumbing link(s) disconnected." % [vessel.name, cut])
		var gm = get_node_or_null("/root/GameManager")
		if gm != null and gm.has_method("show_toast"):
			gm.show_toast("%s moved — its pipes are disconnected. Reconnect it in Plumbing." % \
				str(vessel.get_display_name() if vessel.has_method("get_display_name") else vessel.name), 4.0)

## Start moving a vessel. Called from the vessel's interaction menu.
## `wall_only` restricts placement to spots flush against an exterior wall.
func start_move(vessel: Node2D, bounds: Rect2 = Rect2(), wall_only: bool = false) -> void:
	if is_moving:
		return
	if vessel == null:
		return

	is_moving = true
	_moving_vessel = vessel
	_original_pos = vessel.global_position
	var of = vessel.get("facing")
	_original_facing = str(of) if of != null and vessel.has_method("set_facing") else ""
	_floor_bounds = bounds if bounds.size != Vector2.ZERO else brewery_bounds()
	_wall_only = wall_only

	# Unpause if needed (menu likely paused the game)
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("clear"):
		ms.clear()

	# Create the full-mesh ghost from the live visuals, THEN hide the real piece
	# so the clone still sees legs, ports, and art.
	_create_ghost(vessel)
	_set_vessel_visible(vessel, false)

	# Show hint
	_create_hint()

	# Grab E / A / clicks before the scene does (see _MoveCatcher).
	_catcher = _MoveCatcher.new()
	_catcher.name = "MoveInputCatcher"
	_catcher.vmm = self
	_catcher.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(_catcher)

	print("[VesselMoveManager] Started moving %s from %s" % [vessel.name, _original_pos])

## Cancel the current move — restore original position.
func cancel_move() -> void:
	if not is_moving:
		return

	_moving_vessel.global_position = _original_pos
	if _original_facing != "" and _moving_vessel.has_method("set_facing"):
		_moving_vessel.set_facing(_original_facing)   # undo any R-turns
	_set_vessel_visible(_moving_vessel, true)
	print("[VesselMoveManager] Move cancelled for %s" % _moving_vessel.name)
	_cleanup()

## Confirm placement at the ghost's current position.
func confirm_move(new_pos: Vector2) -> void:
	if not is_moving:
		return

	# Moving a plumbed tank DISCONNECTS it (user 11-25): the header / parts stay
	# where they were, the open end drains until the player reconnects it. A
	# stack base drags the tanks above along, so they come off too.
	if new_pos.distance_to(_original_pos) > 0.5:
		_disconnect_plumbing(_moving_vessel)

	# ── Drop-to-stack: a horizontal tank landing on a compatible stack top ──
	var stack_onto := _stack_target(new_pos)
	if stack_onto != null and _moving_vessel is FermentorTank:
		var mvt := _moving_vessel as FermentorTank
		_detach_from_stack(mvt)                 # leave any prior stack cleanly
		mvt.set_stack_below(stack_onto)
		_set_vessel_visible(mvt, true)
		stack_onto.stack_base().restack_from_base()   # positions mvt + collision
		_lock_moved_tank(mvt)   # this FV is unsettled today — brewing still allowed
		print("[VesselMoveManager] Stacked %s onto %s" % [mvt.name, stack_onto.name])
		vessel_moved.emit(mvt)
		_cleanup()
		return

	# ── Normal placement ──
	# A tank pulled OUT of a stack onto the floor pops off (and closes the gap).
	if _moving_vessel is FermentorTank and (_moving_vessel as FermentorTank).stack_below() != null:
		_detach_from_stack(_moving_vessel as FermentorTank)

	_moving_vessel.global_position = new_pos
	_set_vessel_visible(_moving_vessel, true)

	# Moving a stack BASE drags the whole stack along.
	if _moving_vessel is FermentorTank and (_moving_vessel as FermentorTank).stack_above() != null:
		(_moving_vessel as FermentorTank).restack_from_base()

	# Apply the correct daily penalty based on what was moved.
	if _moving_vessel.is_in_group("movable_fixtures"):
		# Movable fixtures (scales, desk, sink, staging) — purely cosmetic move,
		# no brewing penalty.
		print("[VesselMoveManager] Moved fixture %s — no penalty." % _moving_vessel.name)
	elif _moving_vessel.name == "KegsStorage":
		# Storage move — no penalty, canning/kegging still allowed today.
		print("[VesselMoveManager] Placed %s at %s — no penalty." % [_moving_vessel.name, new_pos])
	elif _moving_vessel.is_in_group("packaging_lines"):
		# Packaging line — block only that line type for the day.
		var lt = _moving_vessel.get("line_type_export")
		if lt == 0:   # CanningRun.LineType.CAN_LINE
			can_line_moved_today = true
			print("[VesselMoveManager] Can Line moved — no canning today.")
		elif lt == 1:  # CanningRun.LineType.BOTTLER
			bottle_line_moved_today = true
			print("[VesselMoveManager] Bottler moved — no bottling today.")
	elif _lock_moved_tank(_moving_vessel):
		# A single FV or BBT — lock ONLY that tank (it's unsettled and can't be
		# filled today). Brewing and every other tank stay available.
		print("[VesselMoveManager] Moved %s — that tank can't be filled today." % _moving_vessel.name)
	else:
		# Some other brewing vessel (e.g. the brewhouse itself) — its plumbing is
		# disturbed, so block brewing for the day.
		moved_vessel_today = true
		print("[VesselMoveManager] Placed %s at %s — no brewing today!" % [_moving_vessel.name, new_pos])

	vessel_moved.emit(_moving_vessel)
	_cleanup()

# ─── Input during move ──────────────────────────────────────────────────

## Catches move input BEFORE anything in the scene: added as the root's LAST child
## while a move runs (Godot hands _input to the last child first), so E / A places
## the ghost instead of flipping the taproom sign, opening a tap or a nearby tank.
class _MoveCatcher extends Node:
	var vmm: Node = null
	func _input(event: InputEvent) -> void:
		if vmm != null and is_instance_valid(vmm):
			vmm._input(event)

var _catcher: Node = null
var _ghost_root: Node2D = null   # the VesselGhost wrapper (by reference: a queued-free old one keeps the name)
var _last_event: InputEvent = null

func _input(event: InputEvent) -> void:
	if not is_moving:
		return
	if event == _last_event:
		return            # already handled through the catcher this frame
	_last_event = event

	# Update ghost position to follow mouse (in world coords)
	if event is InputEventMouseMotion:
		var world_pos := _screen_to_world(event.position)
		if _ghost:
			_update_ghost_position(world_pos)

	# Left click — try to place
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_try_place(_screen_to_world(event.position))
		get_viewport().set_input_as_handled()
		return

	# E / pad A / Enter — place at the ghost (user 12-08: on a controller the right
	# stick moves the ghost but nothing put it down; A just tried to interact).
	if (event.is_action_pressed("interact") or event.is_action_pressed("ui_accept")) and not event.is_echo():
		var gc = _ghost_root if _ghost_root != null and is_instance_valid(_ghost_root) else null
		if gc != null:
			_try_place((gc as Node2D).global_position)
		get_viewport().set_input_as_handled()
		return

	# R / pad Y — rotate the tank's front 90° clockwise (BBTs only). The front-zone ghost
	# swings to the new side so the player sees the facing before placing.
	if (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y):
		if _moving_vessel != null and _moving_vessel.has_method("rotate_front_cw"):
			_moving_vessel.rotate_front_cw()
			_refresh_ghost_size()
			_rebuild_ghost_visuals()
			_reposition_front_ghost()
			if _guides != null and is_instance_valid(_guides) and _ghost_root != null:
				_update_guides(_ghost_root.global_position, _snap_target != null)
			get_viewport().set_input_as_handled()

	# Right click or Escape — cancel
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		cancel_move()
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("ui_cancel"):
		cancel_move()
		get_viewport().set_input_as_handled()

## Place at `world_pos` if it's free; otherwise SAY why (the old silent red ghost
## read as "it won't put it down").
func _try_place(world_pos: Vector2) -> void:
	if _stack_target(world_pos) == null:
		world_pos = _settled(world_pos)
	if _is_placement_valid(world_pos):
		confirm_move(world_pos)
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("Can't put it here — %s." % _friendly_reason(), 2.5)

## The reject reason in plain words for the player.
func _friendly_reason() -> String:
	var r: String = _reject_reason
	if r.begins_with("overlaps '"):
		var nm := r.get_slice("'", 1)
		return "it's on top of the %s" % _nice_name(nm)
	if r.begins_with("off floor"):
		return "it runs past the wall / off the floor"
	if r.begins_with("in cold box"):
		return "that's inside the walk-in cooler"
	if r.begins_with("wall-only"):
		return "it has to sit flush against an outside wall"
	if r.begins_with("must sit on epoxy"):
		return "tanks need finished (epoxy) floor"
	return r if r != "" else "that spot is blocked"

func _nice_name(n: String) -> String:
	var map := {"Dishwasher": "glass sink", "GlassStorage": "glass storage", "BarCounter": "bar",
		"CanLine": "can line", "Bottler": "bottler", "BrewersDesk": "brewer's desk", "PartsSink": "parts sink"}
	if map.has(n):
		return map[n]
	var out := ""
	for i in n.length():
		var ch := n[i]
		if i > 0 and ch == ch.to_upper() and ch != ch.to_lower() and n[i - 1] == n[i - 1].to_lower():
			out += " "
		out += ch
	return out.to_lower()

# ─── Lining tanks up (user 12-28) ───────────────────────────────────────

func _is_tank(v) -> bool:
	return v is FermentorTank or v is BrightTank

## Floor rects of every other tank standing in the room.
func _other_tank_feet() -> Array:
	var out: Array = []
	for g in ["fermentor_tanks", "bright_tanks"]:
		for t in get_tree().get_nodes_in_group(g):
			if t == _moving_vessel or not is_instance_valid(t) or not (t as Node2D).is_visible_in_tree():
				continue
			if t is FermentorTank and ((t as FermentorTank).stack_below() != null \
					or (_moving_vessel is FermentorTank and t in (_moving_vessel as FermentorTank).stack_members())):
				continue                   # up in a rack, or coming along with us
			var r := _object_floor_rect(t)
			if r.size != Vector2.ZERO:
				out.append(r)
	return out

func _facing_of(v: Node) -> String:
	var f = v.get("facing")
	return str(f) if f != null else ""

## Lined up to within a hair of a glowing guide → sit exactly on it. Everywhere else
## the tank goes precisely where the player points.
func _settled(world_pos: Vector2) -> Vector2:
	if not _is_tank(_moving_vessel):
		return world_pos
	return world_pos + PlacementGuides.settle(_moving_feet_rect(world_pos), _other_tank_feet(), _facing_of(_moving_vessel))

func _update_guides(at: Vector2, snapped: bool) -> void:
	if not _is_tank(_moving_vessel) or _ghost_root == null or not is_instance_valid(_ghost_root):
		return
	if _guides == null or not is_instance_valid(_guides):
		_guides = PlacementGuides.new()
		_ghost_root.get_parent().add_child(_guides)
	_guides.visible = not snapped
	_guides.show_for(_moving_feet_rect(at), _facing_of(_moving_vessel), _other_tank_feet())

# ─── Ghost Preview ──────────────────────────────────────────────────────

## The ColorRect used to size the ghost / placement rect: a child named "Visual"
## if present, otherwise the first ColorRect child (fixtures use DeskVisual etc.).
func _find_visual(v: Node) -> ColorRect:
	var direct = v.get_node_or_null("Visual")
	if direct is ColorRect:
		return direct
	for c in v.get_children():
		if c is ColorRect:
			return c
	return null

# ─── Front-zone (keg loading zone) ghost ─────────────────────────────────
# Mirror keg_pallet_station: the zone's LONG axis runs along the tank edge, SHORT
# axis pokes away, so the preview shows the true wide/tall footprint per facing.
const _KEG_ZONE_LONG:  float = 120.0
const _KEG_ZONE_SHORT: float = 92.0
const _KEG_GAP:        float = 14.0

## Offset from a tank's centre to its keg loading zone, per facing. The zone always
## presents its SHORT side to the tank, so the poke distance is the same on any face.
func _front_offset_for(vessel: Node2D, dir: String) -> Vector2:
	var visual := _find_visual(vessel)
	var hw: float = (visual.size.x / 2.0 if visual else 30.0)
	var hh: float = (visual.size.y / 2.0 if visual else 40.0)
	var poke: float = _KEG_ZONE_SHORT * 0.5 + _KEG_GAP
	match dir:
		"north": return Vector2(0.0, -(hh + poke))
		"east":  return Vector2(hw + poke, 0.0)
		"west":  return Vector2(-(hw + poke), 0.0)
		_:       return Vector2(0.0, hh + poke)  # south / default

## Move + shape the front-zone preview to the tank's current facing (local to the
## ghost): wide when on south/north, tall when on east/west.
func _reposition_front_ghost() -> void:
	if _front_ghost == null or _moving_vessel == null:
		return
	var dir_v = _moving_vessel.get("front_dir")
	var dir: String = str(dir_v) if dir_v != null else "south"
	var horizontal := dir == "south" or dir == "north"
	var fsize := Vector2(_KEG_ZONE_LONG, _KEG_ZONE_SHORT) if horizontal \
		else Vector2(_KEG_ZONE_SHORT, _KEG_ZONE_LONG)
	_front_ghost.size = fsize
	_front_ghost.position = _front_offset_for(_moving_vessel, dir) - fsize * 0.5

func _create_ghost(vessel: Node2D) -> void:
	# Determine vessel size from its visual child
	var visual := _find_visual(vessel)
	if visual == null:
		push_warning("[VesselMoveManager] Vessel has no Visual child")
		cancel_move()
		return

	_ghost = ColorRect.new()
	_ghost.size = _vsize(visual)
	# Position offset matches the Visual's offset
	_ghost.position = _vpos(visual)
	_ghost.color = Color(0.3, 0.8, 0.3, 0.0)  # sizing handle only — full mesh is the preview
	_ghost.z_index = 100
	_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Ghost label showing vessel name
	_ghost_label = Label.new()
	_ghost_label.text = vessel.name
	_ghost_label.add_theme_font_size_override("font_size", 11)
	_ghost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ghost_label.position = Vector2(visual.position.x, visual.position.y + visual.size.y + 2)
	_ghost_label.size = Vector2(visual.size.x, 16)
	_ghost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Add ghost as a child of the scene root (not the vessel) so it moves freely
	var scene_root = get_tree().current_scene
	# We need a Node2D wrapper so the ghost transforms correctly
	var ghost_container := Node2D.new()
	ghost_container.name = "VesselGhost"
	ghost_container.z_index = 100
	ghost_container.global_position = _original_pos
	ghost_container.rotation = vessel.rotation
	ghost_container.scale = vessel.scale
	ghost_container.add_child(_ghost)
	ghost_container.add_child(_ghost_label)

	# Full tank / equipment mesh (legs, ports, art, child vessels) — not a bare box.
	_ghost_visual_count = EquipmentGhost.clone_visuals(vessel, ghost_container)
	if _ghost_visual_count <= 0:
		# Fallback so placement still has a visible preview if a piece has no art.
		_ghost.color = Color(0.3, 0.8, 0.3, 0.5)
	EquipmentGhost.tint(ghost_container, true)
	EquipmentGhost.disarm(ghost_container)

	# Keg-zone front preview — only for tanks that carry a front_dir (BBTs).
	if vessel.get("front_dir") != null:
		_front_ghost = ColorRect.new()
		_front_ghost.color = Color(0.30, 0.55, 0.30, 0.45)
		_front_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ghost_container.add_child(_front_ghost)
		_reposition_front_ghost()

	scene_root.add_child(ghost_container)
	_ghost_root = ghost_container

func _update_ghost_position(world_pos: Vector2) -> void:
	# Horizontal tank near a matching stack top: the ghost CLICKS onto that tank's
	# saddle spots (like a pallet snapping into place) instead of trailing the mouse.
	var snap_onto := _stack_target(world_pos)
	if snap_onto == null:
		world_pos = _settled(world_pos)
	var place_pos := world_pos if snap_onto == null else _stack_snap_pos(snap_onto)
	if _ghost_root != null and is_instance_valid(_ghost_root):
		_ghost_root.global_position = place_pos
		if snap_onto != _snap_target:
			_snap_target = snap_onto
			if snap_onto != null:
				_play_snap_click()

	_update_guides(place_pos, snap_onto != null)
	# Update color based on validity — tint the full mesh, not a footprint box.
	var valid := _is_placement_valid(world_pos)
	if _ghost_root != null and is_instance_valid(_ghost_root):
		EquipmentGhost.tint(_ghost_root, valid)
	if _ghost:
		if _ghost_visual_count <= 0:
			_ghost.color = Color(0.3, 0.8, 0.3, 0.5) if valid else Color(0.8, 0.2, 0.2, 0.5)
		else:
			_ghost.color = Color(0.3, 0.8, 0.3, 0.0)
	if valid:
		if _hint_label:
			_hint_label.text = "Click / E / A to place  •  Right-click / Esc / B to cancel"
			if _moving_vessel != null and _moving_vessel.has_method("rotate_front_cw"):
				_hint_label.text += _turn_hint()
			if snap_onto != null:
				_hint_label.text = "✓ Snapped onto %s — click / E / A to set it down  •  Right-click / Esc / B to cancel" \
					% snap_onto.get_display_name()
	else:
		if _hint_label:
			_hint_label.text = "Can't place: %s" % _reject_reason

func _turn_hint() -> String:
	return "  •  R / Y to turn it around" if _moving_vessel is FermentorTank else "  •  R / Y to rotate front"

func _create_hint() -> void:
	_hint_layer = CanvasLayer.new()
	_hint_layer.name = "MoveHint"
	_hint_layer.layer = 80
	get_tree().root.add_child(_hint_layer)

	_hint_label = Label.new()
	_hint_label.text = ("Click / E / A to place against a wall  •  Right-click / Esc / B to cancel"
		if _wall_only else "Click / E / A to place  •  Right-click / Esc / B to cancel")
	if _moving_vessel != null and _moving_vessel.has_method("rotate_front_cw"):
		_hint_label.text += _turn_hint()
	_hint_label.add_theme_font_size_override("font_size", 16)
	_hint_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.8))
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.anchor_left = 0.0
	_hint_label.anchor_right = 1.0
	_hint_label.anchor_top = 0.0
	_hint_label.offset_top = 10
	_hint_label.offset_bottom = 40
	_hint_layer.add_child(_hint_label)

# ─── Collision / Validity Checks ────────────────────────────────────────

func _is_placement_valid(world_pos: Vector2) -> bool:
	# Get vessel size
	if _moving_vessel == null:
		return false
	var visual := _find_visual(_moving_vessel)
	if visual == null:
		return false

	# Drop-to-stack: landing a horizontal tank on a compatible stack top is a valid
	# placement (it shares that tank's already-validated footprint).
	if _stack_target(world_pos) != null:
		return true

	var half_w: float = _vsize(visual).x / 2.0 + PLACEMENT_MARGIN
	var half_h: float = _vsize(visual).y / 2.0 + PLACEMENT_MARGIN
	var vessel_rect := Rect2(
		world_pos.x - half_w,
		world_pos.y - half_h,
		half_w * 2,
		half_h * 2
	)
	var margin := PLACEMENT_MARGIN
	# A tank takes the floor it STANDS on, not the tall body you see (user 12-28: rows
	# needed far too much space).
	if _is_tank(_moving_vessel):
		vessel_rect = _moving_feet_rect(world_pos).grow(margin)
	# Packaging lines reserve their pallet load / unload pads too, not just the machine.
	if _moving_vessel.has_method("reserved_rect"):
		var rr: Rect2 = _moving_vessel.reserved_rect()
		vessel_rect = Rect2(world_pos + rr.position, rr.size).grow(PLACEMENT_MARGIN)

	# Check floor bounds
	# The margin keeps things apart from EACH OTHER — not from the walls: a sink or
	# shelf may sit flush against a wall (user 12-08: they "wouldn't put down" there).
	if not _floor_bounds.encloses(vessel_rect.grow(-margin)):
		_reject_reason = "off floor: rect %s not inside bounds %s" % [str(vessel_rect), str(_floor_bounds)]
		return false

	# The cold box is its OWN room — brewhouse equipment can't be placed inside it
	# unless the piece opts in (via the "cold_box_ok" group / cold_box_allowed prop).
	var sg = get_node_or_null("/root/SiteGrid")
	if sg != null and not _is_cold_box_item(_moving_vessel):
		var cr: Array = sg.cold_rect
		if Rect2(cr[0], cr[1], cr[2], cr[3]).intersects(vessel_rect):
			_reject_reason = "in cold box %s" % str(Rect2(cr[0], cr[1], cr[2], cr[3]))
			return false

	# Wall-only fixtures (Outside Transfer Panel) must end up flush against
	# an exterior wall — it punches through to the Sour Warehouse.
	if _wall_only and not _touches_wall(vessel_rect):
		_reject_reason = "wall-only fixture not against a wall"
		return false

	# Brewing equipment (tanks + filters) must stand on FINISHED (epoxy) floor —
	# raw concrete expansion bays aren't valid until the player lays epoxy. Checked
	# over the FEET footprint (not the tall body), so a tank isn't rejected because
	# its body-visual overhangs a concrete cell it doesn't actually stand on.
	if sg != null and _requires_epoxy(_moving_vessel):
		if not RoofTank.is_hung(_moving_vessel) and not _footprint_on_epoxy(sg, _moving_feet_rect(world_pos)):
			_reject_reason = "must sit on epoxy floor"
			return false

	# Outdoor / roof tanks (400 BBL+) may only sit on a retrofitted tank roof.
	if sg != null and _is_outdoor_or_roof_vessel(_moving_vessel):
		if not sg.has_method("is_tank_roof_at") or not sg.is_tank_roof_at("brewery", vessel_rect.get_center()):
			_reject_reason = "needs a reinforced tank roof — use Build Mode > Reinforce Roof here first"
			return false

	# Check overlap with other vessels (FermentorTanks, BrightTanks, Vessels, filters, swing panels, etc.)
	var all_vessels: Array = []
	all_vessels.append_array(get_tree().get_nodes_in_group("fermentor_tanks"))
	all_vessels.append_array(get_tree().get_nodes_in_group("bright_tanks"))
	all_vessels.append_array(get_tree().get_nodes_in_group("swing_panels"))
	# Brewhouse vessels (mash/lauter/boil/whirl/holding) — via the "vessels" group so
	# it works whether the brewhouse is hand-placed or built by BrewhouseBuilder.
	all_vessels.append_array(get_tree().get_nodes_in_group("vessels"))
	# Packaging lines (bottler / can line) + movable fixtures — so a brewhouse can't
	# be dropped on top of them.
	all_vessels.append_array(get_tree().get_nodes_in_group("packaging_lines"))
	all_vessels.append_array(get_tree().get_nodes_in_group("movable_fixtures"))
	all_vessels.append_array(get_tree().get_nodes_in_group(CellarGear.SOLID_GROUP))
	# Filters (DE / cross-flow / centrifuge) — so a filter can't be dropped into
	# another piece of equipment, and nothing can be dropped onto a filter.
	all_vessels.append_array(get_tree().get_nodes_in_group("filters"))
	var scene_root = get_tree().current_scene
	if scene_root:
		var gs = scene_root.find_child("GrainScale", true, false)
		if gs:
			all_vessels.append(gs)
		# Taproom furniture: the bar counter + tables (a sink can't go on the bar).
		var bar = scene_root.get_node_or_null("World/Taproom/BarCounter")
		if bar:
			all_vessels.append(bar)
		all_vessels.append_array(get_tree().get_nodes_in_group("taproom_tables"))

	for other in all_vessels:
		if not is_instance_valid(other):
			continue
		if other == _moving_vessel:
			continue  # don't collide with ourselves
		if _moving_vessel != null and _moving_vessel.is_ancestor_of(other):
			continue  # moving a whole brewhouse — don't collide with its own vessels
		# Don't collide with the other tanks in our OWN stack (they share our footprint).
		if _moving_vessel is FermentorTank and other is FermentorTank \
				and other in (_moving_vessel as FermentorTank).stack_members():
			continue
		# Roof tanks only get in each other's way: the floor under them is free.
		var hung := RoofTank.is_hung(_moving_vessel)
		if hung and not RoofTank.is_hung(other):
			continue
		var other_rect := _object_floor_rect(other) if not hung else TankFloor.floor_rect(other)
		if other_rect.size == Vector2.ZERO:
			continue
		var mine := vessel_rect
		if _is_tank(_moving_vessel) and _is_tank(other):
			mine = vessel_rect.grow(TANK_MARGIN - margin)
		if mine.intersects(other_rect):
			_reject_reason = "overlaps '%s' (group) rect %s" % [str(other.name), str(other_rect)]
			return false

	_reject_reason = ""
	return true

## Equipment that must stand on epoxy floor: fermentors, bright tanks, and filters.
## (Movable cosmetic fixtures, packaging lines and the brewhouse are unaffected.)
func _requires_epoxy(vessel: Node) -> bool:
	if vessel == null:
		return false
	return vessel.is_in_group("fermentor_tanks") \
		or vessel.is_in_group("bright_tanks") \
		or vessel.is_in_group("filters")

func _is_outdoor_or_roof_vessel(vessel: Node) -> bool:
	if vessel == null:
		return false
	if not (vessel.is_in_group("fermentor_tanks") or vessel.is_in_group("bright_tanks")):
		return false
	var cap := int(vessel.get("capacity_bbl"))
	return TankFarm.is_outdoor_or_roof_tank(cap)

## The moving vessel's FEET footprint if it were placed at `world_pos` — its "Col"
## collision rect (where it actually stands), falling back to the Visual rect.
func _moving_feet_rect(world_pos: Vector2) -> Rect2:
	var col := _moving_vessel.get_node_or_null("Col") as CollisionShape2D
	if col != null and col.shape is RectangleShape2D:
		var sz: Vector2 = (col.shape as RectangleShape2D).size
		return Rect2(world_pos + col.position - sz * 0.5, sz)
	var vis := _find_visual(_moving_vessel)
	if vis != null:
		return Rect2(world_pos + vis.position, vis.size)
	return Rect2(world_pos, Vector2.ONE)

## True if the floor under the whole footprint is epoxy — original-room cells AND
## expansion squares (SiteGrid.is_epoxy_at). Samples the rect on a ≤25 px lattice
## (edges included); insets slightly so grazing the next (concrete) cell still passes.
func _footprint_on_epoxy(sg, feet_rect: Rect2) -> bool:
	var r := feet_rect.grow(-2.0)
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		r = feet_rect
	var nx: int = maxi(1, int(ceil(r.size.x / 25.0)))
	var ny: int = maxi(1, int(ceil(r.size.y / 25.0)))
	for iy in range(ny + 1):
		for ix in range(nx + 1):
			var p := r.position + Vector2(r.size.x * ix / nx, r.size.y * iy / ny)
			if not sg.is_epoxy_at("brewery", p):
				return false
	return true

## The FLOOR footprint an object occupies (for overlap checks) — its collision at
## the FEET, NOT its full body Visual. A tall tank's body-Visual centred on its
## origin sticks far up/down and false-overlaps things placed above or below it,
## even though their feet are clear. Prefer the "Col" collision; fall back to the
## Visual's true rect (position + size), then a point.
func _object_floor_rect(other: Node2D) -> Rect2:
	if other == null or RoofTank.is_hung(other):      # (a roof tank takes no floor)
		return Rect2()
	# Packaging lines: machine + pallet pads — nothing may be dropped on a pad.
	if other.has_method("reserved_rect"):
		var rr: Rect2 = other.reserved_rect()
		return Rect2(other.global_position + rr.position, rr.size)
	var col := other.get_node_or_null("Col") as CollisionShape2D
	if col != null and col.shape is RectangleShape2D:
		var sz: Vector2 = (col.shape as RectangleShape2D).size
		return _world_rect(other, Rect2(col.position - sz * 0.5, sz))
	var vis := other.get_node_or_null("Visual") as ColorRect
	if vis != null and vis.size.x > 1.0 and vis.size.y > 1.0:
		return _world_rect(other, Rect2(vis.position, vis.size))
	return Rect2()

## A rect in `n`'s local space → its world AABB. Taproom things sit in the TURNED
## World/Taproom (90°), so their footprints read sideways in the world.
func _world_rect(n: Node2D, local: Rect2) -> Rect2:
	if absf(sin(n.global_rotation)) < 0.01 and absf(cos(n.global_rotation) - 1.0) < 0.01:
		return Rect2(n.global_position + local.position, local.size)
	return Transform2D(n.global_rotation, n.global_position) * local

## Equipment may sit in the cold box only if it opts in — via the "cold_box_ok"
## group or a truthy `cold_box_allowed` property (nothing does yet, so the cold box
## stays equipment-free). Keep this in sync with brewery_build._is_cold_box_item.
func _is_cold_box_item(node) -> bool:
	if node == null:
		return false
	if node.is_in_group("cold_box_ok"):
		return true
	var v = node.get("cold_box_allowed")
	return v != null and bool(v)

## True if any edge of `rect` sits within tolerance of a real exterior wall
## (top, left, or bottom — the brewery/taproom divide isn't a real wall).
func _touches_wall(rect: Rect2) -> bool:
	if absf(rect.position.y - WALL_TOP_Y) <= WALL_TOUCH_TOLERANCE:
		return true
	if absf(rect.position.x - WALL_LEFT_X) <= WALL_TOUCH_TOLERANCE:
		return true
	if absf(rect.end.y - WALL_BOT_Y) <= WALL_TOUCH_TOLERANCE:
		return true
	return false

# ─── Horizontal-tank stacking ────────────────────────────────────────────────

## If the moving vessel is a horizontal tank being dropped over a COMPATIBLE tank
## that is the top of its stack (and the stack has ceiling room), return that tank
## — the drop should stack rather than collide. Otherwise null.
func _stack_target(world_pos: Vector2) -> FermentorTank:
	var mv := _moving_vessel as FermentorTank
	if mv == null or not mv.is_horizontal():
		return null
	if mv.stack_above() != null:
		return null                        # can't stack a tank that has tanks on it
	var best: FermentorTank = null
	var best_d: float = INF
	for t in get_tree().get_nodes_in_group("fermentor_tanks"):
		if not (t is FermentorTank):
			continue
		var ft := t as FermentorTank
		if ft == mv or not ft.is_horizontal():
			continue
		if ft.stack_above() != null:
			continue                       # only stack onto the TOP tank
		if ft in mv.stack_members():
			continue                       # don't stack onto our own stack
		# Same model (length + diameter) so the rack lines up cleanly.
		if not is_equal_approx(ft.footprint_tiles, mv.footprint_tiles):
			continue
		if not is_equal_approx(ft.height_ft, mv.height_ft):
			continue
		# Catch area: over this tank's body, over the spot it would snap to (one tank
		# up), or near that spot — so the ghost grabs on like a pallet, not pixel-hunting.
		var vis := ft.get_node_or_null("Visual") as ColorRect
		if vis == null:
			continue
		var snap_pos := _stack_snap_pos(ft)
		var rect := Rect2(ft.global_position + vis.position, vis.size)
		var above_rect := Rect2(rect.position + (snap_pos - ft.global_position), rect.size)
		var d := world_pos.distance_to(snap_pos)
		if not (rect.has_point(world_pos) or above_rect.has_point(world_pos)
				or d <= STACK_SNAP_CATCH_PX):
			continue
		# Stack cap: Bottom / Middle / Top only (and still respect ceiling height).
		var new_count: int = ft.stack_members().size() + 1
		if new_count > MAX_HORIZONTAL_STACK:
			continue
		if float(new_count) * (mv.height_ft + 1.0) > CEILING_FT:
			continue
		if d < best_d:                     # several stacks in reach → the nearest wins
			best_d = d
			best = ft
	return best

## Where the moving horizontal tank sits when it snaps onto `top`: straight above
## it, one tank-height up, so its saddle feet land on top's saddle spots. The same
## spot restack_from_base() puts it at once it is set down.
func _stack_snap_pos(top: FermentorTank) -> Vector2:
	var mv := _moving_vessel as FermentorTank
	var pitch: float = mv.stack_pitch_px() if mv != null else top.stack_pitch_px()
	return top.global_position - Vector2(0, pitch)

## The "click" when a tank seats onto a stack: the ghost pops a touch bigger and
## settles, with a short metal clunk.
func _play_snap_click() -> void:
	if _ghost_root != null and is_instance_valid(_ghost_root):
		var base_scale: Vector2 = _moving_vessel.scale if _moving_vessel != null else Vector2.ONE
		_ghost_root.scale = base_scale * 1.06
		var tw := _ghost_root.create_tween()
		tw.tween_property(_ghost_root, "scale", base_scale, 0.12) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _snap_player == null or not is_instance_valid(_snap_player):
		_snap_player = AudioStreamPlayer.new()
		_snap_player.stream = _make_clunk()
		_snap_player.volume_db = -8.0
		add_child(_snap_player)
	_snap_player.play()

## A 70 ms stainless "clunk", made in code so it needs no sound file.
static func _make_clunk() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.07)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in n:
		var t := float(i) / float(rate)
		var env := exp(-t * 60.0)
		var s := (sin(TAU * 190.0 * t) * 0.7 + sin(TAU * 1250.0 * t) * 0.2
			+ rng.randf_range(-1.0, 1.0) * 0.25 * exp(-t * 400.0)) * env
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 26000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav

## Detach `t` from its stack (it becomes a free floor tank) and close the gap: the
## tank that was above it re-seats on t's former neighbour below, and the remaining
## stack re-lays-out. No-op if t isn't stacked.
func _detach_from_stack(t: FermentorTank) -> void:
	var above := t.stack_above()
	var below := t.stack_below()
	if above == null and below == null:
		return
	if above != null:
		if below != null:
			above.set_stack_below(below)
		else:
			above.clear_stack_below()
	t.clear_stack_below()
	var col := t.get_node_or_null("Col") as CollisionShape2D
	if col:
		col.disabled = false
	t.z_index = 0
	if above != null:
		above.stack_base().restack_from_base()

# ─── Helpers ────────────────────────────────────────────────────────────

func _screen_to_world(screen_pos: Vector2) -> Vector2:
	# Convert screen/viewport position to world coordinates
	var canvas_transform = get_tree().current_scene.get_viewport().get_canvas_transform()
	return canvas_transform.affine_inverse() * screen_pos

func _set_vessel_visible(vessel: Node2D, vis: bool) -> void:
	# Hide/show the whole piece (sprites, legs, ports, child vessels) and disable
	# collision so the picked-up equipment vanishes and doesn't block placement.
	if vessel == null:
		return
	if not vis:
		_hidden_canvas.clear()
		_disabled_shapes.clear()
		_hide_equipment_tree(vessel)
		return
	for id in _hidden_canvas.keys():
		var node = instance_from_id(int(id))
		if node is CanvasItem and is_instance_valid(node):
			(node as CanvasItem).visible = bool(_hidden_canvas[id])
	for shape in _disabled_shapes:
		if shape is CollisionShape2D and is_instance_valid(shape):
			(shape as CollisionShape2D).disabled = false
	_hidden_canvas.clear()
	_disabled_shapes.clear()

func _hide_equipment_tree(node: Node) -> void:
	if node == null:
		return
	if node is CollisionShape2D:
		var col := node as CollisionShape2D
		if not col.disabled:
			col.disabled = true
			_disabled_shapes.append(col)
	if node is CanvasItem and node != _ghost_root:
		var ci := node as CanvasItem
		_hidden_canvas[ci.get_instance_id()] = ci.visible
		ci.visible = false
	for c in node.get_children():
		_hide_equipment_tree(c)

func _cleanup() -> void:
	is_moving = false
	if _catcher != null and is_instance_valid(_catcher):
		_catcher.queue_free()
	_catcher = null
	_last_event = null
	_wall_only = false
	_snap_target = null
	# Remove ghost
	if _ghost_root != null and is_instance_valid(_ghost_root):
		_ghost_root.queue_free()
	_ghost_root = null
	if _guides != null and is_instance_valid(_guides):
		_guides.queue_free()
	_guides = null
	_ghost = null
	_ghost_label = null
	_front_ghost = null
	_ghost_visual_count = 0
	_hidden_canvas.clear()
	_disabled_shapes.clear()
	# Remove hint
	if _hint_layer and is_instance_valid(_hint_layer):
		_hint_layer.queue_free()
	_hint_layer = null
	_hint_label = null
	_moving_vessel = null

# ─── Vessel Size Validation ─────────────────────────────────────────────

## Check if a vessel capacity is valid for the current brewhouse.
## Rule: FV/BBT capacity cannot exceed 4x the brewhouse size.
static func is_vessel_size_valid(capacity_bbl: float, brewhouse_bbl: int) -> bool:
	return capacity_bbl <= brewhouse_bbl * 4

## Get the max vessel size allowed for the current brewhouse.
static func max_vessel_bbl(brewhouse_bbl: int) -> int:
	return brewhouse_bbl * 4

## After an R-turn the footprint may have swapped (rotatable fixtures) — resize the
## ghost to the fixture's current footprint rect.
func _refresh_ghost_size() -> void:
	if _ghost == null or _moving_vessel == null:
		return
	var visual := _find_visual(_moving_vessel)
	if visual == null:
		return
	_ghost.size = _vsize(visual)
	_ghost.position = _vpos(visual)
	if _ghost_label:
		_ghost_label.position = Vector2(visual.position.x, visual.position.y + visual.size.y + 2)
		_ghost_label.size = Vector2(visual.size.x, 16)
	if _ghost_root != null and is_instance_valid(_ghost_root) and _moving_vessel != null:
		_ghost_root.rotation = _moving_vessel.rotation
		_ghost_root.scale = _moving_vessel.scale

## Rebuild the cloned mesh after a rotate so orientation stays exact.
func _rebuild_ghost_visuals() -> void:
	if _ghost_root == null or not is_instance_valid(_ghost_root) or _moving_vessel == null:
		return
	var keep: Array = []
	for c in _ghost_root.get_children():
		if c == _ghost or c == _ghost_label or c == _front_ghost:
			keep.append(c)
		else:
			_ghost_root.remove_child(c)
			c.free()
	# The real piece is hidden while moving — flash it visible just long enough
	# to clone the current orientation, then hide it again.
	_set_vessel_visible(_moving_vessel, true)
	_ghost_visual_count = EquipmentGhost.clone_visuals(_moving_vessel, _ghost_root)
	_set_vessel_visible(_moving_vessel, false)
	EquipmentGhost.tint(_ghost_root, true)
	EquipmentGhost.disarm(_ghost_root)

## World-axis size / offset of a Visual rect. Taproom fixtures sit in the TURNED
## World/Taproom (TaproomView, 90°), so their footprint reads sideways in the world.
func _quarter_turned(visual: Control) -> bool:
	var p := visual.get_parent() as Node2D
	return p != null and absf(sin(p.global_rotation)) > 0.5

func _vsize(visual: Control) -> Vector2:
	return Vector2(visual.size.y, visual.size.x) if _quarter_turned(visual) else visual.size

func _vpos(visual: Control) -> Vector2:
	if not _quarter_turned(visual):
		return visual.position
	var p := visual.get_parent() as Node2D
	var r: Rect2 = Transform2D(p.global_rotation, Vector2.ZERO) * Rect2(visual.position, visual.size)
	return r.position
