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

func _fp():
	return get_node_or_null("/root/ForestPlants")

func _ready() -> void:
	prompt = "Wild plant"
	zone_size = Vector2(70, 60)
	super._ready()
	var fp = _fp()
	if fp:
		prompt = fp.plant_name(pid)
		fp.changed.connect(queue_redraw)
	set_process(true)

func _process(delta: float) -> void:
	_cue_t += delta
	_near_t -= delta
	if _near_t <= 0.0:
		_near_t = randf_range(0.1, 0.2)   # spread out, so they don't all check on one frame
		var was := _near
		_near = PlantReadability.animates(self)
		if was and not _near:
			queue_redraw()   # settle back to the still look
	if _near:
		queue_redraw()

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
	var s := 1.0
	var mod := Color.WHITE
	if fp:
		if fp.is_dormant(pid):
			s = 0.55
			mod = DORMANT_TINT
		elif fp.regrowing(patch_id):
			s = 0.6
	var dist := PlantReadability.dist_to_player(self)
	var bounce := 0.0
	if dist <= PlantReadability.CLOSE_RANGE:
		bounce = -2.4 * (0.5 + 0.5 * sin(_cue_t * 5.0))
	var pop := PlantReadability.pop_color(mod)
	if m.is_empty() or tex == null:
		draw_circle(Vector2(0, bounce), 12.0 * s, PlantReadability.OUTLINE)
		draw_circle(Vector2(0, bounce), 10.0 * s, PlantReadability.pop_color(Color(0.25, 0.5, 0.2).lerp(mod, 0.5)))
		PlantReadability.draw_cues(self, dist, _cue_t, absi(hash(patch_id)), bounce)
		return
	# a PATCH: two offshoots behind + the main clump in front, drawn up from real size so
	# it reads at forest zoom (a real 60 cm fern is a speck next to the trees)
	var base := s * PATCH_DRAW / float(m.get("scale", 2))
	var an: Array = m.get("anchor", [0, 0])
	var sz := Vector2(float(m["w"]), float(m["h"]))
	var h := absi(hash(patch_id))
	for c in [[Vector2(-16, -7), 0.62, (h & 1) == 0], [Vector2(15, -5), 0.55, (h & 2) == 0], [Vector2.ZERO, 1.0, (h & 4) == 0]]:
		var k: float = base * float(c[1])
		var at: Vector2 = c[0] * s + Vector2(0, bounce)
		draw_set_transform(at, 0.0, Vector2(-1.0 if bool(c[2]) else 1.0, 1.0))
		# Layer 1: dark outline pass, then colour-popped sprite
		draw_texture_rect(tex, Rect2(-Vector2(float(an[0]), float(an[1])) * k - Vector2(1.5, 1.5), sz * k + Vector2(3, 3)), false, PlantReadability.OUTLINE)
		draw_texture_rect(tex, Rect2(-Vector2(float(an[0]), float(an[1])) * k, sz * k), false, pop)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	PlantReadability.draw_cues(self, dist, _cue_t, h, bounce)
