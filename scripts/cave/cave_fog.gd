# cave_fog.gd — the dark over everything you haven't explored (user 12-28).
# One soft sheet over the floor being shown: black = never seen, dim = seen
# before, clear = in your lamplight. CaveState.explore decides which is which;
# this only draws it. One texture pixel per cave square, blurred by the GPU, so
# the biggest floor costs the same as the smallest.
extends ColorRect

const EDGE := 3            # unseen squares kept round the floor's rectangle
const MARGIN := 14         # squares of dark drawn past that, so the floor's shape isn't given away
const FADE_SEC := 0.28

const SHADER := "
shader_type canvas_item;
uniform sampler2D before : filter_linear, repeat_disable;
uniform sampler2D after : filter_linear, repeat_disable;
uniform float fade = 1.0;
uniform vec2 sheet;        // this rect, in squares
uniform vec2 inner;        // the texture, in squares
uniform vec2 lamp;         // the player, in squares from the rect's corner
uniform float reach = 6.0;
void fragment() {
	vec2 p = UV * sheet;
	vec2 t = (p - (sheet - inner) * 0.5) / inner;
	vec2 know = mix(texture(before, t).rg, texture(after, t).rg, fade);   // explored, lit
	// fades out inside the known square, so the unknown one beside it never peeks through
	float dark = mix(1.0, 0.52 * (1.0 - smoothstep(0.1, 0.9, know.g)), smoothstep(0.5, 0.78, know.r));
	float edge = smoothstep(reach * 0.45, reach + 1.6, distance(p, lamp));
	COLOR = vec4(0.028, 0.024, 0.04, max(dark, edge * 0.52));
}
"

var ctrl: Node = null       # cave_dig_controller
var _rect: Rect2i           # the texture's squares (col, depth)
var _bytes := PackedByteArray()
var _lit: Dictionary = {}   # Vector3i -> true: in the lamplight now
var _now: ImageTexture = null
var _fade: float = 1.0
var _mat := ShaderMaterial.new()

func _ready() -> void:
	name = "Fog"
	z_index = 12            # over rock, ore, pipes and signs; under the ladder hint (20)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat.shader = Shader.new()
	_mat.shader.code = SHADER
	material = _mat

## A new floor: rebuild the sheet from what's explored there.
func show_floor(row: int) -> void:
	var cs = get_node("/root/CaveState")
	_rect = (cs.floor_rect(row) as Rect2i).grow(EDGE)
	_bytes.resize(0)
	_bytes.resize(_rect.size.x * _rect.size.y * 2)
	for z in range(_rect.position.y, _rect.end.y):
		for x in range(_rect.position.x, _rect.end.x):
			if cs.explore.is_explored(Vector3i(x, row, z)):
				_put(Vector3i(x, row, z), false)
	_lit.clear()
	_now = null
	var sheet: Vector2i = _rect.size + Vector2i(MARGIN, MARGIN) * 2
	var cell := Vector2(ctrl.CELL_W, ctrl.CELL_H)
	var corner: Vector2i = ctrl._uv_of(Vector3i(_rect.position.x - MARGIN, row, _rect.end.y - 1 + MARGIN))
	position = ctrl.uv_to_world_center(corner) - cell / 2.0
	size = Vector2(sheet) * cell
	_mat.set_shader_parameter("sheet", Vector2(sheet))
	_mat.set_shader_parameter("inner", Vector2(_rect.size))

## An explored square, two bytes in the texture: explored, lit.
func _put(c: Vector3i, lit: bool) -> void:
	var p := Vector2i(c.x, c.z)
	if _rect.grow(-1).has_point(p):   # the outermost ring stays dark, so the edge fades out
		var i: int = ((_rect.end.y - 1 - p.y) * _rect.size.x + p.x - _rect.position.x) * 2   # north is up
		_bytes[i] = 255
		_bytes[i + 1] = 255 if lit else 0

## The lamp reaches these squares now (CaveState.explore.look_from).
func light(cells: Dictionary, radius: float) -> void:
	for c in _lit:
		_put(c, false)
	for c in cells:
		_put(c, true)
	_lit = cells
	var tex := ImageTexture.create_from_image(Image.create_from_data(_rect.size.x, _rect.size.y, false, Image.FORMAT_RG8, _bytes))
	_mat.set_shader_parameter("before", _now if _now else tex)
	_mat.set_shader_parameter("after", tex)
	_mat.set_shader_parameter("reach", radius)
	_fade = 0.0 if _now else 1.0
	_now = tex

func is_lit(c: Vector3i) -> bool:
	return _lit.has(c)

func _process(delta: float) -> void:
	_fade = minf(1.0, _fade + delta / FADE_SEC)
	_mat.set_shader_parameter("fade", _fade)
	var player: Node2D = ctrl._player_node()
	if player:
		_mat.set_shader_parameter("lamp", (player.global_position - global_position) / Vector2(ctrl.CELL_W, ctrl.CELL_H))
