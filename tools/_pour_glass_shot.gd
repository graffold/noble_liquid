# tools/_pour_glass_shot.gd — contact sheet of the pour minigame's glass drawing
# for every standard glass (real Blender profiles via GlassProfiles), each with a
# pour of beer + head in it. Runs as a SCENE so autoloads exist:
#   godot --path . res://tools/_pour_glass_shot.tscn -- <out.png> [blown]
# "blown" = player-blown glasses instead: perfect-blow outlines, each colorant
# + roll pattern, and a sample VINYL brewery logo embossed in the glass.
extends Node

const KEYS := ["shaker_pint", "nonic_pint", "pilsner_glass", "weizen_glass", "willi_becher",
	"taster", "tulip_glass", "snifter", "teku", "dimple_mug", "stein", "goblet",
	"ipa_glass", "stout_glass", "stemmed_sour", "growler", "crowler"]
const BLOWN := [["shaker_pint", "cobalt_ore", "feather"], ["nonic_pint", "copper", "streak"],
	["tulip_glass", "gold_dust", "speckle"], ["willi_becher", "iron_ore", "feather"],
	["teku", "nickel_ore", "streak"], ["pilsner_glass", "", ""], ["snifter", "cobalt_ore", "speckle"],
	["stein", "", ""], ["goblet", "gold_dust", ""], ["ipa_glass", "copper", "speckle"],
	["stout_glass", "nickel_ore", "feather"], ["weizen_glass", "iron_ore", "streak"]]
const SRM_COL := [Color(0.95, 0.70, 0.20), Color(0.55, 0.22, 0.08), Color(0.98, 0.85, 0.35),
	Color(0.96, 0.80, 0.40), Color(0.90, 0.50, 0.12), Color(0.80, 0.42, 0.10)]

func _ready() -> void:
	var out := "user://pour_glass_shot.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var blown: bool = "blown" in args
	if "pour" in args:
		await _pour_frames(out)
		return
	if "overflow" in args:
		await _pour_frames(out, true)
		return
	if "haze" in args:
		await _haze_frames(out)
		return
	if "swirl" in args:
		await _swirl_frames(out)
		return
	if "bar" in args:
		await _bar_mock(out)
		return
	await get_tree().process_frame   # rasterize adds a SubViewport — not while _ready is busy
	var relief: Texture2D = null
	if blown:
		var raw = await LiveryLogoLibrary.rasterize(_sample_logo())
		relief = GlassRelief.make(raw)
	var keys: Array = KEYS
	if blown:
		keys = []
		for b in BLOWN:
			keys.append(b[0])
	var cols := 6
	var cw := 360.0
	var ch := 470.0
	var rows: int = ceili(float(keys.size()) / float(cols))
	var sv := SubViewport.new()
	sv.size = Vector2i(int(cw * cols), int(ch * rows))
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.12, 0.14)
	bg.size = Vector2(sv.size)
	sv.add_child(bg)
	for i in range(keys.size()):
		var key: String = keys[i]
		var d := PourMinigame.PourDraw.new()
		d.position = Vector2((i % cols) * cw, float(floori(float(i) / float(cols))) * ch)
		d.size = Vector2(cw, ch)
		d.real_key = key
		d.real_foot = GlassProfiles.foot(key)
		d.glass_h = PourMinigame.fit_glass_h(key)
		var cap: float = GlassBlowingMinigame.nominal_cap_oz(key)
		d.capacity_oz = cap
		d.liquid_oz = cap * 0.82
		d.foam_oz = cap * 0.10
		d.target_total_lo = cap * 0.90
		d.target_total_hi = cap * 1.02
		d.tilt_deg = 0.0
		d.beer_color = SRM_COL[i % SRM_COL.size()]
		d.clip_contents = true
		var label: String = "%s  (%d oz)" % [key, int(cap)]
		if blown:
			var b: Array = BLOWN[i]
			# Same draw setup as PourMinigame._apply_blown_profile for a perfect blow.
			for r in CraftingRecipeDatabase.glass_shape_recipes():
				if str(r.output) == key:
					var mw := 0.0
					for w in r.target_widths:
						mw = maxf(mw, float(w))
					d.has_foot = key == "willi_becher"   # show a blown-in heavy foot
					var sc: float = clampf(335.0 / (mw * 110.0 + 300.0 * (1.0 + PourMinigame.blown_foot_frac(key, d.has_foot))), 0.1, 0.85)
					d.donor_key = key
					d.real_key = ""
					d.real_foot = ""
					d.use_custom = true
					d.custom_widths = r.target_widths
					d.custom_heights = r.target_heights
					d.custom_max_hw = sc * 110.0
					d.glass_h = sc * 300.0
			d.colorant_color = GlassBlowingMinigame.COLORANT_COLORS.get(str(b[1]), Color(0, 0, 0, 0))
			d.pattern_style = str(b[2])
			d.pattern_seed = hash(key)
			d.beer_color = Color(0.98, 0.86, 0.45)
			d.logo_tex = relief
			d.logo_v = 0.45
			label = "%s  %s %s" % [key, str(b[1]) if str(b[1]) != "" else "clear", str(b[2])]
		sv.add_child(d)
		var lab := Label.new()
		lab.text = label
		lab.position = d.position + Vector2(8, 6)
		sv.add_child(lab)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	sv.get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()

## A logo the way a player builds one: vinyl shapes + text in the livery editor.
func _sample_logo() -> Dictionary:
	var d := LiveryDesign.new()
	d.transparent_bg = true
	var ring := LiveryDesign.new_shape("circle")
	ring["size_x"] = 0.9
	ring["size_y"] = 0.9
	ring["color"] = "c8a040ff"
	d.elements.append(ring)
	var inner := LiveryDesign.new_shape("circle")
	inner["size_x"] = 0.74
	inner["size_y"] = 0.74
	inner["color"] = "1d3b5aff"
	d.elements.append(inner)
	var hop := LiveryDesign.new_shape("hop")
	hop["v"] = 0.42
	hop["size_x"] = 0.38
	hop["size_y"] = 0.38
	hop["color"] = "6fbf4aff"
	d.elements.append(hop)
	var txt := LiveryDesign.new_text("HOPPY MOON", 20.0)
	txt["v"] = 0.74
	txt["color"] = "ffffffff"
	d.elements.append(txt)
	return d.to_dict()

## "pour" mode: moments of REAL pours — the actual minigame physics poured to a
## point, then drawn big: the film down the wall, the plunging jet + bubble cloud,
## the surge still rising after the tap shuts, and finished heads by beer + glass.
const POUR_SNAP_KEYS := ["tilt_deg", "liquid_oz", "foam_oz", "capacity_oz", "beer_color", "haze", "target_total_lo",
	"target_total_hi", "target_head_lo", "target_head_hi", "overflow_above", "glass_h", "base_hw",
	"top_hw", "bulge", "use_custom", "custom_widths", "custom_heights", "custom_max_hw", "has_foot",
	"real_key", "real_foot", "donor_key", "flowing", "churn", "foam_coarse", "anim_time", "cloud_oz",
	"cloud_fine", "cloud_depth_cm", "foam_wet", "foam_peak_vf", "rocky", "glass_h_cm", "flow_oz_s", "sputter", "drip",
	"dome", "spill", "spill_beer", "spilled_oz"]

func _pour_frames(out: String, over: bool = false) -> void:
	# [glass, technique, stop at total oz (-1 = a finished pour, 0.3 s after), style, carb, srm, haze, label]
	var frames := [
		["shaker_pint", "safe", 4.0, "American Pale Ale", 2.5, 6.0, 0.08, "tilted 45°: the stream lands high on the side, a film runs down"],
		["shaker_pint", "safe", 12.8, "American Pale Ale", 2.5, 6.0, 0.08, "straightening as it fills: short drop, thin head"],
		["shaker_pint", "upright", 2.5, "American Pale Ale", 2.5, 6.0, 0.08, "upright into an empty pint: ~2 m/s jet, splash off the floor"],
		["shaker_pint", "upright", 9.0, "American Pale Ale", 2.5, 6.0, 0.08, "upright: churn loop + bubble cloud"],
		["shaker_pint", "upright", -1.0, "American Pale Ale", 2.5, 6.0, 0.08, "upright, tap shut: the surge still rising"],
		["shaker_pint", "safe", -1.0, "American Pale Ale", 2.5, 6.0, 0.08, "tilt then straighten: perfect"],
		["weizen_glass", "safe", -1.0, "Hefeweizen", 3.6, 4.0, 0.65, "hefeweizen 3.6 vol: tall rocky head"],
		["nonic_pint", "safe", 6.0, "ESB", 1.9, 12.0, 0.06, "nonic: the film runs over the bulge"],
		["pilsner_glass", "upright", 6.0, "German Pilsner", 2.6, 3.0, 0.02, "pilsner upright: a long fall"],
		["snifter", "safe", -1.0, "Imperial Stout", 2.0, 40.0, 0.10, "imperial stout: tan head"],
	]
	if over:
		# technique "over" = upright, "over45" = held at 45°; stop = seconds poured PAST the first spill
		frames = [
			["shaker_pint", "over", 0.35, "American Pale Ale", 2.5, 6.0, 0.08, "overpoured upright: the head domes over the rim"],
			["shaker_pint", "over", 2.5, "American Pale Ale", 2.5, 6.0, 0.08, "still pouring: foam runs down the outside"],
			["shaker_pint", "over45", 1.5, "American Pale Ale", 2.5, 6.0, 0.08, "held at 45°: it pours off the low lip"],
			["weizen_glass", "over", 2.5, "Hefeweizen", 3.6, 4.0, 0.65, "hefeweizen: rocky dome"],
			["snifter", "over", 2.5, "Imperial Stout", 2.0, 40.0, 0.10, "imperial stout: tan foam over the brim"],
			["shaker_pint", "over", 12.0, "American Pale Ale", 2.5, 6.0, 0.08, "kept pouring: the head is gone, beer runs out"],
		]
	await get_tree().process_frame   # not while _ready is still adding children
	var snaps: Array = []
	for fr in frames:
		snaps.append(await _sim_pour(fr))
	var cols := 2
	var cw := 760.0    # the pour screen's real draw area
	var ch := 470.0
	var rows: int = ceili(float(frames.size()) / float(cols))
	var sv := SubViewport.new()
	sv.size = Vector2i(int(cw * cols), int(ch * rows))
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.12, 0.14)
	bg.size = Vector2(sv.size)
	sv.add_child(bg)
	for i in range(frames.size()):
		var st: Dictionary = snaps[i]
		var d := PourMinigame.PourDraw.new()
		d.position = Vector2((i % cols) * cw, float(floori(float(i) / float(cols))) * ch)
		d.size = Vector2(cw, ch)
		for k in POUR_SNAP_KEYS:
			d.set(k, st[k])
		d.clip_contents = true
		sv.add_child(d)
		var g: Array = st["_gas"]
		d.prewarm(1.2, float(g[0]), float(g[1]))   # the bubbles already under way
		var lab := Label.new()
		lab.text = "%s   [%.1f beer + %.1f head]" % [frames[i][7], float(st["liquid_oz"]), float(st["foam_oz"])]
		lab.position = d.position + Vector2(8, 6)
		sv.add_child(lab)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	sv.get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()

## Pour one glass with the real minigame to the frame's moment; return its look.
func _sim_pour(fr: Array) -> Dictionary:
	var mg = PourMinigame.new()
	add_child(mg)
	await get_tree().process_frame
	mg.start("Beer", BarPintRail._srm_to_color(float(fr[5])), 9999.0, 5,
		[{"var": fr[0], "name": fr[0], "count": 5}], float(fr[4]))
	mg.set_beer_look(float(fr[5]), float(fr[6]))
	mg.set_beer_style(str(fr[3]))
	await get_tree().process_frame
	await get_tree().process_frame
	mg.set_process(false)
	mg._armed = true
	var stop: float = float(fr[2]) if float(fr[2]) > 0.0 else (mg._tt_lo + mg._tt_hi) * 0.5
	var over: bool = str(fr[1]).begins_with("over")
	var over_t := -1.0
	var dt := 1.0 / 60.0
	Input.action_press("interact")
	for i in range(60 * 40):
		if over:
			mg._tilt_deg = 45.0 if str(fr[1]) == "over45" else 0.0
			mg._process(dt)
			if over_t < 0.0 and (mg._spilled_oz > 0.0 or mg._draw.dome > 0.0):
				over_t = 0.0
			if over_t >= 0.0:
				over_t += dt
				if over_t >= stop:
					break
			continue
		if str(fr[1]) == "upright":
			mg._tilt_deg = 0.0
		else:
			mg._tilt_deg = _safe_tilt(mg)
		mg._process(dt)
		if mg._total_oz() >= stop:
			break
	Input.action_release("interact")
	if float(fr[2]) <= 0.0:
		for i in range(18):
			mg._process(dt)
	var st := {}
	for k in POUR_SNAP_KEYS:
		st[k] = mg._draw.get(k)
	st["_gas"] = [mg._gas_c_rate, mg._gas_f_rate]
	mg.queue_free()
	await get_tree().process_frame
	return st

func _safe_tilt(mg) -> float:
	var need: float = mg._total_oz() + 0.6
	for deg in range(45, -1, -1):
		mg._draw.tilt_deg = float(deg)
		if mg._cap_oz * mg._draw.held_fraction() >= need:
			return float(deg)
	return 0.0

## "haze" mode: the same pint of different beers — filtered/clear vs hazy.
func _haze_frames(out: String) -> void:
	# [srm, turbidity, label]
	var beers := [
		[3.0, 0.02, "Pilsner — filtered, brilliant"],
		[6.0, 0.08, "Pale ale — clear"],
		[14.0, 0.04, "Amber — filtered"],
		[5.0, 0.30, "Light haze"],
		[4.5, 0.65, "Hefeweizen — hazy"],
		[5.0, 0.85, "Hazy IPA — opaque"],
	]
	var cols := 3
	var cw := 520.0
	var ch := 470.0
	var sv := SubViewport.new()
	sv.size = Vector2i(int(cw * cols), int(ch * 2))
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.12, 0.14)
	bg.size = Vector2(sv.size)
	sv.add_child(bg)
	for i in range(beers.size()):
		var b: Array = beers[i]
		var d := PourMinigame.PourDraw.new()
		d.position = Vector2((i % cols) * cw - 60.0, float(floori(float(i) / float(cols))) * ch)
		d.size = Vector2(760.0, ch)
		d.real_key = "shaker_pint"
		d.real_foot = GlassProfiles.foot("shaker_pint")
		d.glass_h = PourMinigame.fit_glass_h("shaker_pint")
		d.capacity_oz = 16.0
		d.liquid_oz = 14.4
		d.foam_oz = 1.6
		d.tilt_deg = 0.0
		d.anim_time = 2.0 + float(i)
		d.beer_color = BarPintRail._srm_to_color(float(b[0]))
		d.haze = float(b[1])
		d.target_total_lo = 99.0
		d.target_total_hi = 99.0
		sv.add_child(d)
		var lab := Label.new()
		lab.text = "%s  (SRM %d, turbidity %.2f)" % [str(b[2]), int(b[0]), float(b[1])]
		lab.position = Vector2((i % cols) * cw + 8.0, d.position.y + 6.0)
		sv.add_child(lab)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	sv.get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()

## "swirl" mode: the churn loop must stay INSIDE the glass at any tilt (blown + standard IPA
## glass, as reported), plus the overflow states: dome over the rim, spilling upright + tilted.
func _swirl_frames(out: String) -> void:
	# [glass, blown?, tilt, beer oz, foam oz, churn, dome, spill, spilled oz, label]
	var frames := [
		["ipa_glass", true, 26.0, 9.0, 1.9, 1.0, 0.0, 0.0, 0.0, "blown IPA, 26° (reported)"],
		["ipa_glass", true, 12.0, 7.0, 2.0, 1.0, 0.0, 0.0, 0.0, "blown IPA, 12° plunge"],
		["ipa_glass", true, 0.0, 5.0, 2.0, 1.0, 0.0, 0.0, 0.0, "blown IPA, upright"],
		["ipa_glass", false, 20.0, 8.0, 2.0, 1.0, 0.0, 0.0, 0.0, "IPA glass, 20°"],
		["shaker_pint", false, 0.0, 13.5, 3.0, 0.6, 0.8, 0.0, 0.0, "dome over the rim"],
		["shaker_pint", false, 0.0, 13.0, 3.6, 0.8, 1.0, 1.0, 0.6, "spilling (upright)"],
		["shaker_pint", false, 30.0, 13.0, 3.4, 0.0, 1.0, 1.0, 1.4, "spilling (tilted, low lip)"],
		["tulip_glass", false, 0.0, 12.0, 4.0, 0.8, 1.0, 1.0, 3.0, "big spill reaches the base"],
	]
	var cols := 4
	var cw := 760.0
	var ch := 470.0
	var sv := SubViewport.new()
	sv.size = Vector2i(int(cw * cols), int(ch * 2))
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.12, 0.14)
	bg.size = Vector2(sv.size)
	sv.add_child(bg)
	for i in range(frames.size()):
		var fr: Array = frames[i]
		var key: String = fr[0]
		var d := PourMinigame.PourDraw.new()
		d.position = Vector2((i % cols) * cw, float(floori(float(i) / float(cols))) * ch)
		d.size = Vector2(cw, ch)
		d.capacity_oz = GlassBlowingMinigame.nominal_cap_oz(key)
		if bool(fr[1]):
			for r in CraftingRecipeDatabase.glass_shape_recipes():
				if str(r.output) == key:
					var mw := 0.0
					for w in r.target_widths:
						mw = maxf(mw, float(w))
					var sc: float = clampf(335.0 / (mw * 110.0 + 300.0 * (1.0 + PourMinigame.blown_foot_frac(key, false))), 0.1, 0.85)
					d.use_custom = true
					d.custom_widths = r.target_widths
					d.custom_heights = r.target_heights
					d.custom_max_hw = sc * 110.0
					d.glass_h = sc * 300.0
					d.donor_key = key
		else:
			d.real_key = key
			d.real_foot = GlassProfiles.foot(key)
			d.glass_h = PourMinigame.fit_glass_h(key)
		d.tilt_deg = fr[2]
		d.liquid_oz = fr[3]
		d.foam_oz = fr[4]
		d.churn = fr[5]
		d.dome = fr[6]
		d.spill = fr[7]
		d.spilled_oz = fr[8]
		d.flowing = true
		d.haze = 0.85 if key == "ipa_glass" else 0.08
		d.beer_color = BarPintRail._srm_to_color(5.0)
		d.anim_time = 1.7 + float(i) * 0.41
		d.target_total_lo = d.capacity_oz * 0.9
		d.target_total_hi = d.capacity_oz * 1.02
		d.clip_contents = true
		sv.add_child(d)
		var lab := Label.new()
		lab.text = str(fr[9])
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
	get_tree().quit()

## "bar" mode: MOCKUP of finished pints on the bar drawn with the pour view's own look
## (PourDraw.compact): real glass, level beer + head, haze, colour dip, logo — at a big
## preview size (top) and at the bar's real in-game size (bottom).
func _bar_mock(out: String) -> void:
	# [glass, blown?, beer oz (of cap), foam oz, srm, haze, colorant, pattern]
	var pints := [
		["pilsner_glass", false, 11.4, 1.2, 3.0, 0.02, "", ""],
		["weizen_glass", false, 13.0, 2.6, 4.0, 0.65, "", ""],
		["ipa_glass", false, 13.4, 1.6, 5.0, 0.85, "", ""],
		["teku", true, 13.6, 1.4, 5.0, 0.85, "nickel_ore", "streak"],
		["stout_glass", false, 13.8, 1.3, 38.0, 0.10, "", ""],
		["snifter", false, 13.9, 1.0, 38.0, 0.10, "", ""],
		["tulip_glass", false, 13.4, 1.8, 5.0, 0.25, "", ""],
		["stein", false, 14.2, 1.4, 3.0, 0.03, "", ""],
		["shaker_pint", false, 12.0, 3.5, 4.0, 0.65, "", ""],
		["tulip_glass", true, 13.2, 1.6, 5.0, 0.25, "gold_dust", "speckle"],
	]
	var raw = await LiveryLogoLibrary.rasterize(_sample_logo())
	var relief: Texture2D = GlassRelief.make(raw)
	var sv := SubViewport.new()
	sv.size = Vector2i(1500, 620)
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	var bg := ColorRect.new()
	bg.color = Color(0.31, 0.25, 0.17)
	bg.size = Vector2(sv.size)
	sv.add_child(bg)
	var bar := ColorRect.new()          # the bar counter
	bar.color = Color(0.45, 0.32, 0.19)
	bar.position = Vector2(0, 300)
	bar.size = Vector2(1500, 40)
	sv.add_child(bar)
	for row in range(2):
		var gh: float = 150.0 if row == 0 else 30.0          # preview size / in-game bar size
		var step: float = 145.0 if row == 0 else 34.0
		var y0: float = 305.0 if row == 0 else 560.0
		for i in range(pints.size()):
			var pt: Array = pints[i]
			var key: String = pt[0]
			var d := PourMinigame.PourDraw.new()
			d.compact = true
			var scale_k: float = gh / PourMinigame.fit_glass_h(key)
			d.capacity_oz = GlassBlowingMinigame.nominal_cap_oz(key)
			if bool(pt[1]):
				for r in CraftingRecipeDatabase.glass_shape_recipes():
					if str(r.output) == key:
						var mw := 0.0
						for w in r.target_widths:
							mw = maxf(mw, float(w))
						var sc: float = clampf(335.0 / (mw * 110.0 + 300.0 * (1.0 + PourMinigame.blown_foot_frac(key, false))), 0.1, 0.85)
						d.use_custom = true
						d.custom_widths = r.target_widths
						d.custom_heights = r.target_heights
						d.custom_max_hw = sc * 110.0 * scale_k
						d.glass_h = sc * 300.0 * scale_k
						d.donor_key = key
				d.colorant_color = GlassBlowingMinigame.COLORANT_COLORS.get(str(pt[6]), Color(0, 0, 0, 0))
				d.pattern_style = str(pt[7])
				d.pattern_seed = hash(key)
				d.logo_tex = relief
			else:
				d.real_key = key
				d.real_foot = GlassProfiles.foot(key)
				d.glass_h = gh
			var cap: float = d.capacity_oz
			d.liquid_oz = float(pt[2]) / 16.0 * cap
			d.foam_oz = float(pt[3]) / 16.0 * cap
			d.beer_color = BarPintRail._srm_to_color(float(pt[4]))
			d.haze = float(pt[5])
			d.tilt_deg = 0.0
			d.anim_time = 3.0 + float(i)
			var box := Vector2(step, gh * 1.9)
			d.size = box
			d.position = Vector2(20.0 + float(i) * step, y0 - box.y)
			sv.add_child(d)
		var lab := Label.new()
		lab.text = "preview size" if row == 0 else "real bar size (current spacing)"
		lab.position = Vector2(10, 10 if row == 0 else 470)
		sv.add_child(lab)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	sv.get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()
