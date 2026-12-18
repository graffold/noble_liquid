extends Node2D
class_name LooseGlassesView
## Draws every used glass customers left on the bar / tables (FloorInventory
## .loose_glasses) — empty, or still part-full when they didn't like the beer —
## and lets the player bus them: walk up, press E (VesselInteractionManager) to pick
## up every glass in reach, up to FloorInventory.CARRY_MAX. Carried glasses ride
## beside the player until they're tipped into the glass sink (dishwasher).
## Lives under World/Taproom (spawned by TaproomBarArt.ensure).

const PICK_RADIUS: float = 80.0     # reach across a bar or table top: glasses stand on the top, you stand beside it
const REACH_RADIUS: float = 80.0    # proximity zone around the nearest glass (E prompt) = the pick reach

var _fi: Node = null
var _views: Array = []              # PintGlassView per loose glass (same order)
var _carry_views: Array = []        # PintGlassView per carried glass
var _reach: Area2D = null
var _registered: bool = false
var _player: Node2D = null

func _ready() -> void:
	z_index = 3                     # above the bar sprite (z 1) and furniture
	_fi = get_node_or_null("/root/FloorInventory")
	if _fi and _fi.has_signal("glasses_changed"):
		_fi.glasses_changed.connect(_rebuild)
	# A small proximity zone that follows the nearest loose glass, so VIM's reach
	# check works like any other interactable.
	_reach = Area2D.new()
	_reach.name = "GlassReach"
	_reach.monitorable = false
	var cs := CollisionShape2D.new()
	var circ := CircleShape2D.new()
	circ.radius = REACH_RADIUS
	cs.shape = circ
	_reach.add_child(cs)
	add_child(_reach)
	_rebuild()

func _rebuild() -> void:
	if _fi == null:
		return
	var loose: Array = _fi.loose_glasses
	_sync_views(_views, loose.size())
	queue_redraw()   # clear the glow of glasses that were just picked up (was left behind)
	for i in loose.size():
		var e: Dictionary = loose[i]
		var v: PintGlassView = _views[i]
		v.setup(_fi.glass_pint(e), float(e.get("frac", 0.0)))
		v.position = Vector2(float(e["x"]), float(e["y"]))
	var carried: Array = _fi.carried_glasses
	_sync_views(_carry_views, carried.size())
	for i in carried.size():
		var e: Dictionary = carried[i]
		var v: PintGlassView = _carry_views[i]
		v.setup(_fi.glass_pint(e), float(e.get("frac", 0.0)))
		v.scale = Vector2(0.8, 0.8)
	_place_carried()

func _sync_views(arr: Array, n: int) -> void:
	while arr.size() < n:
		var v := PintGlassView.new()
		add_child(v)
		arr.append(v)
	while arr.size() > n:
		(arr.pop_back() as Node).queue_free()

func _find_player() -> Node2D:
	if _player != null and is_instance_valid(_player):
		return _player
	var scene := get_tree().current_scene
	_player = scene.find_child("Player", true, false) as Node2D if scene else null
	if _player is CollisionObject2D:
		_reach.collision_mask = (_player as CollisionObject2D).collision_layer
	return _player

## Carried glasses: a little row at the player's side (like holding a few pints).
func _place_carried() -> void:
	var p := _find_player()
	if p == null:
		return
	var local := to_local(p.global_position)
	for i in _carry_views.size():
		var v: Node2D = _carry_views[i]
		v.position = local + Vector2(16.0 + float(i % 3) * 9.0, 10.0 - float(i / 3) * 6.0)
		v.z_index = 2

func _process(dt: float) -> void:
	if _fi == null:
		return
	var p := _find_player()
	if p == null:
		return
	if not _carry_views.is_empty():
		_place_carried()
	# Loose glasses are stored in ROOM-LOCAL coords (this node sits at the room origin
	# under the turned World/Taproom), so compare against the player in room space.
	var me := to_local(p.global_position)
	_keep_upright()
	# Follow the nearest loose glass with the reach zone; (un)register with VIM.
	var near: Dictionary = _fi.nearest_loose_glass(me)
	var vim = get_node_or_null("/root/VesselInteractionManager")
	var close := not near.is_empty() and Vector2(float(near["x"]), float(near["y"])).distance_to(me) <= PICK_RADIUS
	if close:
		_reach.position = Vector2(float(near["x"]), float(near["y"]))
		if vim and not _registered:
			vim.register(self, _reach, "Pick up glasses")
			_registered = true
	elif _registered:
		if vim:
			vim.unregister(self)
		_registered = false
	if not _views.is_empty():
		queue_redraw()        # the glow pulses
		# Grace clock: glasses only age while the taproom is OPEN (and not paused).
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("is_taproom_mode") and gm.is_taproom_mode():
			_fi.age_loose_glasses(dt)
			var rep = get_node_or_null("/root/TaproomReputation")
			if rep and rep.has_method("note_neglected"):
				rep.note_neglected(_fi.neglected_glass_count())

## GLOW: every used glass waiting to be bussed sits in a soft pulsing halo so it's
## easy to spot across the taproom — brighter (and ringed) when it's in reach.
const GLOW_COL := Color(1.0, 0.86, 0.45)
const GLOW_R: float = 15.0

func _draw() -> void:
	if _fi == null or _views.is_empty():
		return
	var p := _find_player()
	var t: float = Time.get_ticks_msec() / 1000.0
	var loose: Array = _fi.loose_glasses
	for i in _views.size():
		var v: Node2D = _views[i]
		var c: Vector2 = v.position + Vector2(0.0, -9.0)        # around the glass's middle
		var in_reach: bool = p != null and to_global(v.position).distance_to(p.global_position) <= PICK_RADIUS
		# Grace: gold while there's time → orange → red (and pulsing faster) once it's
		# been sitting past FloorInventory.GLASS_GRACE_SEC and is hurting reputation.
		var age: float = float((loose[i] as Dictionary).get("age", 0.0)) if i < loose.size() else 0.0
		var g: float = clampf(age / _fi.GLASS_GRACE_SEC, 0.0, 1.0)
		var over: bool = age >= _fi.GLASS_GRACE_SEC
		var col: Color = GLOW_COL.lerp(Color(1.0, 0.55, 0.15), clampf((g - 0.5) * 2.0, 0.0, 1.0))
		if over:
			col = Color(1.0, 0.25, 0.18)
		var pulse: float = 0.5 + 0.5 * sin(t * (5.5 if over else 3.2) + float(i) * 0.9)
		var a: float = (0.16 if not in_reach else 0.30) + 0.12 * pulse + (0.08 if over else 0.0)
		for k in range(5):                                        # soft radial falloff
			var f: float = 1.0 - float(k) / 5.0
			draw_circle(c, GLOW_R * f * (0.9 + 0.15 * pulse), Color(col, a * (1.0 - f * 0.55) * 0.55))
		if in_reach:
			draw_arc(c, GLOW_R * (0.95 + 0.1 * pulse), 0.0, TAU, 28, Color(col, 0.55 + 0.3 * pulse), 1.2)
		# grace timer: a thin arc that empties as the glass's grace runs out
		if not over:
			draw_arc(c, GLOW_R + 2.5, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - g), 24, Color(col, 0.75), 1.0)

## Room in the player's hands for another glass? (VIM puts glasses first while true.)
func hands_have_room() -> bool:
	return _fi != null and _fi.carried_glasses.size() < int(_fi.CARRY_MAX)

## E at a glass: pick up everything in reach.
func interact_from_manager() -> void:
	var p := _find_player()
	if p == null or _fi == null:
		return
	var gm = get_node_or_null("/root/GameManager")
	if _fi.carried_glasses.size() >= _fi.CARRY_MAX:
		if gm and gm.has_method("show_toast"):
			gm.show_toast("Hands full — take these %d glasses to the glass sink." % _fi.CARRY_MAX, 2.5)
		return
	var got: int = _fi.pick_up_glasses_near(to_local(p.global_position), PICK_RADIUS)
	if got > 0 and gm and gm.has_method("show_toast"):
		gm.show_toast("Picked up %d glass%s (carrying %d/%d) — drop them in the glass sink." % [
			got, "" if got == 1 else "es", _fi.carried_glasses.size(), _fi.CARRY_MAX], 2.0)

func _exit_tree() -> void:
	var vim = get_node_or_null("/root/VesselInteractionManager")
	if vim and _registered:
		vim.unregister(self)

## Glasses stand upright on screen whichever way the room is turned (TaproomView).
func _keep_upright() -> void:
	var tv := get_node_or_null("/root/TaproomView")
	if tv == null:
		return
	var r: float = tv.room_upright_rot()
	for c in get_children():
		if c is Node2D and c != _reach:
			(c as Node2D).rotation = r
