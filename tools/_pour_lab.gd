# tools/_pour_lab.gd — pour lab: real PourMinigame pours of different beers into
# different glasses, three techniques each, graded by the minigame's own
# _grade(). Prints a results table and saves a contact sheet of mid-pour +
# finished glasses. Runs as a SCENE (autoloads), windowed:
#   godot --path . res://tools/_pour_lab.tscn -- <out.png>
extends Node

# [glass var, beer name, style, SRM, turbidity, carb vols]
const POURS := [
	["shaker_pint",   "Pale Ale",          "American Pale Ale", 6.0, 0.08, 2.5],
	["pilsner_glass", "Pilsner",           "German Pilsner",    3.0, 0.02, 2.6],
	["weizen_glass",  "Hefeweizen",        "Hefeweizen",        4.0, 0.65, 3.6],
	["tulip_glass",   "Saison",            "Saison",            5.0, 0.25, 3.0],
	["snifter",       "Imperial Stout",    "Imperial Stout",   40.0, 0.10, 2.0],
	["teku",          "Barrel Sour",       "Wild Ale",          9.0, 0.30, 2.4],
	["nonic_pint",    "ESB",               "ESB",              12.0, 0.06, 1.9],
	["stein",         "Märzen",            "Märzen",            9.0, 0.03, 2.5],
	["ipa_glass",     "Hazy IPA",          "Hazy IPA",          5.0, 0.85, 2.4],
	["stout_glass",   "Dry Stout",         "Irish Stout",      38.0, 0.08, 2.0],
	["blown:tulip_glass", "Belgian Tripel (blown, gold dip)", "Tripel", 5.0, 0.12, 3.2],
	["willi_becher",  "Helles",            "Helles",            4.0, 0.03, 2.5],
]
const TECHNIQUES := ["technique", "upright", "tilted"]

var _rows: Array = []
var _frames: Array = []   # [label, state dict]

func _ready() -> void:
	var out := "user://pour_lab.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	print("glass            beer                              carb | technique            | upright              | tilted")
	for p in POURS:
		var line := "%-16s %-33s %.1f |" % [str(p[0]).trim_prefix("blown:") + ("*" if str(p[0]).begins_with("blown:") else ""), p[1], p[5]]
		for tech in TECHNIQUES:
			var r: Dictionary = await _pour(p, tech)
			line += " %-8s %4.1f+%3.1f |" % [r["tag"], r["beer"], r["head"]]
			_rows.append(r)
		print(line)
	var perfect := 0
	for r in _rows:
		if r["tech"] == "technique" and r["tag"] == "perfect":
			perfect += 1
	print("technique pours graded perfect: %d / %d" % [perfect, POURS.size()])
	await _sheet(out)
	get_tree().quit()

func _options(gv: String) -> Array:
	if not gv.begins_with("blown:"):
		return [{"var": gv, "name": gv, "count": 5}]
	var base := gv.trim_prefix("blown:")
	var widths: Array = []
	var heights: Array = []
	for r in CraftingRecipeDatabase.glass_shape_recipes():
		if str(r.output) == base:
			widths = r.target_widths.duplicate()
			heights = r.target_heights.duplicate()
	widths[2] = float(widths[2]) * 1.06    # a slightly fuller belly than the target
	return [{"var": gv, "name": base + " (yours)", "count": 5, "blown": true,
		"design": {"widths": widths, "heights": heights, "volume_oz": 15.2, "has_foot": false},
		"colorant": {"metal": "gold_dust", "pattern": "feather"},
		"etch": {"mode": "embossed", "ox": 0.0, "oy": 0.0}}]

## One real pour. technique = as tilted as the glass allows (stream down the side)
## until ~75% full, then straighten to upright (at the minigame's tilt speed) and
## top off into the middle; tilted = as tilted as allowed the whole way; upright = 0°.
func _pour(p: Array, tech: String) -> Dictionary:
	var mg = PourMinigame.new()
	add_child(mg)
	await get_tree().process_frame
	mg.start(str(p[1]), BarPintRail._srm_to_color(float(p[3])), 9999.0, 5, _options(str(p[0])), float(p[5]))
	mg.set_beer_look(float(p[3]), float(p[4]))
	mg.set_beer_style(str(p[2]))
	await get_tree().process_frame
	await get_tree().process_frame
	mg.set_process(false)
	mg._armed = true
	var target: float = (mg._tt_lo + mg._tt_hi) * 0.5
	var dt := 1.0 / 60.0
	var mid_taken := false
	Input.action_press("interact")
	for i in range(60 * 30):
		var total: float = mg._total_oz()
		match tech:
			"upright": mg._tilt_deg = 0.0
			"tilted": mg._tilt_deg = _safe_tilt(mg)
			_:
				if total >= target * 0.75 or mg._tilt_deg < _safe_tilt(mg) - 0.5:
					mg._tilt_deg = maxf(0.0, mg._tilt_deg - 70.0 * dt)
				else:
					mg._tilt_deg = _safe_tilt(mg)
		mg._process(dt)
		total = mg._total_oz()
		if tech == "technique" and not mid_taken and total >= target * 0.55:
			_frames.append([str(p[1]) + " — pouring down the side", _snap(mg)])
			mid_taken = true
		if total >= target:
			break
	Input.action_release("interact")
	for i in range(18):                  # 0.3 s: swirl finishes, then hand it over
		mg._process(dt)
	var tag: String = mg._grade()
	if tech == "technique":
		_frames.append([str(p[1]) + " — " + tag, _snap(mg)])
	var r := {"glass": p[0], "beer": mg._liquid_oz, "head": mg._foam_oz, "tag": tag, "tech": tech}
	mg.queue_free()
	await get_tree().process_frame
	return r

func _snap(mg) -> Dictionary:
	var d = mg._draw
	var st := {}
	for k in ["tilt_deg", "liquid_oz", "foam_oz", "capacity_oz", "beer_color", "haze", "target_total_lo",
			"target_total_hi", "target_head_lo", "target_head_hi", "overflow_above", "glass_h", "base_hw",
			"top_hw", "bulge", "use_custom", "custom_widths", "custom_heights", "custom_max_hw", "has_foot",
			"real_key", "real_foot", "donor_key", "colorant_color", "pattern_style", "pattern_seed",
			"flowing", "churn", "foam_coarse", "anim_time", "logo_tex", "logo_v", "logo_h", "cloud_oz", "cloud_fine",
			"cloud_depth_cm", "foam_wet", "foam_peak_vf", "rocky", "glass_h_cm", "flow_oz_s", "sputter"]:
		st[k] = d.get(k)
	st["_gas"] = [mg._gas_c_rate, mg._gas_f_rate]
	return st

func _sheet(out: String) -> void:
	var cols := 4
	var cw := 760.0
	var ch := 470.0
	var rows: int = ceili(float(_frames.size()) / float(cols))
	var sv := SubViewport.new()
	sv.size = Vector2i(int(cw * cols), int(ch * rows))
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.12, 0.14)
	bg.size = Vector2(sv.size)
	sv.add_child(bg)
	for i in range(_frames.size()):
		var d := PourMinigame.PourDraw.new()
		d.position = Vector2((i % cols) * cw, float(floori(float(i) / float(cols))) * ch)
		d.size = Vector2(cw, ch)
		var st: Dictionary = _frames[i][1]
		for k in st:
			if k == "_gas":
				continue
			d.set(k, st[k])
		sv.add_child(d)
		if d.flowing or d.churn > 0.05:
			var g: Array = st["_gas"]
			d.prewarm(1.5, float(g[0]), float(g[1]))   # the bubbles already under way
		var lab := Label.new()
		lab.text = str(_frames[i][0])
		lab.add_theme_font_size_override("font_size", 22)
		lab.position = d.position + Vector2(10, 6)
		sv.add_child(lab)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var img: Image = sv.get_texture().get_image()
	img.resize(img.get_width() / 2, img.get_height() / 2, Image.INTERPOLATE_LANCZOS)
	img.save_png(out)
	print("saved ", out)

## The steepest tilt (deg) at which the glass still holds what's in it plus a
## small margin — a good bartender keeps the stream on the wall without spilling.
func _safe_tilt(mg) -> float:
	var need: float = mg._total_oz() + 0.6
	for deg in range(45, -1, -1):
		mg._draw.tilt_deg = float(deg)
		if mg._cap_oz * mg._draw.held_fraction() >= need:
			return float(deg)
	return 0.0
