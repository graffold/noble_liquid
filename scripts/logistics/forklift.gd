# forklift.gd — A player-driven forklift with REAR-WHEEL STEERING.
#
# Controls (while mounted):
#   W / S  or  RT / LT      = gas forward / reverse (triggers are analog)
#   A / D  or  left stick X = steer left / right
#   E / pad A = pick up / drop / stack pallet
#   T / pad Y = toggle turtle mode  (50 % speed — handy in tight spaces)
#   Q / pad B = dismount
#
# ── HOW PALLET MOVEMENT WORKS ──────────────────────────────────────────────
#
# Pallet extends AnimatableBody2D.  Godot's physics server tracks that body's
# world position independently of the scene-tree hierarchy.  Reparenting it
# under the forklift does NOT move it in the physics world, so global_position
# reads back the old physics-server position — causing the pallet to appear
# to "disappear" on pickup and snap back to its origin on drop.
#
# Fix:
#   • Pallet stays in the scene root (no reparenting).
#   • On pickup  → sync_to_physics = false  (stop the engine overwriting us)
#                  then update global_position every physics frame manually.
#   • On drop    → sync_to_physics = true   (hand control back to physics)
#                  re-enable collision so the pallet is solid again.
#
extends CharacterBody2D

# ── Speeds ───────────────────────────────────────────────────────────────────
const DRIVE_SPEED   : float = 260.0
const REVERSE_SPEED : float = 120.0
const TURTLE_FACTOR : float = 0.5      # 50 % speed in turtle mode

# ── Steering ─────────────────────────────────────────────────────────────────
const MAX_STEER_ANGLE : float = 0.70   # ~40 degrees
const WHEELBASE       : float = 54.0   # front-to-rear axle distance

# ── Dimensions ───────────────────────────────────────────────────────────────
## Blender forklift (user 12-03, art work/forklift 3d/build_forklift.py): body 50 × 84 px
## at the pallet's scale (48" = 64 px), mast + carriage past the front.
const FORKLIFT_WIDTH  : float = 48.0
const FORKLIFT_LENGTH : float = 84.0
## Centre → the fork shanks' front face, where a carried pallet's BACK edge sits
## (so the pallet rides on the forks in front of the truck, never over it).
const CARRIAGE_FACE   : float = 54.0
const FORK_DISTANCE   : float = CARRIAGE_FACE + 45.0   # centre → a 90-deep pallet's centre
const ART_DIR         := "res://assets/brewery/forklift/"

# ── State ────────────────────────────────────────────────────────────────────
var is_driving     : bool = false
var carried_pallet : Node = null
var turtle_mode    : bool = false

## Body paint colour. Brewery forklift = yellow (default); the sour warehouse
## one is set to orange in its scene.
@export var body_color : Color = Color(0.85, 0.65, 0.10, 1.0)

# ── Internal refs ────────────────────────────────────────────────────────────
var _player_ref : CharacterBody2D = null
var _label      : Label           = null
var _rect       : ColorRect       = null
var _fork_area  : Area2D          = null
var _mount_area : Area2D          = null   # player-proximity zone for "get in" via VIM
var _camera     : Camera2D        = null
var _art        : HeadingArt      = null   # Blender layers (null = placeholder boxes)
var _driver     : Sprite2D        = null   # the player, seated (their own look)
var _seated     : Dictionary      = {}     # "s" / "n" / "e" -> seated ImageTexture
var _driver_scale : Vector2       = Vector2(2, 2)
var _lift_now   : float           = 0.0    # carriage height (screen px) right now
var _z_pallet   : Node            = null   # the pallet whose draw order we changed


func _ready() -> void:
	motion_mode    = CharacterBody2D.MOTION_MODE_FLOATING
	collision_mask = collision_mask | 8   # layer 1 + layer 4 (hoses)

	if not _has_collision():
		var shape  = RectangleShape2D.new()
		shape.size = Vector2(FORKLIFT_WIDTH, FORKLIFT_LENGTH + 10.0)   # + mast / carriage
		var col    = CollisionShape2D.new()
		col.shape  = shape
		col.position = Vector2(0, -5.0)
		col.name   = "ForkliftCollision"
		add_child(col)

	_fork_area          = Area2D.new()
	_fork_area.name     = "ForkArea"
	_fork_area.position = Vector2(0, -(CARRIAGE_FACE + 30.0))
	var fork_shape      = RectangleShape2D.new()
	fork_shape.size     = Vector2(FORKLIFT_WIDTH + 16, 60)
	var fork_col        = CollisionShape2D.new()
	fork_col.shape      = fork_shape
	fork_col.name       = "ForkCol"
	_fork_area.add_child(fork_col)
	add_child(_fork_area)

	# Player-proximity zone: lets the forklift join the VesselInteractionManager
	# so [E] can "get in" even when parked near tanks (touching it = get in; if
	# several things are near, it shows up as "Get in Forklift" in the picker).
	_mount_area = Area2D.new()
	_mount_area.name = "MountArea"
	_mount_area.collision_layer = 0
	_mount_area.collision_mask = 1   # player
	var ma_shape = RectangleShape2D.new()
	ma_shape.size = Vector2(FORKLIFT_WIDTH + 56, FORKLIFT_LENGTH + 56)
	var ma_col = CollisionShape2D.new()
	ma_col.shape = ma_shape
	_mount_area.add_child(ma_col)
	add_child(_mount_area)
	_mount_area.body_entered.connect(_on_mount_body_entered)
	_mount_area.body_exited.connect(_on_mount_body_exited)

	_draw_placeholder()

func _on_mount_body_entered(b: Node) -> void:
	if b is CharacterBody2D and b.is_in_group("player"):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("register"):
			vim.register(self, self, "Get in Forklift")

func _on_mount_body_exited(b: Node) -> void:
	if b is CharacterBody2D and b.is_in_group("player"):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("unregister"):
			vim.unregister(self)

## Called by the VesselInteractionManager when the forklift wins the [E] contest.
func interact_from_manager() -> void:
	if is_driving:
		return
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and mover.has_method("_enter_forklift"):
		mover._enter_forklift(self)


func _has_collision() -> bool:
	for c in get_children():
		if c is CollisionShape2D:
			return true
	return false


# ═════════════════════════════════════════════════════════════════════════════
#  INPUT — turtle toggle (only while driving)
# ═════════════════════════════════════════════════════════════════════════════

func _unhandled_input(event: InputEvent) -> void:
	if not is_driving:
		return
	var key_t: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T
	var pad_y: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y
	if key_t or pad_y:
		turtle_mode = not turtle_mode
		_refresh_label()
		print("Forklift: turtle mode = ", turtle_mode)


# ═════════════════════════════════════════════════════════════════════════════
#  MOUNT / DISMOUNT
# ═════════════════════════════════════════════════════════════════════════════

func mount(player: CharacterBody2D) -> void:
	_player_ref = player
	is_driving  = true

	player.visible = false
	player.set_deferred("process_mode", Node.PROCESS_MODE_DISABLED)

	_camera = null
	for child in player.get_children():
		if child is Camera2D:
			_camera = child
			break
	if _camera:
		player.remove_child(_camera)
		add_child(_camera)
		_camera.position = Vector2.ZERO
		_camera.make_current()

	_build_seated(player)
	_refresh_label()
	# It's running the moment you sit down — no second E (user 12-17). Say how to go.
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("Forklift: W / RT drive · S / LT reverse · A D steer · E forks · Q get out", 3.0)
	print("Forklift: MOUNTED")


func dismount() -> void:
	if _player_ref == null:
		return
	is_driving  = false
	turtle_mode = false

	if carried_pallet:
		_drop_pallet()

	if _camera:
		remove_child(_camera)
		_player_ref.add_child(_camera)
		_camera.position = Vector2.ZERO
		_camera.make_current()
		_camera = null

	var side_dir = Vector2.RIGHT.rotated(rotation)
	_player_ref.global_position = global_position + side_dir * (FORKLIFT_WIDTH + 12)
	_player_ref.visible         = true
	_player_ref.set_deferred("process_mode", Node.PROCESS_MODE_INHERIT)
	_player_ref = null
	_refresh_label()
	print("Forklift: DISMOUNTED")


# ═════════════════════════════════════════════════════════════════════════════
#  DRIVING — rear-wheel-steered bicycle model
# ═════════════════════════════════════════════════════════════════════════════

func drive(throttle: float, steer: float, delta: float) -> void:
	if not is_driving or delta <= 0.0:
		velocity = Vector2.ZERO
		move_and_slide()
		_update_carried_pallet()
		return

	var spd_factor : float = TURTLE_FACTOR if turtle_mode else 1.0

	# Analog: a half-pressed trigger = half speed (keys give the full 1.0).
	var spd = 0.0
	if throttle > 0.1:
		spd = DRIVE_SPEED * spd_factor * clampf(throttle, 0.0, 1.0)
	elif throttle < -0.1:
		spd = REVERSE_SPEED * spd_factor * clampf(throttle, -1.0, 0.0)

	if abs(spd) < 0.1:
		velocity = Vector2.ZERO
		move_and_slide()
		_update_carried_pallet()
		return

	var forward   = Vector2.UP.rotated(rotation)
	var steer_rad = -steer * MAX_STEER_ANGLE
	var half_wb   = WHEELBASE / 2.0

	var front_axle = global_position + forward * half_wb
	var rear_axle  = global_position - forward * half_wb
	front_axle    += forward * spd * delta

	var rear_dir = Vector2.UP.rotated(rotation + steer_rad)
	rear_axle   += rear_dir * spd * delta

	var diff = front_axle - rear_axle
	if diff.length() > 0.1:
		rotation = atan2(diff.x, -diff.y)

	var desired_pos = (front_axle + rear_axle) / 2.0
	velocity = (desired_pos - global_position) / delta
	move_and_slide()

	_update_carried_pallet()


## Glue the carried pallet to the fork tips every physics frame.
## Works because sync_to_physics is set to false on pickup, so the physics
## engine cannot override our direct global_position writes.
func _update_carried_pallet() -> void:
	if carried_pallet == null or not is_instance_valid(carried_pallet):
		return
	carried_pallet.global_position = _fork_world_pos() + _lift_vec()
	carried_pallet.rotation        = rotation

## The carriage lift as a world vector (straight up the screen — heights draw upward).
func _lift_vec() -> Vector2:
	return _art.screen_up_world() * _lift_now if _art else Vector2.ZERO


# ═════════════════════════════════════════════════════════════════════════════
#  FORK INTERACTION  (E key while driving)
# ═════════════════════════════════════════════════════════════════════════════

func interact_fork() -> void:
	# (12-02) parked on the cooler's cave elevator: E opens it instead
	var cf = get_node_or_null("/root/CaveFreight")
	if cf and bool(cf.get("forklift_at_elevator")) and cf.get("_forklift") == self:
		cf.open_elevator_menu()
		return
	if carried_pallet:
		_try_stack_or_drop()
	else:
		_try_pickup()


func _try_pickup() -> void:
	# 1) Area2D overlap check
	if _fork_area:
		for body in _fork_area.get_overlapping_bodies():
			if _is_pallet(body) and not body.is_being_moved:
				_attach(body)
				return

	# 2) Distance fallback
	var fork_pos = _fork_world_pos()
	var root     = get_tree().current_scene
	if root:
		var best = {"node": null, "dist": 90.0}
		_scan_pallets(root, fork_pos, best)
		if best["node"] and not best["node"].is_being_moved:
			_attach(best["node"])
			return

	print("Forklift: no pallet in range")


func _attach(pallet: Node) -> void:
	# A stack of beer pallets: always lift the TOP one off.
	if pallet is Pallet:
		pallet = (pallet as Pallet).top_of_stack()
		(pallet as Pallet).unstack_from_below()
	carried_pallet        = pallet
	pallet.is_being_moved = true
	pallet.carried_by     = self

	# Disable pallet collision so it can't block the forklift.
	_set_pallet_collision(pallet, false)

	# Disable collision on every item riding this pallet (kegs, drums, etc.).
	# Without this the items land on the fork area and shove the forklift
	# backwards, and they block every drop attempt via _drop_spot_occupied().
	_set_cargo_collision(pallet, false)

	# CRITICAL: disable physics sync so the physics engine stops overwriting
	# the position we set manually each frame in _update_carried_pallet().
	pallet.sync_to_physics = false

	# Snap to forks immediately.
	pallet.global_position = _fork_world_pos() + _lift_vec()
	pallet.rotation        = rotation

	if _art:
		# Blender art: the pallet slots in between the layers by heading (_apply_layer_z).
		_apply_layer_z()
	else:
		# Placeholder: draw the forklift body OVER the pallet so the cab isn't hidden.
		if not has_meta("_base_z"):
			set_meta("_base_z", z_index)
		z_index = int(get_meta("_base_z")) + 2

	_refresh_label()
	print("Forklift: picked up '%s'" % pallet.name)

## Restore the forklift's normal draw order once it's no longer carrying.
func _restore_carry_z() -> void:
	_restore_load_z()
	if has_meta("_base_z"):
		z_index = int(get_meta("_base_z"))
		remove_meta("_base_z")


func _drop_pallet() -> void:
	if carried_pallet == null:
		return

	if _drop_spot_occupied():
		print("Forklift: space occupied — cannot drop here!")
		return

	# Place at current fork-tip world position; keep whatever rotation the
	# forklift is facing so the player can orient the pallet before dropping.
	carried_pallet.global_position = _fork_world_pos()

	# Hand physics control back to the engine.
	carried_pallet.sync_to_physics = true

	carried_pallet.is_being_moved  = false
	carried_pallet.carried_by      = null
	_set_pallet_collision(carried_pallet, true)
	_set_cargo_collision(carried_pallet, true)   # re-solidify kegs/items on pallet

	carried_pallet = null
	_restore_carry_z()
	_refresh_label()
	print("Forklift: dropped pallet at ", _fork_world_pos())


func _try_stack_or_drop() -> void:
	var target = _find_stack_target()
	# Pallets of finished cases stack as REAL pallets (2 high), never merged —
	# merging would throw away the top pallet's cases.
	if target is Pallet and carried_pallet is Pallet \
			and ((carried_pallet as Pallet).is_case_pallet() or (target as Pallet).is_case_pallet()):
		var bottom: Pallet = (target as Pallet).top_of_stack()
		if bottom.can_take_beer_stack(carried_pallet):
			var top: Pallet = carried_pallet
			carried_pallet = null
			top.is_being_moved = false
			top.carried_by = null
			_set_cargo_collision(top, true)
			_restore_load_z()          # before stack_on, which sets the stack's own z
			top.stack_on(bottom)
			_restore_carry_z()
			_refresh_label()
			print("Forklift: stacked beer pallet '%s' on '%s'" % [top.name, bottom.name])
		else:
			print("Forklift: can't stack there (beer pallets stack 2 high, cases on cases only)")
		return
	if target and carried_pallet is Pallet and not (carried_pallet as Pallet).is_empty():
		print("Forklift: only empty pallets merge into a stack")
		return
	if target:
		target.add_to_stack()
		var dropping        = carried_pallet
		carried_pallet      = null
		dropping.is_being_moved  = false
		dropping.carried_by      = null
		dropping.sync_to_physics = true
		_set_cargo_collision(dropping, true)
		dropping.queue_free()
		_restore_carry_z()
		_refresh_label()
		print("Forklift: stacked! (now %d high)" % target.stack_count)
		return
	_drop_pallet()


func _find_stack_target() -> Node:
	var fork_pos = _fork_world_pos()

	if _fork_area:
		for body in _fork_area.get_overlapping_bodies():
			if body == carried_pallet:
				continue
			if _is_pallet(body) and body.can_stack_more():
				return body

	var root = get_tree().current_scene
	if root:
		var best = {"node": null, "dist": 90.0}
		_scan_pallets(root, fork_pos, best)
		if best["node"] and best["node"] != carried_pallet and best["node"].can_stack_more():
			return best["node"]

	return null


# ═════════════════════════════════════════════════════════════════════════════
#  OCCUPIED-SPACE CHECK
# ═════════════════════════════════════════════════════════════════════════════

func _drop_spot_occupied() -> bool:
	var drop_pos    = _fork_world_pos()
	var space_state = get_world_2d().direct_space_state

	var shape      = RectangleShape2D.new()
	shape.size     = Vector2(60.0, 86.0)   # slightly inside 64×90 pallet footprint

	var query      = PhysicsShapeQueryParameters2D.new()
	query.shape    = shape
	query.transform = Transform2D(0.0, drop_pos)
	query.collision_mask = 1
	query.exclude  = [get_rid()]          # ignore the forklift itself

	var hits = space_state.intersect_shape(query, 1)
	return hits.size() > 0


# ═════════════════════════════════════════════════════════════════════════════
#  HELPERS
# ═════════════════════════════════════════════════════════════════════════════

func _is_pallet(node: Node) -> bool:
	return node.has_method("is_empty") and node.has_method("load_cargo")


func _scan_pallets(node: Node, pos: Vector2, best: Dictionary) -> void:
	if _is_pallet(node):
		var d = pos.distance_to(node.global_position)
		if d < best["dist"]:
			best["node"] = node
			best["dist"] = d
	for child in node.get_children():
		_scan_pallets(child, pos, best)


## Where a pallet on the forks has its centre: its back edge on the carriage face.
func _fork_world_pos() -> Vector2:
	var half: float = 45.0
	if carried_pallet != null and is_instance_valid(carried_pallet) and carried_pallet.has_method("_pd"):
		half = float(carried_pallet.call("_pd")) * 0.5
	return global_position + Vector2.UP.rotated(rotation) * (CARRIAGE_FACE + half)


func _set_pallet_collision(pallet: Node, enabled: bool) -> void:
	# Disabling is IMMEDIATE (direct set), not deferred. _attach() snaps the
	# pallet onto the fork the same frame; if the disable waited until end-of-
	# frame, the physics step in between would see a solid pallet overlapping the
	# forklift and eject it backwards (through walls — worse on the wide 1/2 BBL
	# pallet). Re-enabling stays deferred so a drop never ejects the forklift.
	for child in pallet.get_children():
		if child is CollisionShape2D:
			if enabled:
				child.set_deferred("disabled", false)
			else:
				child.disabled = true


## Disable / re-enable collision on every item registered in pallet.cargo_nodes.
## Called on pickup (disable) and drop (enable) so cargo doesn't push the forklift.
func _set_cargo_collision(pallet: Node, enabled: bool) -> void:
	if not (pallet is Pallet):
		return
	for item in pallet.cargo_nodes:
		if not is_instance_valid(item):
			continue
		for child in item.get_children():
			if child is CollisionShape2D:
				if enabled:
					child.set_deferred("disabled", false)
				else:
					child.disabled = true   # immediate — prevents pickup eject


# ═════════════════════════════════════════════════════════════════════════════
#  PLACEHOLDER DRAWING
# ═════════════════════════════════════════════════════════════════════════════

func _draw_placeholder() -> void:
	if _build_art():
		_add_label(Vector2(-FORKLIFT_WIDTH / 2.0 - 10, FORKLIFT_LENGTH / 2.0 + 4))
		return
	_rect           = ColorRect.new()
	_rect.color     = body_color
	_rect.size      = Vector2(FORKLIFT_WIDTH, FORKLIFT_LENGTH)
	_rect.position  = Vector2(-FORKLIFT_WIDTH / 2.0, -FORKLIFT_LENGTH / 2.0)
	_rect.name      = "ForkliftBody"
	add_child(_rect)

	var cab         = ColorRect.new()
	cab.color       = body_color.darkened(0.2)
	cab.size        = Vector2(FORKLIFT_WIDTH - 6, 28)
	cab.position    = Vector2(-(FORKLIFT_WIDTH - 6) / 2.0, 4)
	cab.name        = "Cab"
	add_child(cab)

	for side in [-1, 1]:
		var tine      = ColorRect.new()
		tine.color    = Color(0.05, 0.05, 0.05, 1.0)   # black forks — easy to see
		tine.size     = Vector2(6, 24)
		tine.position = Vector2(side * 12 - 3, -FORKLIFT_LENGTH / 2.0 - 22)
		tine.name     = "Tine"
		add_child(tine)

	for wy in [-18, 18]:
		for wx in [-1, 1]:
			var wheel      = ColorRect.new()
			wheel.color    = Color(0.15, 0.15, 0.15, 1.0)
			wheel.size     = Vector2(6, 10)
			wheel.position = Vector2(wx * (FORKLIFT_WIDTH / 2.0 - 1), wy - 5)
			wheel.name     = "Wheel"
			add_child(wheel)

	_add_label(Vector2(-FORKLIFT_WIDTH / 2.0 - 10, -FORKLIFT_LENGTH / 2.0 - 28))


func _add_label(at: Vector2) -> void:
	_label = Label.new()
	_label.name = "ForkliftLabel"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = at
	_label.size     = Vector2(FORKLIFT_WIDTH + 20, 16)
	_label.add_theme_font_size_override("font_size", 9)
	add_child(_label)
	_refresh_label()


func _refresh_label() -> void:
	if _label == null:
		return
	if is_driving:
		var base = "Forklift"
		if turtle_mode:
			base += " [TURTLE]"
		if carried_pallet:
			base += " [pallet]"
		_label.text = base
	else:
		_label.text = "Forklift (park)"


# ═════════════════════════════════════════════════════════════════════════════
#  BLENDER ART  (user 12-03: "remake the forklift in Blender, see the player
#  sitting in it, pick a pallet up with the forks, pallet not over the forklift")
# ═════════════════════════════════════════════════════════════════════════════
# HeadingArt shows the 32-heading renders. Layers, back → front:
#   shadow · tines · carriage · back · DRIVER · front
# "front" is the part of the truck nearer the camera than the driver's hip (seat
# back, dash, steering wheel, guard posts), so the player sits IN the seat.
# A carried pallet slots in by heading: forks pointing up the screen → pallet behind
# the carriage + body (tines under it); pointing down → pallet in front of it all.

const _PA := preload("res://scripts/player/player_animator.gd")

func _build_art() -> bool:
	var paint := "orange" if body_color.h < 0.09 else "yellow"
	var a := HeadingArt.new()
	a.name = "ForkliftArt"
	add_child(a)
	if not a.setup(ART_DIR, "forklift_meta.json", [["shadow", "shadow"], ["tines", "tines"],
			["carriage", "carriage"], ["back", paint + "_back"], ["front", paint + "_front"]]):
		a.queue_free()
		return false
	a.lift_roles = ["tines", "carriage"]
	_driver = Sprite2D.new()
	_driver.name = "Driver"
	_driver.centered = false
	_driver.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_driver.visible = false
	a.add_child(_driver)
	a.move_child(_driver, a.sprite("front").get_index())
	_art = a
	_apply_layer_z()
	return true

func _process(delta: float) -> void:
	if _art == null:
		return
	if _z_pallet != null and _z_pallet != carried_pallet:
		_restore_load_z()        # taken off the forks by something else (cave freight)
	var target: float = float(_art.meta.get("lift_px", 8.4)) if carried_pallet else 0.0
	_lift_now = move_toward(_lift_now, target, delta * 40.0)
	_art.lift = _lift_now
	_art.refresh()
	_apply_layer_z()
	if carried_pallet and is_instance_valid(carried_pallet) and is_driving:
		_update_carried_pallet()
	_update_driver()
	_place_label()

## z (relative to this node) per layer, and the carried pallet + its cargo in between.
func _apply_layer_z() -> void:
	if _art == null:
		return
	var toward: bool = _art.forks_toward_camera()
	var body_z: int = 0 if toward else 4
	var zs := {"shadow": 0, "tines": 1 if toward else 0, "carriage": 1 if toward else 4,
			"back": body_z, "front": body_z}
	for role in zs:
		var s := _art.sprite(role)
		if s:
			s.z_index = zs[role]
	if _driver:
		_driver.z_index = body_z
	if carried_pallet != null and is_instance_valid(carried_pallet):
		_set_load_z(carried_pallet, z_index + (2 if toward else 1))

func _set_load_z(p: Node, z: int) -> void:
	if _z_pallet != p:
		_restore_load_z()
		_z_pallet = p
	var items: Array = [p]
	if p is Pallet:
		items.append_array((p as Pallet).cargo_nodes)
	for it in items:
		if it is CanvasItem and is_instance_valid(it):
			if not it.has_meta("_fl_z0"):
				it.set_meta("_fl_z0", it.z_index)
			it.z_index = z

func _restore_load_z() -> void:
	var p := _z_pallet
	_z_pallet = null
	if p == null or not is_instance_valid(p):
		return
	var items: Array = [p]
	if p is Pallet:
		items.append_array((p as Pallet).cargo_nodes)
	for it in items:
		if it is CanvasItem and is_instance_valid(it) and it.has_meta("_fl_z0"):
			it.z_index = int(it.get_meta("_fl_z0"))
			it.remove_meta("_fl_z0")

## The seated player: their own sprite, picked by the way the truck faces on screen.
func _update_driver() -> void:
	if _driver == null:
		return
	_driver.visible = is_driving and _player_ref != null and not _seated.is_empty()
	if not _driver.visible:
		return
	var info: Array = _PA.facing_to_dir(Vector2.UP.rotated(_art.frame_index() * HeadingArt.STEP))
	var d: String = str(info[0])
	var key: String = d if d == "s" or d == "n" else "e"
	var tex: Texture2D = _seated.get(key, _seated.values()[0])
	_driver.texture = tex
	_driver.flip_h = bool(info[1])
	_driver.offset = -Vector2(tex.get_width() * 0.5, float(tex.get_meta("hip", tex.get_height())))
	_driver.scale = _driver_scale
	_driver.position = _art.meta_point("hip")
	_driver.rotation = -_art.residual()

## Seated poses built from the player's own idle frames (the creator has no sitting
## art): down = torso + a short lap, up = torso (the seat back hides the hips),
## side = torso + legs turned forward along the seat.
func _build_seated(player: Node) -> void:
	_seated.clear()
	var spr: AnimatedSprite2D = null
	for c in player.get_children():
		if c is AnimatedSprite2D and c.visible:
			spr = c
	if spr == null or spr.sprite_frames == null:
		return
	_driver_scale = spr.scale.abs()
	var sf := spr.sprite_frames
	for key in ["s", "n", "e"]:
		var an: String = "idle_" + str(key)
		if not sf.has_animation(an):
			an = "idle_s"
		if not sf.has_animation(an) or sf.get_frame_count(an) == 0:
			continue
		var t := sf.get_frame_texture(an, 0)
		var img: Image = t.get_image() if t else null
		if img == null:
			continue
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		var st := _seat_image(img, key)
		if st:
			_seated[key] = st

static func _seat_image(img: Image, key: String) -> ImageTexture:
	var w := img.get_width()
	var h := img.get_height()
	var top := -1
	var feet := -1
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a > 0.1:
				if top < 0:
					top = y
				feet = y + 1
				break
	if top < 0:
		return null
	var legs := maxi(2, int(round((feet - top) * 0.22)))
	var hip := feet - legs
	var out: Image
	match key:
		"n":
			out = Image.create(w, hip, false, Image.FORMAT_RGBA8)
			out.blit_rect(img, Rect2i(0, 0, w, hip), Vector2i.ZERO)
		"s":
			var lap := img.get_region(Rect2i(0, hip, w, legs))
			var lh := maxi(1, int(ceil(legs * 0.5)))
			lap.resize(w, lh, Image.INTERPOLATE_NEAREST)
			out = Image.create(w, hip + lh, false, Image.FORMAT_RGBA8)
			out.blit_rect(img, Rect2i(0, 0, w, hip), Vector2i.ZERO)
			out.blit_rect(lap, Rect2i(0, 0, w, lh), Vector2i(0, hip))
		_:
			var c0 := w
			var c1 := -1
			for y in range(hip, feet):
				for x in w:
					if img.get_pixel(x, y).a > 0.1:
						c0 = mini(c0, x)
						c1 = maxi(c1, x)
			if c1 < c0:
				return null
			var lw := c1 - c0 + 1
			# legs turned 90°: hip end at the back, shoes forward (toes up)
			var rot := Image.create(legs, lw, false, Image.FORMAT_RGBA8)
			for sy in legs:
				for sx in lw:
					rot.set_pixel(sy, lw - 1 - sx, img.get_pixel(c0 + sx, hip + sy))
			rot.resize(int(round(legs * 1.6)), maxi(2, int(round(lw * 0.7))), Image.INTERPOLATE_NEAREST)
			var ext := rot.get_width()
			out = Image.create(w + ext * 2, hip + rot.get_height(), false, Image.FORMAT_RGBA8)
			out.blit_rect(rot, Rect2i(Vector2i.ZERO, rot.get_size()), Vector2i(ext + c0, hip - 1))
			var torso := img.get_region(Rect2i(0, 0, w, hip))
			out.blend_rect(torso, Rect2i(0, 0, w, hip), Vector2i(ext, 0))
	var tex := ImageTexture.create_from_image(out)
	tex.set_meta("hip", hip)
	return tex

## The name label reads upright on screen and sits just under the truck, whichever
## way it faces (meta base 0 = TaproomView's own label pass computes the same angle).
func _place_label() -> void:
	if _label == null:
		return
	_label.set_meta(&"tv_label_base", 0.0)
	var tv := get_node_or_null("/root/TaproomView")
	var r: float = (float(tv.get("angle")) if tv else 0.0) - global_rotation
	_label.pivot_offset = _label.size * 0.5
	_label.rotation = r
	_label.position = Vector2(0, 50).rotated(r) - _label.size * 0.5
