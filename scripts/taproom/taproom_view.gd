extends Node
## TaproomView (autoload) — while the taproom is OPEN the camera turns 90° so the
## EAST wall (the tap wall) sits at the top of the screen; north is on the left.
## Closed = the normal north-up brewery view.
##
## Everything that cares reads `angle` (radians: 0 = normal, PI/2 = turned):
##   * the camera rotates by `angle` (east → screen up),
##   * player input is rotated into the world (screen_to_world),
##   * standing sprites (player, customers, furniture art) set rotation = angle so
##     they stay upright on screen while the room turns under them,
##   * 8-way facing is picked in SCREEN space (world_to_screen).
## `turned` is the ART state: it flips at the middle of the swing, under the dark,
## and `view_swapped` tells art to swap front/side renders right then.
##
## Godot's Camera2D limits ignore rotation, so while the view is turned the camera
## goes top_level and this script clamps it itself (`_clamp_turned_camera`).

signal view_swapped(turned: bool)
signal angle_changed(angle: float)
## The opening swing is done: room lights come on one by one (TaproomLights).
signal lights_up()

const TURNED_ANGLE := PI * 0.5
## World area the turned camera may show (x = depth now: walk-in edge → east wall).
const TURNED_BOUNDS := Rect2(1150, -8, 1780, 1208)   # x end 2930: past the tap wall to the end of the patio lawn (PatioState.LAWN — room y -900 = world x 2920; the walk-in container reaches -867)
const SHADE_COLOR := Color(0.03, 0.025, 0.02, 1.0)
const DIM_IN_SEC := 0.3        # closing only (opening arrives already black)
const SWING_SEC := 0.55
const LIGHTS_UP_SEC := 0.6
const SWING_SHADE := 0.86      # how dark the room stays while it turns

var angle: float = 0.0
var turned: bool = false
## The angle PLAYER INPUT is read at. It only catches up with `angle` once the
## stick / keys are let go, so holding "down" to walk out of the taproom keeps
## walking the same way through a swing instead of suddenly turning.
var input_angle: float = 0.0

var _tween: Tween = null
var _layer: CanvasLayer = null
var _shade: ColorRect = null
var _cam: Camera2D = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 118   # under TaproomTransition (120) so its black hands off cleanly
	add_child(_layer)
	_shade = ColorRect.new()
	_shade.color = Color(SHADE_COLOR, 0.0)
	_shade.anchor_right = 1.0
	_shade.anchor_bottom = 1.0
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_shade)
	var gm := get_node_or_null("/root/GameManager")
	if gm and gm.has_signal("taproom_mode_changed"):
		gm.taproom_mode_changed.connect(_on_taproom_mode_changed)


# ── The room frame ───────────────────────────────────────────────────────────
# World/Taproom is turned as ONE unit (user 12-03: taps on the EAST wall): its
# children keep their old, tuned coordinates — the old north back-bar wall (y 20)
# lands on the east wall (x 2000), the old west end (x 1330) on the north wall.
# So "room-local" == the old world frame, and taproom data saved in old world
# coords (added taps, loose glasses, fixture spots) is simply room-local now.
#   world = (2020 - local.y, local.x - 1330)
const ROOM_ROT := PI * 0.5
const ROOM_ORIGIN := Vector2(2020, -1330)
const FACINGS := ["south", "west", "north", "east"]   # each step = +90° on screen

## Turn World/Taproom into place (main_scene calls this first thing in _ready).
func place_room(main: Node) -> void:
	var r := main.get_node_or_null("World/Taproom") as Node2D
	if r:
		r.rotation = ROOM_ROT
		r.position = ROOM_ORIGIN
		var bs := r.get_node_or_null("BarSign")   # OPEN/CLOSED board: keep it readable
		if bs:
			bs.add_to_group("room_upright")

func room() -> Node2D:
	var s := get_tree().current_scene
	return s.get_node_or_null("World/Taproom") as Node2D if s else null

func room_to_world(p: Vector2) -> Vector2:
	var r := room()
	return r.to_global(p) if r else p

func world_to_room(p: Vector2) -> Vector2:
	var r := room()
	return r.to_local(p) if r else p

## A world direction / offset expressed along the room's own axes.
func world_dir_to_room(v: Vector2) -> Vector2:
	var r := room()
	return v.rotated(-r.global_rotation) if r else v

func room_dir_to_world(v: Vector2) -> Vector2:
	var r := room()
	return v.rotated(r.global_rotation) if r else v

## Rotation that keeps a sprite INSIDE the room upright on screen (0 when turned).
func room_upright_rot() -> float:
	var r := room()
	return angle - (r.global_rotation if r else 0.0)

## Quarter turns the room is drawn at on screen (0 when turned, 1 closed). Follows
## the ART state (`turned`, which flips mid-swing), not the in-between angle.
func room_screen_quarters() -> int:
	var r := room()
	var net: float = (r.global_rotation if r else 0.0) - (TURNED_ANGLE if turned else 0.0)
	return posmod(int(round(net / (PI * 0.5))), 4)

## A room-local facing ("south" = front toward room +y) as it looks on screen now.
func room_facing_on_screen(f: String) -> String:
	var i := FACINGS.find(f)
	if i < 0:
		return f
	return FACINGS[(i + room_screen_quarters()) % 4]

## A WORLD node's facing ("south" = front toward +y) as it reads on screen now — for
## brewery things the turned view also shows (the walk-in cooler's hop shelf / scale).
func facing_on_screen(f: String, node: Node2D) -> String:
	var i := FACINGS.find(f)
	if i < 0 or node == null:
		return f
	var net: float = node.global_rotation - (TURNED_ANGLE if turned else 0.0)
	return FACINGS[(i + posmod(int(round(net / (PI * 0.5))), 4)) % 4]

## Rotation for drawing inside `n` so it stands upright on screen (0 unturned).
func upright_rot_for(n: CanvasItem) -> float:
	if n == null:
		return 0.0
	return angle - n.get_global_transform().get_rotation()

## Keep standing art inside the room upright on screen: every node in the
## "room_upright" group (stools, chairs, tables, glasses…) and every Label in the
## room. Runs on every angle step, so they stay upright through the swing too.
func apply_room_upright() -> void:
	var r := room()
	if r == null:
		return
	var rot := room_upright_rot()
	for n in get_tree().get_nodes_in_group("room_upright"):
		if n is Node2D and r.is_ancestor_of(n):
			(n as Node2D).rotation = rot
	var world := r.get_parent()
	if world:
		_upright_labels(world, TURNED_BOUNDS.grow(260))
	# World things parked outside World (the cooler's comp-entry zone sits on the scene root)
	for extra in get_tree().get_nodes_in_group("view_upright_labels"):
		if world == null or not world.is_ancestor_of(extra):
			_upright_labels(extra, TURNED_BOUNDS.grow(260))

const _LABEL_BASE := &"tv_label_base"

## Every Label in World that the turned camera can see (room signs, "You" over the
## player, "Logistics Area"…) reads upright on screen: rotation = its own original
## tilt + view angle − whatever its parents are turned by. The original tilt is
## kept in meta, so closing puts each one back exactly.
func _upright_labels(n: Node, area: Rect2) -> void:
	for c in n.get_children():
		if c is CanvasLayer:
			continue
		if c is Label:
			var l := c as Label
			if l.has_meta(_LABEL_BASE) or area.has_point(l.get_global_transform().origin):
				if not l.has_meta(_LABEL_BASE):
					l.set_meta(_LABEL_BASE, l.rotation)
				var p := l.get_parent() as CanvasItem
				var prot: float = p.get_global_transform().get_rotation() if p else 0.0
				l.pivot_offset = l.size * 0.5
				l.rotation = float(l.get_meta(_LABEL_BASE)) + angle - prot
		_upright_labels(c, area)

## World AABB of a Control under the room (Rect2 math ignores rotation otherwise).
static func control_world_rect(c: Control) -> Rect2:
	return c.get_global_transform() * Rect2(Vector2.ZERO, c.size)


# ── Direction helpers ────────────────────────────────────────────────────────

## A direction the player pushed on screen → the world direction it means.
func screen_to_world(v: Vector2) -> Vector2:
	return v.rotated(angle)

## A world direction → how it looks on screen (for picking 8-way sprites).
func world_to_screen(v: Vector2) -> Vector2:
	return v.rotated(-angle)

func is_turned() -> bool:
	return turned


# ── Switching ────────────────────────────────────────────────────────────────

func _on_taproom_mode_changed(is_open: bool) -> void:
	# Opening comes out of TaproomTransition's full black: start dark, no dim-in.
	# Opened from the brewery side (e.g. the walk-in)? The view stays put until the
	# player walks into the taproom.
	set_turned(is_open and player_in_taproom(false), true, is_open, false, is_open)

## Snap or swing to the turned/normal view. `from_black` = the screen is already
## black (the sign-flip transition), so skip the dim-in. `walk` = the player crossed
## between brewery and taproom while open: a quick, light swing (no blackout).
## `lights` = this is the OPENING: emit `lights_up` so the room lights come on in order.
func set_turned(on: bool, animate: bool = true, from_black: bool = false, walk: bool = false, lights: bool = false) -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_walk_swing = walk
	_walk_target = on
	var target: float = TURNED_ANGLE if on else 0.0
	if not animate or not _in_building():
		_walk_swing = false
		_set_angle(target)
		_swap(on)
		_shade.color.a = 0.0
		if lights:
			lights_up.emit()
		return
	var swing_sec: float = WALK_SWING_SEC if walk else SWING_SEC
	var swing_shade: float = WALK_SHADE if walk else SWING_SHADE
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	if from_black:
		_shade.color.a = 1.0
	elif not walk:
		_tween.tween_property(_shade, "color:a", 1.0 if _shade.color.a > 0.5 else SWING_SHADE, DIM_IN_SEC) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	# Swing: angle eases over swing_sec; the art swaps at the halfway point.
	_tween.tween_method(_set_angle, angle, target, swing_sec) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.parallel().tween_property(_shade, "color:a", maxf(swing_shade, _shade.color.a) if from_black else swing_shade, swing_sec * 0.5)
	_tween.parallel().tween_callback(_swap.bind(on)).set_delay(swing_sec * 0.5)
	# Lights up (opening: the room lights then come on one by one — TaproomLights).
	if lights:
		_tween.tween_callback(func(): lights_up.emit())
	_tween.tween_property(_shade, "color:a", 0.0, WALK_LIGHT_SEC if walk else LIGHTS_UP_SEC) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(func(): _walk_swing = false)


# ── Walking between brewery and taproom while open ───────────────────────────
# The taproom side is x > ZONE_X (the turned camera's west edge), minus the walk-in
# cold room, which is brewery storage. Crossing swings the view (quick, no blackout);
# a little hysteresis stops it flapping on the line.
const ZONE_X := 1150.0
const ZONE_HYST := 28.0
const WALK_SWING_SEC := 0.45
const WALK_SHADE := 0.35
const WALK_LIGHT_SEC := 0.25
var _walk_swing := false
var _snap_until_msec := 0

## Is the player on the taproom side? `now_turned` picks which way the hysteresis
## leans (stay where you are until clearly across).
func player_in_taproom(now_turned: bool) -> bool:
	var tes := get_node_or_null("/root/TaproomEventsState")
	if tes and tes.release_running():
		return false      # bottle release: they stay in the brewery, and so does the view
	var pm := get_node_or_null("/root/PlayerMover")
	var player = pm.get("player") if pm else null
	if not (player is Node2D) or not is_instance_valid(player):
		return true
	var p: Vector2 = (player as Node2D).global_position
	var lean: float = -ZONE_HYST if now_turned else ZONE_HYST
	# The walk-in cooler stays TURNED while the taproom is open (user 12-08: you run in
	# and out for kegs all shift, and every trip flipped the view 90°).
	if in_cold_box(p, -lean * 0.5):
		return true
	return p.x >= ZONE_X + lean

## Is `p` inside the walk-in cooler (grown by `grow` px)?
func in_cold_box(p: Vector2, grow: float = 0.0) -> bool:
	var sg := get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("cold_box_rect"):
		var cold: Rect2 = sg.cold_box_rect()
		return cold.has_area() and cold.grow(grow).has_point(p)
	return false

func _check_zone() -> void:
	if not _in_building():
		return
	var gm := get_node_or_null("/root/GameManager")
	if gm == null or not gm.is_taproom_mode():
		return
	# Leave an open / close transition alone; a walk swing may be re-aimed.
	var swinging: bool = _tween != null and _tween.is_valid() and _tween.is_running()
	if swinging and not _walk_swing:
		return
	var aim: bool = _walk_target if swinging else turned
	var want := player_in_taproom(aim)
	if want == aim:
		return
	_walk_target = want
	set_turned(want, Time.get_ticks_msec() > _snap_until_msec, false, true)

var _walk_target := false

func _swap(on: bool) -> void:
	if turned == on:
		return
	turned = on
	view_swapped.emit(on)

func _set_angle(a: float) -> void:
	angle = a
	_apply_camera()
	apply_room_upright()
	angle_changed.emit(a)


# ── Camera ───────────────────────────────────────────────────────────────────

func _camera() -> Camera2D:
	var pm := get_node_or_null("/root/PlayerMover")
	var cam = pm.get("camera") if pm else null
	# validity FIRST: PlayerMover can still hold the last scene's freed camera
	if is_instance_valid(cam) and cam is Camera2D:
		return cam
	return null

## The brewery building (main.tscn) is the only place the view turns.
func _in_building() -> bool:
	var gm := get_node_or_null("/root/GameManager")
	return gm != null and gm.has_method("is_taproom_mode") and get_tree().current_scene != null \
		and get_tree().current_scene.scene_file_path.ends_with("main.tscn")

func _apply_camera() -> void:
	var cam := _camera()
	if cam == null:
		return
	if cam != _cam:
		_cam = cam
	cam.ignore_rotation = absf(angle) < 0.0001
	cam.rotation = angle
	if absf(angle) < 0.0001:
		if cam.top_level:
			cam.top_level = false
			cam.position = Vector2.ZERO
			_restore_limits(cam)
	elif not cam.top_level:
		var gp := cam.global_position
		cam.top_level = true
		cam.global_position = gp
		_open_limits(cam)

const _OPEN := 10000000
var _saved_limits: Array = []

## Camera2D limits clamp an UNROTATED screen rect — wrong once the view turns —
## so they're opened while turned (we clamp ourselves) and put back after.
func _open_limits(cam: Camera2D) -> void:
	if cam.limit_left == -_OPEN:
		return
	_saved_limits = [cam.limit_left, cam.limit_top, cam.limit_right, cam.limit_bottom]
	cam.limit_left = -_OPEN
	cam.limit_top = -_OPEN
	cam.limit_right = _OPEN
	cam.limit_bottom = _OPEN

func _restore_limits(cam: Camera2D) -> void:
	if _saved_limits.size() == 4 and cam.limit_left == -_OPEN:
		cam.limit_left = _saved_limits[0]
		cam.limit_top = _saved_limits[1]
		cam.limit_right = _saved_limits[2]
		cam.limit_bottom = _saved_limits[3]
	_saved_limits = []

func _process(_delta: float) -> void:
	var cam := _camera()
	if cam == null:
		return
	if cam != _cam:
		# New scene / new camera: never carry a turn into it. Zone fixes right
		# after a load snap instead of swinging.
		_snap_until_msec = Time.get_ticks_msec() + 600
		_cam = cam
		if not _in_building() and (angle != 0.0 or turned):
			if _tween and _tween.is_valid():
				_tween.kill()
			_shade.color.a = 0.0
			_swap(false)
			_set_angle(0.0)
		else:
			_apply_camera()
	if Input.get_vector("move_left", "move_right", "move_up", "move_down") == Vector2.ZERO:
		input_angle = angle
	_check_zone()
	if cam.top_level:
		if cam.limit_left != -_OPEN:
			_open_limits(cam)   # something re-applied the brewery limits mid-turn
		_clamp_turned_camera(cam)
		# Labels / upright art made after the swing (a new tap, the service sign…).
		_upright_tick += _delta
		if _upright_tick >= 0.5:
			_upright_tick = 0.0
			apply_room_upright()

var _upright_tick: float = 0.0
var _bound_lx: float = 1.0e9   # eased west edge of the turned camera (reaches over the walk-in)

## Follow the player, but keep the (rotated) view inside TURNED_BOUNDS. On screen
## the view is W wide × H tall; turned, that covers H of world x and W of world y.
func _clamp_turned_camera(cam: Camera2D) -> void:
	var pm := get_node_or_null("/root/PlayerMover")
	var player = pm.get("player") if pm else null
	if not (player is Node2D) or not is_instance_valid(player):
		return
	var want: Vector2 = (player as Node2D).global_position
	var vp: Vector2 = cam.get_viewport_rect().size / cam.zoom
	# Visible world extents at the current angle (blend through the swing).
	var c := absf(cos(angle))
	var s := absf(sin(angle))
	var ext := Vector2(vp.x * c + vp.y * s, vp.x * s + vp.y * c) * 0.5
	var b := TURNED_BOUNDS
	# In the walk-in the view reaches west over the whole cooler (it straddles ZONE_X);
	# the edge eases over so the camera glides instead of jumping.
	var want_lx: float = TURNED_BOUNDS.position.x
	if in_cold_box(want, 4.0):
		var sg := get_node_or_null("/root/SiteGrid")
		want_lx = minf(want_lx, sg.cold_box_rect().position.x - 34.0)
	if _bound_lx > 1.0e8:
		_bound_lx = want_lx
	_bound_lx = lerpf(_bound_lx, want_lx, 0.12)
	if absf(_bound_lx - want_lx) < 0.5:
		_bound_lx = want_lx
	b = Rect2(Vector2(_bound_lx, b.position.y), Vector2(b.end.x - _bound_lx, b.size.y))
	for i in 2:
		var lo: float = b.position[i] + ext[i]
		var hi: float = b.end[i] - ext[i]
		want[i] = (lo + hi) * 0.5 if lo > hi else clampf(want[i], lo, hi)
	cam.global_position = want
