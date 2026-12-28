# echo_fork.gd — striking the Echo Fork (user 12-28: "a tool to echolocate
# different metals or pockets of wild yeast"). Rings spread out from you through
# the dark; whatever the fork is tuned to answers as the ring passes over it, and
# glows there for a while. What it can hear is CaveState.explore.listen().
extends Node2D

const STRIKE_MIN := 5.0        # minutes of the day per strike
const RING_SPEED := 13.0       # squares a second
const GLOW_SEC := 14.0
const ART := "res://assets/cave_explore/"
const YEAST_COLOR := Color(0.95, 0.93, 0.55)

var ctrl: Node = null          # cave_dig_controller
var _echoes: Array = []
var _from := Vector2.ZERO
var _reach: float = 0.0
var _color := YEAST_COLOR
var _t: float = 1000.0
var _fork := Sprite2D.new()

func _ready() -> void:
	name = "EchoForkRings"
	z_index = 14               # over the fog: that's the point
	_fork.scale = Vector2.ONE * (48.0 / 128.0)
	_fork.hide()
	add_child(_fork)

func ready_to_strike() -> bool:
	return _t > _reach / RING_SPEED + 0.3

## Rings from the player's square. `echoes` is what listen() heard.
func ring(here: Vector3i, echoes: Array, reach: float, color: Color, fork_item: String) -> void:
	_from = ctrl.uv_to_world_center(ctrl._uv_of(here))
	_echoes = echoes
	_reach = reach
	_color = color
	_t = 0.0
	_fork.texture = load(ART + fork_item + ".png")
	_fork.show()

## Another floor: those echoes aren't here.
func clear() -> void:
	_echoes = []
	_t = 1000.0
	_fork.hide()
	queue_redraw()

func _process(delta: float) -> void:
	if _t > GLOW_SEC + _reach / RING_SPEED:
		return
	_t += delta
	if _fork.visible:
		var player: Node2D = ctrl._player_node()
		if player:
			_fork.position = player.global_position + Vector2(20 + sin(_t * 90.0) * 2.5 * maxf(0.0, 1.0 - _t), -34)
		_fork.modulate.a = clampf(2.2 - _t * 1.6, 0.0, 1.0)
		_fork.visible = _fork.modulate.a > 0.0
	queue_redraw()

func _draw() -> void:
	var cell: float = ctrl.CELL_W
	for i in 3:
		var r: float = (_t - float(i) * 0.13) * RING_SPEED
		if r > 0.0 and r < _reach:
			draw_arc(_from, r * cell, 0.0, TAU, 96, Color(_color, (1.0 - r / _reach) * (0.75 - 0.2 * i)), 5.0 - i, true)
	for e in _echoes:
		var age: float = _t - float(e["dist"]) / RING_SPEED
		if age < 0.0 or age > GLOW_SEC:
			continue
		var a: float = clampf((GLOW_SEC - age) / 4.0, 0.0, 1.0)
		var p: Vector2 = ctrl.uv_to_world_center(ctrl._uv_of(e["cell"]))
		if age < 0.7:      # the answer, ringing back
			draw_arc(p, 14.0 + age * 60.0, 0.0, TAU, 40, Color(_color, (0.7 - age) * 1.2), 3.0, true)
		var pulse: float = 0.75 + 0.25 * sin(age * 4.0)
		var yeast: bool = String(e["label"]) != ""
		var size: float = cell * (1.9 if yeast else 0.42)
		for k in 5:        # a soft glow
			draw_circle(p, size * (1.0 - 0.17 * k), Color(_color, a * pulse * (0.07 if yeast else 0.2)))
		if not yeast:
			draw_circle(p, 5.0, Color(_color.lightened(0.4), a * pulse))
		if yeast:
			var font := ThemeDB.fallback_font
			var w := font.get_string_size(e["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			draw_string_outline(font, p + Vector2(-w / 2.0, 5), e["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, a * 0.9))
			draw_string(font, p + Vector2(-w / 2.0, 5), e["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.97, 0.8, a))
