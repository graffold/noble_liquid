# vessel_interaction_manager.gd
# Autoload singleton that centralises E-key vessel interactions.
#
# Problem it solves:
#   When tanks sit next to each other their oversized proximity areas
#   overlap.  Every interaction script has its own _input() handler
#   and whichever fires first (based on scene-tree order, NOT distance)
#   wins the E-key press — so FV4 opens instead of FV3.
#
# Solution:
#   1. Each interaction script *registers* itself when the player
#      enters its area, and *unregisters* when the player leaves.
#   2. This manager listens for the "interact" action in _input().
#   3. It picks the CLOSEST registered vessel (by player ↔ tank center).
#   4. If two or more vessels are within a "too-close-to-tell" threshold
#      it shows a quick picker popup instead of guessing.
#
# Interaction scripts keep their click handling (mouse clicks are
# positional, so they don't have the same ambiguity problem).
extends Node

## Distance (px) within which two vessels are "too close to call" and
## we show the picker instead of auto-selecting.
const AMBIGUITY_THRESHOLD: float = 30.0

## If the player is within this many px of a vessel's EDGE, they're "touching"
## it. Touching exactly one vessel wins outright — no picker.
const TOUCH_DIST: float = 16.0

## For a registered vessel with no testable Area2D: max edge distance (px) at
## which A/E still reaches it.
const FALLBACK_REACH: float = 120.0

## Vessels currently in range of the player.
## Each entry: { "node": <InteractionScript>, "owner": <Tank/Filter node>, "label": String }
var _nearby: Array[Dictionary] = []

## True while the picker popup is open (prevents re-entry).
var _picker_open: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

# ─── Registration API ──────────────────────────────────────────────────

## Call from an interaction script's body_entered callback.
## `interaction_node` — the interaction script (FermentorInteraction, etc.)
## `owner_node`       — the actual tank / filter / keg node (for position)
## `display_label`    — human-readable name, e.g. "Fermentor #3"
func register(interaction_node: Node, owner_node: Node2D, display_label: String) -> void:
	# Avoid duplicates
	for entry in _nearby:
		if entry["node"] == interaction_node:
			return
	_nearby.append({
		"node": interaction_node,
		"owner": owner_node,
		"label": display_label,
	})

## Call from an interaction script's body_exited callback.
## The interaction scripts fire register/unregister for ANY CharacterBody2D —
## NPCs included — so an NPC leaving must not drop a vessel the player is still
## standing at (and an NPC entering mustn't make a far-off vessel answer A/E;
## see _player_in_reach, checked at press time).
func unregister(interaction_node: Node) -> void:
	var player := _find_player()
	for i in range(_nearby.size() - 1, -1, -1):
		if _nearby[i]["node"] == interaction_node:
			if player != null and _player_in_reach(_nearby[i], player) == 1:
				continue   # someone else left; the player is still here
			_nearby.remove_at(i)

## Returns true if this node is currently registered in the nearby list.
func is_registered(interaction_node: Node) -> bool:
	for entry in _nearby:
		if entry["node"] == interaction_node:
			return true
	return false

# ─── E-key handling ────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("interact"):
		return
	# When the player is in the forklift, let the forklift handle E itself.
	# VIM must NOT consume the event here or player_mover._unhandled_input never fires.
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and mover.is_in_forklift():
		return
	if _picker_open:
		return
	# Placing a moved fixture: E / A puts it down (VesselMoveManager) — never a menu.
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm and bool(vmm.get("is_moving")):
		return
	# Walking the CIP pump cart → E always PARKS it (never a nearby tank's menu).
	for cart in get_tree().get_nodes_in_group("cip_pump"):
		if cart.has_method("is_pushed") and cart.is_pushed():
			cart.stop_push()
			var gm = get_node_or_null("/root/GameManager")
			if gm and gm.has_method("show_toast"):
				gm.show_toast("Parked the CIP pump.", 2.0)
			get_viewport().set_input_as_handled()
			return
	# Standing right at a butterfly valve / drain → A / E flips it, no menu or
	# valve screen (user 11-30). Y still opens the part's full action menu.
	if _toggle_valve_underfoot():
		get_viewport().set_input_as_handled()
		return
	# Don't intercept if a menu is already open
	if _any_menu_open():
		return
	# Don't intercept during a hose drag — E-key is used to attach hoses
	if _find_active_hose_drag() != null:
		return

	# Clean stale entries (nodes freed since registration)
	_prune_invalid()
	# Beer cases (user 12-17): grab one off a case pallet / set the carried one
	# down. Nothing else here → the case action answers E.
	var case_d: float = _case_edge_dist()
	if _nearby.is_empty():
		if case_d < INF and _do_case_action():
			get_viewport().set_input_as_handled()
		return

	# Sort by distance to player
	var player := _find_player()
	if player == null:
		return

	var player_pos: Vector2 = player.global_position

	# Build sorted list of (distance, entry)
	var ranked: Array = []
	for entry in _nearby:
		var owner_node = entry["owner"]
		if not is_instance_valid(owner_node):
			continue
		# Registered by an NPC walking past, not the player → not a candidate.
		var reach := _player_in_reach(entry, player)
		if reach == 0:
			continue
		if reach == -1 and _edge_dist(owner_node, player_pos) > FALLBACK_REACH:
			continue
		# Distance to the vessel's EDGE (its collision shape), not its center —
		# so standing against a tank reads as touching even if its center is far.
		var dist: float = _edge_dist(owner_node, player_pos)
		ranked.append({ "dist": dist, "entry": entry })

	if ranked.is_empty():
		if case_d < INF and _do_case_action():
			get_viewport().set_input_as_handled()
		return

	ranked.sort_custom(func(a, b): return a["dist"] < b["dist"])

	# A bottle-release customer is waiting to pay at the folding table → sell first,
	# even with the case pallet right behind you.
	for r in ranked:
		var tn = r["entry"]["node"]
		if tn.has_method("claims_interact") and tn.claims_interact():
			get_viewport().set_input_as_handled()
			tn.interact_from_manager()
			return

	# Standing at a case pallet (closer than any tank / keg) → the case answers.
	# Touching both a keg and a case stack (a fest pallet: kegs ride the front,
	# cases the back — user 12-18) → whichever is nearer to you answers.
	if case_d < INF:
		var case_wins: bool = case_d < float(ranked[0]["dist"])
		if not case_wins and case_d <= float(ranked[0]["dist"]) + 12.0 and player.has_method("case_action_point"):
			var top_owner = ranked[0]["entry"]["owner"]
			if top_owner is BeerKeg:
				var cp: Vector2 = player.call("case_action_point")
				case_wins = player_pos.distance_to(cp) < player_pos.distance_to((top_owner as Node2D).global_position)
		if case_wins and _do_case_action():
			get_viewport().set_input_as_handled()
			return

	# Consume the E-key so individual scripts don't also fire
	get_viewport().set_input_as_handled()

	# GLASSES FIRST (user 12-08: "hard to pick up glasses on the bar", worst beside
	# the glass sink — standing at the sink always won). While your hands have room,
	# a used glass in reach is picked up before any sink / tap / fixture menu.
	for r in ranked:
		var gn = r["entry"]["node"]
		if gn is LooseGlassesView and gn.has_method("hands_have_room") and gn.hands_have_room():
			_do_interact(r["entry"])
			return
	# Hands full → the glasses step aside so the sink (or whatever's here) answers.
	if ranked.size() > 1:
		ranked = ranked.filter(func(r): return not (r["entry"]["node"] is LooseGlassesView))

	# VEHICLES FIRST (user 12-17: "why do I have to hit E to get in then E to
	# start the forklift"). A forklift parked by pallets / tanks used to pop the
	# "which one?" picker, so it took a second E. Walking up to a forklift and
	# pressing E means get in and go — skip the picker.
	# (Still lets you open a tank you're physically touching with a forklift nearby.)
	var d0: float = ranked[0]["dist"]
	for r in ranked:
		if r["dist"] - d0 > AMBIGUITY_THRESHOLD:
			break
		var vn = r["entry"]["node"]
		if vn != null and vn.has_method("mount") and (r == ranked[0] or d0 > TOUCH_DIST):
			_do_interact(r["entry"])
			return

	# FACING WINS among tanks (user 12-28): in the aisle between two rows you touch a
	# tank on every side, so the one she's looking at opens.
	if _is_tank(ranked[0]["entry"]["owner"]):
		var tanks: Array = []
		for r in ranked:
			var o = r["entry"]["owner"]
			if _is_tank(o) and not tanks.has(o):
				tanks.append(o)
		var mover_f = mover.get("last_facing") if mover else null
		if tanks.size() > 1 and mover_f is Vector2:
			var looked_at := TankFloor.faced(player_pos, mover_f, tanks)
			if looked_at != null:
				var hits: Array = ranked.filter(func(r): return r["entry"]["owner"] == looked_at)
				if hits.size() == 1:
					_do_interact(hits[0]["entry"], true)
				else:
					_show_picker(hits.slice(0, 6), player_pos)     # a stack: which level?
				return

	# TOUCHING WINS: if the player is physically against exactly one vessel, open
	# it directly — never ask which one. (You're standing on the tank you want.)
	var touch_hits: Array = ranked.filter(func(r): return r["dist"] <= TOUCH_DIST)
	if touch_hits.size() == 1:
		# Something else close by → glow the one we opened so the player can see
		# WHICH tank / keg the menu is for (user 12-08).
		var others_near: bool = ranked.size() > 1 \
				and ranked[1]["dist"] - touch_hits[0]["dist"] <= AMBIGUITY_THRESHOLD + TOUCH_DIST
		_do_interact(touch_hits[0]["entry"], others_near)
		return

	var closest = ranked[0]

	# Check if multiple vessels are within the ambiguity threshold of the closest
	var ambiguous: Array = [closest]
	for i in range(1, ranked.size()):
		if ranked[i]["dist"] - closest["dist"] <= AMBIGUITY_THRESHOLD:
			ambiguous.append(ranked[i])
		else:
			break

	if ambiguous.size() == 1:
		# Clear winner — interact with it directly
		_do_interact(closest["entry"])
	else:
		# Too close to call — tanks AND kegs alike get the picker, which glows
		# the highlighted one (user 12-08; kegs used to silently open keg #1).
		# A pallet of kegs can crowd in a dozen: list the nearest 6.
		_show_picker(ambiguous.slice(0, 6), player_pos)

## The tank E would open right now (for its name tag), or null.
func tank_at_hand(player: Node2D) -> Node2D:
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and mover.is_in_forklift():
		return null
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm and bool(vmm.get("is_moving")):
		return null                        # the piece being placed shows its own name
	var tanks: Array = []
	for entry in _nearby:
		var o = entry["owner"]
		if is_instance_valid(entry["node"]) and is_instance_valid(o) and _is_tank(o) \
				and not tanks.has(o) and _player_in_reach(entry, player) == 1:
			tanks.append(o)
	if tanks.is_empty():
		return null
	tanks.sort_custom(func(a, b): return _edge_dist(a, player.global_position) < _edge_dist(b, player.global_position))
	var mover_f = mover.get("last_facing") if mover else null
	if tanks.size() > 1 and mover_f is Vector2:
		var looked_at := TankFloor.faced(player.global_position, mover_f, tanks)
		if looked_at != null:
			return looked_at
	return tanks[0]

func _is_tank(owner_node) -> bool:
	return owner_node is FermentorTank or owner_node is BrightTank

# ─── Beer cases (user 12-17) ───────────────────────────────────────────

## Distance to the case action's target, measured to the pallet's EDGE (≈ centre
## − half a pallet) so it compares fairly with the vessels' edge distances.
## INF when there's nothing to grab / nowhere to set the carried case.
func _case_edge_dist() -> float:
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and int(mover.get("mode")) != 0:      # forklift / pallet jack
		return INF
	var player := _find_player()
	if player == null or not player.has_method("case_action_distance"):
		return INF
	var d: float = float(player.call("case_action_distance"))
	return d   # already measured to the pallet edge by the player

func _do_case_action() -> bool:
	var player := _find_player()
	return player != null and player.has_method("do_case_action") and bool(player.call("do_case_action"))

# ─── Valves underfoot ──────────────────────────────────────────────────

## How close (px, player centre → valve centre) counts as "at the valve".
const VALVE_REACH: float = 40.0

func _toggle_valve_underfoot() -> bool:
	if _any_menu_open() or _find_active_hose_drag() != null:
		return false
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and int(mover.get("mode")) != 0:     # forklift / pallet jack
		return false
	var player := _find_player()
	if player == null:
		return false
	var best = null
	var best_d: float = VALVE_REACH
	for p in get_tree().get_nodes_in_group("connectable_parts"):
		if not (p is Node2D) or not p.is_visible_in_tree() or not p.has_method("_is_valve_part"):
			continue
		if not p._is_valve_part():
			continue
		var d: float = (p as Node2D).global_position.distance_to(player.global_position)
		if d <= best_d:
			best_d = d
			best = p
	if best == null:
		return false
	best._toggle_valve()
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		var nm: String = "Drain" if "drain" in str(best.get("part_key")) else "Valve"
		gm.show_toast("%s %s" % [nm, "OPEN" if bool(best.get("is_open")) else "SHUT"], 1.2)
	return true

# ─── Interact ──────────────────────────────────────────────────────────

func _do_interact(entry: Dictionary, _from_crowd: bool = false) -> void:
	var node = entry["node"]
	if not is_instance_valid(node):
		return
	var ms = get_node_or_null("/root/MenuStack")
	var depth_before: int = int(ms.get("_depth")) if ms else 0
	var layers_before: Dictionary = WorldPickHighlight.layer_snapshot(get_tree())
	# All interaction scripts expose `interact_from_manager()` for this purpose
	if node.has_method("interact_from_manager"):
		node.interact_from_manager()
	else:
		push_warning("[VesselInteractionManager] %s has no interact_from_manager()" % node.name)
		return
	if node.has_method("mount"):
		return   # got into a vehicle — no menu, no pick glow; just drive

	# The menu it opens shows WHICH vessel it's for (user 12-08): the vessel glows
	# gold with its name, the menu's backdrop goes see-through and its panel moves
	# beside the vessel instead of blacking out the room. Picked out of a
	# crowd (_from_crowd); every vessel menu gets the same treatment so it reads the same.
	var owner_node = entry.get("owner")
	if is_instance_valid(owner_node) and owner_node is Node2D:
		var hl := WorldPickHighlight.focus(owner_node, str(entry.get("label", "")), depth_before)
		if hl:
			hl.adopt_new_menu(layers_before)

# ─── Picker popup ──────────────────────────────────────────────────────

func _show_picker(ambiguous: Array, _player_pos: Vector2) -> void:
	_picker_open = true

	# Pause the game while choosing
	get_tree().paused = true

	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()

	var layer := CanvasLayer.new()
	layer.name = "VesselPicker"
	layer.layer = 91
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	# Light see-through backdrop (user 12-08: you have to SEE the tanks you're
	# picking between — the highlighted choice glows on the real tank).
	var bg := ColorRect.new()
	bg.color = WorldPickHighlight.BACKDROP
	bg.set_meta("pad_modal", true)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	# Clicking outside closes the picker
	bg.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			_close_picker(layer)
	)
	layer.add_child(bg)

	# Panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(300, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -150
	panel.offset_top = -80
	panel.offset_right = 150
	panel.offset_bottom = 80
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Which vessel?"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "You're near multiple vessels. Pick one:"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	# Vessel buttons — closest first (already sorted)
	var pick_btns: Array = []
	var pick_owners: Array = []
	var pick_names: Array = []
	for ranked_entry in ambiguous:
		var entry = ranked_entry["entry"]
		var dist_val = ranked_entry["dist"]
		var btn := Button.new()
		btn.text = entry["label"]
		if dist_val < 10.0:
			btn.text += "  (touching)"
		btn.custom_minimum_size = Vector2(0, 36)
		var captured_entry = entry
		btn.pressed.connect(func():
			_close_picker(layer)
			_do_interact(captured_entry, true)   # keeps glowing while its menu is up
		)
		vbox.add_child(btn)
		pick_btns.append(btn)
		pick_owners.append(entry["owner"])
		pick_names.append(entry["label"])

	# Cancel button
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(0, 32)
	cancel.pressed.connect(func(): _close_picker(layer))
	vbox.add_child(cancel)

	get_tree().root.add_child(layer)
	# Menu moves off the tanks; the highlighted choice glows on its tank.
	WorldPickHighlight.attach(layer, panel, pick_owners, pick_btns, pick_names)

func _close_picker(layer: CanvasLayer) -> void:
	_picker_open = false
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	if is_instance_valid(layer):
		layer.queue_free()

# ─── Helpers ───────────────────────────────────────────────────────────

## Distance from a point to the vessel's solid edge (0 if inside). Uses the
## vessel's smallest collision shape (its body, not a big proximity area). Falls
## back to centre distance if no shape is found.
func _edge_dist(owner: Node2D, p: Vector2) -> float:
	var rect := _owner_solid_rect(owner)
	if rect.size == Vector2.ZERO:
		return p.distance_to(owner.global_position)
	var dx: float = maxf(maxf(rect.position.x - p.x, 0.0), p.x - (rect.position.x + rect.size.x))
	var dy: float = maxf(maxf(rect.position.y - p.y, 0.0), p.y - (rect.position.y + rect.size.y))
	return sqrt(dx * dx + dy * dy)

## Global AABB of the vessel's BODY footprint, used for edge distance.
## Prefer the "Visual" body rect (every tank/filter has one) — robust against
## tiny valve/sensor shapes and the big proximity Area2D, which would otherwise
## be mistaken for the body and pick the wrong (often stacked) vessel.
func _owner_solid_rect(owner: Node2D) -> Rect2:
	if owner.has_method("interaction_rect"):
		var ir: Rect2 = owner.interaction_rect()
		if ir.size != Vector2.ZERO:
			return ir
	var vis = owner.get_node_or_null("Visual")
	if vis is Control:
		var c := vis as Control
		if c.size.x > 1.0 and c.size.y > 1.0:
			return Rect2(c.global_position, c.size)
	# Fallback (owners without a "Visual"): smallest collision shape.
	var best_rect := Rect2()
	var best_area: float = INF
	for cs in _collect_shapes(owner):
		var shp = cs.shape
		var half := Vector2.ZERO
		if shp is RectangleShape2D:
			half = (shp as RectangleShape2D).size * 0.5
		elif shp is CircleShape2D:
			var r: float = (shp as CircleShape2D).radius
			half = Vector2(r, r)
		elif shp is CapsuleShape2D:
			var cap := shp as CapsuleShape2D
			half = Vector2(cap.radius, cap.height * 0.5 + cap.radius)
		else:
			continue
		var area: float = half.x * half.y
		if area < best_area and area > 0.0:
			best_area = area
			best_rect = Rect2(cs.global_position - half, half * 2.0)
	return best_rect

func _collect_shapes(node: Node) -> Array:
	var out: Array = []
	for c in node.get_children():
		if c is CollisionShape2D and (c as CollisionShape2D).shape != null:
			out.append(c)
		out.append_array(_collect_shapes(c))
	return out

## Is the player inside this entry's proximity zone? 1 = yes, 0 = no, -1 = the
## entry has no Area2D we can test (caller falls back to a distance check).
func _player_in_reach(entry: Dictionary, player: Node2D) -> int:
	var areas: Array = []
	var node = entry.get("node")
	var owner_node = entry.get("owner")
	# Interactables without a proximity shape (the farm grid works per tile)
	# answer for themselves.
	if is_instance_valid(node) and node.has_method("player_in_reach"):
		return 1 if node.player_in_reach(player) else 0
	if is_instance_valid(node):
		if node is Area2D:
			areas.append(node)
		areas.append_array(node.find_children("*", "Area2D", true, false))
	if is_instance_valid(owner_node):
		areas.append_array(owner_node.find_children("*", "Area2D", true, false))
	var tested := false
	for a in areas:
		var area := a as Area2D
		# Click-only areas (mask 0) never see the player — not a proximity zone.
		if area == null or not area.monitoring or not area.is_inside_tree() \
				or area.collision_mask == 0:
			continue
		tested = true
		if area.overlaps_body(player):
			return 1
	return 0 if tested else -1

func _prune_invalid() -> void:
	for i in range(_nearby.size() - 1, -1, -1):
		if not is_instance_valid(_nearby[i]["node"]) or not is_instance_valid(_nearby[i]["owner"]):
			_nearby.remove_at(i)

func _find_player() -> Node2D:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	var p = scene.find_child("Player", true, false)
	if p is Node2D:
		return p as Node2D
	return null

func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("is_open"):
		return ms.is_open()
	# Fallback: check if game is paused (menus pause the game)
	return get_tree().paused

func _find_active_hose_drag():
	var scene = get_tree().current_scene
	if scene == null:
		return null
	for child in scene.get_children():
		if child is HoseDrag and child._is_dragging:
			return child
	return null
