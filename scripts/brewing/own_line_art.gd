# own_line_art.gd — a line the player laid out: the belts, machines and every container on them.
#
# Takes the place of PackagingLineArt on the PackagingLine (whose position is the middle of the
# filler). Everything is placed on the FLOOR, in px from there, and drawn as high above that as
# the belt is at that point: BELT everywhere, but the first belt starts at the height of the
# pallet's top layer and comes down (LineSim.DROPS). Pictures: tools/blender/build_own_line.py.
#
# own["unload" | "labeler" | "packer"] = [x, y, turn]: its middle, and which way the line runs
# through it (LineSim.turn_of: 0 right, 1 down, 2 left, 3 up). own["face"] = the filler's turn.
# own["belts"]: see LineSim.
class_name OwnLineArt
extends PackagingLineArt

const BELT := 31.5                 # screen px from the floor to the belt
const HIGH := 57.75                # ... to the unload table
const WIDTH_W := 44.0              # belt pictures, edge to edge
const WIDTH_N := 20.0
const TILE := 48.0
const CUT_TOP := 4.0               # px in the pictures above the belt's back edge, below its front edge
const CUT_SKIRT := 9.0
const HALF := 25.0                 # half a machine, along the line
const DEEP := 50.0                 # ... and front to back
const UNLOAD_DEEP := 26.0
const LANE_HALF := 22.0            # floor a belt takes either side of its middle
const PAD := HALF + 6.0 + PackagingLineSpec.PAD_W * 0.5     # a machine's middle → the pallet beside it
const CASE_PADS := 1               # pallets for cases at the end
const STEPS := 4
const TOWERS := ["twist", "drum", "grip", "grip_rinse", "switchback", "spiral"]    # ways down with a picture of their own
const OWN_DIR := "res://assets/brewery/own_line/"
const LAMP := [Color(0.35, 0.90, 0.45), Color(0.98, 0.80, 0.25), Color(0.95, 0.32, 0.26), Color(0.35, 0.62, 1.0)]    # busy, waiting, stuck, needs a hand

var sim: LineSim = null
var half := 37.5                   # half the filler
var glow := -1                     # a belt to show off (the panel is on it)
var ghost: Array = []              # floor rects being offered (OwnLineBuilder)
var ghost_ok := true
var advice: Array = []            # floor rects of a layout shown to someone new (OwnLineBuilder)
var advice_at := Vector2.INF       # ...and where the next click goes
var bench := false                 # show just the filler, close up
var mark := Rect2()                # a machine to show off
var show_people := true
var show_rings := false            # how far each person can go from their main job
var show_pads := 0                 # while laying it out: how many case pallets it has room for

var _prof: Array = []              # belt → [(s, height)]
var _items: Array = []
static var _pics: Dictionary = {}

static func half_filler(line: int) -> float:
	return 50.0 if line == PackagingLineSpec.CAN else 37.5

const PARK := Vector2(0, 74)       # the forklift waits this far from where its driver would stand
const TRUCK := "res://assets/brewery/forklift/"
const LAYERS := ["shadow", "tines", "carriage", "yellow_back", "", "yellow_front"]       # "" = the driver
static var _seats := {}            # person and way they face → picture, sitting

## Loaded once and kept: a picture that's only drawn, and not held by anything, comes out white.
static func _kept(path: String) -> Texture2D:
	if not _pics.has(path):
		_pics[path] = load(path)
	return _pics[path]

static func pic(key: String) -> Texture2D:
	if not _pics.has(key):
		_pics[key] = load(OWN_DIR + key + ".png")
	return _pics[key]

func show_line(line: int, s: LineSim) -> void:
	line_type = line
	sim = s
	half = half_filler(line)
	z_index = 1
	_load_meta()
	relay()

func setup(_line: int, _tier: int) -> void:
	pass

func _stages(d: Dictionary) -> Dictionary:
	var out := super(d)
	if line_type == PackagingLineSpec.CAN:       # these come without a print: they get a label here
		var blank := d.duplicate(true)
		blank["elements"] = []
		blank["base_color"] = "#c9ccd0"
		out["blank"] = blank
	return out

# ── Where things are ──────────────────────────────────────────────

const WAYS := [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]

## Which way the line runs through a machine.
static func way(piece: Array) -> Vector2:
	return WAYS[LineSim.turn_of(piece)]

static func face(layout: Dictionary) -> Vector2:
	return WAYS[posmod(int(layout.get("face", 0)), 4)]

static func turn_to(dir: Vector2) -> int:
	return posmod(roundi(dir.angle() / (PI * 0.5)), 4)

## `along` the line and `across` it → floor px, for a line going `dir`.
static func turned(dir: Vector2, along_: float, across_: float) -> Vector2:
	return Vector2(along_, across_) if dir.y == 0.0 else Vector2(across_, along_)

## The floor a machine takes.
static func body(at: Vector2, dir: Vector2, half_along: float, half_deep: float) -> Rect2:
	var s := turned(dir, half_along, half_deep)
	return box(at, s.x, s.y)

static func filler_box(layout: Dictionary, half_f: float, at := Vector2.ZERO) -> Rect2:
	return body(at, face(layout), half_f, DEEP)

static func spot(piece: Array) -> Vector2:
	return Vector2(float(piece[0]), float(piece[1]))

static func box(at: Vector2, w: float, d: float) -> Rect2:
	return Rect2(at.x - w, at.y - d, w * 2.0, d * 2.0)

## The line pulled out straight along y = 0, for OwnLineMenu. Shares everything but where it stands.
static func straight(own: Dictionary, s: LineSim, half_f: float) -> Dictionary:
	var out := own.duplicate()
	var starts := [-half_f - s.length(0), half_f, half_f + s.length(1) + HALF * 2.0]
	out["belts"] = []
	for i in 3:
		var b: Dictionary = s.belt(i).duplicate()
		var stops := [0.0, s.length(i)] if s.table_at(i) == INF else [0.0, s.table_at(i), s.length(i)]
		b["pts"] = stops.map(func(at: float) -> Array: return [starts[i] + at, 0.0])
		b["table"] = 1 if stops.size() > 2 else -1
		out["belts"].append(b)
	out["unload"] = [starts[0], 0.0, 0]
	out["labeler"] = [starts[2] - HALF, 0.0, 0]
	out["packer"] = [starts[2] + s.length(2) + HALF, 0.0, 0]
	out["face"] = 0
	return out

static func pad_box(at: Vector2) -> Rect2:
	return box(at, PackagingLineSpec.PAD_W * 0.5, PackagingLineSpec.PAD_D * 0.5)

## Where the pallets stand: empties beside the unload table, cases past the packing table.
static func in_pads_of(own: Dictionary) -> Array:
	return [pad_at(own["unload"], -1.0)] if own.has("unload") else []

## The middle of the pallet beside a machine, before it (`side` -1) or after it (1).
static func pad_at(piece: Array, side: float) -> Vector2:
	var dir := way(piece)
	return spot(piece) + dir * side * (PAD if dir.y == 0.0 else PAD - PackagingLineSpec.PAD_W * 0.5 + PackagingLineSpec.PAD_D * 0.5)

static func out_pads_of(own: Dictionary, count: int) -> Array:
	var out: Array = []
	if own.has("packer"):
		for i in count:
			out.append(pad_at(own["packer"], 1.0) + way(own["packer"]) * PackagingLineSpec.PAD_PITCH * i)
	return out

## The floor under one stretch of belt.
static func lane_box(a: Vector2, b: Vector2) -> Rect2:
	var r := Rect2(a, Vector2.ZERO).expand(b)
	return r.grow_individual(0, LANE_HALF, 0, LANE_HALF) if absf(a.x - b.x) > absf(a.y - b.y) else r.grow_individual(LANE_HALF, 0, LANE_HALF, 0)

## All the floor it takes, from the filler's middle: [what, rect, which belt].
static func floor_of(own: Dictionary, out_count: int) -> Array:
	var out: Array = []
	if own.has("unload"):
		out.append(["unload", body(spot(own["unload"]), way(own["unload"]), HALF, UNLOAD_DEEP), -1])
	for m: String in ["labeler", "packer"]:
		if own.has(m):
			out.append([m, body(spot(own[m]), way(own[m]), HALF, DEEP), -1])
	for p: Vector2 in in_pads_of(own) + out_pads_of(own, out_count):
		out.append(["pad", pad_box(p), -1])
	for i in own.get("belts", []).size():
		var pts: Array = own["belts"][i]["pts"]
		for k in range(1, pts.size()):
			var a := Vector2(float(pts[k - 1][0]), float(pts[k - 1][1]))
			var b := Vector2(float(pts[k][0]), float(pts[k][1]))
			var dir := (b - a).normalized()
			out.append(["belt", lane_box(a - dir * (LANE_HALF if k > 1 else 0.0), b + dir * (LANE_HALF if k < pts.size() - 1 else 0.0)), i])
			if int(own["belts"][i]["table"]) == k:
				out.append(["table", box(b, LineSim.table_r(own["belts"][i]), LineSim.table_r(own["belts"][i])), i])
	return out

func width(i: int) -> float:
	return WIDTH_W if sim.across(i) > 1 else WIDTH_N

func relay() -> void:
	_prof.clear()
	if sim == null:
		return
	for i in sim.own["belts"].size():
		_prof.append(_profile(i))
	queue_redraw()

## How high the belt is along the way: level round the corners, down in between.
func _profile(i: int) -> Array:
	var total := sim.length(i)
	if i > 0 or total < 60.0:
		return [Vector2(0, HIGH if i == 0 else BELT), Vector2(maxf(total, 1.0), HIGH if i == 0 else BELT)]
	if sim.has_drop():
		var a := sim.drop_in()
		var b := sim.drop_out()
		var down := [Vector2(0, HIGH), Vector2(a, HIGH)]
		if sim.drop_key() == "steps":
			for n in range(1, STEPS + 1):
				var s := lerpf(a, b, float(n) / STEPS)
				down.append(Vector2(s - 1.0, lerpf(HIGH, BELT, float(n - 1) / STEPS)))
				down.append(Vector2(s, lerpf(HIGH, BELT, float(n) / STEPS)))
		return down + [Vector2(b, BELT), Vector2(total, BELT)]
	var level: Array = [Vector2(0, HALF + 1.0)]
	var hw := width(0) * 0.5
	for s in _corners_at(0):
		level.append(Vector2(s - hw, s + hw))
	level.append(Vector2(total - 8.0, total))
	var falling := 0.0
	for k in range(1, level.size()):
		falling += maxf(level[k].x - level[k - 1].y, 0.0)
	var out: Array = []
	var h := HIGH
	for k in level.size():
		if k > 0:
			h -= (HIGH - BELT) * maxf(level[k].x - level[k - 1].y, 0.0) / maxf(falling, 1.0)
		out.append(Vector2(level[k].x, h))
		out.append(Vector2(level[k].y, h))
	return out

func _corners_at(i: int) -> Array:
	var at: PackedFloat32Array = sim._paths[i]["at"]
	return Array(at.slice(1, at.size() - 1)) if at.size() > 2 else []

func height_at(i: int, s: float) -> float:
	var pr: Array = _prof[i]
	for k in range(1, pr.size()):
		if s <= pr[k].x:
			return lerpf(pr[k - 1].y, pr[k].y, clampf((s - pr[k - 1].x) / maxf(pr[k].x - pr[k - 1].x, 0.01), 0.0, 1.0))
	return pr[pr.size() - 1].y

## The floor under `s` along belt `i`, and which way it's going there: [point, direction].
func along(i: int, s: float) -> Array:
	var pts := sim.points(i)
	var at: PackedFloat32Array = sim._paths[i]["at"]
	for k in range(1, pts.size()):
		if s > at[k] and k < pts.size() - 1:
			continue
		var dir := (pts[k] - pts[k - 1]).normalized()
		var p := pts[k - 1] + dir * (s - at[k - 1])
		var bend := width(i) * 0.5
		for c in [k - 1, k]:                           # round a corner: a quarter circle
			if c > 0 and c < pts.size() - 1 and absf(s - at[c]) < bend and c != int(sim.belt(i)["table"]):
				var d0 := (pts[c] - pts[c - 1]).normalized()
				var d1 := (pts[c + 1] - pts[c]).normalized()
				var turn := (s - at[c] + bend) / (bend * 2.0) * d0.angle_to(d1)
				return [pts[c] + (d1 - d0) * bend - (d1 * bend).rotated(turn), d0.rotated(turn)]
		return [p, dir]
	return [pts[0], Vector2.RIGHT]

# ── Each frame ────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if running:
		_t += delta
	if running or not ghost.is_empty() or glow >= 0 or not advice.is_empty():
		queue_redraw()

func _add(y: float, what: Callable) -> void:
	_items.append([y, _items.size(), what])

func _draw() -> void:
	if sim == null:
		return
	if bench:
		_draw_bench()
		return
	if mark.has_area():
		draw_rect(mark, Color(NLStyle.GOLD, 0.16))
		draw_rect(mark, Color(NLStyle.GOLD, 0.8), false, 2.0)
	_items.clear()
	var own := sim.own
	for f: Array in floor_of(own, 0):
		if f[0] == "belt":
			draw_rect((f[1] as Rect2).grow(-10.0), Color(0, 0, 0, 0.13))
	if show_pads > 0:
		for f: Array in floor_of(own, show_pads):
			if f[0] == "pad":
				draw_rect(f[1], Color(0.35, 0.65, 1.0, 0.18))
				draw_rect(f[1], Color(0.35, 0.65, 1.0, 0.7), false, 2.0)
	for r: Rect2 in advice:
		draw_rect(r, Color(NLStyle.SKY, 0.12))
		draw_rect(r, Color(NLStyle.SKY, 0.6), false, 1.5)
	for r: Rect2 in ghost:
		draw_rect(r, Color(0.35, 0.9, 0.4, 0.35) if ghost_ok else Color(0.95, 0.3, 0.25, 0.35))
		draw_rect(r, Color(0.35, 0.9, 0.4, 0.9) if ghost_ok else Color(0.95, 0.3, 0.25, 0.9), false, 2.0)
	if show_rings:
		_draw_rings()
	for i in own["belts"].size():
		_lay_belt(i)
	if own.has("unload"):
		_unload_table(spot(own["unload"]), way(own["unload"]))
	_filler()
	if own.has("labeler"):
		_labeler()
	if own.has("packer"):
		_packing(own["packer"])
		if show_people:
			_people()
			_supplies()
	for i in own["belts"].size():
		for c: Array in sim.on_belt(i):
			var a := along(i, float(c[0]))
			var side: Vector2 = (a[1] as Vector2).orthogonal() * float(c[1]) * sim.half_room(i, float(c[0]))
			var p: Vector2 = a[0] + side
			_add(p.y, _container.bind(p, height_at(i, float(c[0])), i, float(c[2]) > 0.0))
		_on_table(i)
	_on_drop()
	_items.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	for it: Array in _items:
		(it[2] as Callable).call()
	if advice_at != Vector2.INF:
		var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.005)
		draw_circle(advice_at, 5.0, NLStyle.GOLD)
		draw_arc(advice_at, 15.0 + 5.0 * beat, 0.0, TAU, 32, Color(NLStyle.GOLD, 1.0 - 0.5 * beat), 3.0, true)

# ── Belts ─────────────────────────────────────────────────────────

func _lay_belt(i: int) -> void:
	var pts := sim.points(i)
	var at: PackedFloat32Array = sim._paths[i]["at"]
	var hw := width(i) * 0.5
	var table: int = sim.belt(i)["table"]
	var r := LineSim.table_r(sim.belt(i))
	var last := pts.size() - 1
	for k in range(1, pts.size()):
		var a := at[k - 1] + ((r - 3.0 if k - 1 == table else hw) if k > 1 else 0.0)
		var b := at[k] - ((r - 3.0 if k == table else hw) if k < last else 0.0)
		var cuts := [a]
		for q: Vector2 in _prof[i]:
			if q.x > a + 0.5 and q.x < b - 0.5:
				cuts.append(q.x)
		cuts.append(b)
		var y := minf(pts[k - 1].y, pts[k].y) - hw
		for n in range(1, cuts.size()):
			_add(y, _strip.bind(i, cuts[n - 1], cuts[n], pts[k - 1] + (pts[k] - pts[k - 1]).normalized() * (cuts[n - 1] - at[k - 1]),
				pts[k - 1] + (pts[k] - pts[k - 1]).normalized() * (cuts[n] - at[k - 1])))
		if k < last:
			if k == table:
				_add(pts[k].y - r, _centred.bind("table_big" if sim.belt(i).get("big", false) else "table", pts[k]))
			else:
				var name_: String = ("e" if maxf(pts[k - 1].x, pts[k + 1].x) > pts[k].x + 1.0 else "w") + ("n" if minf(pts[k - 1].y, pts[k + 1].y) < pts[k].y - 1.0 else "s")
				_add(pts[k].y - hw - 5.0, _corner.bind(i, name_, pts[k], height_at(i, at[k])))
	if i == 0 and last > 0:
		if sim.drop_key() in TOWERS:
			_add(_tower().y - 0.3, _centred.bind(sim.drop_key(), _tower()))
		elif sim.drop_key() == "vacuum":
			var fan: Vector2 = along(0, minf(74.0, sim.length(0) * 0.6))[0]
			_add(fan.y - hw - 1.0, _centred.bind("vacuum", fan))
	if sim.belt(i).get("eye", false) and last > 0:
		var a := along(i, maxf(sim.length(i) - 34.0, sim.length(i) * 0.5))
		var front: Vector2 = a[0] + (Vector2(0, hw + 3.0) if absf(a[1].x) > 0.5 else Vector2(hw + 3.0, 0))
		_add(front.y, _centred.bind("eye", front))
	if last > 0:
		_lay_rails(i)

func _tower() -> Vector2:
	return along(0, (sim.drop_in() + sim.drop_out()) * 0.5)[0]

func _centred(key: String, at: Vector2, flip := false) -> void:
	var t := pic(key)
	draw_set_transform(at, 0.0, Vector2(-1 if flip else 1, 1))
	draw_texture_rect(t, Rect2(-t.get_size() * 0.25, t.get_size() * 0.5), false)
	draw_set_transform(Vector2.ZERO)

func _corner(i: int, which: String, at: Vector2, h: float) -> void:
	var w := width(i)
	if which[1] == "n":
		_leg(at + Vector2(0, w * 0.5), h)
	draw_texture_rect(pic("belt_%s_%s" % ["w" if w == WIDTH_W else "n", which]), Rect2(at.x - w * 0.5, at.y - h - w * 0.5 - CUT_TOP, w, w + CUT_TOP + CUT_SKIRT), false)

func _leg(foot: Vector2, h: float) -> void:
	var t := pic("leg")
	var tall := minf(h * 2.0, t.get_height() - 8.0)
	draw_texture_rect_region(t, Rect2(foot.x - t.get_width() * 0.25, foot.y - tall * 0.5, t.get_width() * 0.5, tall * 0.5 + 4.0),
		Rect2(0, t.get_height() - 8.0 - tall, t.get_width(), tall + 8.0))

## A straight stretch from floor point `a` (`sa` along the belt) to `b`, sloping if it does.
func _strip(i: int, sa: float, sb: float, a: Vector2, b: Vector2) -> void:
	var w := width(i)
	var chute := i == 0 and sim.drop_key() == "slide" and sa > sim.drop_in() - 0.5 and sb < sim.drop_out() + 0.5
	var k := ("w" if w == WIDTH_W else "n") + ("_slide" if chute else "")
	var ha := height_at(i, sa + 0.01)
	var hb := height_at(i, sb - 0.01)
	var from := a - Vector2(0, ha)
	var to := b - Vector2(0, hb)
	var runs := absf(a.x - b.x) > absf(a.y - b.y)
	var legs := maxi(1, int(a.distance_to(b) / 70.0)) if a.distance_to(b) > 12.0 else 0       # none under a step
	for n in legs:
		var f := (n + 0.5) / legs
		_leg(a.lerp(b, f) + (Vector2(0, w * 0.5) if runs else Vector2(w * 0.5 - 2.0, 0)), lerpf(ha, hb, f))
		if not runs:
			_leg(a.lerp(b, f) - Vector2(w * 0.5 - 2.0, 0), lerpf(ha, hb, f))
	var x := 0.0
	if runs:
		var l := from if from.x < to.x else to
		var r := to if from.x < to.x else from
		var long := r.x - l.x
		draw_set_transform_matrix(Transform2D(Vector2(1.0, (r.y - l.y) / maxf(long, 0.01)), Vector2(0, 1), l))
		while x < long:
			var c := minf(TILE, long - x)
			draw_texture_rect_region(pic("belt_%s_h" % k), Rect2(x, -w * 0.5 - CUT_TOP, c, w + CUT_TOP + CUT_SKIRT), Rect2(0, 0, c * 2.0, (w + CUT_TOP + CUT_SKIRT) * 2.0))
			x += c
	else:
		var up := from if from.y < to.y else to
		var long := absf(a.y - b.y)
		draw_set_transform_matrix(Transform2D(Vector2(1, 0), Vector2(0, absf(from.y - to.y) / maxf(long, 0.01)), up))
		while x < long:
			var c := minf(TILE, long - x)
			draw_texture_rect_region(pic("belt_%s_v" % k), Rect2(-w * 0.5, x, w, c), Rect2(0, 0, w * 2.0, c * 2.0))
			x += c
	draw_set_transform_matrix(Transform2D.IDENTITY)
	# the chain, moving
	var along_ := (to - from) / maxf(sb - sa, 0.01)
	var across_ := Vector2(0, w * 0.5 - 4.0) if runs else Vector2(w * 0.5 - 3.0, 0)
	var s := ceilf((sa - fmod(_t * float(sim.belt(i)["speed"]), 9.0)) / 9.0) * 9.0 + fmod(_t * float(sim.belt(i)["speed"]), 9.0)
	while s < sb and not chute:
		var p := from + along_ * (s - sa)
		draw_line(p - across_, p + across_, Color(0.30, 0.31, 0.34, 0.8), 1.0)
		s += 9.0
	if i == glow:
		draw_line(from, to, Color(NLStyle.GOLD, 0.35 + 0.15 * sin(Time.get_ticks_msec() * 0.005)), w - 6.0)

## The guide rails: as far apart as the player set them, closing in to single file. Cut up like
## the belt pictures they lie on, so what's on the belt is drawn over them.
func _lay_rails(i: int) -> void:
	var pts := sim.points(i)
	var at: PackedFloat32Array = sim._paths[i]["at"]
	var hw := width(i) * 0.5
	var cut := sim.table_at(i)
	var total := sim.length(i)
	var stops := [HALF if i == 0 else 2.0]
	for k in range(1, pts.size() - 1):
		var gap := LineSim.table_r(sim.belt(i)) if at[k] == cut else hw
		stops.append_array([at[k] - gap, at[k] + gap])
	stops.append(total)
	for n in range(1, stops.size()):
		var round_corner := n % 2 == 0
		@warning_ignore("integer_division")
		var k := n / 2
		if round_corner and at[k] == cut:
			continue
		var y := pts[k].y - hw - 4.9 if round_corner else minf(pts[k].y, pts[k + 1].y) - hw + 0.1
		for side in [-1.0, 1.0]:
			var line := PackedVector2Array()
			var parts := maxi(1, ceili((stops[n] - stops[n - 1]) / 6.0))
			for m in parts + 1:
				var s := lerpf(stops[n - 1], stops[n], float(m) / parts)
				var a := along(i, s)
				line.append(a[0] + (a[1] as Vector2).orthogonal() * side * (sim.half_room(i, s) + 7.0) - Vector2(0, height_at(i, s) + 3.0))
			_add(y, _rail.bind(line))

func _rail(line: PackedVector2Array) -> void:
	if line.size() > 1:
		draw_polyline(line, Color(0.25, 0.28, 0.32, 0.9), 3.0)
		draw_polyline(line, Color(0.93, 0.79, 0.36), 1.5)

func _on_table(i: int) -> void:
	var at := int(sim.belt(i)["table"])
	if at < 1 or sim.on_table(i) == 0:
		return
	var mid := sim.points(i)[at]
	var start: float = (sim.points(i)[at - 1] - mid).angle()
	for c: Array in sim.live["tables"][i]:
		var r := LineSim.table_r(sim.belt(i)) - 8.0 - 8.5 * float(int(c[1]))
		var a: float = start + float(c[0]) * float(sim.belt(i)["speed"]) / (LineSim.table_r(sim.belt(i)) - 8.0) + int(c[1]) * 0.6
		var p := mid + Vector2(cos(a), sin(a)) * r
		_add(p.y, _container.bind(p, BELT, i))

## Those on the way down: one behind the other, each as far along as it's had time for.
func _on_drop() -> void:
	if sim.own["belts"].is_empty() or not sim.has_drop() or sim.length(0) < 60.0:
		return
	var key := sim.drop_key()
	var held := sim.on_drop()
	var holds := float(sim.drop()["holds"])
	for k in held.size():
		var u := minf(float(held[k][0]) / float(sim.drop()["s"]), 1.0 - k / holds)
		var h := lerpf(HIGH, BELT, u)
		var off := Vector2.ZERO
		match key:
			"slide", "steps":
				var s := lerpf(sim.drop_in(), sim.drop_out(), u)
				var p: Vector2 = along(0, s)[0]
				_add(p.y, _container.bind(p, height_at(0, s), 0))
				continue
			"twist":
				_add(_tower().y - 0.2, _tumbling.bind(_tower() - Vector2(0, h), u * TAU))
				continue
			"spiral":
				off = Vector2.from_angle(PI * 0.5 + u * TAU * 2.0) * 17.0
			"drum":
				off = Vector2.from_angle(-PI * 0.5 + u * TAU) * 15.0
			"switchback":
				var run := minf(u * 4.0, 3.999)
				off = Vector2((-15.0 + 30.0 * fmod(run, 1.0)) * (1.0 if int(run) % 2 == 0 else -1.0), -13.5 + 9.0 * int(run))
				h = lerpf(HIGH, BELT, int(run) / 3.0)
		var at := _tower() + off
		_add(_tower().y + (-0.35 if off.y < -3.0 and (key == "drum" or (key == "spiral" and u > 0.5)) else 0.1 + off.y * 0.001), _container.bind(at, h, 0))

## Turning over as it drops, about its own middle.
func _tumbling(at: Vector2, angle: float) -> void:
	draw_set_transform(at - Vector2(0, 8), angle, Vector2.ONE)
	if not _draw_real_product(Vector2(0, 8), {"filled": false, "closed": false, "labeled": false}):
		_draw_sprite("can_open" if line_type == PackagingLineSpec.CAN else "bottle_empty", Vector2(0, 8))
	draw_set_transform(Vector2.ZERO)

# ── Containers ────────────────────────────────────────────────────

## stage: 0 empty, 1 filled and capped, 2 labelled
func _container(floor_pt: Vector2, h: float, stage: int, lying := false) -> void:
	var st := {"filled": stage > 0, "closed": stage > 0, "labeled": stage > 1}
	var p := floor_pt - Vector2(0, h)
	if lying:
		draw_set_transform(p + Vector2(8, 0), PI * 0.5, Vector2.ONE)
		p = Vector2(0, 8)
	if not _draw_real_product(p, st):
		if line_type == PackagingLineSpec.CAN:
			_draw_sprite("can_lid" if stage > 0 else "can_open", p)
			if stage > 1:
				_draw_sprite("can_band", p, _print_color())
		else:
			_draw_sprite(["bottle_empty", "bottle_crowned", "bottle_labeled"][stage], p)
			if stage > 1:
				_draw_sprite("bottle_band", p, _print_color())
	if lying:
		draw_set_transform(Vector2.ZERO)

# ── Machines ──────────────────────────────────────────────────────

func _machine(m: String, key: String, piece: Array, lamp: float) -> void:
	var at := spot(piece)
	var flip := way(piece).x < 0.0
	_add(at.y - 0.4, _station.bind(key, at, HALF, flip))
	_add(at.y + 0.4, _station.bind(key + "_front", at, HALF, flip))
	_add(at.y + 0.5, _lamp.bind(m, at - Vector2(0, lamp)))

## One of ours (build_own_line.py). Those standing up and down the screen have their own
## picture, with the tall side to the right: flipped, it's to the left.
func _ours(m: String, key: String, at: Vector2, dir: Vector2, lamp: float) -> void:
	if dir.y != 0.0:
		var flip := not LineSim.back_east(sim.own, m)
		_add(at.y - HALF, _centred.bind(key + "_v", at, flip))
		_add(at.y + HALF, _lamp.bind(m, at - Vector2(-30.0 if flip else 30.0, lamp + 8.0)))
	else:
		_add(at.y - 0.4, _centred.bind(key, at, dir.x < 0.0))
		_add(at.y + 0.5, _lamp.bind(m, at - Vector2(0, lamp)))

func _labeler() -> void:
	var piece: Array = sim.own["labeler"]
	var at := spot(piece)
	var dir := way(piece)
	if sim.level("labeler") == 0 and dir.y == 0.0:
		_machine("labeler", "bot_t0_labeler", piece, 92.0)
	else:
		_ours("labeler", "labeler_%d" % sim.level("labeler"), at, dir, 104.0)
	var on: Array = sim.live["lab"]
	for c: float in on:
		var u := clampf(c / sim.takes("labeler"), 0.0, 1.0)
		var p := at + dir * lerpf(-16.0, 16.0, u) if on.size() > 1 else at
		if sim.bite("labeler") > 1:             # round the back of the wheel and out again
			p = at + turned(dir, -cos(u * PI) * 16.0, 0.0) + Vector2(0, -sin(u * PI) * 9.0)
		_add(p.y, _container.bind(p, BELT, 2 if u > 0.5 else 1))

## A machine picture; front layers share the anchor of the machine they belong to.
func _station(key: String, at: Vector2, w: float, flip: bool) -> void:
	var t := _tex(key)
	var m: Dictionary = _load_meta().get(key.trim_suffix("_front"), {})
	if t == null or m.is_empty():
		return
	var anc := Vector2(float(m["anchor"][0]), float(m["anchor"][1])) * SPRITE_SCALE
	draw_set_transform(at + Vector2(w if flip else -w, DEEP), 0.0, Vector2(-1 if flip else 1, 1))
	draw_texture_rect(t, Rect2(-anc, t.get_size() * SPRITE_SCALE), false)
	draw_set_transform(Vector2.ZERO)

func _lamp(m: String, at: Vector2) -> void:
	var on: int = int(sim.live.get("now_" + m, LineSim.WAITING))
	var col: Color = LAMP[on] if running else Color(0.45, 0.47, 0.50)
	draw_line(at, at + Vector2(0, 9), Color(0.3, 0.32, 0.35), 2.0)
	if running:
		draw_circle(at, 9.0, Color(col, 0.25))
	draw_circle(at, 4.5, col.darkened(0.35))
	draw_circle(at, 3.4, col)

## Bottles going round between its two pictures.
func _ring_filler() -> void:
	_add(-half, _centred.bind("ring", Vector2.ZERO, false))
	_add(half, _centred.bind("ring_heads", Vector2.ZERO, false))
	_add(half + 0.1, _lamp.bind("filler", Vector2(30, -118)))
	var r: Dictionary = sim.own["ring"]
	for it: Dictionary in RingFiller.state(sim)["items"]:
		var on := (float(it["p"]) - RingFiller.LEAD) / (int(r["valves"]) * RingFiller.ROUND)
		if on >= 0.0 and on <= 1.0:
			var p := Vector2.from_angle(TAU * (0.25 + on * RingFiller.ROUND)) * 23.0
			if p.y > -8.0:                             # those behind the post don't show
				_add(p.y * 0.1, _product.bind(p - Vector2(0, BELT + 6.0), it["beer"], false))

func _filler() -> void:
	if RingFiller.is_on(sim.own):
		_ring_filler()
		return
	var dir := face(sim.own)
	if dir.y != 0.0:
		var key := "filler_v_" + ("can" if line_type == PackagingLineSpec.CAN else "bot")
		var flip := not LineSim.back_east(sim.own, "filler")
		_add(-half, _centred.bind(key, Vector2.ZERO, flip))
		_add(half, _centred.bind(key + "_heads", Vector2.ZERO, flip))
		_add(half, _lamp.bind("filler", Vector2(32.0 if flip else -32.0, -118.0) * Vector2(-1, 1)))
		var row_: Array = _under_heads("fill")
		var each := minf(12.0, (half * 2.0 - 26.0) / sim.heads("fill"))
		for k in row_.size():
			var p := dir * (half - 24.0 - each * k)
			_add(p.y, _product.bind(p - Vector2(0, BELT), row_[k], false))
		if sim.held("cap") > 0:
			_add(dir.y * (half - 8.0), _product.bind(dir * (half - 8.0) - Vector2(0, BELT), true, false))
		return
	var back := dir.x < 0.0
	var parts := [["can_t0_rinser", -37.5, 12.5], ["can_t0_filler", 0.0, 25.0], ["can_t0_seamer", 37.5, 12.5]] if line_type == PackagingLineSpec.CAN else [["bot_t0_filler", 0.0, 37.5]]
	for p: Array in parts:
		_add(-0.4, _station.bind(p[0], Vector2(p[1] * dir.x, 0), p[2], back))
		_add(0.4, _station.bind(p[0] + "_front", Vector2(p[1] * dir.x, 0), p[2], back))
	_add(0.5, _lamp.bind("filler", Vector2(0, -112)))
	# there's only room to see the row under the fill heads, and what's being closed
	var under: Array = _under_heads("fill")
	var gap := minf(12.0, (half * 2.0 - 22.0) / sim.heads("fill"))
	for k in under.size():
		_add(0.0, _product.bind(Vector2((half - 20.0 - gap * k) * dir.x, -BELT), under[k], false))
	if sim.held("cap") > 0:
		_add(0.0, _product.bind(Vector2((half - 7.0) * dir.x, -BELT), true, false))

## What's under a row of heads, from the front of it: filled or not. Those that don't fit wait.
func _under_heads(h: String) -> Array:
	var r := sim.row(h)
	var out: Array = []
	if h == "cap":
		for k in sim.held("cap"):
			out.append(true)
	elif int(r["work"]) + int(r["out"]) > 0:
		var full: bool = h == "fill" and (int(r["work"]) == 0 or float(r["t"]) < sim.head_takes("fill") * 0.4)
		for k in int(r["work"]) + int(r["out"]):
			out.append(full)
	else:
		for k in mini(int(r["in"]), sim.heads(h)):
			out.append(false)
	return out

func _product(p: Vector2, filled: bool, closed: bool) -> void:
	if not _draw_real_product(p, {"filled": filled, "closed": closed, "labeled": false}):
		_draw_sprite("can_open" if line_type == PackagingLineSpec.CAN else ("bottle_full" if filled else "bottle_empty"), p)

# ── The filler close up (OwnLineMenu): every head on it ───────────

const SLOT := 12.0                 # one head's width, floor px
const WAIT := 36.0                 # where purged ones wait
const BENCH_TOP := 106.0           # the bench pictures: from here above the floor ...
const BENCH_H := 98.0              # ... this far down

func bench_width() -> float:
	return (sim.heads("purge") + sim.heads("fill") + sim.heads("cap")) * SLOT + WAIT * 2.0

func _draw_bench() -> void:
	if RingFiller.is_on(sim.own):
		for key: String in ["ring", "ring_heads"]:
			var tex := pic(key)
			var size_ := tex.get_size() * 0.42
			draw_texture_rect(tex, Rect2(-size_ * 0.5 - Vector2(0, 45), size_), false)
		return
	var x := -bench_width() * 0.5
	for h: String in LineSim.HEADS:
		var n := sim.heads(h)
		var r := sim.row(h)
		if h != "purge":           # the stretch before it
			for k in 3:
				_bench_piece("bench", x + k * SLOT)
			var spare := maxi(int(r["in"]) - (_under_heads(h).size() if int(r["work"]) + int(r["out"]) == 0 else 0), 0) if h == "fill" else 0
			for k in spare:
				_product(Vector2(x + WAIT - 5.0 - (WAIT - 8.0) / maxf(spare, 3.0) * k, -BELT), false, false)
			x += WAIT
		for k in n:
			_bench_piece("bench_" + h, x + k * SLOT)
		var under := _under_heads(h)
		var dip: float = 4.0 if int(r["work"]) > 0 else 0.0
		for k in under.size():
			_product(Vector2(x + (n - 0.5 - k) * SLOT, -BELT), under[k], h == "cap" and int(r["out"]) > 0)
		var key := "head_" + (h if h != "cap" or line_type != PackagingLineSpec.CAN else "seam")
		for k in n:
			_bench_piece(key, x + k * SLOT, dip + (PROD_H_BOTTLE - PROD_H_CAN if line_type == PackagingLineSpec.CAN else 0.0))
		draw_string(ThemeDB.fallback_font, Vector2(x - 40.0, 2.0), "%d %s" % [n, sim.head_name(h).to_lower() if n > 1 else sim.head_name(h).to_lower().trim_suffix("s")],
			HORIZONTAL_ALIGNMENT_CENTER, n * SLOT + 80.0, 7, NLStyle.GOLD if h == sim.slowest_heads() else NLStyle.CHALK)
		x += n * SLOT

func _bench_piece(key: String, x: float, down := 0.0) -> void:
	draw_texture_rect(pic(key), Rect2(x, -BENCH_TOP + down, SLOT, BENCH_H), false)

func _unload_table(at: Vector2, dir: Vector2) -> void:
	if dir.y != 0.0:
		_add(at.y - UNLOAD_DEEP, _centred.bind("unload_v", at))
		_add(at.y + 0.5, _lamp.bind("unload", at - Vector2(26.0, 98)))
	else:
		_add(at.y - 0.4, _centred.bind("unload", at, dir.x < 0.0))
		_add(at.y + 0.5, _lamp.bind("unload", at - Vector2(20.0 * dir.x, 98)))
	if not running or bool(sim.live["no_empties"]):
		return
	var u := 1.0 - clampf(float(sim.live["unload_t"]) / sim.takes("unload"), 0.0, 1.0)
	for k in sim.bite("unload"):
		var far := -16.0 + u * 26.0 - (k / 3) * 9.0
		var p := at + dir * far + turned(dir, 0.0, (k % 3 - 1) * 11.0)
		if absf(far) < 22.0:
			_add(p.y, _container.bind(p, HIGH, 0))

func _packing(piece: Array) -> void:
	var at := spot(piece)
	var dir := way(piece)
	if dir.y == 0.0:
		if sim.own_cell():
			_ours("packer", "packer_3", at, dir, 74.0)
		else:
			_machine("packer", "bot_t0_pack", piece, 74.0)
	else:
		_ours("packer", "packer_3" if sim.own_cell() else "packer", at, dir, 74.0)
	if sim.own_cell():
		for it: Array in sim.cell.live["items"]:
			var p := at + dir * (-19.0 + float(it[0]) * 5.0) + turned(dir, 0.0, (float(it[1]) - 3.0) * 4.0)
			_add(p.y + 0.1, _container.bind(p, BELT, 2))
	var loose: int = int(sim.live["six"]) if float(sim.live["pack_t"]) <= 0.0 else 6
	for k in loose:
		var p := at + dir * (-14.0 + (k % 3) * 9.0) + turned(dir, 0.0, -5.0 + (k / 3) * 9.0)
		_add(p.y + 0.1, _container.bind(p, BELT, 2))
	var cases := ceili((int(sim.live["packs"]) + int(sim.live["ready"])) / 6.0)
	for k in mini(cases, 4):
		var p := at + dir * 16.0 + (Vector2(0, 3) if dir.y == 0.0 else Vector2(0, 0))
		_add(p.y + 0.2 + k * 0.01, _draw_sprite.bind("case", p - Vector2(0, BELT + 9.0 * k), _case_tint()))

# ── People ────────────────────────────────────────────────────────

const SHIRTS := [Color("#3d5a80"), Color("#b5652c"), Color("#4f7a4a"), Color("#7d4f7a")]
static var _folk: Dictionary = {}      # person → pose → pictures, at the size they're drawn

static func folk(n: int, pose: String) -> Array:
	if not _folk.has(n):
		var look := CharacterAppearance.new()
		look.body = "fem" if n % 2 == 1 else "masc"
		look.hairstyle = "ponytail" if n % 2 == 1 else "short"
		look.skin_color = [Color("#e8b07f"), Color("#b57c4a"), Color("#f2d3b8"), Color("#8d5a34")][n % 4]
		look.hair_color = [Color("#6b3f22"), Color("#241d1b"), Color("#b06a2c"), Color("#2a211d")][n % 4]
		look.outfit = "apron"
		look.shirt_color = SHIRTS[n % 4]
		var frames := CharacterBuilder.build_frames(look)
		_folk[n] = {}
		for a in frames.get_animation_names():
			_folk[n][str(a)] = range(frames.get_frame_count(a)).map(func(k: int) -> Texture2D:
				var im := frames.get_frame_texture(a, k).get_image()
				im.resize(im.get_width() * 2, im.get_height() * 2, Image.INTERPOLATE_NEAREST)
				return ImageTexture.create_from_image(im))
	return _folk[n].get(pose, _folk[n].get("idle_down", []))

## Each person's ring, round the job that ties them down the most.
func _draw_rings() -> void:
	for n: int in sim.own["crew"].size():
		var m := sim.main_job(n)
		if m != "":
			var col: Color = SHIRTS[n % 4].lightened(0.35)
			draw_circle(sim.stand(m), sim.ring(m), Color(col, 0.10))
			draw_arc(sim.stand(m), sim.ring(m), 0.0, TAU, 96, col, 3.0, true)

## Everyone working on the line: at their machine, or walking to the next one.
func _people() -> void:
	for n in sim.people():
		var p := sim.person(n)
		if str(p["at"]) == "" or str(p["away"]) != "" or (sim.jobs_of(n).is_empty() and float(p["walk"]) <= 0.0):
			continue
		var at := sim.stand(p["at"])
		if n == sim.driver():
			_add(at.y + PARK.y, func() -> void: draw_truck(self, at + PARK, PI * 0.5, n))
			continue
		var pose := "idle_up"
		var flip := false
		if float(p["walk"]) > 0.0:
			var to := sim.stand(p["to"])
			var dir := to - at
			at = to.lerp(at, float(p["walk"]) / float(p["all"]))
			pose = "walk_side" if absf(dir.x) > absf(dir.y) else ("walk_down" if dir.y > 0.0 else "walk_up")
			flip = dir.x < 0.0
		else:                                   # facing the machine
			var m := str(p["at"])
			var up: Vector2 = face(sim.own) if m == "filler" else way(sim.own[m])
			if up.y != 0.0:
				pose = "idle_side"
				flip = not LineSim.back_east(sim.own, m)
		var pics := folk(n, pose)
		if pics.is_empty():
			continue
		var moving := float(p["walk"]) > 0.0 and running
		_add(at.y, _person.bind(pics[int(_t * CharacterBuilder.WALK_FPS) % pics.size() if moving else 0], at, flip, n == sim.lead()))

## What the line uses up, standing where it's needed: the box of crowns or lids, rolls of labels and
## the spare roller. It goes down as they use it.
func _supplies() -> void:
	var st := LineStock.state(sim)
	if int(st["box"]) > 0:
		var at := _beside("filler", 34.0)
		_add(at.y, _centred.bind("caps_box" if sim.is_bottle else "lids_box", at))
	if not sim.kind("labeler").has("roll"):
		return
	var by := _beside("labeler", 30.0)
	for k: int in int(st["rolls"]):
		_add(by.y + k * 0.01, _centred.bind("label_roll", by - Vector2(0, 5.5 * k)))
	if LineStock.roller(sim):
		var post := _beside("labeler", -30.0)
		_add(post.y, _centred.bind("spare_roller_full" if st["spare"] else "spare_roller", post))

## Next to where someone stands to work at `m`.
func _beside(m: String, far: float) -> Vector2:
	var up: Vector2 = face(sim.own) if m == "filler" else way(sim.own[m])
	return sim.stand(m) + (Vector2(far, -4) if up.y == 0.0 else Vector2(0, far - 10.0))

func _person(t: Texture2D, at: Vector2, flip: bool, lead: bool) -> void:
	draw_set_transform(at, 0.0, Vector2(-1 if flip else 1, 1))
	draw_texture(t, Vector2(-t.get_width() * 0.5, 4.0 - t.get_height()))
	draw_set_transform(Vector2.ZERO)
	if lead:
		draw_string_outline(ThemeDB.fallback_font, at + Vector2(-30, 2 - t.get_height()), "LEAD", HORIZONTAL_ALIGNMENT_CENTER, 60, 11, 4, Color(0, 0, 0, 0.7))
		draw_string(ThemeDB.fallback_font, at + Vector2(-30, 2 - t.get_height()), "LEAD", HORIZONTAL_ALIGNMENT_CENTER, 60, 11, NLStyle.GOLD)

## A forklift with person `n` on it, from the same pictures as the player's. `heading` 0 = up the screen.
static func draw_truck(on: CanvasItem, at: Vector2, heading: float, n: int) -> void:
	var meta := HeadingArt.load_meta(TRUCK + "forklift_meta.json")
	if meta.is_empty():
		return
	var k := posmod(roundi(heading / HeadingArt.STEP), HeadingArt.N_HEAD)
	var frame: Dictionary = meta["frames"][k]
	var big := float(meta.get("scale", 2))
	var mid := Vector2(frame["anchor"][0], frame["anchor"][1])
	for what: String in LAYERS:
		if what == "":
			_draw_driver(on, at + (Vector2(frame["hip"][0], frame["hip"][1]) - mid) / big, k * HeadingArt.STEP, n)
		elif frame["layers"].get(what) is Array:
			var t := _kept("%s%s_%02d.png" % [TRUCK, what, k])
			on.draw_texture_rect(t, Rect2(at + (Vector2(frame["layers"][what][0], frame["layers"][what][1]) - mid) / big, t.get_size() / big), false)

static func _draw_driver(on: CanvasItem, hip: Vector2, heading: float, n: int) -> void:
	var way := "n" if cos(heading) > 0.7 else ("s" if cos(heading) < -0.7 else "e")
	var key := "%d%s" % [n, way]
	if not _seats.has(key):
		var pics := folk(n, {"n": "idle_up", "s": "idle_down", "e": "idle_side"}[way])
		_seats[key] = load("res://scripts/logistics/forklift.gd")._seat_image(pics[0].get_image(), way) if not pics.is_empty() else null
	var t: Texture2D = _seats[key]
	if t != null:
		on.draw_set_transform(hip, 0.0, Vector2(-1 if way == "e" and sin(heading) < 0.0 else 1, 1))
		on.draw_texture(t, Vector2(-t.get_width() * 0.5, -float(t.get_meta("hip"))))
		on.draw_set_transform(Vector2.ZERO)
