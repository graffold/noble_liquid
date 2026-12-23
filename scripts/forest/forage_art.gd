# forage_art.gd — how a forage spot looks: a Blender-rendered plant (forage_sprites.gd),
# picked by what's on it right now.
# set_state(frac, blossom): frac = share of a full crop still on it (ripe → part picked →
# just leaves); blossom = the season before it fruits. Off season it turns with the year
# (fall colour, bare in winter).
# The gold edge + basket mean "you can pick this now" (PlantReadability); no edge = not
# now, or never.
# Lives under the forage node's "Visual".
extends Node2D

const Sprites := preload("res://scripts/forest/forage_sprites.gd")
const SOME_BELOW := 0.6
const TALL := 45.0               # taller than this and you can walk behind it
const BEHIND_ALPHA := 0.55
const BEHIND_Z := 2              # GROUND_Z (-1) + this = in front of you

var yield_var: String = "wild_herbs"
var seed_i: int = 0
var frac: float = 1.0
var blossom: bool = false
## wild volunteer sapling: "" (not one) / "alive" / "dead" (frost) / "dug"
var vol_state: String = ""
var _cue_t: float = 0.0
var _near := false
var _near_t: float = 0.0
var _hover := false
var _mat: ShaderMaterial = null
var _cues: Node2D = null

func _ready() -> void:
	_mat = Sprites.outline_material()
	material = _mat
	_cues = PlantReadability.cue_layer(self, _paint_cues)
	set_process(true)

func _exit_tree() -> void:
	PlantReadability.set_hover(self, false)

func _process(delta: float) -> void:
	_cue_t += delta
	_near_t -= delta
	if _near_t <= 0.0:
		_near_t = randf_range(0.1, 0.2)   # spread out, so they don't all check on one frame
		var was := _near
		_near = PlantReadability.animates(self)
		if was and not _near:
			_set_hover(false)
			queue_redraw()   # settle back to the still look
	if _near:
		_set_hover(is_visible_in_tree() and hit(get_global_mouse_position()))
		_walk_behind()
		queue_redraw()

func _set_hover(on: bool) -> void:
	if on != _hover:
		_hover = on
		PlantReadability.set_hover(self, on and can_pick())

func set_volunteer(s: String) -> void:
	if s != vol_state:
		vol_state = s
		queue_redraw()

func set_state(f: float, b: bool) -> void:
	frac = f
	blossom = b
	queue_redraw()

func _host() -> ForageNode:
	var host := get_parent()
	while host and not (host is ForageNode):
		host = host.get_parent()
	return host as ForageNode

func can_pick() -> bool:
	var h := _host()
	return h != null and h.can_pick()

## Which sprite: "<fruit>_<look>".
func sprite_key() -> String:
	var k := FruitDB.key_of(yield_var)
	if vol_state == "dug":
		return "sapling_dug_ripe"
	if vol_state != "":
		return "sapling_%s_%s" % [k, "dead" if vol_state == "dead" else ("ripe" if frac > 0.01 else "leaf")]
	if k == "" or k == "wild_fruit":
		return ("blackberry" if k != "" else yield_var) + "_ripe"
	if frac > 0.01:
		return k + ("_ripe" if frac >= SOME_BELOW else "_some")
	var look := "leaf"
	var h := _host()
	if h and not h.in_season():
		look = ["bare", "leaf", "leaf", "fall"][FruitDB.now_season(get_tree())]
		if blossom:
			look = "bloom"
	return "%s_%s" % [k, look] if Sprites.has("%s_%s" % [k, look]) else k + "_leaf"

## Top of the plant above its ground point (positive px): signs sit above this.
func height() -> float:
	return -Sprites.rect(sprite_key()).position.y

## Is this world point on the plant?
func hit(world: Vector2) -> bool:
	var r := Sprites.rect(sprite_key()).grow(-3.0)
	return r.has_point(to_local(world)) or to_local(world).length() < 16.0

## A tree taller than you: it stands in front when you're behind it, and goes see-through.
func _walk_behind() -> void:
	var h := _host()
	var r := Sprites.rect(sprite_key())
	if h == null or -r.position.y < TALL:
		return
	var p := to_local(PlantReadability.player_pos(self))
	var behind := p.y < -4.0 and p.y > r.position.y - 20.0 and absf(p.x) < r.size.x * 0.5
	z_index = BEHIND_Z if p.y < -4.0 else 0
	self_modulate.a = BEHIND_ALPHA if behind else 1.0

func _draw() -> void:
	var ready := can_pick()
	var dist := PlantReadability.dist_to_player(self)
	_mat.set_shader_parameter("strength", PlantReadability.edge_strength(ready, dist, _cue_t, _hover))
	Sprites.draw(self, sprite_key())
	_cues.queue_redraw()

func _paint_cues() -> void:
	if can_pick():
		var h := _host()
		var dist := PlantReadability.dist_to_player(self)
		PlantReadability.draw_cues(_cues, dist, _cue_t, seed_i, height(), "pick" if vol_state == "" else "dig", h.prompt_showing())
