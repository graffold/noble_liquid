# walk_behind_fade.gd — tall art you can walk behind (user 12-08: foeders and
# stacked barrel racks in the Sour Warehouse). When the player is BEHIND it
# (feet above its base line) and overlapping its drawn art, the host is drawn
# over the player and fades to see-through, so she never pops in front of a
# foeder she's actually behind — and you can still see her.
#
#   WalkBehindFade.attach(host, target, rect_fn, base_y)
#     host    the thing on the floor (its z_index is raised while she's behind)
#     target  what fades (a Sprite2D, or the host itself — self_modulate keeps
#             child labels readable)
#     rect_fn Callable → the art's GLOBAL Rect2
#     base_y  host-local y of its front/base line (0 = footprint centre)
extends Node
class_name WalkBehindFade

const ALPHA := 0.4               # how see-through it gets
const SPEED := 10.0              # fade speed (per second, lerp)
const FEET := 28.0               # player origin → feet (VesselSilhouette uses the same)
const BODY := Vector2(30, 66)    # the player's drawn size, roughly

var host: Node2D
var target: CanvasItem
var rect_fn: Callable
var base_y := 0.0
var behind := false              # player behind it (draw order)
var faded := false               # …and overlapping the art (fading)
var _player: Node2D = null
var _base_z := 0
var _raised := false
var _alpha := 1.0

static func attach(h: Node2D, t: CanvasItem, rf: Callable, by: float = 0.0) -> WalkBehindFade:
	var old := h.get_node_or_null("WalkBehindFade")
	if old:
		old.free()
	var f := WalkBehindFade.new()
	f.name = "WalkBehindFade"
	f.host = h
	f.target = t
	f.rect_fn = rf
	f.base_y = by
	h.add_child(f)
	return f

func _process(delta: float) -> void:
	if not is_instance_valid(host) or not is_instance_valid(target):
		return
	if _player == null or not is_instance_valid(_player):
		var sc := get_tree().current_scene
		_player = sc.find_child("Player", true, false) as Node2D if sc else null
		if _player == null:
			return
	update_now()
	var want := ALPHA if faded else 1.0
	_alpha = lerpf(_alpha, want, clampf(delta * SPEED, 0.0, 1.0))
	if absf(_alpha - want) < 0.01:
		_alpha = want
	_set_alpha(_alpha)

## Work out behind / faded right now (tests call this directly).
func update_now() -> void:
	if _player == null:
		return
	var carried = host.get("carried_by")
	if carried != null:              # on the forks: the forklift owns its z
		behind = false
		faded = false
		_lower()
		return
	var feet: float = _player.global_position.y + FEET
	behind = feet < host.global_position.y + base_y
	var body := Rect2(_player.global_position - Vector2(BODY.x * 0.5, BODY.y - FEET), BODY)
	var r: Rect2 = rect_fn.call()
	faded = behind and r.intersects(body)
	if behind:
		if not _raised:
			_base_z = host.z_index
			_raised = true
		host.z_index = _base_z + 2
	else:
		_lower()

func _lower() -> void:
	if _raised:
		host.z_index = _base_z
		_raised = false

func _set_alpha(a: float) -> void:
	if target == host:
		var c := host.self_modulate
		c.a = a
		host.self_modulate = c
	else:
		var c2 := target.modulate
		c2.a = a
		target.modulate = c2

## Snap straight to the current state (no fade-in), for screenshots/tests.
func settle() -> void:
	update_now()
	_alpha = ALPHA if faded else 1.0
	_set_alpha(_alpha)
