# graphics_settings.gd — Autoload "GraphicsSettings".
# Smooth motion is the player's switch for camera hitching: pixel snapping plus
# Camera2D smoothing made walking jump, especially outside. The same autoload
# watches frame times and offers the setting if play stays hitchy.
extends Node

const DEFAULT_PATH := "user://noble_liquid_settings.cfg"
const SECTION := "graphics"
const KEY_SMOOTH := "smooth_motion"
const KEY_HITCH_DISMISSED := "hitch_popup_dismissed"
const HITCH_MS := 33.0
const WINDOW := 90
const HITCH_RATIO := 0.28
const SETTLE_SEC := 4.0

signal changed

var path: String = DEFAULT_PATH
var smooth_motion: bool = true
var hitch_popup_dismissed: bool = false

var _frames: Array = []
var _settle: float = SETTLE_SEC
var _popup: CanvasLayer = null
var _shown_this_session: bool = false
var _watch_live: bool = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_from_disk()
	apply()
	# Headless Health Bot runs hitch on slow CI frames; tests inject their own samples.
	_watch_live = DisplayServer.get_name() != "headless"
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root:
		_settle = SETTLE_SEC
		_frames.clear()


func _process(delta: float) -> void:
	if not _watch_live:
		return
	if _settle > 0.0:
		_settle -= delta
		return
	if get_tree().paused:
		return
	note_frame_ms(delta * 1000.0)


func load_from_disk() -> void:
	load_from_path(path)


func load_from_path(p: String) -> void:
	var cf := ConfigFile.new()
	if cf.load(p) != OK:
		smooth_motion = true
		hitch_popup_dismissed = false
		return
	smooth_motion = bool(cf.get_value(SECTION, KEY_SMOOTH, true))
	hitch_popup_dismissed = bool(cf.get_value(SECTION, KEY_HITCH_DISMISSED, false))


func save_to_disk() -> void:
	save_to_path(path)


func save_to_path(p: String) -> void:
	var cf := ConfigFile.new()
	cf.load(p)
	cf.set_value(SECTION, KEY_SMOOTH, smooth_motion)
	cf.set_value(SECTION, KEY_HITCH_DISMISSED, hitch_popup_dismissed)
	cf.save(p)


func set_smooth_motion(on: bool) -> void:
	smooth_motion = on
	save_to_disk()
	apply()
	changed.emit()


func set_hitch_popup_dismissed(on: bool) -> void:
	hitch_popup_dismissed = on
	save_to_disk()


func apply() -> void:
	var vp := get_tree().root
	vp.snap_2d_transforms_to_pixel = not smooth_motion
	vp.snap_2d_vertices_to_pixel = not smooth_motion
	var pm = get_node_or_null("/root/PlayerMover")
	if pm != null and pm.has_method("apply_walk_smooth"):
		pm.apply_walk_smooth()


func apply_walk(player: Node, camera: Camera2D) -> void:
	var tree := get_tree()
	var vp := tree.root
	if player != null and not is_instance_valid(player):
		player = null
	if camera != null and not is_instance_valid(camera):
		camera = null
	if smooth_motion and player != null:
		vp.snap_2d_transforms_to_pixel = false
		vp.snap_2d_vertices_to_pixel = false
		vp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		tree.physics_interpolation = true
		player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
		if camera != null:
			camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
			# Interpolation already draws between ticks. Extra camera smoothing
			# lagged and then caught up in jumps, especially with pixel snap.
			camera.position_smoothing_enabled = false
	elif player != null:
		tree.physics_interpolation = false
		vp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		vp.snap_2d_transforms_to_pixel = true
		vp.snap_2d_vertices_to_pixel = true
		player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		if camera != null:
			camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
			if camera.name == "PlayerCamera":
				camera.position_smoothing_enabled = true
				camera.position_smoothing_speed = 8.0


func drive_smooth() -> bool:
	return smooth_motion


func note_frame_ms(ms: float) -> void:
	if hitch_popup_dismissed or _shown_this_session:
		return
	if _popup != null and is_instance_valid(_popup):
		return
	_frames.append(ms)
	if _frames.size() > WINDOW:
		_frames.pop_front()
	if _frames.size() < WINDOW:
		return
	var hits := 0
	for x in _frames:
		if float(x) >= HITCH_MS:
			hits += 1
	if float(hits) / float(_frames.size()) >= HITCH_RATIO:
		_show_popup()


func find_popup() -> CanvasLayer:
	if _popup != null and is_instance_valid(_popup):
		return _popup
	return null


func reset_for_test() -> void:
	_watch_live = false
	_frames.clear()
	_shown_this_session = false
	hitch_popup_dismissed = false
	smooth_motion = true
	_close_popup()
	save_to_disk()
	apply()


func _show_popup() -> void:
	if _popup != null and is_instance_valid(_popup):
		return
	_shown_this_session = true
	_popup = load("res://scripts/ui/hitch_popup.gd").new()
	_popup.name = "HitchPopup"
	get_tree().root.add_child(_popup)


func _close_popup() -> void:
	if _popup != null and is_instance_valid(_popup):
		_popup.queue_free()
	_popup = null


func dismiss_popup() -> void:
	set_hitch_popup_dismissed(true)
	_close_popup()


func accept_smooth_from_popup() -> void:
	set_smooth_motion(true)
	set_hitch_popup_dismissed(true)
	_close_popup()
