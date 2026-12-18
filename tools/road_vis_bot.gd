# ROAD VISIBILITY BOT (user 2026-11-01: "the road goes from visible to invisible ... half the parking lot is not
# visible ... the bot needs to fix it too"). Needs a window (it renders):
#   Godot --path . -s res://tools/road_vis_bot.gd            measure, search for a fix, WRITE the tuning
#   Godot --path . -s res://tools/road_vis_bot.gd -- check   measure the current tuning only (no writes)
#
# How it measures: in The Heights driving zone it hides everything except the GROUND (terrain + flat ground
# sheets) and the DECALS (road ribbons, district streets, lots, plazas, campus feature drapes) and paints them in
# flat unlit colours — ground green, decals magenta. For each camera view it renders twice: through a camera with a 2 m
# near clip (perfect depth precision: how much road SHOULD show) and with the tuned camera (how much DOES). Lost = z-fighting the ground
# ate. Views: chase-cam height over the roads, a mid height, and aerial — along the whole road network + the lots.
#
# How it fixes: coordinate search over the settings in data/campus/road_render_tuning.json, which
# heights_campus.gd reads at load — cam_near (the chase camera's near clip: depth precision on the OpenGL
# renderer), cam_far, ground_drop (flat ground sheets below 0), decal_lift (districts / re-layout areas),
# road_lift (road ribbons above the terrain). It prefers the SMALLEST lifts that reach the targets (big lifts
# make roads float), writes the winner, and a report to bot_reports/road_vis_latest.md (+ worst-view PNGs).
extends SceneTree

const TUNING := "res://data/campus/road_render_tuning.json"
const REPORT := "res://bot_reports/road_vis_latest.md"
const SHOT_DIR := "res://bot_reports/road_vis/"
const W := 480
const H := 270
const REF_NEAR := 2.0                                # reference pass: a near clip this deep gives near-perfect depth precision
const TARGET := {"chase": 0.995, "far": 0.99, "mid": 0.99, "aerial": 0.98}
const WORST_MIN := 0.90                             # the worst single view must keep at least this much road
const SEARCH := [                                   # tried in this order; values ascending = least intrusive first
	["cam_near", [0.05, 0.1, 0.2, 0.35, 0.5]],
	["cam_far", [4000.0, 3000.0, 2200.0]],
	["ground_drop", [0.01, 0.03, 0.06]],
	["decal_lift", [0.0, 0.03, 0.06, 0.1]],
	["road_lift", [0.06, 0.09, 0.13, 0.18]],
]

var _s = null
var _cam : Camera3D = null
var _ground : Array = []          # GeometryInstance3D
var _decals : Array = []          # GeometryInstance3D
var _roads : Array = []           # road ribbon MeshInstance3Ds (moved for road_lift)
var _lifted : Array = []          # districts + re-layout areas (moved for decal_lift)
var _strips : Array = []          # flat ground sheets (moved for ground_drop)
var _base : Dictionary = {}       # the tuning the scene was BUILT with
var _base_y : Dictionary = {}     # node -> its y as built
var _views : Array = []           # [kind, cam pos, look at, label]
var _mag : StandardMaterial3D = null
var _grn : StandardMaterial3D = null
var _check_only := false
var _log : Array = []

func _initialize() -> void:
	_check_only = "check" in OS.get_cmdline_user_args()
	root.size = Vector2i(W, H)
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.set("skip_dressing", true)
	root.add_child(_s)
	_run()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _say(t: String) -> void:
	print("[road bot] " + t)
	_log.append(t)

# ── setup ────────────────────────────────────────────────────────────────────
func _unlit(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m

func _flat(gi: GeometryInstance3D) -> bool:
	var ab : AABB = gi.global_transform * gi.get_aabb()
	return ab.size.y < 0.6 and maxf(ab.size.x, ab.size.z) > 3.0

func _top(nd: Node):
	while nd != null and nd.get_parent() != _s:
		nd = nd.get_parent()
	return nd

func _setup() -> void:
	_base = {"road_lift": _s.road_lift, "decal_lift": _s.decal_lift, "ground_drop": _s.ground_drop,
		"cam_near": _s.cam_near, "cam_far": _s.cam_far}
	_mag = _unlit(Color(1, 0, 1))
	_grn = _unlit(Color(0, 0.6, 0))
	var lifted_roots : Array = [_s.mill, _s.main_st] + _s.plan_areas
	for gi in _s.find_children("*", "GeometryInstance3D", true, false):
		var g := gi as GeometryInstance3D
		if g is MeshInstance3D and g.material_override == _s._grass_mat:
			_ground.append(g)
			if (g as MeshInstance3D).mesh is PlaneMesh:
				_strips.append(g)
				_base_y[g] = g.position.y
			g.material_override = _grn
			continue
		var nm := str(g.name)
		var top = _top(g)
		var is_decal : bool = nm.begins_with("Roads_") or nm.contains("Patio") or nm.contains("Street") or (_flat(g) and top in lifted_roots)
		if g is MeshInstance3D and top == g and not nm.begins_with("Roads_") and _flat(g) and g.material_override != null:
			is_decal = false                               # campus-level flat bits (pond sheet) — not road
		if is_decal:
			_decals.append(g)
			g.material_override = _mag
			if nm.begins_with("Roads_"):
				_roads.append(g)
				_base_y[g] = g.position.y
		elif not _lawn_sheets(g):
			g.visible = false
	for r in lifted_roots:
		if r != null:
			_lifted.append(r)
			_base_y[r] = r.position.y
	for cl in root.find_children("*", "CanvasLayer", true, false):   # the HUD + autoload overlays (clock)
		(cl as CanvasLayer).visible = false
	for we in _s.find_children("*", "WorldEnvironment", true, false):
		var env : Environment = (we as WorldEnvironment).environment
		if env:
			env.fog_enabled = false
			env.glow_enabled = false
			env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	if _s._van:
		_s._van.visible = false
		_s._van.process_mode = Node.PROCESS_MODE_DISABLED
	_cam = Camera3D.new()
	_cam.fov = 68.0
	_s.add_child(_cam)
	_cam.current = true
	_say("ground meshes %d (flat sheets %d), decals %d (road ribbons %d), lifted areas %d" % [_ground.size(), _strips.size(), _decals.size(), _roads.size(), _lifted.size()])

func _build_views() -> void:
	var step := 220.0
	var acc := step
	for sg in _s._segs:
		var a : Vector2 = sg[0]
		var b : Vector2 = sg[1]
		var L := a.distance_to(b)
		acc += L
		if acc < step or L < 0.5:
			continue
		acc = 0.0
		var d := (b - a).normalized()
		var p3 := Vector3(a.x, _s._hworld(a.x, a.y), a.y)
		var d3 := Vector3(d.x, 0, d.y)
		_views.append(["chase", p3 - d3 * 7.0 + Vector3(0, 5.0, 0), p3 + d3 * 25.0, "road (%.0f, %.0f)" % [a.x, a.y]])
		_views.append(["mid", p3 - d3 * 70.0 + Vector3(0, 35.0, 0), p3, "road (%.0f, %.0f)" % [a.x, a.y]])
		_views.append(["far", p3 - d3 * 5.0 + Vector3(0, 3.0, 0), p3 + d3 * 250.0, "road (%.0f, %.0f)" % [a.x, a.y]])   # down the road to the horizon: where flicker shows while driving
		if _views.size() % 4 == 0:
			_views.append(["aerial", p3 - d3 * 160.0 + Vector3(0, 260.0, 0), p3, "road (%.0f, %.0f)" % [a.x, a.y]])
	for r in _s.paved:
		var c : Vector2 = (r as Rect2).get_center() if r is Rect2 else Vector2.ZERO
		if r is PackedVector2Array:
			for q in r:
				c += q
			c /= (r as PackedVector2Array).size()
		var p3 := Vector3(c.x, _s._hworld(c.x, c.y), c.y)
		_views.append(["chase", p3 + Vector3(-30, 5.0, 10), p3 + Vector3(20, 0, -5), "lot (%.0f, %.0f)" % [c.x, c.y]])
		_views.append(["mid", p3 + Vector3(-90, 45, 60), p3, "lot (%.0f, %.0f)" % [c.x, c.y]])
		_views.append(["aerial", p3 + Vector3(-150, 260, 160), p3, "lot (%.0f, %.0f)" % [c.x, c.y]])
	# the street districts + re-layout areas: along the street at every shop (district asphalt sits on the ground sheets)
	for d in [_s.mill, _s.main_st] + _s.plan_areas:
		if d == null:
			continue
		for nm in d.poi:
			var c : Vector3 = d.poi_curb(nm)
			var o : Vector3 = d.poi[nm]["out"]
			var al := Vector3(-o.z, 0.0, o.x)
			_views.append(["chase", c - al * 8.0 + Vector3(0, 5.0, 0), c + al * 25.0, "street at %s" % nm])
			_views.append(["far", c - al * 5.0 + Vector3(0, 3.0, 0), c + al * 250.0, "street at %s" % nm])
	_say("%d camera views over the roads, lots and district streets" % _views.size())

# ── measuring ────────────────────────────────────────────────────────────────
func _apply(cfg: Dictionary) -> void:
	for g in _roads:
		g.position.y = float(_base_y[g]) + float(cfg["road_lift"]) - float(_base["road_lift"])
	for r in _lifted:
		r.position.y = float(_base_y[r]) + float(cfg["decal_lift"]) - float(_base["decal_lift"])
	for g in _strips:
		g.position.y = -float(cfg["ground_drop"])
	_cam.near = float(cfg["cam_near"])
	_cam.far = float(cfg["cam_far"])

func _count(img: Image) -> int:
	img.resize(W, H, Image.INTERPOLATE_NEAREST)       # the window renders bigger than asked; count at a fixed size
	img.convert(Image.FORMAT_RGB8)
	var d := img.get_data()
	var n := 0
	var i := 0
	var sz := d.size()
	while i < sz:
		if d[i] > 150 and d[i + 2] > 150 and d[i + 1] < 110:
			n += 1
		i += 6                                           # every other pixel
	return n

func _measure(cfg: Dictionary, save_worst: String = "") -> Dictionary:
	# REFERENCE: the SAME geometry seen through a camera with excellent depth precision (near clip 2 m), so hills hide
	# exactly what they hide — any road the candidate settings lose against it is depth-precision flicker (z-fighting)
	var ref := cfg.duplicate()
	ref["cam_near"] = maxf(REF_NEAR, float(cfg["cam_near"]))
	_apply(ref)
	var exp := []
	for v in _views:
		_cam.make_current()
		_cam.look_at_from_position(v[1], v[2], Vector3.UP)
		await _frames(2)
		exp.append(_count(root.get_texture().get_image()))
	_apply(cfg)
	var sums := {"chase": [0, 0], "far": [0, 0], "mid": [0, 0], "aerial": [0, 0]}
	var per := []
	for k in _views.size():
		var v : Array = _views[k]
		if int(exp[k]) < 40:
			continue
		_cam.make_current()
		_cam.look_at_from_position(v[1], v[2], Vector3.UP)
		await _frames(2)
		var img := root.get_texture().get_image()
		var got := _count(img.duplicate())
		sums[v[0]][0] += int(exp[k])
		sums[v[0]][1] += mini(got, int(exp[k]))
		per.append([float(mini(got, int(exp[k]))) / float(exp[k]), v[0], v[3], k, img])
	per.sort_custom(func(a, b): return a[0] < b[0])
	var res := {}
	for kd in sums:
		res[kd] = float(sums[kd][1]) / maxf(1.0, float(sums[kd][0]))
	var score := 99.0
	for kd in TARGET:
		score = minf(score, float(res[kd]) / float(TARGET[kd]))
	res["score"] = score
	var worst_ratio : float = per[0][0] if not per.is_empty() else 1.0
	res["worst_ratio"] = worst_ratio
	score = minf(score, worst_ratio / WORST_MIN)              # and no single view may lose more than 10%
	res["score"] = score
	res["ok"] = score >= 1.0
	res["worst"] = []
	for w in per.slice(0, 6):
		res["worst"].append("%.1f%%  %s  %s" % [w[0] * 100.0, w[1], w[2]])
		if save_worst != "":
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
			(w[4] as Image).save_png(SHOT_DIR + "%s_%d.png" % [save_worst, w[3]])
	return res

func _fmt(cfg: Dictionary, r: Dictionary) -> String:
	return "near %.2f far %.0f drop %.2f decal %.2f road %.2f -> chase %.2f%% far %.2f%% mid %.2f%% aerial %.2f%% %s" % [
		cfg["cam_near"], cfg["cam_far"], cfg["ground_drop"], cfg["decal_lift"], cfg["road_lift"],
		r["chase"] * 100.0, r["far"] * 100.0, r["mid"] * 100.0, r["aerial"] * 100.0, "OK" if r["ok"] else ""]

# ── the run: measure, search, write ──────────────────────────────────────────
func _run() -> void:
	await _frames(45)                                # heights_campus.warm_up() hands the camera back to the car after a few frames
	_setup()
	_build_views()
	var cfg := _base.duplicate()
	var before : Dictionary = await _measure(cfg, "before")
	_say("BEFORE  " + _fmt(cfg, before))
	var tried := [[cfg.duplicate(), before]]
	var best : Dictionary = cfg.duplicate()
	var best_r : Dictionary = before
	if not _check_only and not before["ok"]:
		for step in SEARCH:
			var key : String = step[0]
			var pick = best[key]
			var pick_r : Dictionary = best_r
			for val in step[1]:
				var c : Dictionary = best.duplicate()
				c[key] = val
				var r : Dictionary = await _measure(c)
				tried.append([c, r])
				_say("try     " + _fmt(c, r))
				if r["ok"]:                              # the least intrusive value that reaches the targets
					pick = val
					pick_r = r
					break
				if float(r["score"]) > float(pick_r["score"]) + 0.0005:
					pick = val
					pick_r = r
			best[key] = pick
			best_r = pick_r
			if best_r["ok"]:
				break
	var after : Dictionary = before
	if best != cfg:
		after = await _measure(best, "after")
		_say("AFTER   " + _fmt(best, after))
		var out := best.duplicate()
		out["written_by"] = "tools/road_vis_bot.gd"
		out["chase_pct"] = snappedf(after["chase"] * 100.0, 0.01)
		out["far_pct"] = snappedf(after["far"] * 100.0, 0.01)
		out["mid_pct"] = snappedf(after["mid"] * 100.0, 0.01)
		out["aerial_pct"] = snappedf(after["aerial"] * 100.0, 0.01)
		var f := FileAccess.open(TUNING, FileAccess.WRITE)
		f.store_string(JSON.stringify(out, "  "))
		f.close()
		_say("wrote " + TUNING)
	_report(cfg, before, best, after, tried)
	quit(0 if after["ok"] else 1)

func _report(cfg: Dictionary, before: Dictionary, best: Dictionary, after: Dictionary, tried: Array) -> void:
	var L := ["# Road Visibility Bot", "",
		"How much of the road / lot surface actually shows (the rest is lost to z-fighting with the ground).",
		"Targets: chase %.1f%%, far %.1f%%, mid %.1f%%, aerial %.1f%%. %d camera views." % [TARGET["chase"] * 100, TARGET["far"] * 100, TARGET["mid"] * 100, TARGET["aerial"] * 100, _views.size()], "",
		"| | settings + visibility |", "|---|---|",
		"| before | %s |" % _fmt(cfg, before), "| after | %s |" % _fmt(best, after), "",
		"**Result: %s**" % ("PASS — roads stay visible" if after["ok"] else "still below target — see worst views"), "",
		"## Worst views before", ""]
	for w in before["worst"]:
		L.append("- " + w)
	L += ["", "## Worst views after", ""]
	for w in after["worst"]:
		L.append("- " + w)
	L += ["", "## Every setting tried", ""]
	for t in tried:
		L.append("- " + _fmt(t[0], t[1]))
	L += ["", "Worst-view images (green = ground, magenta = road that shows): bot_reports/road_vis/before_*.png, after_*.png"]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://bot_reports"))
	var f := FileAccess.open(REPORT, FileAccess.WRITE)
	f.store_string("\n".join(L))
	f.close()
	_say("report: " + REPORT)

## Building models can carry flat lawn sheets from their Blender site plans (hb_lawn — the pale mint that covered
## the road by Admissions + Dining Commons, user 2026-11-02). Any still drawn compete with the roads like ground:
## show those surfaces green (the rest of the model invisible). Sheets the game hides (hb_lawn_hidden) stay hidden.
var _clear : StandardMaterial3D = null
func _lawn_sheets(g: GeometryInstance3D) -> bool:
	if not (g is MeshInstance3D) or (g as MeshInstance3D).mesh == null:
		return false
	var mi := g as MeshInstance3D
	var found := false
	for i in mi.mesh.get_surface_count():
		var src = mi.mesh.surface_get_material(i)
		var ov = mi.get_surface_override_material(i)
		if src != null and str(src.resource_name).begins_with("hb_lawn") and not (ov != null and str(ov.resource_name) == "hb_lawn_hidden"):
			found = true
	if not found:
		return false
	if _clear == null:
		_clear = StandardMaterial3D.new()
		_clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_clear.albedo_color = Color(0, 0, 0, 0)
	for i in mi.mesh.get_surface_count():
		var src = mi.mesh.surface_get_material(i)
		mi.set_surface_override_material(i, _grn if (src != null and str(src.resource_name).begins_with("hb_lawn")) else _clear)
	_ground.append(mi)
	return true
