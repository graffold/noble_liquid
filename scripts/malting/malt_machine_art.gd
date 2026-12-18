# malt_machine_art.gd — one malt-house machine, drawn from its Blender sprites
# (art work/malt house 3d/build_malt_equipment.py → assets/malting/, same house look
# as the packaging line: 30° ortho, heights ×0.739, floor 1:1, rendered at 2×).
#   idle      → <kind>_idle.png
#   running   → <kind>_run_0..7.png looped (only while this machine's stage is on)
#   kiln      → kiln_ready.png once the malt is finished
#   germ      → germ_full.png + the turner gantry layer sliding along the bed
#   malt_pallet → the brewery's pallet art filled with branded 50 lb sacks
#                 (sack_a/b.png + a white band layer tinted with the malt's colour,
#                 the brewery logo printed on top in the same ink)
#   source:  "malt" → MaltHouseState, "flake" → FlakingState
#   stage:   the batch stage this machine works in
# Child of the machine's StaticBody2D; hides the old flat placeholder rects.
extends Node2D
class_name MaltMachineArt

const DIR := "res://assets/malting/"   # default art folder (see art_dir)
const GAME_PXM := 50.0 / 0.9144
const RISE := 0.739 * 0.8660254           # screen px per px of height (house squash × cos 30°)
const FPS := 12.0

@export var kind: String = "steep"
@export var source: String = "malt"
@export var stage: int = 0
@export var shows_ready: bool = false
## Art folder under res://assets/ and its meta file (malt house vs hop pelletizer).
@export var art_dir: String = "malting"
@export var meta_name: String = "malt_equipment_meta.json"
## Hop lines: run while ANY of these autoloads' stage_name() is one of `steps`
## (overrides source/stage). e.g. sources ["PelletizerState","PelletPressState"], steps ["Milling"].
@export var sources: PackedStringArray = PackedStringArray()
@export var steps: PackedStringArray = PackedStringArray()

## Testing hook: -1 = follow the game, 0 = force idle, 1 = force running.
var force_active: int = -1

static var _metas: Dictionary = {}
var _spr: Sprite2D
var _gantry: Sprite2D
var _frames: Array[Texture2D] = []
var _gantry_frames: Array[Texture2D] = []
var _active := false
var _ready_on := false
var _t := 0.0
var _anchor := Vector2.ZERO
var _static := false

func _dir() -> String:
	return "res://assets/%s/" % art_dir

func _load_meta() -> Dictionary:
	var path := _dir() + meta_name
	if not _metas.has(path):
		var d = {}
		var f := FileAccess.open(path, FileAccess.READ)
		if f:
			d = JSON.parse_string(f.get_as_text())
		_metas[path] = d if d is Dictionary else {}
	return _metas[path]

func _tex(name: String) -> Texture2D:
	var p := _dir() + name + ".png"
	return load(p) if ResourceLoader.exists(p) else null

func _ready() -> void:
	_hide_placeholders()
	if kind == "malt_pallet":
		_pallet_ready()
		return
	if kind == "hop_pallet":
		_hop_pallet_ready()
		return
	var m: Dictionary = _load_meta().get(kind, {})
	if m.is_empty():
		push_warning("MaltMachineArt: no sprites for '%s' in %s" % [kind, art_dir])
		return
	_anchor = Vector2(m.anchor[0], m.anchor[1])
	_spr = _make_sprite()
	if not m.has("frames"):                  # a still prop (CO₂ cylinder, extract tank)
		_spr.texture = _tex(kind)
		_static = true
		return
	if kind == "germ":
		_gantry = _make_sprite()
		for i in int(m.get("frames", 4)):
			_gantry_frames.append(_tex("germ_gantry_%d" % i))
	else:
		for i in int(m.get("frames", 8)):
			_frames.append(_tex("%s_run_%d" % [kind, i]))
	_apply(true)

func _make_sprite() -> Sprite2D:
	var s := Sprite2D.new()
	s.centered = false
	s.scale = Vector2(0.5, 0.5)                    # rendered at 2× game scale
	s.position = -_anchor * 0.5                    # anchor pixel = the body's origin
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(s)
	return s

func _state_node():
	return get_node_or_null("/root/MaltHouseState" if source == "malt" else "/root/FlakingState")

func _hide_placeholders() -> void:
	var body := get_parent()
	if body == null:
		return
	for ch in body.get_children():
		if ch is ColorRect:
			(ch as CanvasItem).visible = false
		elif ch is Label and ch.name == "L" and (ch as Control).offset_top < 0.0:   # centred name tags
			(ch as CanvasItem).visible = false

## Hop lines: true while any listed autoload is in one of our steps.
func _step_active() -> bool:
	for n in sources:
		var s = get_node_or_null("/root/" + n)
		if s and s.has_method("stage_name") and String(s.stage_name()) in steps:
			return true
	return false

func _stage_now() -> int:
	var s = _state_node()
	return s.stage() if s and s.has_method("stage") else -1

func _apply(force := false) -> void:
	var st := _stage_now()
	var active := _step_active() if not steps.is_empty() else st == stage
	if force_active >= 0:
		active = force_active == 1
	var ready_on := shows_ready and st == 4 and force_active != 1
	if not force and active == _active and ready_on == _ready_on:
		return
	_active = active
	_ready_on = ready_on
	if _gantry:
		_gantry.visible = active
	if not active:
		_spr.texture = _tex(kind + ("_ready" if ready_on else "_idle"))
	elif kind == "germ":
		_spr.texture = _tex("germ_full")

func _process(dt: float) -> void:
	if kind == "malt_pallet":
		_pallet_process(dt)
		return
	if kind == "hop_pallet":
		_hop_pallet_process(dt)
		return
	if _spr == null or _static:
		return
	_apply()
	if not _active:
		return
	_t += dt
	var i := int(_t * FPS)
	if kind == "germ":
		if not _gantry_frames.is_empty():
			_gantry.texture = _gantry_frames[i % _gantry_frames.size()]
		# the turner rides the rails end to end and back (bed is 5.44 m, gantry 0.55 m)
		_gantry.position = -_anchor * 0.5 + Vector2(sin(_t * 0.22) * 2.3 * GAME_PXM, 0.0)
	elif not _frames.is_empty():
		_spr.texture = _frames[i % _frames.size()]

# ── finished-malt pallets ───────────────────────────────────────────────────
# Two brewery pallets (same art + 64×90 px footprint as the brewery's). 50 lb sacks
# stack 2 across × 3 deep, 7 layers (42 per pallet), alternate layers turned; they
# appear when the batch is Ready (one per 50 lb) and clear when it's collected.
const PALLET_PX := Vector2(64, 90)
const DECK_H := 0.2                          # metres (7 px of front face)
const SACK_H := 0.13
const SACK_LAYERS := 7
const SACK_LBS := 50.0
const FILL_RATE := 12.0
var _pal_top: Texture2D
var _pal_front: Texture2D
var _sack: Array = []          # [tex_a, band_a, tex_b, band_b]
var _sack_anchor: Array = []   # anchors for a / b
var _logo: Texture2D
var _ink := Color.html("#c9a54a")
var _fill := 0.0
var _shown := -1
var _slots: Array = []         # [pos(Vector2 px), turned(bool)] in draw order

func _pallet_ready() -> void:
	_pal_top = load("res://assets/brewery/pallet/pallet_top.png")
	_pal_front = load("res://assets/brewery/pallet/pallet_front.png")
	var m := _load_meta()
	for k in ["sack_a", "sack_b"]:
		_sack.append(_tex(k)); _sack.append(_tex(k + "_band"))
		var e: Dictionary = m.get(k, {"anchor": [0, 0]})
		_sack_anchor.append(Vector2(e.anchor[0], e.anchor[1]))
	var pw := PALLET_PX.x / GAME_PXM; var pd := PALLET_PX.y / GAME_PXM
	var gap := 0.3
	for p in 2:
		var cx := (-1.0 if p == 0 else 1.0) * (pw + gap) / 2.0
		for layer in SACK_LAYERS:
			var z := DECK_H + SACK_H * layer
			var turned := layer % 2 == 1
			for j in 3:                       # north row first, so the south ones draw over
				for i in 2:
					var x := cx - pw / 4.0 + i * pw / 2.0
					if turned:
						x += 0.025 * (1.0 if j % 2 == 0 else -1.0)
					var north := pd / 3.0 - j * pd / 3.0
					_slots.append([Vector2(x, -(north + z * RISE)) * GAME_PXM, turned, p, layer])
	# draw order: pallet by pallet would be wrong across layers; sort by layer, then north→south
	_slots.sort_custom(func(a, b): return a[3] < b[3] or (a[3] == b[3] and a[0].y < b[0].y))
	call_deferred("_load_logo")            # rasterizing needs the tree free (not mid-_ready)

func _load_logo() -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm == null or (gm.brewery_logo as Dictionary).is_empty():
		return
	var tex = await LiveryLogoLibrary.rasterize(gm.brewery_logo)
	if tex and is_instance_valid(self):
		_logo = tex
		queue_redraw()

func _malt_colour() -> Color:
	var s = _state_node()
	var var_name := String(s.batch.get("malt_var", "")) if s else ""
	for g in GrainDatabase.all_grains():
		if g.inventory_var == var_name:
			return BarPintRail._srm_to_color(maxf(1.5, g.lovibond)).lerp(Color(0.5, 0.42, 0.3), 0.35)
	return Color.html("#c9a54a")

func _fill_target() -> int:
	var cap := _slots.size()
	if force_active == 1:
		return int(cap * 0.6)
	if force_active == 0:
		return 0
	var s = _state_node()
	if s == null or not s.has_method("stage") or s.stage() != 4:
		return 0
	return clampi(ceili(float(s.batch.get("out_lbs", 0.0)) / SACK_LBS), 1, cap)

func _pallet_process(dt: float) -> void:
	var target := _fill_target()
	if target > 0 and _shown <= 0:
		_ink = _malt_colour()
	_fill = 0.0 if target == 0 else move_toward(_fill, float(target), FILL_RATE * dt)
	var n := int(_fill)
	if n != _shown:
		_shown = n
		queue_redraw()

func _draw() -> void:
	if kind == "hop_pallet":
		_hop_draw()
		return
	if kind != "malt_pallet" or _pal_top == null:
		return
	var pw := PALLET_PX.x / GAME_PXM; var gap := 0.3
	var deck_px := DECK_H * RISE * GAME_PXM
	for p in 2:
		var cx := (-1.0 if p == 0 else 1.0) * (pw + gap) / 2.0 * GAME_PXM
		var r := Rect2(cx - PALLET_PX.x / 2.0, -PALLET_PX.y / 2.0 - deck_px, PALLET_PX.x, PALLET_PX.y)
		draw_rect(Rect2(r.position + Vector2(2, deck_px), r.size - Vector2(4, 2)), Color(0.12, 0.09, 0.06, 0.9))
		draw_texture_rect(_pal_front, Rect2(cx - PALLET_PX.x / 2.0, PALLET_PX.y / 2.0 - deck_px, PALLET_PX.x, deck_px), false)
		draw_texture_rect(_pal_top, r, false)
	var n := maxi(_shown, 0)
	# count sacks per pallet in fill order (pallet 0 fills first)
	var per := 6 * SACK_LAYERS
	var on0 := mini(n, per)
	var on1 := clampi(n - per, 0, per)
	var seen := {}
	for slot in _slots:
		var p: int = slot[2]
		var key := "%d_%d" % [p, slot[3]]
		var k: int = seen.get(key, 0)
		seen[key] = k + 1
		var order: int = int(slot[3]) * 6 + k
		if order >= (on0 if p == 0 else on1):
			continue
		var t: int = 1 if slot[1] else 0
		var tex: Texture2D = _sack[t * 2]
		var band: Texture2D = _sack[t * 2 + 1]
		if tex == null:
			continue
		var a: Vector2 = _sack_anchor[t]
		var pos: Vector2 = slot[0] - a * 0.5
		var size := Vector2(tex.get_width(), tex.get_height()) * 0.5
		draw_texture_rect(tex, Rect2(pos, size), false, Color.WHITE.lerp(_ink, 0.12))   # kraft, faintly tinted
		if band:
			draw_texture_rect(band, Rect2(pos, size), false, _ink)
		if _logo:
			var top: Vector2 = slot[0] - Vector2(0, SACK_H * RISE * GAME_PXM) + Vector2(-4 if t == 1 else 0, -3 if t == 0 else 0)
			var ls := 0.3 * GAME_PXM
			draw_texture_rect(_logo, Rect2(top - Vector2(ls, ls) / 2.0, Vector2(ls, ls)), false, _ink.darkened(0.25))

# ── packed-hops pallet (pelletizer) ─────────────────────────────────────────
# The brewery pallet filled with the cold-room hop boxes (same Blender model as the
# hop storage shelf): one sealed box per 44 lb (4 × 11 lb Mylar bags), plus an open
# box showing the bags for a part-box. 2 across × 4 deep, up to 4 layers (32 boxes).
# Fills when either hop line has a batch Ready; clears when it's collected.
const BOX_W := 0.56
const BOX_D := 0.38
const BOX_H := 0.28
const BAG_OZ := 176.0                 # 11 lb
var _box_tex: Texture2D
var _box_open_tex: Texture2D
var _box_anchor := Vector2.ZERO
var _box_open_anchor := Vector2.ZERO
var _hop_slots: Array = []            # [screen px, layer] in draw order
var _hop_target := 0                  # bags
var _hop_bags := 0.0
var _hop_shown := -1

func _hop_pallet_ready() -> void:
	_pal_top = load("res://assets/brewery/pallet/pallet_top.png")
	_pal_front = load("res://assets/brewery/pallet/pallet_front.png")
	var m := _load_meta()
	_box_tex = _tex("hopbox"); _box_open_tex = _tex("hopbox_open")
	var a: Array = m.get("hopbox", {"anchor": [0, 0]}).anchor
	var b: Array = m.get("hopbox_open", {"anchor": [0, 0]}).anchor
	_box_anchor = Vector2(a[0], a[1]); _box_open_anchor = Vector2(b[0], b[1])
	var pw := PALLET_PX.x / GAME_PXM; var pd := PALLET_PX.y / GAME_PXM
	for layer in 4:
		var z := DECK_H + BOX_H * layer
		for j in 4:                                  # north row first
			for i in 2:
				var x := -pw / 4.0 + i * pw / 2.0
				var north := pd * 3.0 / 8.0 - j * pd / 4.0
				_hop_slots.append([Vector2(x, -(north + z * RISE)) * GAME_PXM, layer])

func _hop_bags_ready() -> int:
	if force_active == 1:
		return 45
	if force_active == 0:
		return 0
	var oz := 0.0
	for n in ["PelletizerState", "PelletPressState"]:
		var s = get_node_or_null("/root/" + n)
		if s and s.has_method("stage_name") and String(s.stage_name()) == "Ready":
			oz += float(s.batch.get("out_oz", 0.0))
	return ceili(oz / BAG_OZ) if oz > 0.0 else 0

func _hop_pallet_process(dt: float) -> void:
	var target := _hop_bags_ready()
	_hop_bags = 0.0 if target == 0 else move_toward(_hop_bags, float(target), FILL_RATE * 2.0 * dt)
	var n := int(_hop_bags)
	if n != _hop_shown:
		_hop_shown = n
		queue_redraw()

func _hop_draw() -> void:
	if _pal_top == null:
		return
	var deck_px := DECK_H * RISE * GAME_PXM
	var r := Rect2(-PALLET_PX.x / 2.0, -PALLET_PX.y / 2.0 - deck_px, PALLET_PX.x, PALLET_PX.y)
	draw_rect(Rect2(r.position + Vector2(2, deck_px), r.size - Vector2(4, 2)), Color(0.12, 0.09, 0.06, 0.9))
	draw_texture_rect(_pal_front, Rect2(-PALLET_PX.x / 2.0, PALLET_PX.y / 2.0 - deck_px, PALLET_PX.x, deck_px), false)
	draw_texture_rect(_pal_top, r, false)
	var bags := maxi(_hop_shown, 0)
	var full := mini(bags / 4, _hop_slots.size())
	var part := 1 if (bags % 4 != 0 and full < _hop_slots.size()) else 0
	for i in full + part:
		var slot: Array = _hop_slots[i]
		var open := i == full                        # the part-box sits open on top
		var tex: Texture2D = _box_open_tex if open else _box_tex
		if tex == null:
			continue
		var a: Vector2 = _box_open_anchor if open else _box_anchor
		draw_texture_rect(tex, Rect2(slot[0] - a * 0.5, Vector2(tex.get_width(), tex.get_height()) * 0.5), false)
