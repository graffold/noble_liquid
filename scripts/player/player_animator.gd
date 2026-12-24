extends AnimatedSprite2D
## MC animation controller.
##
## Attach this to an AnimatedSprite2D named "Visual" that is a direct child of the
## Player (CharacterBody2D), replacing the placeholder ColorRect. Each frame it:
##   1. resolves the player's STATE (idle / walk / run / carry_keg / drag_hose /
##      pallet_jack / carry_case / forklift) from PlayerMover + the player's flags,
##   2. resolves the 8-way DIRECTION from PlayerMover.last_facing,
##   3. plays the animation "<state>_<dir>" and mirrors the west-facing three via flip_h.
##
## It is SAFE TO SHIP BEFORE ART EXISTS: if the requested animation (or the whole
## SpriteFrames) is missing it falls back gracefully and never errors, so the game
## keeps running with no visible sprite until real frames are packed in.
##
## Animation naming contract (see docs/mc_sprite_pipeline.md):
##   base dirs authored = {s, se, e, ne, n};  west dirs {sw, w, nw} reuse east via flip_h.
##   plain:      idle_s   walk_e   run_n
##   encumbered: carry_keg_walk_s   drag_hose_idle_e   pallet_jack_walk_n   carry_case_idle_se
##   forklift:   forklift_s   forklift_e   (seated pose, no walk/idle split)

## Speed (px/s) above which the player counts as "moving" for walk vs idle.
const MOVE_EPSILON: float = 6.0

## PlayerMover.Mode values (kept as plain ints so we don't depend on the enum symbol).
const MODE_WALKING: int = 0
const MODE_PALLET_JACK: int = 1
const MODE_FORKLIFT: int = 2

var _player: CharacterBody2D = null
var _mover: Node = null
## Last (anim_name, flip) we asked to play — so we only restart on a real change.
var _last_anim: String = ""
var _last_flip: bool = false
## True once we've warned about a missing parent/SpriteFrames (warn once, not per frame).
var _warned: bool = false


func _ready() -> void:
	var p := get_parent()
	if p is CharacterBody2D:
		_player = p as CharacterBody2D
	_mover = get_node_or_null("/root/PlayerMover")
	# Nothing to animate yet is fine — _process guards against it every frame.


func _process(_delta: float) -> void:
	if _player == null:
		return
	if sprite_frames == null:
		if not _warned:
			_warned = true
			push_warning("[PlayerAnimator] No SpriteFrames assigned — animator idle until art is packed in.")
		return

	var facing: Vector2 = _current_facing()
	# Turned taproom view: stay upright on screen and pick the 8-way pose in
	# SCREEN space (world east looks like "up" while the camera faces east).
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		var a: float = float(tv.get("angle"))
		rotation = a
		facing = facing.rotated(-a)
	var dir_info: Array = facing_to_dir(facing)   # [base_dir: String, flip: bool]
	var base_dir: String = dir_info[0]
	var flip: bool = dir_info[1]

	var state: String = _resolve_state()
	_play_best("%s_%s" % [state, base_dir], flip, state, base_dir)


# ── State resolution ─────────────────────────────────────────────────────────

## Pick the animation STATE from the current mode + carry flags + motion.
func _resolve_state() -> String:
	# Forklift is a seated pose with no walk/idle split.
	if _mover != null and int(_mover.get("mode")) == MODE_FORKLIFT:
		return "forklift"

	var moving: bool = _player.velocity.length() > MOVE_EPSILON

	# Encumbrance prefix (mutually exclusive, priority top→bottom).
	var prefix: String = ""
	if _player.get("is_dragging_hose") == true:
		prefix = "drag_hose"
	elif _mover != null and int(_mover.get("mode")) == MODE_PALLET_JACK:
		prefix = "pallet_jack"
	elif _player.get("is_carrying_keg") == true:
		prefix = "carry_keg"
	elif _has_carried_case():
		prefix = "carry_case"

	# Plain (unencumbered) locomotion may sprint; encumbered states never do.
	if prefix == "":
		if not moving:
			return "idle"
		if Input.is_action_pressed("run"):
			return "run"
		return "walk"

	return "%s_%s" % [prefix, "walk" if moving else "idle"]


func _has_carried_case() -> bool:
	var c = _player.get("carried_case")
	if c is Dictionary and not (c as Dictionary).is_empty():
		return true
	var ts = get_node_or_null("/root/TrailState")   # cases for the trail
	return ts != null and not ts.carried.is_empty()


## Prefer PlayerMover.last_facing (persists while standing still so idle keeps facing
## the last-moved direction); fall back to live velocity.
func _current_facing() -> Vector2:
	if _mover != null:
		var lf = _mover.get("last_facing")
		if lf is Vector2 and (lf as Vector2) != Vector2.ZERO:
			return lf
	if _player.velocity.length() > 0.1:
		return _player.velocity
	return Vector2.DOWN


# ── Playback with graceful fallback ──────────────────────────────────────────

## Play `anim` if it exists; otherwise fall back so partial art never breaks playback:
##   <state>_<dir>  →  <state>_s (front)  →  idle_<dir>  →  idle_s  →  (do nothing).
func _play_best(anim: String, flip: bool, state: String, base_dir: String) -> void:
	var pick: String = ""
	for candidate in [anim, "%s_s" % state, "idle_%s" % base_dir, "idle_s"]:
		if sprite_frames.has_animation(candidate):
			pick = candidate
			break
	if pick == "":
		return   # no matching frames packed yet — stay as-is, no error

	if pick != _last_anim or flip != _last_flip:
		_last_anim = pick
		_last_flip = flip
		flip_h = flip
		play(pick)


# ── Direction bucketing (shared helper) ──────────────────────────────────────

## Map a facing vector to [base_dir, flip_h].
## Godot 2D: +x = east (right), +y = south (down). Buckets every 45°.
## West-facing three (sw, w, nw) reuse the east-facing rows mirrored (flip = true).
static func facing_to_dir(v: Vector2) -> Array:
	if v == Vector2.ZERO:
		v = Vector2.DOWN
	var deg: float = fposmod(rad_to_deg(atan2(v.y, v.x)), 360.0)
	var bucket: int = int(round(deg / 45.0)) % 8   # 0=E,1=SE,2=S,3=SW,4=W,5=NW,6=N,7=NE
	match bucket:
		0: return ["e", false]
		1: return ["se", false]
		2: return ["s", false]
		3: return ["se", true]
		4: return ["e", true]
		5: return ["ne", true]
		6: return ["n", false]
		7: return ["ne", false]
	return ["s", false]
