# forest_plant_patch.gd — a patch of a wild plant in the forest (ForestPlants, 12-03).
# Walk up + E: see what it is (rarity, colour), dig up a division for the taproom.
# The patch stays; it shows thin while it fills back in, and bare-brown in winter if
# the kind dies back. Art = wild_<id>.png (Blender, build_plant_decor.py).
class_name ForestPlantPatch
extends ForestMenuNode

const DORMANT_TINT := Color(0.72, 0.56, 0.38)
const PATCH_DRAW := 1.9      # drawn this much bigger than real size, like the other forest props

var patch_id: String = ""
var pid: String = ""
var _cue_t: float = 0.0
var _near := false
var _near_t: float = 0.0
var _hover := false
var _mat: ShaderMaterial = null
var _cues: Node2D = null

func _fp():
	return get_node_or_null("/root/ForestPlants")

func _ready() -> void:
	prompt = "Wild plant"
	_mat = PlantReadability.Sprites.outline_material()
	material = _mat
	_cues = PlantReadability.cue_layer(self, _paint_cues)
	zone_size = Vector2(70, 60)
	super._ready()
	var fp = _fp()
	if fp:
		prompt = fp.plant_name(pid)
		fp.changed.connect(queue_redraw)
	body_entered.connect(func(b: Node2D):
		if b.is_in_group("player") and can_dig():
			PlantReadability.tell_once(self))
	set_process(true)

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
		_set_hover(_hit(get_global_mouse_position()))
		queue_redraw()

func _exit_tree() -> void:
	PlantReadability.set_hover(self, false)

func _set_hover(on: bool) -> void:
	if on != _hover:
		_hover = on
		PlantReadability.set_hover(self, on and can_dig())

func can_dig() -> bool:
	var fp = _fp()
	return fp != null and fp.dig_block_reason(patch_id) == ""

func _hit(world: Vector2) -> bool:
	return Rect2(-26, -_top() - 4.0, 52, _top() + 14.0).has_point(to_local(world))

## Height of the main clump (px).
func _top() -> float:
	var m: Dictionary = TaproomWallDecor.meta().get("wild_" + pid, {})
	if m.is_empty():
		return 14.0
	return float((m.get("anchor", [0, 0]) as Array)[1]) * _size() * PATCH_DRAW / float(m.get("scale", 2))

## It's drawn small while it's died back or filling in.
func _size() -> float:
	var fp = _fp()
	if fp == null:
		return 1.0
	return 0.55 if fp.is_dormant(pid) else (0.6 if fp.regrowing(patch_id) else 1.0)

## A click on it from close by opens it, like [E].
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return
	if PlantReadability.dist_to_player(self) <= PlantReadability.CLICK_RANGE and _hit(get_global_mouse_position()):
		get_viewport().set_input_as_handled()
		open_menu()

func _title() -> String:
	return _plant_name()

func _plant_name() -> String:
	var fp = _fp()
	return str(fp.plant_name(pid)) if fp else "Wild plant"

func _subtitle() -> String:
	var fp = _fp()
	if fp == null:
		return ""
	var d: Dictionary = fp.info(pid)
	return "%s · %s\n%s\nYou have %d · found %d of %d kinds" % [fp.rarity_name(pid), str(d.get("palette", "")),
			str(d.get("blurb", "")), fp.count(pid), fp.found_count(), fp.ORDER.size()]

func _fill(b: VBoxContainer) -> void:
	var fp = _fp()
	if fp == null:
		return
	var why: String = fp.dig_block_reason(patch_id)
	b.add_child(_btn("Dig up a division (%d min) — for the taproom" % int(fp.DIG_MINUTES), _dig, why != ""))
	if why != "":
		b.add_child(_lbl(why, 11, Color(0.7, 0.68, 0.6)))
	else:
		b.add_child(_lbl("The patch stays and fills back in after about %d days." % int(fp.REGROW_DAYS[fp.rarity(pid)]), 11, Color(0.7, 0.68, 0.6)))
	var r := Label.new()
	r.text = fp.rarity_name(pid)
	r.add_theme_color_override("font_color", fp.rarity_color(pid))
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_child(r)

func _dig() -> void:
	var fp = _fp()
	var err: String = fp.dig(patch_id)
	_do(err, "Dug up a %s. It'll keep in the brewery till you hang it in the taproom (Computer → Taproom → Decorate)." % str(fp.plant_name(pid)))

func _draw() -> void:
	var fp = _fp()
	var nm := "wild_" + pid
	var m: Dictionary = TaproomWallDecor.meta().get(nm, {})
	var tex := TaproomWallDecor.sprite(nm)
	var s := _size()
	var mod := DORMANT_TINT if fp and fp.is_dormant(pid) else Color.WHITE
	var dist := PlantReadability.dist_to_player(self)
	var ready := can_dig()
	_mat.set_shader_parameter("strength", PlantReadability.edge_strength(ready, dist, _cue_t, _hover))
	var h := absi(hash(patch_id))
	if m.is_empty() or tex == null:
		draw_circle(Vector2.ZERO, 10.0 * s, Color(0.25, 0.5, 0.2).lerp(mod, 0.5))
	else:
		# a PATCH: two offshoots behind + the main clump in front, drawn up from real size so
		# it reads at forest zoom (a real 60 cm fern is a speck next to the trees)
		var base := s * PATCH_DRAW / float(m.get("scale", 2))
		_mat.set_shader_parameter("width", 1.5 / base)
		var an: Array = m.get("anchor", [0, 0])
		var sz := Vector2(float(m["w"]), float(m["h"]))
		for c in [[Vector2(-16, -7), 0.62, (h & 1) == 0], [Vector2(15, -5), 0.55, (h & 2) == 0], [Vector2.ZERO, 1.0, (h & 4) == 0]]:
			var k: float = base * float(c[1])
			draw_set_transform(c[0] * s, 0.0, Vector2(-1.0 if bool(c[2]) else 1.0, 1.0))
			draw_texture_rect(tex, Rect2(-Vector2(float(an[0]), float(an[1])) * k, sz * k), false, mod)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_cues.queue_redraw()

func _paint_cues() -> void:
	if can_dig():
		PlantReadability.draw_cues(_cues, PlantReadability.dist_to_player(self), _cue_t, absi(hash(patch_id)), _top(), "dig", false)
