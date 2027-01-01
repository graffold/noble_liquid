# packaging_line_art.gd
# Top-down drawing of a bottling / canning line, sized from PackagingLineSpec.
# Child of a PackagingLine, centred on it (same frame as its "Visual" rect).
#
# What the player sees:
#   • one machine block per station, colour-coded by job (depal, filler, seamer,
#     labeler, inspection, packing), drawn to the tier's real footprint
#   • filler heads as dots — a row (inline) or a spinning ring (rotary) — so the
#     head count visibly grows with each upgrade
#   • product riding the conveyor while the line runs, changing as it passes
#     each station:
#       CANS    — silver, a bit wider, PRE-PRINTED (brand-colour band from the
#                 empties pallet on); dark lid appears at the seamer
#       BOTTLES — amber glass, narrower with a neck dot; pale until filled,
#                 gold crown at the capper, cream label ring at the labeler
#   • finished product vanishes into the pack station, cases slide off the end
extends Node2D
class_name PackagingLineArt

var line_type: int = PackagingLineSpec.BOTTLE
var tier: int = 0
var running: bool = false
## Beer's brand colour (printed cans, case boxes). Alpha < 0 = none yet.
var brand_color: Color = Color(-1, -1, -1, -1)
## What's in the bottles on a LIQUOR line.
var spirit_color: Color = Color(0.80, 0.46, 0.16)
## Local centres of the load (empties, north) and unload (cases, south) pallet pads.
## The pads themselves are drawn by PalletSlotMarker; the art draws the transfer
## aprons that tie each pad to the machine so the whole cell reads as one unit.
var in_pads: Array = []
var out_pads: Array = []
## Auto pallet cell conveyor positions (outer rows), empty on manual tiers.
var in_lane: Array = []
var out_lane: Array = []

const BELT_W := 14.0
const COL_BELT := Color(0.16, 0.16, 0.17)
const COL_SLAT := Color(0.26, 0.26, 0.28)
const COL_FRAME := Color(0.62, 0.64, 0.66)
const COL_FRAME_D := Color(0.30, 0.31, 0.33)
const KIND_COL := {
	"h": Color(0.55, 0.57, 0.60),   # handling — bare stainless
	"f": Color(0.36, 0.62, 0.58),   # filler — teal guard
	"c": Color(0.48, 0.44, 0.66),   # seamer / capper — purple
	"l": Color(0.86, 0.62, 0.22),   # labeler — amber
	"q": Color(0.35, 0.55, 0.78),   # inspection / coding — blue
	"p": Color(0.78, 0.45, 0.32),   # pack / pasteurize / palletize — coral
}
# Containers
const CAN_R := 5.0
const BOTTLE_R := 4.2
const COL_ALU := Color(0.80, 0.80, 0.78)
const COL_ALU_D := Color(0.52, 0.52, 0.50)
const COL_LID := Color(0.36, 0.36, 0.35)
const COL_CAN_PRINT_DEFAULT := Color(0.85, 0.25, 0.22)
const COL_GLASS_EMPTY := Color(0.80, 0.62, 0.36, 0.75)
const COL_GLASS_FULL := Color(0.45, 0.25, 0.05)
const COL_CROWN := Color(0.94, 0.70, 0.18)
const COL_LABEL := Color(0.97, 0.92, 0.80)
const COL_CASE := Color(0.73, 0.50, 0.24)
const COL_CASE_EDGE := Color(0.40, 0.24, 0.07)

var _t: float = 0.0        # animation clock (only advances while running)
var _spin: float = 0.0
var _size := Vector2.ZERO
var _stations: Array = []  # [{x0, x1, kind, name}]


func setup(p_line_type: int, p_tier: int) -> void:
	line_type = p_line_type
	tier = p_tier
	_size = PackagingLineSpec.size_px(line_type, tier)
	_stations.clear()
	var x := -_size.x * 0.5
	for s in PackagingLineSpec.get_tier(line_type, tier)["stations"]:
		var w := float(s[1]) * PackagingLineSpec.PX_PER_TILE
		_stations.append({"x0": x, "x1": x + w, "kind": str(s[2]), "name": str(s[0]),
			"art": str(s[3]) if s.size() > 3 else ""})
		x += w
	_load_sprites()
	queue_redraw()


# ── Blender sprites (art work/packaging 3d/build_packaging.py) ───────────────
# Each station module renders at 2x with an ANCHOR = its front-left floor corner;
# products / cases anchor at their floor point. packaging_meta.json holds sizes +
# anchors. A tier draws in SPRITE mode only when every one of its stations has art;
# otherwise it falls back to the flat procedural look below.
const ART_DIR := "res://assets/brewery/packaging/"
const SPRITE_SCALE := 0.5
static var _meta: Dictionary = {}
static var _tex_cache: Dictionary = {}
var _sprite_mode := false
var _belt_lift := 31.5      # screen px from floor to belt top (from meta)
var _belt_h := 16.4         # belt top surface depth on screen

static func _load_meta() -> Dictionary:
	if _meta.is_empty():
		var f := FileAccess.open(ART_DIR + "packaging_meta.json", FileAccess.READ)
		if f != null:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_meta = d
				_meta.merge(JSON.parse_string(FileAccess.get_file_as_string(ART_DIR + "liquor_meta.json")))   # build_liquor_line.py
	return _meta

static func _tex(key: String) -> Texture2D:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var p := ART_DIR + key + ".png"
	var t: Texture2D = load(p) if ResourceLoader.exists(p) else null
	_tex_cache[key] = t
	return t

func _prefix() -> String:
	return ["can", "bot", "liq"][line_type]

func _station_key(st: Dictionary) -> String:
	return "%s_t%d_%s" % [_prefix(), tier, st.art] if st.art != "" else ""

func _load_sprites() -> void:
	var meta := _load_meta()
	_sprite_mode = not _stations.is_empty() and not meta.is_empty()
	for st in _stations:
		var k := _station_key(st)
		if k == "" or not meta.has(k) or _tex(k) == null:
			_sprite_mode = false
			break
	# Rotary turrets (fillers / labelers): centre + radius in game px, so product can
	# ride round the front of the turret and the valve heads can turn with it.
	var gpm0 := float(meta.get("game_px_per_m", 54.68))
	for st in _stations:
		var mk: Dictionary = meta.get(_station_key(st), {})
		var trs: Array = []
		for i in mk.get("turrets", []).size():
			var tr: Dictionary = mk["turrets"][i]
			trs.append({"cx": float(st.x0) + float(tr["cx"]) * gpm0, "r": float(tr["r"]) * gpm0,
				"heads": int(tr.get("heads", 12)), "idx": i, "frames": int(mk.get("rot_frames", 6))})
		if not trs.is_empty():
			st["turrets"] = trs
	if meta.has("belt_z_m"):
		var gpm := float(meta.get("game_px_per_m", 54.68))
		_belt_lift = float(meta["belt_z_m"]) * float(meta.get("zsq", 0.739)) * 0.866 * gpm
		_belt_h = 0.30 * 2.0 * 0.5 * gpm

func _draw_sprite(key: String, at: Vector2, mod := Color.WHITE) -> void:
	var t := _tex(key)
	var m: Dictionary = _load_meta().get(key, {})
	if t == null or m.is_empty():
		return
	var anc := Vector2(float(m["anchor"][0]), float(m["anchor"][1])) * SPRITE_SCALE
	draw_texture_rect(t, Rect2(at - anc, t.get_size() * SPRITE_SCALE), false, mod)


func _ready() -> void:
	z_index = 1
	if _stations.is_empty():
		setup(line_type, tier)


var _idle_grace := 0.0   # keep product on the belt briefly after a stop (no pop-out)
var _was_running := false

func _process(delta: float) -> void:
	if _was_running and not running:
		_idle_grace = 1.5
	_was_running = running
	_update_packer()
	if not running:
		if _idle_grace > 0.0:
			_idle_grace -= delta
			if _idle_grace <= 0.0:
				queue_redraw()
		return
	_t += delta
	_tick_placing(delta)
	var spec := PackagingLineSpec.get_tier(line_type, tier)
	_spin += delta * (0.6 + float(spec["units_per_min"]) / 120.0)
	queue_redraw()


# ── Drawing ──────────────────────────────────────────────────────────────────

func _draw() -> void:
	if _stations.is_empty():
		return
	var spec := PackagingLineSpec.get_tier(line_type, tier)
	var hh := _size.y * 0.5
	_draw_pad_aprons(hh)
	if _sprite_mode:
		_draw_sprite_line(hh)
		return
	# Base frame / shadow under the whole line
	draw_rect(Rect2(-_size.x * 0.5 - 2, -hh - 2, _size.x + 4, _size.y + 4), Color(0, 0, 0, 0.25))
	# Station machines
	for st in _stations:
		var w: float = st.x1 - st.x0
		var r := Rect2(st.x0 + 1.5, -hh + 1.5, w - 3.0, _size.y - 3.0)
		var c: Color = KIND_COL.get(st.kind, COL_FRAME)
		draw_rect(r, COL_FRAME_D)
		draw_rect(r.grow(-1.5), c.darkened(0.15))
		# Guard panels above and below the belt (the machine body you look down on)
		var top := Rect2(r.position.x + 3, r.position.y + 3, r.size.x - 6, hh - BELT_W * 0.5 - 6)
		var bot := Rect2(r.position.x + 3, BELT_W * 0.5 + 3, r.size.x - 6, hh - BELT_W * 0.5 - 6)
		if top.size.y > 2.0:
			draw_rect(top, c)
			draw_rect(bot, c)
			draw_line(top.position, top.position + Vector2(top.size.x, 0), c.lightened(0.35), 1.0)
			draw_line(bot.position, bot.position + Vector2(bot.size.x, 0), c.lightened(0.35), 1.0)
	# Conveyor belt through every station
	var belt := Rect2(-_size.x * 0.5, -BELT_W * 0.5, _size.x, BELT_W)
	draw_rect(belt, COL_BELT)
	var slat_gap := 8.0
	var off := fmod(_t * _belt_speed(), slat_gap)
	var sx := belt.position.x + off
	while sx < belt.end.x:
		draw_line(Vector2(sx, belt.position.y + 1), Vector2(sx, belt.end.y - 1), COL_SLAT, 1.0)
		sx += slat_gap
	draw_line(belt.position, Vector2(belt.end.x, belt.position.y), COL_FRAME, 1.0)
	draw_line(Vector2(belt.position.x, belt.end.y), belt.end, COL_FRAME, 1.0)
	# Station details under the product (rotary ring, labeler, seamer)
	for st in _stations:
		match st.kind:
			"f":
				if bool(spec["rotary"]):
					_draw_filler(st, spec)
			"l": _draw_labeler(st)
			"c": _draw_seamer(st)
	# Product on the belt
	_draw_product()
	# Inline filler heads sit ABOVE the containers (looking down on the valves),
	# so the head count always reads, even with product passing under them.
	for st in _stations:
		if st.kind == "f" and not bool(spec["rotary"]):
			_draw_filler(st, spec)
	# Cases sliding off the last pack station
	_draw_cases()


## Sprite mode: Blender machine modules side by side, the chain belt animated on
## top, product sprites riding it (and passing BEHIND the front guards), cases
## sliding off the pack table.
func _draw_sprite_line(hh: float) -> void:
	# 1. machine modules (back layers)
	for st in _stations:
		_draw_sprite(_station_key(st), Vector2(st.x0, hh))
	# 2. moving chain: link lines across the belt's top surface
	var by := -_belt_lift
	var belt_x0: float = _stations[0].x0
	var belt_x1: float = _belt_end_x()
	var off := fmod(_t * _belt_speed(), 6.0)
	var x := belt_x0 + off
	while x < belt_x1:
		draw_line(Vector2(x, by - _belt_h * 0.5 + 1.0), Vector2(x - 1.5, by + _belt_h * 0.5 - 1.0),
			Color(0.24, 0.24, 0.26, 0.9), 1.0)
		x += 6.0
	# 3. product + cases — only while the line runs (an idle line is cleared down)
	var live: bool = running or _t > 0.0 and _idle_grace > 0.0
	if live:
		_draw_product_sprites(by, belt_x0 + 3.0, belt_x1 - 3.0)
		_draw_case_sprites(by)
	_draw_turret_tops(hh)
	_draw_palletizer(by, hh, live)
	# 4. front layers (guards / HMI between camera and belt)
	for st in _stations:
		var k := _station_key(st) + "_front"
		if _tex(k) != null:
			_draw_sprite_front(_station_key(st), k, Vector2(st.x0, hh))


func _draw_sprite_front(base_key: String, front_key: String, at: Vector2) -> void:
	var t := _tex(front_key)
	var m: Dictionary = _load_meta().get(base_key, {})
	if t == null or m.is_empty():
		return
	var anc := Vector2(float(m["anchor"][0]), float(m["anchor"][1])) * SPRITE_SCALE
	draw_texture_rect(t, Rect2(at - anc, t.get_size() * SPRITE_SCALE), false)


## Where the belt stops: halfway across the last pack table (its conveyor stub).
func _belt_end_x() -> float:
	var last: Dictionary = _stations[_stations.size() - 1]
	if last.art == "palletizer":
		return last.x0 + (last.x1 - last.x0) * 0.45
	if last.kind == "p":
		return last.x0 + (last.x1 - last.x0) * 0.55
	return last.x1


# ── The beer's REAL container art (livery editor) ───────────────────────────
# PackagingLine hands us the design of the beer being packed; each product stage
# is baked from it with LiveryLogoLibrary.rasterize_container (same as the taproom
# shelf), so the cans / bottles on the belt are that beer's actual livery — and the
# lid / crown wear the brand's chosen colours as soon as they go on.
#   can:    "done"  (pre-printed; an open mouth is drawn over the lid until seamed)
#   bottle: "full" (glass + beer, no crown) → "crowned" (+ crown) → "labeled" (finished)
const PROD_H_CAN := 19.0      # game px on the belt (exaggerated like the Blender sprites)
const PROD_H_BOTTLE := 31.0
var _design_key := ""
var _design: Dictionary = {}
var _prod_tex: Dictionary = {}

func set_beer_design(design: Dictionary) -> void:
	var d := design.duplicate(true)
	var want_bottle := line_type == PackagingLineSpec.BOTTLE
	var c := int(d.get("container", 0))
	if want_bottle != LiveryContainerArt.is_bottle(c):
		d["container"] = LiveryDesign.ContainerType.BOTTLE if want_bottle else LiveryDesign.ContainerType.CAN_12
	var key := str(JSON.stringify(d).hash())
	if key == _design_key:
		return
	_design_key = key
	_design = d
	_prod_tex = {}
	_bake_products(d, key)

func _bake_products(d: Dictionary, key: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var stages := _stages(d)
	for stage in stages:
		var tex: ImageTexture = await LiveryLogoLibrary.rasterize_container(stages[stage], 160)
		if _design_key != key or not is_instance_valid(self):
			return   # the beer changed while we were baking
		if tex != null:
			_prod_tex[stage] = tex
			queue_redraw()

## Stage → the design as it looks then.
func _stages(d: Dictionary) -> Dictionary:
	if line_type == PackagingLineSpec.CAN:
		return {"done": d}
	var crowned := d.duplicate(true)
	crowned["elements"] = []
	crowned["base_color"] = "#ffffff00"      # no paper label yet
	var full := crowned.duplicate(true)
	full["crown_color"] = "#ffffff00"        # no crown yet
	full["waxed"] = false
	return {"labeled": d, "crowned": crowned, "full": full}

## Draw a baked container with its base at `base` (bottom-centre), `h` px tall.
func _draw_container(tex: Texture2D, base: Vector2, h: float, mod := Color.WHITE) -> Rect2:
	var s := h / float(tex.get_height())
	var sz := Vector2(tex.get_width(), tex.get_height()) * s
	var r := Rect2(base - Vector2(sz.x * 0.5, sz.y), sz)
	draw_texture_rect(tex, r, false, mod)
	return r

func _draw_real_product(p: Vector2, st: Dictionary) -> bool:
	if line_type == PackagingLineSpec.LIQUOR:
		_draw_sprite("spirit_empty", p)
		if st.filled:
			_draw_sprite("spirit_fill", p, spirit_color)
		if st.closed:
			_draw_sprite("spirit_cork", p)
		if st.labeled:
			_draw_sprite("spirit_label", p, _print_color())
		return true
	if line_type == PackagingLineSpec.CAN:
		var t: Texture2D = _prod_tex.get("done" if st.labeled else "blank", _prod_tex.get("done"))
		if t == null:
			return false
		var r := _draw_container(t, p + Vector2(0, 1), PROD_H_CAN)
		if not st.closed:
			# Open can: bare aluminium flange + open mouth where the brand-coloured lid
			# goes on at the seamer (covers the baked lid until then).
			var rx: float = r.size.x * 0.49
			var ry: float = maxf(1.6, r.size.y * 0.075)
			var c := Vector2(r.position.x + r.size.x * 0.5, r.position.y + ry * 0.9)
			draw_set_transform(c, 0.0, Vector2(1.0, ry / rx))
			draw_circle(Vector2.ZERO, rx, Color(0.80, 0.81, 0.82))                 # flange
			draw_circle(Vector2(0, rx * 0.05), rx * 0.80, Color(0.14, 0.14, 0.15))  # mouth
			if st.filled:
				draw_circle(Vector2(0, rx * 0.12), rx * 0.66, Color(0.93, 0.86, 0.62))  # foam
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return true
	var stage := "full"
	if st.closed:
		stage = "crowned"
	if st.labeled:
		stage = "labeled"
	var bt: Texture2D = _prod_tex.get(stage)
	if bt == null:
		return false
	var mod := Color.WHITE if st.filled else Color(1.25, 1.2, 1.1, 0.55)   # empty: thin pale glass
	_draw_container(bt, p + Vector2(0, 1), PROD_H_BOTTLE, mod)
	return true


## Where a container at belt position x actually is: on the straight conveyor, or
## — inside a rotary turret's span — riding round the FRONT half of the turret
## (top-down floor is 1:1 in these sprites, so the turret path is a true circle).
## Turret rotation: the cans ride the front half of the turret at belt speed, so
## the turret turns at ω = v·π / (2r). Its top is a Blender loop of `frames` poses
## covering ONE valve pitch; this is the pose angle showing right now.
func _turret_angle(tr: Dictionary) -> float:
	var n: int = max(1, int(tr.heads))
	var pitch := TAU / float(n)
	var omega := _belt_speed() * PI / (2.0 * float(tr.r))
	var k := int(floor(fposmod(omega * _t / pitch, 1.0) * float(tr.frames)))
	return pitch * float(k) / float(tr.frames)


## Where a container at belt position x actually is: on the straight conveyor, or
## — inside a rotary turret's span — riding round the FRONT half of the turret,
## held under the nearest valve / chuck (snapped to the pose being drawn, so can
## and valve move together). Top-down floor is 1:1, so the path is a true circle.
func _belt_point(x: float, by: float) -> Vector2:
	for st in _stations:
		for tr in st.get("turrets", []):
			var cx: float = tr.cx
			var r: float = tr.r
			if x > cx - r and x < cx + r:
				# angle CCW from +x seen from above: π (left) → 3π/2 (front) → 2π (right)
				var a := PI + (x - (cx - r)) / (2.0 * r) * PI
				var pitch := TAU / float(max(1, int(tr.heads)))
				var th := _turret_angle(tr)
				a = th + round((a - th) / pitch) * pitch
				return Vector2(cx + r * cos(a), by - r * sin(a))
	return Vector2(x, by)


## Rotating turret tops (bowl + valves, seamer / crowner heads, labeler table),
## drawn OVER the cans so the valves and bells come down onto them.
func _draw_turret_tops(hh: float) -> void:
	for st in _stations:
		var trs: Array = st.get("turrets", [])
		if trs.is_empty():
			continue
		var key := _station_key(st)
		var m: Dictionary = _load_meta().get(key, {})
		if m.is_empty():
			continue
		var anc := Vector2(float(m["anchor"][0]), float(m["anchor"][1])) * SPRITE_SCALE
		for tr in trs:
			var n: int = max(1, int(tr.heads))
			var omega := _belt_speed() * PI / (2.0 * float(tr.r))
			var k := int(floor(fposmod(omega * _t / (TAU / float(n)), 1.0) * float(tr.frames)))
			var t := _tex("%s_rot%d_f%d" % [key, int(tr.idx), k])
			if t != null:
				draw_texture_rect(t, Rect2(Vector2(st.x0, hh) - anc, t.get_size() * SPRITE_SCALE), false)


func _draw_product_sprites(by: float, x0: float, x1: float) -> void:
	var sp := maxf(_spacing(), 17.0)
	var off := fmod(_t * _belt_speed(), sp)
	var x := x0 + off
	var tint := _print_color()
	while x < x1:
		var st := _stage_at(x)
		if not st.packed:
			var p := _belt_point(x, by)
			if _draw_real_product(p, st):
				pass
			elif line_type == PackagingLineSpec.CAN:
				_draw_sprite("can_lid" if st.closed else "can_open", p)
				_draw_sprite("can_band", p, tint)     # pre-printed: brand colour from the start
			else:
				var k := "bottle_empty"
				if st.filled:
					k = "bottle_full"
				if st.closed:
					k = "bottle_crowned"
				if st.labeled:
					k = "bottle_labeled"
				_draw_sprite(k, p)
				if st.labeled:
					_draw_sprite("bottle_band", p, tint)
		x += sp


func _case_tint() -> Color:
	if brand_color.a >= 0.0 and brand_color.r >= 0.0:
		return brand_color.lerp(Color.WHITE, 0.55)
	return COL_CASE


func _last_pack_station() -> Dictionary:
	var last: Dictionary = {}
	for st in _stations:
		if st.kind == "p":
			last = st
	return last


## ── End of line, driven by REAL production ─────────────────────────────────
## Every case the line actually packs (CanningRun.case_produced → on_case_produced)
## joins a queue at the end of the line. The robot / packer takes everything that's
## waiting on each trip (several at once when the line is fast) and sets it on the
## pallet — so the cases you see placed keep pace with the pallet's real count,
## and an idle or starved line leaves the robot / packer waiting.
const MAX_SHOWN := 4            # cases drawn in one load (a bigger load still counts)
var pending_cases := 0          # packed, waiting at the end of the line
## Preview tools only: fake production at this rate (cases / s) when no run feeds us.
var demo_cases_per_s := 0.0
var _demo_acc := 0.0
var _place_busy := false
var _place_u := 0.0             # 0..1 through the current trip
var _place_carry := 0           # cases in the current load

func on_case_produced() -> void:
	pending_cases += 1

func _place_cycle_s() -> float:
	var last := _last_pack_station()
	return PAL_CYCLE if (not last.is_empty() and last.art == "palletizer") else PACKER_CYCLE

## Advance the place cycle (called only while the line runs).
func _tick_placing(delta: float) -> void:
	if demo_cases_per_s > 0.0:
		_demo_acc += delta * demo_cases_per_s
		while _demo_acc >= 1.0:
			_demo_acc -= 1.0
			pending_cases += 1
	if not _place_busy and pending_cases > 0:
		_place_carry = pending_cases       # take everything waiting
		pending_cases = 0
		_place_busy = true
		_place_u = 0.0
	if _place_busy:
		_place_u += delta / _place_cycle_s()
		if _place_u >= 1.0:
			_place_busy = false
			_place_u = 0.0
			_place_carry = 0


## Cases WAITING at the end of the line (the real queue): lined up on the robot's
## pick conveyor, or on the pack table where the packer lifts them off.
func _draw_case_sprites(by: float) -> void:
	var last := _last_pack_station()
	if last.is_empty():
		return
	var w: float = last.x1 - last.x0
	var stop: float
	if last.art == "palletizer":
		stop = last.x0 + w * PAL_PICK_FRAC - 4.0
	else:
		stop = last.x1 - 12.0
	var tint := _case_tint()
	var shown := mini(pending_cases, 6)
	for i in shown:
		_draw_sprite("case", Vector2(stop - 11.0 - 22.0 * float(i), by + 2.0), tint)


## A load of `n` cases at `p` (stacked, bottom first).
func _draw_case_load(p: Vector2, n: int) -> void:
	var tint := _case_tint()
	for j in mini(n, MAX_SHOWN):
		_draw_sprite("case", p + Vector2(0, -9.0 * float(j)), tint)


# ── Robot palletizer (auto lines): arm poses rendered in Blender (…_palletizer_armN)
# with the gripper tip of every pose in packaging_meta.json ("arm_tips").
# Trip: grab the waiting cases at the pick stop → swing out → set them on the pallet
# on the build pad at the end of the line → swing back.
const PAL_CYCLE := 1.5          # s per trip
const PAL_PICK_FRAC := 0.40     # pick stop, fraction across the palletizer cell

func _draw_palletizer(by: float, hh: float, _live: bool) -> void:
	for st in _stations:
		if st.art != "palletizer":
			continue
		var key := _station_key(st)
		var m: Dictionary = _load_meta().get(key, {})
		var tips: Array = m.get("arm_tips", [])
		var n := tips.size()
		if n == 0:
			continue
		var u: float = _place_u if _place_busy else 0.0
		var f := 0.0
		var holding := false
		if _place_busy:
			if u < 0.12:
				f = 0.0
				holding = u > 0.06
			elif u < 0.50:
				f = (u - 0.12) / 0.38 * float(n - 1)
				holding = true
			elif u < 0.58:
				f = float(n - 1)
			else:
				f = (1.0 - (u - 0.58) / 0.42) * float(n - 1)
		var i := clampi(int(round(f)), 0, n - 1)
		var origin := Vector2(st.x0, hh)
		var anc := Vector2(float(m["anchor"][0]), float(m["anchor"][1]))
		if holding:
			var tip := origin + (Vector2(float(tips[i][0]), float(tips[i][1])) - anc) * SPRITE_SCALE
			_draw_case_load(tip + Vector2(0, 14.0), _place_carry)
		var arm := _tex("%s_arm%d" % [key, i])
		if arm != null:
			draw_texture_rect(arm, Rect2(origin - anc * SPRITE_SCALE, arm.get_size() * SPRITE_SCALE), false)


# ── Packer (manual lines): a worker carries the waiting cases from the end of the
# pack table onto the pallet on the end-of-line pad, then walks back.
const PACKER_CYCLE := 1.8
var _packer: AnimatedSprite2D = null
var _packer_cases: Array = []   # Sprite2D per case he can be seen carrying

func _ensure_packer() -> void:
	var last := _last_pack_station()
	var want: bool = _sprite_mode and not last.is_empty() and last.art == "pack" and not out_pads.is_empty()
	if not want:
		if _packer != null:
			_packer.queue_free()
			_packer = null
			_packer_cases.clear()
		return
	if _packer != null:
		return
	_packer = AnimatedSprite2D.new()
	_packer.name = "Packer"
	var look := CharacterAppearance.new()
	look.outfit = "apron"
	look.shirt_color = Color("#3d5a80")
	look.hat = "none"
	_packer.sprite_frames = CharacterBuilder.build_frames(look)
	_packer.centered = true
	_packer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_packer.offset = CharacterBuilder.SPRITE_OFFSET
	_packer.scale = Vector2(2, 2)
	_packer.z_index = 1
	_packer.visible = false
	add_child(_packer)
	for j in MAX_SHOWN:
		var c := Sprite2D.new()
		c.texture = _tex("case")
		c.scale = Vector2(0.25, 0.25)                    # case sprite is 2x; packer is scaled 2x
		c.position = Vector2(0, -15.0 - 4.5 * float(j))  # a stack held at chest height
		c.visible = false
		_packer.add_child(c)
		_packer_cases.append(c)

func _update_packer() -> void:
	_ensure_packer()   # pads are handed over after setup(); tiers can change on upgrade
	if _packer == null:
		return
	_packer.visible = running
	if not running:
		return
	var last := _last_pack_station()
	var table := Vector2(float(last.x1) - 16.0, 30.0)
	var pallet := Vector2(float(out_pads[0].x) - 30.0, 30.0)
	var u: float = _place_u if _place_busy else 0.0
	var anim := "idle_up"
	var holding := false
	if not _place_busy:
		_packer.position = table           # waiting for cases
	elif u < 0.15:                     # lift the waiting cases off the table
		_packer.position = table
		holding = u > 0.08
	elif u < 0.45:                     # carry them to the pallet
		_packer.position = table.lerp(pallet, (u - 0.15) / 0.30)
		anim = "walk_side"
		_packer.flip_h = false
		holding = true
	elif u < 0.60:                     # set them on the stack
		_packer.position = pallet
		anim = "idle_side"
		_packer.flip_h = false
		holding = u < 0.52
	else:                              # walk back for the next load
		_packer.position = pallet.lerp(table, (u - 0.60) / 0.40)
		anim = "walk_side"
		_packer.flip_h = true
	if _packer.animation != anim and _packer.sprite_frames.has_animation(anim):
		_packer.play(anim)
	var tint := _case_tint()
	for j in _packer_cases.size():
		var c: Sprite2D = _packer_cases[j]
		c.visible = holding and j < _place_carry
		c.modulate = tint


## Painted floor strip around each pad (blue = empties in, green = cases out) plus a
## hazard-striped forklift lane edge on the outer side of each pad row.
func _draw_pad_aprons(_hh: float) -> void:
	var pw := PackagingLineSpec.PAD_W
	var pd := PackagingLineSpec.PAD_D
	# Roller conveyors under the auto-cell lanes (drawn first, under the pads' tint)
	for lane in [in_lane, out_lane]:
		for c in lane:
			_draw_rollers(Rect2(c.x - pw * 0.5 - 2, c.y - pd * 0.5 - 2, pw + 4, pd + 4))
		# Short transfer rollers bridging lane row → pad row
		for c in lane:
			var toward: float = 1.0 if c.y < 0.0 else -1.0
			var gy: float = c.y + toward * (pd * 0.5 + PackagingLineSpec.LANE_GAP * 0.5)
			draw_rect(Rect2(c.x - pw * 0.35, gy - 2.5, pw * 0.7, 5.0), Color(0.55, 0.57, 0.60, 0.9))
	var cols := [[in_pads, Color(0.35, 0.65, 1.0), in_lane], [out_pads, Color(0.45, 0.85, 0.35), out_lane]]
	for pair in cols:
		var pads: Array = pair[0]
		var tint: Color = pair[1]
		var lane: Array = pair[2]
		for c in pads:
			var r := Rect2(c.x - pw * 0.5 - 2, c.y - pd * 0.5 - 2, pw + 4, pd + 4)
			draw_rect(r, Color(tint, 0.07))
			if lane.is_empty():
				_draw_hazard_edge(r, c.y < 0.0)
		# With an auto cell the forklift works the OUTER (lane) row instead.
		for c in lane:
			var r := Rect2(c.x - pw * 0.5 - 2, c.y - pd * 0.5 - 2, pw + 4, pd + 4)
			_draw_hazard_edge(r, c.y < 0.0)


## Forklift lane edge: yellow/black hazard ticks along a pad's outer edge.
func _draw_hazard_edge(r: Rect2, north: bool) -> void:
	var oy: float = r.position.y if north else r.end.y
	var x := r.position.x
	var on := true
	while x < r.end.x:
		var x2 := minf(x + 6.0, r.end.x)
		draw_line(Vector2(x, oy), Vector2(x2, oy), Color(0.95, 0.80, 0.15) if on else Color(0.1, 0.1, 0.1), 2.0)
		on = not on
		x = x2


## Gravity / powered roller bed: steel frame with rollers crossing the flow (rollers
## run east-west so pallets travel north-south between lane and pad).
func _draw_rollers(r: Rect2) -> void:
	draw_rect(r, Color(0.20, 0.21, 0.22))
	var y := r.position.y + 4.0
	var step := 7.0
	var off := fmod(_t * 12.0, step) if running else 0.0
	y += off
	while y < r.end.y - 2.0:
		draw_line(Vector2(r.position.x + 3, y), Vector2(r.end.x - 3, y), Color(0.55, 0.57, 0.60), 2.0)
		y += step
	draw_rect(r, Color(0.62, 0.64, 0.66), false, 1.5)


func _draw_filler(st: Dictionary, spec: Dictionary) -> void:
	var heads := int(spec["heads"])
	var w: float = st.x1 - st.x0
	var cx: float = (st.x0 + st.x1) * 0.5
	if bool(spec["rotary"]):
		var rr := minf(w, _size.y) * 0.5 - 6.0
		draw_circle(Vector2(cx, 0), rr + 4.0, KIND_COL["f"].darkened(0.35))
		draw_arc(Vector2(cx, 0), rr + 4.0, 0, TAU, 48, COL_FRAME, 1.5)
		draw_circle(Vector2(cx, 0), rr - 5.0, KIND_COL["f"].lightened(0.1))
		var hr := clampf(rr * 2.4 / float(heads), 1.6, 3.5)
		for k in heads:
			var a := _spin + float(k) / float(heads) * TAU
			var p := Vector2(cx, 0) + Vector2(cos(a), sin(a)) * rr
			draw_circle(p, hr, COL_FRAME_D)
			draw_circle(p, hr * 0.6, COL_ALU)
		draw_circle(Vector2(cx, 0), 4.0, COL_FRAME)
	else:
		# Inline: heads in a row over the belt (two rows past 6 heads)
		var rows := 2 if heads > 6 else 1
		var per := int(ceil(float(heads) / float(rows)))
		var span := w - 10.0
		var step := span / float(per)
		var hr := minf(3.4, step * 0.36)
		# Filler manifold bar(s) the heads hang from
		for row in rows:
			var by := 0.0 if rows == 1 else (-4.5 if row == 0 else 4.5)
			draw_line(Vector2(st.x0 + 4, by), Vector2(st.x1 - 4, by), Color(COL_FRAME_D, 0.85), hr * 1.2)
		var n := 0
		for row in rows:
			var y := 0.0 if rows == 1 else (-4.5 if row == 0 else 4.5)
			for k in per:
				if n >= heads:
					break
				var p := Vector2(st.x0 + 5.0 + step * (k + 0.5), y)
				var pulse := 0.0
				if running:
					pulse = 0.5 * sin(_t * 6.0 + float(k))
				draw_circle(p, hr + 0.8 + pulse, COL_FRAME_D)
				draw_circle(p, hr, COL_ALU)
				draw_circle(p, hr * 0.4, COL_FRAME_D)
				n += 1


func _draw_labeler(st: Dictionary) -> void:
	# Label roll on the guard + applicator arm reaching the belt
	var cx: float = (st.x0 + st.x1) * 0.5
	var ry := -_size.y * 0.25
	draw_circle(Vector2(cx - 6, ry), 7.0, COL_LABEL.darkened(0.1))
	draw_circle(Vector2(cx - 6, ry), 2.5, COL_FRAME_D)
	draw_line(Vector2(cx - 6, ry), Vector2(cx + 4, -BELT_W * 0.5), COL_LABEL, 2.0)


func _draw_seamer(st: Dictionary) -> void:
	var cx: float = (st.x0 + st.x1) * 0.5
	var a := _spin * 3.0
	draw_circle(Vector2(cx, -BELT_W * 0.5 - 6), 5.0, COL_FRAME_D)
	draw_line(Vector2(cx, -BELT_W * 0.5 - 6), Vector2(cx, -BELT_W * 0.5 - 6) + Vector2(cos(a), sin(a)) * 4.5, COL_ALU, 1.5)


func _belt_speed() -> float:
	var upm := float(PackagingLineSpec.get_tier(line_type, tier)["units_per_min"])
	return 18.0 + upm * 0.12


func _spacing() -> float:
	var r := CAN_R if line_type == PackagingLineSpec.CAN else BOTTLE_R
	var upm := float(PackagingLineSpec.get_tier(line_type, tier)["units_per_min"])
	# Faster lines run product tighter on the belt (but never touching)
	return maxf(r * 2.0 + 2.0, 22.0 - upm / 20.0)


## What has happened to a container at belt position x.
func _stage_at(x: float) -> Dictionary:
	var s := {"filled": false, "closed": false, "labeled": false, "packed": false}
	var has_closer := false
	for st in _stations:
		if st.kind == "c":
			has_closer = true
	for st in _stations:
		var mid: float = (st.x0 + st.x1) * 0.5
		if x < mid:
			continue
		match st.kind:
			"f":
				s.filled = true
				if not has_closer:
					s.closed = true   # monoblock / rotary filler-seamer closes too
			"c": s.closed = true
			"l": s.labeled = true
	# Packed = most of the way through the first station of the trailing pack run
	# (a tunnel pasteurizer mid-line is "p" too, but product comes back out of it).
	var ps := _pack_station()
	if not ps.is_empty() and x > ps.x0 + (ps.x1 - ps.x0) * 0.6:
		s.packed = true
	return s


## First station of the run of "p" stations at the END of the line, or {}.
func _pack_station() -> Dictionary:
	var found: Dictionary = {}
	for i in range(_stations.size() - 1, -1, -1):
		if _stations[i].kind != "p":
			break
		found = _stations[i]
	return found


func _draw_product() -> void:
	var sp := _spacing()
	var x0 := -_size.x * 0.5 + 4.0
	var x1 := _size.x * 0.5 - 4.0
	var off := fmod(_t * _belt_speed(), sp)
	var x := x0 + off
	while x < x1:
		var st := _stage_at(x)
		if not st.packed:
			if line_type == PackagingLineSpec.CAN:
				_draw_can(Vector2(x, 0), st)
			else:
				_draw_bottle(Vector2(x, 0), st)
		x += sp


func _print_color() -> Color:
	return brand_color if brand_color.a >= 0.0 and brand_color.r >= 0.0 else COL_CAN_PRINT_DEFAULT


## Top-down can: silver rim, brand-printed body band (printed before packaging,
## so it's there from the depal table on), open mouth until seamed.
func _draw_can(p: Vector2, st: Dictionary) -> void:
	draw_circle(p, CAN_R, COL_ALU_D)
	draw_circle(p, CAN_R - 0.8, _print_color())
	draw_circle(p, CAN_R - 2.0, COL_ALU)
	if st.closed:
		draw_circle(p, CAN_R - 2.6, COL_LID)
		draw_circle(p + Vector2(0.8, -0.6), 0.9, COL_ALU)   # tab
	elif st.filled:
		draw_circle(p, CAN_R - 2.6, Color(0.95, 0.85, 0.55))  # foam in the open mouth
	else:
		draw_circle(p, CAN_R - 2.6, COL_ALU_D.darkened(0.3))  # empty, open


## Top-down bottle: amber glass shoulder, small neck/crown in the middle.
## Pale until filled, gold crown once capped, cream label ring once labeled.
func _draw_bottle(p: Vector2, st: Dictionary) -> void:
	var glass := COL_GLASS_FULL if st.filled else COL_GLASS_EMPTY
	if st.labeled:
		draw_circle(p, BOTTLE_R + 1.0, COL_LABEL)
	draw_circle(p, BOTTLE_R, glass)
	draw_circle(p + Vector2(-1.2, -1.2), 1.0, Color(1, 1, 1, 0.35))   # glass glint
	if st.closed:
		draw_circle(p, 1.9, COL_CROWN)
	else:
		draw_circle(p, 1.6, glass.darkened(0.5))   # open neck


func _draw_cases() -> void:
	# Last "p" station: brand-tinted cases slide toward the out pallet.
	var last: Dictionary = {}
	for st in _stations:
		if st.kind == "p":
			last = st
	if last.is_empty():
		return
	# Cases start where product is packed (60% into the FIRST pack station), so
	# they never sit on top of loose cans / bottles.
	var start: float = last.x0
	var ps := _pack_station()
	if not ps.is_empty():
		start = maxf(start, ps.x0 + (ps.x1 - ps.x0) * 0.6)
	var w: float = last.x1 - start
	var cs := 9.0
	var cc := COL_CASE
	if brand_color.a >= 0.0 and brand_color.r >= 0.0:
		cc = brand_color.lerp(COL_CASE, 0.35)
	var gap := cs + 6.0
	var off := fmod(_t * _belt_speed() * 0.5, gap)
	var x: float = start + 2.0 + off
	while x + cs < last.x1 - 2.0:
		var r := Rect2(x, -cs * 0.5, cs, cs)
		draw_rect(r, COL_CASE_EDGE)
		draw_rect(r.grow(-0.8), cc)
		draw_line(Vector2(r.position.x + 1, 0), Vector2(r.end.x - 1, 0), Color(0.55, 0.78, 0.88, 0.6), 0.6)
		x += gap
		if w < gap * 1.5:
			break
