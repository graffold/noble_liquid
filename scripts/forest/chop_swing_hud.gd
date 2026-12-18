# chop_swing_hud.gd — lightweight, NON-pausing power-bar overlay for the
# tree-felling swing (see tree_node.gd). Deliberately NOT a CanvasLayer/
# MenuStack modal like pour_minigame.gd/glass_blowing_minigame.gd — those are
# "sit down and craft one thing" actions; chopping happens dozens of times
# per forest visit, so pausing the whole game on every single swing would
# kill the pace this was built to fix. Parented directly under the player
# (same idea as the carried-case/keg visuals in player_controller.gd) so it
# moves with them, not the tree.
extends Control
class_name ChopSwingHud

signal swing_resolved(tag: String)   # "miss" | "good" | "perfect"

const BAR_WIDTH: float = 70.0
const BAR_HEIGHT: float = 10.0
const SWING_PERIOD_SEC: float = 0.55   # one full sweep across the bar
const PERFECT_FRACTION: float = 0.4    # inner slice of the sweet zone that counts as Perfect

var _t: float = 0.0            # 0..1 marker position along the bar, ping-pongs
var _going_up: bool = true
var _sweet_center: float = 0.5 # 0..1, set by setup() before the sweep starts
var _sweet_half_width: float = 0.12
var _resolved: bool = false

func _ready() -> void:
	custom_minimum_size = Vector2(BAR_WIDTH, BAR_HEIGHT)
	size = custom_minimum_size
	position = Vector2(-BAR_WIDTH / 2.0, -70.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 20

## Called once right after instantiation, before the sweep starts.
func setup(sweet_center: float, sweet_half_width: float) -> void:
	_sweet_center = clampf(sweet_center, sweet_half_width, 1.0 - sweet_half_width)
	_sweet_half_width = sweet_half_width

func _process(delta: float) -> void:
	if _resolved:
		return
	var speed: float = 1.0 / SWING_PERIOD_SEC
	if _going_up:
		_t += speed * delta
		if _t >= 1.0:
			_t = 1.0
			_going_up = false
	else:
		_t -= speed * delta
		if _t <= 0.0:
			_t = 0.0
			_going_up = true
	queue_redraw()

## Locks in wherever the marker currently sits and emits the result. Safe to
## call multiple times — only the first call resolves anything.
func resolve() -> void:
	if _resolved:
		return
	_resolved = true
	var dist := absf(_t - _sweet_center)
	var tag := "miss"
	if dist <= _sweet_half_width * PERFECT_FRACTION:
		tag = "perfect"
	elif dist <= _sweet_half_width:
		tag = "good"
	swing_resolved.emit(tag)

func _draw() -> void:
	draw_rect(Rect2(0, 0, BAR_WIDTH, BAR_HEIGHT), Color(0.08, 0.08, 0.08, 0.85))
	var sz_x: float = (_sweet_center - _sweet_half_width) * BAR_WIDTH
	var sz_w: float = _sweet_half_width * 2.0 * BAR_WIDTH
	draw_rect(Rect2(sz_x, 0, sz_w, BAR_HEIGHT), Color(0.3, 0.85, 0.35, 0.85))
	var pz_half: float = _sweet_half_width * PERFECT_FRACTION
	var pz_x: float = (_sweet_center - pz_half) * BAR_WIDTH
	var pz_w: float = pz_half * 2.0 * BAR_WIDTH
	draw_rect(Rect2(pz_x, 0, pz_w, BAR_HEIGHT), Color(0.95, 0.85, 0.2, 0.9))
	var marker_x: float = _t * BAR_WIDTH
	draw_rect(Rect2(marker_x - 1.5, -2, 3.0, BAR_HEIGHT + 4), Color(1, 1, 1, 0.95))
