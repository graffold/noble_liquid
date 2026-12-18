# pallet_jack.gd — A hand-operated pallet jack with HANDLE STEERING.
#
# Node type: Area2D.  Press E / pad A near it to grab the handle.
#
# While grabbed the forks always point AWAY from the player (the player holds
# the handle end). PlayerMover feeds the move stick into push_and_steer():
#   • Stick toward the forks  = push forward.
#   • Stick away from forks   = pull backward.
#   • Stick to the side       = swing the jack that way (pivots at the handle).
#   The jack never slides sideways — lining it up with a pallet is the skill.
#
# Pallets:
#   • Forks only go under a pallet from an open end and roughly straight on
#     (within ALIGN_TOLERANCE). Coming in crooked, the tines bump the pallet.
#   • E / pad A with the forks under a pallet = LIFT it.
#   • E / pad A while lifted = LOWER it in place — you keep the handle, so you
#     can pull the forks back out.
#   • E / pad A with nothing to lift, or Q / pad B = let go of the jack.
#   • A lifted pallet stops at walls, tanks and other pallets (corner checks).
#   • Loaded = slower and turns wider, scaled by how much is on the pallet.
extends Area2D

# ── Speed / handling ─────────────────────────────────────────────────────────
const SPEED_FRACTION   : float = 0.75   # of walk speed, empty jack
const LOADED_SPEED_MIN : float = 0.55   # speed multiplier with a FULL pallet
const TURN_RATE_EMPTY  : float = 3.2    # rad/s the handle can swing the jack
const TURN_RATE_LOADED : float = 1.6    # rad/s with a full pallet
const ALIGN_TOLERANCE  : float = 0.5236   # 30° — how straight the forks must enter

# ── Geometry (jack-local, forks point toward local -Y like the forklift) ─────
const BODY_WIDTH   : float = 30.0
const TINE_WIDTH   : float = 7.0
const TINE_GAP     : float = 26.0      # centre-to-centre of the two tines (Blender art, 12-03)
const TINE_LENGTH  : float = 60.0      # from the body front to the tips
const BODY_FRONT_Y : float = 10.0      # tines start here and run to -50
const BODY_BACK_Y  : float = 34.0
const HANDLE_Y     : float = 40.0
const GRIP_DIST    : float = 58.0      # player centre → jack origin
const PALLET_CENTER: float = 36.0     # jack origin → lifted pallet centre
const PICKUP_RADIUS: float = 34.0      # pallet centre must be this close to fork centre

# ── State ────────────────────────────────────────────────────────────────────
var is_grabbed      : bool    = false
var attached_pallet : Node    = null
## Direction the forks point (world space, unit vector).
var heading         : Vector2 = Vector2.UP

# ── Internal refs ────────────────────────────────────────────────────────────
var _label  : Label     = null
var _player : CharacterBody2D = null
var _base_z : int = 0
var _hint_timer : float = 0.0
const ART_DIR := "res://assets/brewery/pallet_jack/"
var _art : HeadingArt = null      # Blender art (null = placeholder boxes)
var _lift_now : float = 0.0
var _z_pallet : Node = null
var _player_z0 = null             # the pusher's own z while we lift it over the handle


func _ready() -> void:
	heading = Vector2.UP.rotated(rotation)
	_base_z = z_index
	if not _has_collision():
		var shape   = RectangleShape2D.new()
		shape.size  = Vector2(BODY_WIDTH, BODY_BACK_Y + TINE_LENGTH - BODY_FRONT_Y)
		var col     = CollisionShape2D.new()
		col.shape   = shape
		col.position = Vector2(0, (BODY_BACK_Y + BODY_FRONT_Y - TINE_LENGTH) / 2.0)
		col.name    = "JackCollision"
		add_child(col)
	add_to_group("pallet_jacks")
	_draw_placeholder()


func _process(delta: float) -> void:
	_art_tick(delta)
	if _hint_timer > 0.0:
		_hint_timer -= delta
		if _hint_timer <= 0.0:
			_refresh_label()


func _has_collision() -> bool:
	for c in get_children():
		if c is CollisionShape2D:
			return true
	return false


# ═════════════════════════════════════════════════════════════════════════════
#  GRAB / RELEASE  (called by PlayerMover)
# ═════════════════════════════════════════════════════════════════════════════

func grab(player: CharacterBody2D) -> void:
	is_grabbed = true
	_player = player
	# Block the player from crossing hoses on the ground while pushing the jack.
	# Hoses are on collision layer 4 (bit 3 = value 8).
	player.collision_mask = player.collision_mask | 8

	# Forks swing to point away from wherever the player grabbed it.
	var away: Vector2 = global_position - player.global_position
	if away.length() > 1.0:
		heading = away.normalized()
	_apply_pose()
	_refresh_label()
	print("Pallet jack GRABBED")


func release(player: CharacterBody2D) -> void:
	if attached_pallet:
		lower_pallet()
		if attached_pallet:
			# Couldn't set it down here — keep it lifted and keep the handle.
			return
	is_grabbed = false
	_restore_player_z()
	_player = null
	player.collision_mask = player.collision_mask & ~8
	_refresh_label()
	print("Pallet jack RELEASED")


# ═════════════════════════════════════════════════════════════════════════════
#  MOVEMENT  (called every physics frame by PlayerMover)
# ═════════════════════════════════════════════════════════════════════════════

## dir = move stick / WASD. Moves the player (handle end) and the jack.
func push_and_steer(player: CharacterBody2D, dir: Vector2, walk_speed: float, delta: float) -> void:
	if not is_grabbed:
		return
	if dir.length() < 0.1:
		player.velocity = Vector2.ZERO
		player.move_and_slide()
		_apply_pose()
		return

	var load_k: float = _load_fraction()
	var turn_rate: float = lerpf(TURN_RATE_EMPTY, TURN_RATE_LOADED, load_k)
	var spd: float = walk_speed * SPEED_FRACTION * lerpf(1.0, LOADED_SPEED_MIN, load_k)

	var push: float = dir.dot(heading)            # + push, − pull
	# Steering: swing the forks toward the stick when pushing / turning; when
	# pulling back, the forks swing the opposite way (like backing a trailer).
	var target: Vector2 = dir if push > -0.3 else -dir
	var ang: float = heading.angle_to(target.normalized())
	var new_heading: Vector2 = heading.rotated(clampf(ang, -turn_rate * delta, turn_rate * delta))

	var step: Vector2 = new_heading * push * spd * delta
	var ppos: Vector2 = player.global_position
	# Already overlapping something (e.g. just set a pallet down)? Never trap the
	# player: a straight pull back out is always allowed.
	if push < 0.0 and _blocked(ppos, heading):
		step = heading * push * spd * delta
	# Try turn + move, then move only, then turn only — whichever fits.
	elif not _blocked(ppos + step, new_heading):
		heading = new_heading
	elif not _blocked(ppos + heading * push * spd * delta, heading):
		step = heading * push * spd * delta
	elif not _blocked(ppos, new_heading):
		heading = new_heading
		step = Vector2.ZERO
	else:
		step = Vector2.ZERO
		_show_hint("Blocked")

	player.velocity = step / delta
	player.move_and_slide()
	_apply_pose()


## Put the jack (and any lifted pallet) at the handle position for the player.
func _apply_pose() -> void:
	if _player == null:
		return
	global_position = _player.global_position + heading * GRIP_DIST
	rotation = heading.angle() + PI / 2.0
	if attached_pallet and is_instance_valid(attached_pallet):
		attached_pallet.global_position = global_position + heading * PALLET_CENTER + _lift_vec()
		attached_pallet.rotation = rotation


## Would the jack (posed for a player at `ppos` facing `h`) hit something?
func _blocked(ppos: Vector2, h: Vector2) -> bool:
	var origin: Vector2 = ppos + h * GRIP_DIST
	var side: Vector2 = Vector2(-h.y, h.x)
	var pts: Array = []
	var tip: float = TINE_LENGTH - BODY_FRONT_Y        # forward reach of the tips
	pts.append(origin + h * tip + side * (TINE_GAP / 2.0))
	pts.append(origin + h * tip - side * (TINE_GAP / 2.0))
	pts.append(origin + h * (tip * 0.5) + side * (TINE_GAP / 2.0))
	pts.append(origin + h * (tip * 0.5) - side * (TINE_GAP / 2.0))
	if attached_pallet and is_instance_valid(attached_pallet):
		var c: Vector2 = origin + h * PALLET_CENTER
		var hw: float = _pallet_w(attached_pallet) / 2.0 - 2.0
		var hd: float = _pallet_d(attached_pallet) / 2.0 - 2.0
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				pts.append(c + side * hw * sx + h * hd * sy)
			pts.append(c + side * hw * sx)

	# Kegs etc. riding on a pallet the empty forks can slide under don't block
	# the tines (they sit ON the pallet, the forks go UNDER it).
	var riders: Dictionary = {}
	for pal in _all_pallets():
		if pal == attached_pallet:
			continue
		if attached_pallet == null and _aligned(pal, h):
			var items = pal.get("cargo_nodes")
			if items is Array:
				for it in items:
					if is_instance_valid(it):
						riders[it] = true

	var space := get_world_2d().direct_space_state
	for p in pts:
		var q := PhysicsPointQueryParameters2D.new()
		q.position = p
		q.collide_with_bodies = true
		q.collide_with_areas = false
		q.collision_mask = _player.collision_mask if _player else 1
		q.exclude = [_player.get_rid()] if _player else []
		for hit in space.intersect_point(q, 8):
			var col = hit.get("collider")
			if col == null or col == attached_pallet or riders.has(col):
				continue
			if attached_pallet and attached_pallet.get("cargo_nodes") is Array \
					and col in attached_pallet.cargo_nodes:
				continue
			if _is_pallet(col):
				# Empty forks slide under a pallet that's lined up with them.
				if attached_pallet == null and _aligned(col, h):
					continue
				return true
			if col is StaticBody2D:
				return true
	return false


# ═════════════════════════════════════════════════════════════════════════════
#  LIFT / LOWER  (E / pad A — PlayerMover calls interact())
# ═════════════════════════════════════════════════════════════════════════════

## Returns false when there was nothing to do (PlayerMover then lets go).
func interact() -> bool:
	if attached_pallet:
		lower_pallet()
		return true
	return try_lift()


func try_lift() -> bool:
	var fork_c: Vector2 = global_position + heading * PALLET_CENTER
	var best: Node = null
	var best_d: float = PICKUP_RADIUS * 2.0
	for p in _all_pallets():
		if p.is_being_moved:
			continue
		var d: float = fork_c.distance_to(p.global_position)
		if d < best_d:
			best = p
			best_d = d
	if best == null:
		return false
	if not _aligned(best, heading):
		_show_hint("Line up the forks")
		return true
	if best_d > PICKUP_RADIUS:
		_show_hint("Push in further")
		return true
	_lift(best)
	return true


func _lift(pallet: Node) -> void:
	attached_pallet       = pallet
	pallet.is_being_moved = true
	pallet.carried_by     = self
	_set_pallet_collision(pallet, false)
	_set_cargo_collision(pallet, false)
	pallet.sync_to_physics = false     # we write its position every frame
	_apply_pose()
	if _art:
		_apply_layer_z()
	else:
		z_index = _base_z + 2          # placeholder: jack handle draws over the pallet
	_refresh_label()
	print("Jack: lifted pallet '%s'" % pallet.name)


func lower_pallet() -> void:
	if attached_pallet == null:
		return
	var p: Node = attached_pallet
	p.global_position = global_position + heading * PALLET_CENTER
	p.sync_to_physics = true
	p.is_being_moved  = false
	p.carried_by      = null
	_set_pallet_collision(p, true)
	_set_cargo_collision(p, true)
	attached_pallet = null
	_restore_load_z()
	z_index = _base_z
	_refresh_label()
	print("Jack: lowered pallet '%s'" % p.name)


# ═════════════════════════════════════════════════════════════════════════════
#  HELPERS
# ═════════════════════════════════════════════════════════════════════════════

## Forks can enter a pallet from either open end (pallet local ±Y).
func _aligned(pallet: Node, h: Vector2) -> bool:
	var axis: Vector2 = Vector2.UP.rotated(pallet.global_rotation)
	return absf(h.dot(axis)) >= cos(ALIGN_TOLERANCE)


## 0 = empty pallet, 1 = full.
func _load_fraction() -> float:
	if attached_pallet == null or not is_instance_valid(attached_pallet):
		return 0.0
	var cap = attached_pallet.get("max_cargo")
	var amt = attached_pallet.get("cargo_amount")
	if cap is int or cap is float:
		if float(cap) > 0.0 and (amt is int or amt is float):
			return clampf(float(amt) / float(cap), 0.0, 1.0)
	var riders = attached_pallet.get("cargo_nodes")
	if riders is Array and riders.size() > 0:
		return clampf(float(riders.size()) / 8.0, 0.0, 1.0)   # ~8 kegs = full
	if attached_pallet.has_method("is_full") and attached_pallet.is_full():
		return 1.0
	if attached_pallet.has_method("is_empty") and attached_pallet.is_empty():
		return 0.0
	return 0.5


func _pallet_w(p: Node) -> float:
	return float(p._pw()) if p.has_method("_pw") else 64.0


func _pallet_d(p: Node) -> float:
	return float(p._pd()) if p.has_method("_pd") else 90.0


func _all_pallets() -> Array:
	var out: Array = []
	var root = get_tree().current_scene
	if root:
		_collect_pallets(root, out)
	return out


func _collect_pallets(node: Node, out: Array) -> void:
	if _is_pallet(node):
		out.append(node)
	for c in node.get_children():
		_collect_pallets(c, out)


func _is_pallet(node: Object) -> bool:
	return node is Node and node.has_method("is_empty") and node.has_method("load_cargo")


## Disable immediately (so a lift can't eject anything), re-enable deferred.
func _set_pallet_collision(pallet: Node, enabled: bool) -> void:
	for child in pallet.get_children():
		if child is CollisionShape2D:
			if enabled:
				child.set_deferred("disabled", false)
			else:
				child.disabled = true


func _set_cargo_collision(pallet: Node, enabled: bool) -> void:
	var items = pallet.get("cargo_nodes")
	if not (items is Array):
		return
	for item in items:
		if not is_instance_valid(item):
			continue
		for child in item.get_children():
			if child is CollisionShape2D:
				if enabled:
					child.set_deferred("disabled", false)
				else:
					child.disabled = true


func _show_hint(text: String) -> void:
	if _label:
		_label.text = text
		_hint_timer = 1.2


# ═════════════════════════════════════════════════════════════════════════════
#  PLACEHOLDER DRAWING  (forks toward local -Y, handle toward +Y)
# ═════════════════════════════════════════════════════════════════════════════

func _draw_placeholder() -> void:
	if _build_art():
		_add_label()
		return
	# Two long tines that slide under a pallet
	for s in [-1.0, 1.0]:
		var tine      = ColorRect.new()
		tine.color    = Color(0.32, 0.32, 0.37, 1.0)
		tine.size     = Vector2(TINE_WIDTH, TINE_LENGTH)
		tine.position = Vector2(s * TINE_GAP / 2.0 - TINE_WIDTH / 2.0, BODY_FRONT_Y - TINE_LENGTH)
		tine.name     = "Tine"
		add_child(tine)

	# Pump body
	var body       = ColorRect.new()
	body.color     = Color(0.85, 0.20, 0.15, 1.0)
	body.size      = Vector2(BODY_WIDTH, BODY_BACK_Y - BODY_FRONT_Y)
	body.position  = Vector2(-BODY_WIDTH / 2.0, BODY_FRONT_Y)
	body.name      = "JackBody"
	add_child(body)

	# Handle shaft + grip toward the player
	var shaft      = ColorRect.new()
	shaft.color    = Color(0.6, 0.6, 0.65, 1.0)
	shaft.size     = Vector2(4, HANDLE_Y - BODY_BACK_Y + 4)
	shaft.position = Vector2(-2, BODY_BACK_Y)
	shaft.name     = "HandleShaft"
	add_child(shaft)
	var grip       = ColorRect.new()
	grip.color     = Color(0.15, 0.15, 0.15, 1.0)
	grip.size      = Vector2(18, 5)
	grip.position  = Vector2(-9, HANDLE_Y)
	grip.name      = "Handle"
	add_child(grip)

	_add_label()


func _add_label() -> void:
	_label = Label.new()
	_label.name = "JackLabel"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector2(-40, HANDLE_Y + 8)
	_label.size     = Vector2(80, 16)
	_label.add_theme_font_size_override("font_size", 9)
	add_child(_label)
	_refresh_label()


func _refresh_label() -> void:
	if _label == null:
		return
	if is_grabbed:
		_label.text = "Jack + Pallet" if attached_pallet else "Jack (empty)"
	else:
		_label.text = "Pallet Jack"


# ═════════════════════════════════════════════════════════════════════════════
#  BLENDER ART  (user 12-03 — art work/forklift 3d/build_forklift.py)
# ═════════════════════════════════════════════════════════════════════════════
# 32-heading renders in three layers: shadow · tines · body (yoke, pump, handle).
# The tines always sit UNDER a lifted pallet. Forks pointing up the screen → the
# pallet is behind the jack body and the player (who stands in front of the handle);
# pointing down → pallet and tines in front of the body.

func _build_art() -> bool:
	var a := HeadingArt.new()
	a.name = "JackArt"
	add_child(a)
	if not a.setup(ART_DIR, "jack_meta.json", [["shadow", "shadow"], ["tines", "tines"], ["body", "body"]]):
		a.queue_free()
		return false
	a.lift_roles = ["tines"]
	_art = a
	_apply_layer_z()
	return true

func _lift_vec() -> Vector2:
	return _art.screen_up_world() * _lift_now if _art else Vector2.ZERO

func _art_tick(delta: float) -> void:
	if _art == null:
		return
	var target: float = float(_art.meta.get("lift_px", 2.0)) if attached_pallet else 0.0
	if _lift_now != target:
		_lift_now = move_toward(_lift_now, target, delta * 12.0)
		_apply_pose()
	_art.lift = _lift_now
	_art.refresh()
	_apply_layer_z()
	_place_label()

func _apply_layer_z() -> void:
	if _art == null:
		return
	var toward: bool = _art.forks_toward_camera()
	var zs := {"shadow": 0, "tines": 2 if toward else 0, "body": 1 if toward else 4}
	for role in zs:
		var s := _art.sprite(role)
		if s:
			s.z_index = zs[role]
	if attached_pallet != null and is_instance_valid(attached_pallet):
		_set_load_z(attached_pallet, z_index + (3 if toward else 1))
	# the pusher stands in front of the handle when the forks point away
	if is_grabbed and _player != null and is_instance_valid(_player):
		if toward:
			_restore_player_z()
		else:
			if _player_z0 == null:
				_player_z0 = _player.z_index
			_player.z_index = z_index + 5

func _restore_player_z() -> void:
	if _player_z0 != null and _player != null and is_instance_valid(_player):
		_player.z_index = int(_player_z0)
	_player_z0 = null

func _set_load_z(p: Node, z: int) -> void:
	if _z_pallet != p:
		_restore_load_z()
		_z_pallet = p
	var items: Array = [p]
	var riders = p.get("cargo_nodes")
	if riders is Array:
		items.append_array(riders)
	for it in items:
		if it is CanvasItem and is_instance_valid(it):
			if not it.has_meta("_jk_z0"):
				it.set_meta("_jk_z0", it.z_index)
			it.z_index = z

func _restore_load_z() -> void:
	var p := _z_pallet
	_z_pallet = null
	if p == null or not is_instance_valid(p):
		return
	var items: Array = [p]
	var riders = p.get("cargo_nodes")
	if riders is Array:
		items.append_array(riders)
	for it in items:
		if it is CanvasItem and is_instance_valid(it) and it.has_meta("_jk_z0"):
			it.z_index = int(it.get_meta("_jk_z0"))
			it.remove_meta("_jk_z0")

## The name label reads upright on screen just under the jack (see forklift.gd).
func _place_label() -> void:
	if _label == null:
		return
	_label.set_meta(&"tv_label_base", 0.0)
	var tv := get_node_or_null("/root/TaproomView")
	var r: float = (float(tv.get("angle")) if tv else 0.0) - global_rotation
	_label.pivot_offset = _label.size * 0.5
	_label.rotation = r
	_label.position = Vector2(0, 44).rotated(r) - _label.size * 0.5
