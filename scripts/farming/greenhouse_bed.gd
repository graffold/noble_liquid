# greenhouse_bed.gd — one bed in the hop nursery's greenhouse (user 11-26).
# GreenhouseState holds the beds; this is the walk-up spot + its art.
# Empty: pick a start to plant (any tropical, any season). Growing: days to the
# crop. Ripe: harvest into your carrier (ripe, or green if the fruit allows).
# Art: a Blender-rendered cedar bed + the crop at its growth stage (NurseryArt);
# the plant sprite swaps sprout → young → growing → fruiting → ripe as the days
# pass. Without the art it falls back to the old drawn shapes.
extends ForestMenuNode

## Bed footprint (game px) — solid, so you walk round it, not through it.
const BED_SIZE := Vector2(112, 52)

var bed_i: int = 0
var _lbl_node: Label = null
var _pull_armed: bool = false   # pulling a crop up takes a second press
var _bed_spr: Sprite2D = null
var _plant_spr: Sprite2D = null
var _shown_key: String = ""

func _gs():
	return get_node_or_null("/root/GreenhouseState")

func _ready() -> void:
	prompt = "Greenhouse bed"
	zone_size = Vector2(130, 90)
	super._ready()
	var gs = _gs()
	if gs:
		gs.changed.connect(_on_changed)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed"):
		tm.day_changed.connect(func(_a = 0, _b = 0, _c = 0): _on_changed())
	_bed_spr = NurseryArt.make("bed_greenhouse", "BedArt")
	if _bed_spr:
		add_child(_bed_spr)
		_plant_spr = Sprite2D.new()
		_plant_spr.name = "PlantArt"
		add_child(_plant_spr)
	var body := StaticBody2D.new()
	body.name = "BedBody"
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = BED_SIZE
	cs.shape = rs
	body.add_child(cs)
	add_child(body)
	_lbl_node = Label.new()
	_lbl_node.add_theme_font_size_override("font_size", 10)
	_lbl_node.add_theme_color_override("font_color", Color(0.85, 0.95, 0.75))
	_lbl_node.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_lbl_node.add_theme_constant_override("outline_size", 3)
	_lbl_node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_node.size = Vector2(160, 16)
	_lbl_node.position = Vector2(-80, -52) if _bed_spr == null else Vector2(-80, 31)
	add_child(_lbl_node)
	_lbl_node.z_index = 1      # over the plants of the bed below
	_on_changed()

func _on_changed() -> void:
	queue_redraw()
	_update_art()
	var gs = _gs()
	if gs == null or _lbl_node == null:
		return
	if gs.is_empty(bed_i):
		_lbl_node.text = "Empty bed"
	elif gs.is_ripe(bed_i):
		_lbl_node.text = "%s — ripe!" % str(FruitDB.def(gs.fruit_of(bed_i)).label)
	else:
		_lbl_node.text = "%s — %d d" % [str(FruitDB.def(gs.fruit_of(bed_i)).label), gs.days_left(bed_i)]
	prompt = _lbl_node.text

func _title() -> String:
	return "Greenhouse bed %d" % (bed_i + 1)

func _subtitle() -> String:
	return "Under glass it's summer all year: tropicals AND wild fruit grow here in any season. Wild fruit that's in season outside is cheaper to start."

func _fill(body: VBoxContainer) -> void:
	var gs = _gs()
	if gs == null:
		return
	if gs.is_empty(bed_i):
		body.add_child(_lbl("Plant a start:", 13, Color(0.9, 0.85, 0.7)))
		var sc := ScrollContainer.new()
		sc.custom_minimum_size = Vector2(480, 250)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation", 4)
		sc.add_child(list)
		body.add_child(sc)
		# wild saplings you dug up in the forest go first: free + a head start
		var held: Dictionary = gs.saplings_held()
		for k in held:
			var dv: Dictionary = FruitDB.def(str(k))
			var days := FruitDB.gh_grow(str(k)) - int(round(float(FruitDB.gh_grow(str(k))) * FruitDB.SAPLING_HEAD_START))
			list.add_child(_btn("Plant your wild %s sapling (×%d)  —  free · already growing, fruit in %d d · → %s" % [
					FruitDB.sapling_name(str(k)).to_lower(), int(held[k]), days, dv.style_name], _plant_sapling.bind(str(k))))
		# then: wild fruit in season outside (cheaper now) · the tropicals · the rest of the wild fruit
		var season: int = FruitDB.now_season(get_tree())
		var in_season: Array = FruitDB.forest_keys().filter(func(k): return FruitDB.in_season_outside(k, season))
		var off_season: Array = FruitDB.forest_keys().filter(func(k): return not FruitDB.in_season_outside(k, season))
		var groups := [
			["In season outside now — starts are half price", in_season, Color(0.6, 0.95, 0.55)],
			["Tropical — only under glass", FruitDB.greenhouse_keys(), Color(0.95, 0.8, 0.45)],
			["Wild fruit, out of season — grow it here anyway (full price)", off_season, Color(0.75, 0.78, 0.7)],
		]
		for g in groups:
			if (g[1] as Array).is_empty():
				continue
			list.add_child(_lbl(str(g[0]), 12, g[2]))
			for k in g[1]:
				list.add_child(_start_btn(gs, str(k)))
		return
	var key: String = gs.fruit_of(bed_i)
	var d2: Dictionary = FruitDB.def(key)
	body.add_child(_lbl(str(d2.label), 16, d2.color))
	if gs.is_ripe(bed_i):
		var waiting: float = float(gs.bed(bed_i).get("waiting", 0.0))
		var lbs: float = waiting if waiting >= 0.5 else FruitDB.gh_yield(key)
		body.add_child(_lbl("Ripe: %.0f lb ready to pick." % lbs, 13, Color(0.75, 0.95, 0.7)))
		body.add_child(_btn("Harvest it (ripe)", _harvest.bind(false)))
		if bool(d2.get("green", false)):
			body.add_child(_btn("Harvest it green (keeps longer, ripens in the pantry)", _harvest.bind(true)))
	else:
		body.add_child(_lbl("Growing — ready in %d day%s." % [gs.days_left(bed_i), "" if gs.days_left(bed_i) == 1 else "s"], 13, Color(0.8, 0.85, 0.75)))
	body.add_child(_lbl("Makes %s at the still. %s" % [d2.style_name,
			"Crops again every %d days." % FruitDB.gh_regrow(key) if FruitDB.gh_regrow(key) > 0 else "One crop, then plant a new start."], 11, Color(0.7, 0.72, 0.65)))
	body.add_child(_btn("Really pull it up? Press again — the crop is lost" if _pull_armed else "Pull it up (empty the bed)", _pull))

func _plant(k: String) -> void:
	var gs = _gs()
	_do(gs.plant(bed_i, k), "Planted %s." % str(FruitDB.def(k).label).to_lower())

func _plant_sapling(k: String) -> void:
	_do(_gs().plant_sapling(bed_i, k), "Planted the wild %s. Safe from the frost in here." % FruitDB.sapling_name(k).to_lower())

func _harvest(green: bool) -> void:
	var gs = _gs()
	var r: Dictionary = gs.harvest(bed_i, green)
	if r.has("error"):
		_do(str(r.error), "")
	else:
		_do("", "Picked %.0f lb%s." % [float(r.taken), (" — %.0f lb still on the bed (carrier full)" % float(r.left)) if float(r.get("left", 0.0)) > 0.0 else ""])

func _pull() -> void:
	if not _pull_armed:
		_pull_armed = true
		_do("", "")
		return
	_pull_armed = false
	_gs().clear_bed(bed_i)
	_do("", "Bed cleared.")

## The sprite key for what's growing now ("" = empty bed).
func art_key() -> String:
	var gs = _gs()
	if gs == null or gs.is_empty(bed_i):
		return ""
	var regrowing: bool = int(gs.bed(bed_i).get("last", -1)) >= 0
	return NurseryArt.fruit_key(gs.fruit_of(bed_i), NurseryArt.fruit_stage(gs.growth(bed_i), gs.is_ripe(bed_i), regrowing))

func _update_art() -> void:
	if _plant_spr == null:
		return
	var key := art_key()
	if key == _shown_key:
		return
	_shown_key = key
	if key == "" or not NurseryArt.apply(_plant_spr, key):
		_plant_spr.visible = false

func _draw() -> void:
	if _bed_spr != null:
		return       # rendered art is showing
	# raised wooden bed with dark soil
	draw_rect(Rect2(-58, -30, 116, 60), Color(0.4, 0.27, 0.15))
	draw_rect(Rect2(-53, -25, 106, 50), Color(0.22, 0.15, 0.1))
	var gs = _gs()
	if gs == null or gs.is_empty(bed_i):
		return
	var d: Dictionary = FruitDB.def(gs.fruit_of(bed_i))
	var g: float = gs.growth(bed_i)
	var ripe: bool = gs.is_ripe(bed_i)
	var leaf := Color(0.2, 0.5, 0.2)
	var col: Color = d.get("color", Color.YELLOW)
	var plant := str(d.get("plant", "plant"))
	for k in 3:
		var c := Vector2(-34 + k * 34, 0)
		var s := lerpf(0.35, 1.0, g if int(gs.bed(bed_i).get("last", -1)) < 0 else 1.0)
		if plant == "tree":
			draw_circle(c, 15.0 * s, leaf)
			draw_circle(c + Vector2(-4, -4), 9.0 * s, leaf.lightened(0.12))
		elif gs.fruit_of(bed_i) == "sugarcane":
			for j in 4:
				draw_line(c + Vector2(-6 + j * 4, 18), c + Vector2(-6 + j * 4, 18 - 34 * s), Color(0.55, 0.7, 0.3), 3.0)
		else:
			for j in 6:
				draw_line(c, c + Vector2.from_angle(TAU * j / 6.0) * 14.0 * s, leaf.lightened(0.05 * j), 4.0)
		if ripe:
			for j in 4:
				draw_circle(c + Vector2.from_angle(TAU * j / 4.0 + k) * 8.0, 3.5, col)

func open_menu() -> void:
	_pull_armed = false
	super.open_menu()

## One "plant a start" button: price (with the in-season deal), crop, spirit.
func _start_btn(gs, k: String) -> Button:
	var d: Dictionary = FruitDB.def(k)
	var rg := FruitDB.gh_regrow(k)
	var crops := ("then every %d d" % rg) if rg > 0 else "one crop"
	var price: float = gs.start_price(k)
	var base := FruitDB.gh_base_price(k)
	var price_txt := ("$%d (was $%d)" % [int(price), int(base)]) if price < base else ("$%d" % int(price))
	var t := "%s  —  %s · %.0f lb in %d d, %s · → %s" % [d.label, price_txt, FruitDB.gh_yield(k), FruitDB.gh_grow(k), crops, d.style_name]
	return _btn(t, _plant.bind(k), gs.plant_block_reason(bed_i, k) != "")
