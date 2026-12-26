extends Node

# This autoload handles player movement, camera, and scene transitions.
# Works WITHOUT needing a script attached to the Player node.
#
# Vehicle modes:
#   WALKING     — normal player control
#   PALLET_JACK — player pushes/pulls a pallet jack (75 % walk speed)
#   FORKLIFT    — player rides inside the forklift (260 px/s, faster than walk)

var player: CharacterBody2D = null
var speed = 200.0
var run_speed = 320.0
var camera: Camera2D = null
var is_transitioning = false
## Doors ignore body_entered for this long after a scene loads, so spawning the
## player overlapping a door (e.g. the return door) can't instantly bounce them
## back. Counts down in _physics_process.
var _door_cooldown: float = 0.0

# ── Vehicle / tool modes ─────────────────────────────────────────────────────
enum Mode { WALKING, PALLET_JACK, FORKLIFT }
var mode : int = Mode.WALKING

## True while something else owns the left stick / WASD (e.g. the controller
## floor-build cursor) — the player stands still and doesn't interact.
var movement_locked: bool = false

## Currently-grabbed pallet jack (only valid in PALLET_JACK mode).
var active_jack : Node = null
## Currently-driven forklift (only valid in FORKLIFT mode).
var active_forklift : Node = null
## Last direction the player was facing.
var last_facing : Vector2 = Vector2.DOWN

# Scene paths
const INSIDE_SCENE  = "res://scenes/main.tscn"
const OUTSIDE_SCENE = "res://scenes/outside.tscn"
## Each place's own loading screen (the forest shows your map, the cave your headlamp...).
const PLACE_LOADING = preload("res://scripts/ui/nl_place_loading.gd")

# Where to spawn after transition
var spawn_position: Vector2 = Vector2.ZERO
var has_custom_spawn = false

# ── Auto-walk (used by hose-attach flow) ─────────────────────────────────────
signal auto_walk_cancelled()
var _is_auto_walking: bool = false
var _auto_walk_target: Vector2 = Vector2.ZERO
var _auto_walk_callback: Callable = Callable()
const AUTO_WALK_ARRIVE_DIST: float = 48.0

func walk_to(target: Vector2, on_arrive: Callable) -> void:
	_auto_walk_target  = target
	_auto_walk_callback = on_arrive
	_is_auto_walking   = true

func cancel_auto_walk() -> void:
	_is_auto_walking    = false
	_auto_walk_callback = Callable()
	auto_walk_cancelled.emit()


# ═════════════════════════════════════════════════════════════════════════════
#  SETUP
# ═════════════════════════════════════════════════════════════════════════════

func _ready():
	get_tree().node_added.connect(_on_node_added)
	await get_tree().process_frame
	_setup_scene()


func _setup_scene():
	player          = null
	camera          = null
	movement_locked = false
	is_transitioning = false
	mode            = Mode.WALKING
	active_jack     = null
	active_forklift = null
	_door_cooldown  = 0.6   # ignore door triggers briefly after a load
	_find_player()
	_connect_doors()
	# a forklift that just drove into this scene re-mounts the player now that
	# they exist (CaveFreight — the cave's Band 3 cold storage)
	var cf = get_node_or_null("/root/CaveFreight")
	if cf and cf.has_method("on_player_ready"):
		cf.on_player_ready.call_deferred()


func _find_player():
	var root = get_tree().current_scene
	if root == null:
		return
	player = _search(root, "Player")
	if player:
		print("PLAYER READY - MOVER CONNECTED!")
		player.motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
		if has_custom_spawn:
			player.position = spawn_position
			has_custom_spawn = false
		# Reuse an existing camera (the scene's own, or one we already made).
		# Creating a fresh Camera2D every _setup_scene() left multiple cameras
		# all calling make_current() — the viewport flickered between them and
		# the whole view jittered. Never make more than one.
		camera = _find_existing_camera(player)
		if camera == null:
			camera = Camera2D.new()
			camera.name = "PlayerCamera"
			camera.zoom = Vector2(1.0, 1.0)
			camera.position_smoothing_enabled = true
			camera.position_smoothing_speed   = 8.0
			player.add_child(camera)
		camera.make_current()
		apply_walk_smooth()
	else:
		print("WARNING: Player node not found in scene")


## Smooth motion: draw the walker and camera between physics ticks, without
## snapping to whole pixels. Pixel snap + camera smoothing was the hitch.
func apply_walk_smooth() -> void:
	var gs = get_node_or_null("/root/GraphicsSettings")
	if gs != null and gs.has_method("apply_walk"):
		gs.apply_walk(player, camera)


## Returns the first Camera2D already parented under the player, or null.
func _find_existing_camera(p: Node) -> Camera2D:
	for child in p.get_children():
		if child is Camera2D:
			return child as Camera2D
	return null


func _connect_doors():
	var root = get_tree().current_scene
	if root == null:
		return
	var doors = _find_all_areas(root)
	for door in doors:
		if door.name == "DoorToOutside":
			if not door.body_entered.is_connected(_on_door_to_outside):
				door.body_entered.connect(_on_door_to_outside)
		elif door.name == "DoorToInside":
			if not door.body_entered.is_connected(_on_door_to_inside):
				door.body_entered.connect(_on_door_to_inside)


func _on_door_to_outside(_body):
	if is_transitioning or _door_cooldown > 0.0 or _body != player:
		return
	is_transitioning = true
	# Snapshot the brewery's live tank/keg state before main.tscn is freed, so it
	# survives the trip outside and gets restored on the way back in.
	SaveSystem.snapshot_scene_data()
	# South of the building's south wall, clear of the outside DoorToInside zone
	# (~y 417–447) so we don't spawn overlapping it and bounce straight back in.
	spawn_position   = Vector2(1100, 500)
	# The entrance moves south when squares are built in front of it.
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("outside_exit_spawn"):
		spawn_position = sg.outside_exit_spawn("brewery")
	has_custom_spawn = true
	_change_scene(OUTSIDE_SCENE)


func _on_door_to_inside(_body):
	if is_transitioning or _door_cooldown > 0.0 or _body != player:
		return
	is_transitioning = true
	# No-op unless we're leaving the brewery, but keep it for symmetry/safety.
	SaveSystem.snapshot_scene_data()
	spawn_position   = Vector2(1000, 1150)
	# Arrive just inside the exit, wherever south expansion has moved it.
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("interior_entry_spawn"):
		spawn_position = sg.interior_entry_spawn("brewery")
	has_custom_spawn = true
	_change_scene(INSIDE_SCENE)


## Generic scene transition used by SceneDoor (door.gd). Loads `scene_path` and
## places the player at `spawn` there. Same transition guards as the named doors.
## `from_menu` = the player picked this in a menu (the car's destination list), so
## skip the door cooldown: that only guards walk-in door triggers, and it can't
## count down while a menu has the game paused (back from a drive you spawn at the
## van, its menu opens inside the cooldown, and every choice was silently ignored).
func go_to(scene_path: String, spawn: Vector2, from_menu: bool = false) -> void:
	if is_transitioning or (_door_cooldown > 0.0 and not from_menu):
		return
	var carry = get_node_or_null("/root/CarryState")
	if carry and not from_menu and carry.scene_block_reason(scene_path) != "":
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast(carry.scene_block_reason(scene_path), 3.0)
		_door_cooldown = 1.0
		return
	if scene_path == "" or not ResourceLoader.exists(scene_path):
		push_warning("[PlayerMover] go_to: scene not found: %s" % scene_path)
		return
	is_transitioning = true
	# Snapshot brewery state before any scene swap (no-op when not in the brewery).
	SaveSystem.snapshot_scene_data()
	spawn_position   = spawn
	has_custom_spawn = true
	_change_scene(scene_path)



## Changes scene behind the place's own loading screen (nl_place_loading.gd) when
## it has one, otherwise straight away as before. The screen hangs off this
## autoload, not the tree root (a new root child reads as "a new scene arrived"
## in _on_node_added), and snapshots the brewery again just before the swap so
## nothing that changed while it showed is lost.
func _change_scene(path: String) -> void:
	movement_locked = true
	if PLACE_LOADING.try_go_to(get_tree(), path, self, SaveSystem.snapshot_scene_data):
		return
	get_tree().change_scene_to_file(path)

func _on_node_added(_node):
	# A scene change adds the new scene's root as a direct child of the tree
	# root. We can't rely on comparing against get_tree().current_scene here:
	# during change_scene_to_file() the new root is added to the tree BEFORE
	# current_scene is repointed at it, so that equality is often false at this
	# moment. When it failed, _setup_scene() never ran — doors went unconnected
	# and is_transitioning stayed stuck true, freezing the player (the "exit
	# stops working" bug). Detect the new scene root by its parent instead.
	if _node.get_parent() == get_tree().root:
		await get_tree().process_frame
		_setup_scene()


# ═════════════════════════════════════════════════════════════════════════════
#  INPUT
# ═════════════════════════════════════════════════════════════════════════════

func _unhandled_input(event: InputEvent) -> void:
	# Escape — cancel auto-walk (hose-drag flow etc.)
	if event.is_action_pressed("ui_cancel"):
		if _is_auto_walking:
			cancel_auto_walk()
			get_viewport().set_input_as_handled()
			return

	# E key — interact
	if event.is_action_pressed("interact") and not movement_locked:
		_handle_interact()

	# Q key / pad B — dismount forklift / let go of the pallet jack
	var pad_b: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
	if (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_Q) or pad_b:
		if mode == Mode.FORKLIFT and active_forklift:
			_exit_forklift()
		elif mode == Mode.PALLET_JACK and active_jack:
			_release_jack()


# ═════════════════════════════════════════════════════════════════════════════
#  PHYSICS — movement per mode
# ═════════════════════════════════════════════════════════════════════════════

func _physics_process(delta):
	if _door_cooldown > 0.0:
		_door_cooldown -= delta
	if player == null or is_transitioning:
		return

	match mode:
		Mode.WALKING:
			_walk(_get_input_dir())
		Mode.PALLET_JACK:
			_walk_with_jack(_get_input_dir())
		Mode.FORKLIFT:
			_drive_forklift(delta)


func _get_input_dir() -> Vector2:
	if movement_locked:
		return Vector2.ZERO
	# Auto-walk overrides WASD until player arrives or presses Escape.
	if _is_auto_walking and player != null:
		var diff := _auto_walk_target - player.global_position
		if diff.length() < AUTO_WALK_ARRIVE_DIST:
			_is_auto_walking = false
			var cb := _auto_walk_callback
			_auto_walk_callback = Callable()
			if cb.is_valid():
				cb.call()
			return Vector2.ZERO
		return diff.normalized()

	# WASD / arrows AND the left stick, via the move_* actions (analog + deadzone).
	# Turned taproom view: "up" on screen is world east, so rotate into the world.
	var v := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var tv := get_node_or_null("/root/TaproomView")
	if tv and v != Vector2.ZERO:
		v = v.rotated(float(tv.get("input_angle")))   # held keys keep their way through a swing
	return v


# ── WALKING ──────────────────────────────────────────────────────────────────

func _walk(dir: Vector2) -> void:
	if dir.length() > 0.1:
		last_facing = dir
	# No sprinting while dragging a hose — you're hauling heavy rubber
	var is_dragging = player.get("is_dragging_hose") == true
	var current_speed: float
	if is_dragging:
		current_speed = speed * 0.25  # 25% walk speed, no sprinting
	elif Input.is_action_pressed("run"):
		current_speed = run_speed
	else:
		current_speed = speed
	# pushing a loaded wheelbarrow is slow (CarryState)
	var carry = get_node_or_null("/root/CarryState")
	if carry:
		current_speed *= float(carry.speed_mult())
	if dir == Vector2.ZERO:
		player.velocity = Vector2.ZERO   # crisp stop — no residual drift into walls
	else:
		var target_velocity: Vector2 = dir * current_speed
		# Smooths direction changes without the one-frame diagonal spike.
		player.velocity = player.velocity.lerp(target_velocity, 25.0 * get_physics_process_delta_time())
	player.move_and_slide()


# ── PALLET JACK ──────────────────────────────────────────────────────────────

func _walk_with_jack(dir: Vector2) -> void:
	if active_jack == null:
		return
	# Handle steering: stick toward the forks = push, away = pull, sideways =
	# swing the jack. The jack moves the player (it owns the move_and_slide).
	active_jack.push_and_steer(player, dir, speed, get_physics_process_delta_time())
	last_facing = active_jack.heading   # player faces the jack they're holding


# ── FORKLIFT ─────────────────────────────────────────────────────────────────

func _drive_forklift(delta: float) -> void:
	if active_forklift == null:
		return
	# Gas pedal: RT (or W/Up) = forward, LT (or S/Down) = reverse — analog on
	# the triggers. Left stick X (or A/D) = rear-wheel steering. Stick Y no
	# longer drives, so steering with the stick never creeps the truck.
	var throttle: float = Input.get_action_strength("gas") - Input.get_action_strength("brake")
	var steer: float = Input.get_axis("move_left", "move_right")

	active_forklift.drive(throttle, steer, delta)

	# Update last_facing from forklift's heading (for consistency)
	last_facing = Vector2.UP.rotated(active_forklift.rotation)


# ═════════════════════════════════════════════════════════════════════════════
#  INTERACTION
# ═════════════════════════════════════════════════════════════════════════════

func _handle_interact() -> void:
	match mode:
		Mode.WALKING:
			_interact_walking()
		Mode.PALLET_JACK:
			_interact_with_jack()
		Mode.FORKLIFT:
			_interact_with_forklift()


func _interact_walking() -> void:
	var nearest = _find_nearest_interactable(120.0)
	if nearest == null:
		return
	if nearest.has_method("mount"):
		_enter_forklift(nearest)
	elif nearest.has_method("grab"):
		_grab_jack(nearest)


func _interact_with_jack() -> void:
	if active_jack == null:
		return
	# E / pad A: lift the pallet on the forks, or lower the lifted one (you keep
	# the handle). Nothing on/near the forks → let go of the jack.
	if active_jack.interact():
		return
	_release_jack()


func _release_jack() -> void:
	if active_jack == null:
		return
	active_jack.release(player)
	if active_jack.is_grabbed:
		return   # couldn't set the pallet down here — still holding it
	active_jack = null
	mode = Mode.WALKING
	print("PlayerMover: released pallet jack → WALKING")


func _interact_with_forklift() -> void:
	if active_forklift:
		active_forklift.interact_fork()


# ── Enter / exit vehicles ────────────────────────────────────────────────────

func _grab_jack(jack: Node) -> void:
	active_jack = jack
	jack.grab(player)
	mode = Mode.PALLET_JACK
	print("PlayerMover: grabbed jack → PALLET_JACK")


func _enter_forklift(forklift: Node) -> void:
	active_forklift = forklift
	forklift.mount(player)
	mode = Mode.FORKLIFT
	print("PlayerMover: entered forklift → FORKLIFT")


func _exit_forklift() -> void:
	if active_forklift:
		active_forklift.dismount()
		active_forklift = null
		var cf = get_node_or_null("/root/CaveFreight")
		if cf and cf.has_method("player_climbed_out"):
			cf.player_climbed_out()
	mode = Mode.WALKING
	print("PlayerMover: exited forklift → WALKING")


## Convenience helper for other systems that need to know the current mode
## without importing the enum.
func is_in_forklift() -> bool:
	return mode == Mode.FORKLIFT


# ═════════════════════════════════════════════════════════════════════════════
#  HELPERS — scene-tree scanning
# ═════════════════════════════════════════════════════════════════════════════

func _find_all_areas(node: Node) -> Array:
	var result = []
	if node is Area2D:
		result.append(node)
	for child in node.get_children():
		result.append_array(_find_all_areas(child))
	return result


func _search(node: Node, target: String) -> Node:
	if node.name == target:
		return node
	for child in node.get_children():
		var r = _search(child, target)
		if r:
			return r
	return null


## Find the nearest pallet jack or forklift within `radius` of the player.
## Uses a Dictionary so the recursive scan can update the best match
## (GDScript passes primitives by value, but Dictionaries by reference).
func _find_nearest_interactable(radius: float) -> Node:
	if player == null:
		return null
	var root = get_tree().current_scene
	if root == null:
		return null
	var best = {"node": null, "dist": radius}
	_scan_interactables(root, best)
	return best["node"]


func _scan_interactables(node: Node, best: Dictionary) -> void:
	if node.has_method("grab") or node.has_method("mount"):
		var d = player.global_position.distance_to(node.global_position)
		if d < best["dist"]:
			best["node"] = node
			best["dist"] = d
	for child in node.get_children():
		_scan_interactables(child, best)


## Find the nearest pallet within `radius` of a given point.
## Used by the pallet jack and forklift to detect pallets by distance.
func _find_nearest_pallet_to(pos: Vector2, radius: float) -> Node:
	var root = get_tree().current_scene
	if root == null:
		return null
	var best = {"node": null, "dist": radius}
	_scan_pallets(root, pos, best)
	return best["node"]


func _scan_pallets(node: Node, pos: Vector2, best: Dictionary) -> void:
	if node.has_method("is_empty") and node.has_method("load_cargo"):
		var d = pos.distance_to(node.global_position)
		if d < best["dist"]:
			best["node"] = node
			best["dist"] = d
	for child in node.get_children():
		_scan_pallets(child, pos, best)
