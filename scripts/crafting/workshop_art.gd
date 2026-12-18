extends Sprite2D
class_name WorkshopArt
## The three crafting WORKSHOPS as Blender art (user 11-09; art work/workshops 3d/
## build_workshops.py), each on its own floor pad:
##   GlassStation    → furnace, glory hole, annealer, blowpipe rack — firebrick floor
##   MetalShop       → welding bench (vise, grinder, helmet) + MIG welder cart — diamond plate
##   WoodworkingBench → table saw, planer, workbench + hand tools, wood lathe — plywood + sawdust
## Every workshop is movable AND rotatable (R while moving) — one render per facing,
## anchored on the floor under the footprint centre (= the fixture's origin).

const ART_DIR := "res://assets/brewery/workshops/"
const SHOPS := {"GlassStation": "glass", "MetalShop": "metal", "WoodworkingBench": "wood"}
## Machine area (game px, front along x) — the solid body; the pad adds a margin.
## TRUE floor size of each workspace pad in px (2.9+0.3 × 2.5+0.3 m etc. at 53.33 px/m);
## RotatableFixture.foreshorten halves the depth on screen (30° camera).
const FOOT := {"glass": Vector2(171, 149), "metal": Vector2(160, 139), "wood": Vector2(181, 155)}

static var _meta: Dictionary = {}

static func ensure(main: Node) -> void:
	if _meta.is_empty():
		var f := FileAccess.open(ART_DIR + "workshops_meta.json", FileAccess.READ)
		if f:
			var m = JSON.parse_string(f.get_as_text())
			if m is Dictionary:
				_meta = m
	for node_name in SHOPS:
		var kind: String = SHOPS[node_name]
		var root := main.find_child(node_name, true, false) as Node2D
		if root == null or root.get_node_or_null("WorkshopArt") != null \
				or not ResourceLoader.exists(ART_DIR + kind + "_south.png"):
			continue
		var vis := root.get_node_or_null("Visual") as CanvasItem
		if vis:
			vis.visible = false
			vis.set_meta("keep_hidden", true)
		var s := WorkshopArt.new()
		s.name = "WorkshopArt"
		s.kind = kind
		s.centered = false
		s.scale = Vector2(0.5, 0.5)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		s.set_meta("fixture_art", true)
		root.add_child(s)
		root.move_child(s, 0)
		var fx := RotatableFixture.adopt(root, {
			"facing": "south", "footprint_ns": FOOT[kind], "foreshorten": true, "interact_ns": Vector2(FOOT[kind].x + 20.0, 40.0),
			"solid_path": "SolidBody", "interact_path": "Interaction",
			"title_path": "Title", "hint_path": "Label", "north_label_lift": 70.0})
		fx.facing_changed.connect(s.show_facing)
		s.show_facing(str(fx.get("facing")))

var kind := "glass"
var _lights: Array = []      # [{node, type, phase}]

## Each workshop's own light source (user 11-09), drawn as an additive glow at the
## fixture in the art: glass = flickering furnace / glory-hole fire, metal = cool-white
## LED floodlight + the odd blue weld-arc flash, wood = warm task lamp. Lit while the
## brewery is working, dark while the taproom is open (the benches are locked then).
const LIGHT_LOOK := {
	"fire": [Color(1.0, 0.55, 0.18), 70.0, 0.55],
	"cool": [Color(0.75, 0.88, 1.0), 95.0, 0.42],
	"arc":  [Color(0.55, 0.75, 1.0), 60.0, 0.0],
	"warm": [Color(1.0, 0.80, 0.45), 80.0, 0.48],
}
static var _glow_tex: Texture2D = null

static func _glow() -> Texture2D:
	if _glow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.45))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 128
		gt.height = 128
		_glow_tex = gt
	return _glow_tex

var _facing := "south"
var _dark := false

func show_facing(fc: String) -> void:
	_facing = fc
	var key := "%s_%s" % [kind, _screen_facing()]
	if not ResourceLoader.exists(ART_DIR + key + ".png"):
		key = kind + "_south"
	_apply_texture(key)
	_place_lights(_meta.get(key, {}).get("lights", []))

## Lit art while brewing; the "_off" render (furnace cold, lamps + screens dark) while
## the taproom is open (user 11-09: "when the taproom is open the lights need to be off").
func _apply_texture(key: String) -> void:
	var k := key + "_off" if _dark and ResourceLoader.exists(ART_DIR + key + "_off.png") else key
	texture = load(ART_DIR + k + ".png")
	var a = _meta.get(k, _meta.get(key, {})).get("anchor", [0, 0])
	# offset (not position) so the sprite turns in place about the fixture centre
	position = Vector2.ZERO
	offset = -Vector2(float(a[0]), float(a[1]))
	_shown_q = _screen_q()
	rotation = _upright_rot()
	# Turned view: the hint line ("Craft metal - advanced parts") would sit beside the
	# shop name instead of under it — the benches are locked then, so fade it out.
	var hint := get_parent().get_node_or_null("Label") as CanvasItem if get_parent() else null
	if hint:
		hint.modulate.a = 1.0 if _shown_q == 0 else 0.0
	_fit_shade()

## Taproom open → the workshop sits in the dark (user 11-09): a dark shade over the
## whole workshop art, drawn above the taproom's lighting. Follows moves / turns.
var _shade: NinePatchRect = null
const SHADE_COL := Color(0.02, 0.03, 0.07, 0.72)
const SHADE_SOFT := 18                # px of soft fade around the edge
static var _soft_tex: Texture2D = null

## A dark square whose edges fade out — nine-patch so it stretches to any size.
static func _soft() -> Texture2D:
	if _soft_tex == null:
		var n := SHADE_SOFT * 2 + 2
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var e: float = minf(minf(x, n - 1 - x), minf(y, n - 1 - y)) / float(SHADE_SOFT)
				img.set_pixel(x, y, Color(1, 1, 1, clampf(e, 0.0, 1.0) * clampf(e, 0.0, 1.0) * (3.0 - 2.0 * clampf(e, 0.0, 1.0))))
		_soft_tex = ImageTexture.create_from_image(img)
	return _soft_tex

func _fit_shade() -> void:
	if texture == null or get_parent() == null:
		return
	if _shade == null or not is_instance_valid(_shade):
		_shade = NinePatchRect.new()
		_shade.name = "WorkshopShade"
		_shade.texture = _soft()
		for m in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			_shade.set_patch_margin(m, SHADE_SOFT)
		_shade.self_modulate = SHADE_COL
		_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_shade.z_index = 101
		_shade.set_meta("fixture_art", true)
		get_parent().add_child(_shade)
	var r := Rect2(offset * 0.5, texture.get_size() * 0.5).grow(float(SHADE_SOFT))
	_shade.position = r.position
	_shade.size = r.size
	_shade.visible = false   # taproom darkness now comes from TaproomLights (dim + table pools)

func _place_lights(pts: Array) -> void:
	var root := get_parent()
	for l in _lights:
		(l["node"] as Node).queue_free()
	_lights.clear()
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	for p in pts:
		var look: Array = LIGHT_LOOK.get(str(p[0]), LIGHT_LOOK["warm"])
		var s := Sprite2D.new()
		s.name = "WorkshopLight"
		s.texture = _glow()
		s.material = mat
		s.modulate = Color(look[0], float(look[2]))
		s.scale = Vector2.ONE * (float(look[1]) / 64.0)
		s.position = Vector2(float(p[1]), float(p[2])).rotated(_upright_rot())
		s.z_index = 101            # over the mode tint, like the old bench lamps
		s.set_meta("fixture_art", true)
		root.add_child(s)
		_lights.append({"node": s, "type": str(p[0]), "phase": randf() * 10.0, "look": look})

func _ready() -> void:
	set_process(true)

## Work light: while the player is at this workshop (user 11-09: "lighted better /
## brighter when using that area") the shop's own lights swell and a broad soft work
## light washes over the whole workspace. Fades in/out; everything is OFF while the
## taproom is open.
const WORK_RANGE := 120.0          # px beyond the footprint edge that counts as "at it"
var _boost := 0.0
var _work: Sprite2D = null

func _work_light() -> Sprite2D:
	if _work == null or not is_instance_valid(_work):
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_work = Sprite2D.new()
		_work.name = "WorkshopWorkLight"
		_work.texture = _glow()
		_work.material = mat
		_work.z_index = 101
		_work.set_meta("fixture_art", true)
		get_parent().add_child(_work)
	return _work

func _player_near() -> bool:
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	var root := get_parent() as Node2D
	if pl == null or root == null:
		return false
	var fp: Vector2 = root.call("footprint") if root.has_method("footprint") else Vector2(160, 130)
	var r := Rect2(root.global_position - fp * 0.5, fp).grow(WORK_RANGE * 0.5)
	return r.has_point(pl.global_position)

func _process(d: float) -> void:
	var gm := get_node_or_null("/root/GameManager")
	var lit: bool = gm == null or gm.current_state != gm.GameState.TAPROOM
	if _dark == lit or _shown_q != _screen_q():   # taproom opened / closed, or the view turned
		_dark = not lit
		show_facing(_facing)
	rotation = _upright_rot()
	var t := Time.get_ticks_msec() / 1000.0
	var target: float = 1.0 if lit and _player_near() else 0.0
	_boost = move_toward(_boost, target, d * 2.5)
	var root := get_parent() as Node2D
	var w := _work_light()
	w.visible = lit and visible and _boost > 0.01
	if root and root.has_method("footprint"):
		var fp: Vector2 = root.footprint()
		w.position = Vector2(0, -fp.y * 0.25)
		w.scale = Vector2(fp.x, fp.y * 1.4) / 64.0 * 1.1
	w.modulate = Color(1.0, 0.95, 0.85, 0.42 * _boost)
	for l in _lights:
		var s: Sprite2D = l["node"]
		if not is_instance_valid(s):
			continue
		var base: float = float(l["look"][2])
		var a := base
		match str(l["type"]):
			"fire":   # slow breathing + fast flicker
				a = base * (0.82 + 0.12 * sin(t * 2.3 + l["phase"]) + 0.08 * sin(t * 13.0 + l["phase"] * 3.0))
			"arc":    # a short bright blue flash every few seconds
				var c: float = fmod(t + l["phase"], 4.5)
				a = 0.75 * (1.0 - c / 0.35) * (0.6 + 0.4 * sin(t * 60.0)) if c < 0.35 else 0.0
		s.visible = lit and visible
		var col: Color = l["look"][0]
		s.modulate = Color(col, a * (1.0 + 0.9 * _boost))   # brighter while the player works here

# ── Open taproom's turned view (TaproomView) ─────────────────────────────────
# The camera turns 90° while the taproom is open; the workshops sit in the brewery
# (not the taproom room), so they'd spin with the world and read sideways / upside
# down (user 12-03). Show the render for how the shop faces ON SCREEN and keep the
# sprite standing upright, like the taproom's own rotatable fixtures.
const _FACINGS := ["south", "west", "north", "east"]   # each step = +90° on screen
var _shown_q := 0

func _screen_q() -> int:
	var tv := get_node_or_null("/root/TaproomView")
	if tv == null or get_parent() == null:
		return 0
	var par_rot: float = (get_parent() as Node2D).global_rotation
	var t: bool = tv.get("turned")
	var net: float = par_rot - (TaproomView.TURNED_ANGLE if t else 0.0)
	return posmod(int(round(net / (PI * 0.5))), 4)

func _screen_facing() -> String:
	var i := _FACINGS.find(_facing)
	return _FACINGS[(i + _screen_q()) % 4] if i >= 0 else _facing

func _upright_rot() -> float:
	var tv := get_node_or_null("/root/TaproomView")
	if tv == null or get_parent() == null:
		return 0.0
	var a: float = tv.get("angle")
	return a - (get_parent() as Node2D).global_rotation
