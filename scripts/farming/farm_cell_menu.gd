# farm_cell_menu.gd
# Popup for a single farm cell (opened by FarmGrid on E / click). Code-built,
# reads/writes FarmState. Contents follow the cell's lifecycle:
#   untilled            → Plow
#   tilled, empty       → seed picker (season crops) + Build Trellis
#   tilled, has trellis → hop variety picker → plant hops
#   growing             → Fertilize (one/cycle) + Water now
#   harvestable         → Harvest
extends CanvasLayer
class_name FarmCellMenu

var cell_index: int = 0

var _panel: PanelContainer
var _content: VBoxContainer
var _toast: Label

func _ready() -> void:
	layer = 50
	name = "FarmCellMenu"
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	_panel = PanelContainer.new()
	_panel.anchor_left = 0.5; _panel.anchor_right = 0.5
	_panel.anchor_top = 0.5;  _panel.anchor_bottom = 0.5
	_panel.offset_left = -200; _panel.offset_right = 200
	_panel.offset_top = -200;  _panel.offset_bottom = 200
	add_child(_panel)

	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 6)
	_panel.add_child(_content)
	_rebuild()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()


func _rebuild() -> void:
	for c in _content.get_children():
		c.queue_free()
	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		_close(); return
	var cell: Dictionary = fs.get_cell(cell_index)
	if cell.is_empty():
		_close(); return

	var rc: Vector2i = fs.col_row(cell_index)
	_add_title("Cell (%d, %d)" % [rc.x + 1, rc.y + 1])
	_add_label(fs.status_text(cell_index))

	match int(cell.state):
		FarmPlot.PlotState.EMPTY:
			if not cell.tilled:
				_add_action("Plow soil", func(): _do(fs.plow(cell_index), "Plowed."))
			elif cell.has_trellis:
				_build_hop_picker(fs)
				_build_amendment_picker(fs, cell)
				_add_action("Dig up trellis", func(): fs.clear(cell_index); _flash("Cleared."); _rebuild())
			else:
				_build_seed_picker(fs)
				_build_amendment_picker(fs, cell)
				_add_action("Build Trellis ($%d)" % int(FarmPlot.TRELLIS_COST),
					func(): _do(fs.build_trellis(cell_index), "Trellis built — plant hops here."))
				_add_action("Un-till", func(): fs.clear(cell_index); _flash("Reset."); _rebuild())
		FarmPlot.PlotState.PLANTED, FarmPlot.PlotState.GROWING:
			_build_care(fs, cell)
		FarmPlot.PlotState.HARVESTABLE:
			_add_action("Harvest", func():
				var amt: float = fs.harvest(cell_index)
				var oz_or_lbs: float = amt * FarmPlot.inventory_mult_for(cell.crop_type)
				_flash("Harvested %.0f %s." % [oz_or_lbs, "oz wet cones" if cell.crop_type == FarmPlot.CropType.HOPS else "lbs raw grain"])
				_rebuild())
			# Moonshine: keep some of the pick off the books (MoonshineState.off_books).
			if cell.crop_type != FarmPlot.CropType.HOPS:
				_add_action("Harvest — log the usual %d lb, skim any extra" % int(FarmPlot.yield_for(cell.crop_type)), func():
					var amt: float = fs.harvest(cell_index, "extra")
					_flash(_skim_text(amt, fs.last_skim_lbs))
					_rebuild())
				_add_action("Harvest — skim 5% off the top (risky)", func():
					var amt: float = fs.harvest(cell_index, "pct5")
					_flash(_skim_text(amt, fs.last_skim_lbs))
					_rebuild())

	_toast = Label.new()
	_toast.add_theme_font_size_override("font_size", 11)
	_toast.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_content.add_child(_toast)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(_close)
	_content.add_child(close_btn)

## "2 bags in the barn" when stocked (bought on the computer: Supplies → Farm
## Supply), else the on-the-spot price.
func _seed_price(fs, crop: int) -> String:
	var n: int = int(fs.seeds_on_hand(crop)) if fs.has_method("seeds_on_hand") else 0
	if n > 0:
		return "%d bag%s in the barn" % [n, "" if n == 1 else "s"]
	return "$%d · stock up on the computer: 🛒 Order tab" % int(FarmPlot.seed_cost_for(crop))

func _fert_price(fs, fert: int, cost: int) -> String:
	var n: int = int(fs.fert_on_hand(fert)) if fs.has_method("fert_on_hand") else 0
	if n > 0:
		return "%d bag%s in the barn" % [n, "" if n == 1 else "s"]
	return "$%d" % cost

func _build_seed_picker(fs) -> void:
	var crops: Array = fs.plantable_crops()
	if crops.is_empty():
		_add_label("Nothing can be planted this season.")
		return
	_add_label("Plant:")
	for crop in crops:
		var c: int = crop
		var label := "%s  (%s, %dd)" % [FarmPlot.crop_display_name(c), _seed_price(fs, c), FarmPlot.grow_days_for(c)]
		_add_action(label, func(): _do(fs.plant(cell_index, c), "Planted %s." % FarmPlot.crop_display_name(c)))

func _build_hop_picker(fs) -> void:
	_add_label("Plant a hop — commercial: %s · your own cultivars cost a rhizome:" % _seed_price(fs, FarmPlot.CropType.HOPS))
	# Season context: what you'll get if you plant in the CURRENT season. Skill
	# relief softens off-season penalties (see HopKnowledge.off_season_relief).
	var season: int = fs._current_season()
	var relief: float = fs._hop_skill_relief()
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(380, 220)
	_content.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	# YOUR bred cultivars first — propagated from rhizome stock, never bought.
	var nsn = get_node_or_null("/root/NurseryState")
	if nsn:
		var mine: Array = nsn.released_cultivars
		if not mine.is_empty():
			var head := Label.new()
			head.text = "—  YOUR CULTIVARS (planted with rhizomes)  —"
			head.add_theme_color_override("font_color", Color(0.88, 0.9, 0.6))
			head.add_theme_font_size_override("font_size", 12)
			list.add_child(head)
			for cv in mine:
				var cid: String = cv.id
				var cname: String = cv.display_name()
				var stock: int = nsn.rhizome_count(cid)
				var cnote: String = HopDatabase.season_planting_label(cv, season, relief)
				var cb := Button.new()
				cb.text = "%s  —  %d rhizome%s\n%s" % [cname, stock, "" if stock == 1 else "s", cnote]
				cb.disabled = stock <= 0
				if stock <= 0:
					cb.tooltip_text = "No rhizomes left. Harvest an existing %s to propagate more." % cname
				cb.pressed.connect(func(): _do(fs.plant(cell_index, FarmPlot.CropType.HOPS, cid), "Planted %s." % cname))
				list.add_child(cb)

	# Grouped by ideal season (Spring→Summer→Fall→Winter), alphabetical within.
	for group in HopDatabase.hops_grouped_by_season():
		var header := Label.new()
		header.text = "—  %s  —" % group["name"]
		header.add_theme_color_override("font_color", Color(0.7, 0.82, 0.6))
		header.add_theme_font_size_override("font_size", 12)
		list.add_child(header)
		for hop_def in group["hops"]:
			var v: String = hop_def.display_name
			var note: String = HopDatabase.season_planting_label(hop_def, season, relief)
			var b := Button.new()
			b.text = ("%s\n%s" % [v, note]) if note != "" else v
			b.pressed.connect(func(): _do(fs.plant(cell_index, FarmPlot.CropType.HOPS, v), "Planted %s hops." % v))
			list.add_child(b)

# PRE-PLANT amendments (Bulk Bloom / Premium Feed) — offered on a tilled, empty
# cell before you plant, since they're worked into the soil at seed time.
func _build_amendment_picker(fs, cell: Dictionary) -> void:
	if int(cell.get("amendment", 0)) == FarmPlot.Fertilizer.NONE:
		_add_label("Soil amendment (before planting):")
		for fert in [FarmPlot.Fertilizer.BULK_BLOOM, FarmPlot.Fertilizer.PREMIUM_FEED]:
			var f: int = fert
			var cost: int = int(FarmPlot.FERT_COST.get(fert, 0.0))
			_add_action("%s (%s) — %s" % [FarmPlot.fertilizer_name(fert), _fert_price(fs, fert, cost), _fert_blurb(fert)],
				func(): _do(fs.apply_fertilizer(cell_index, f), "Worked in %s." % FarmPlot.fertilizer_name(f)))
		# spent yeast from your own fermentor waste-outs — free, paid in buckets
		var ci = get_node_or_null("/root/CraftingInventory")
		var buckets: int = int(ci.get_count(FarmPlot.SPENT_YEAST_ITEM)) if ci else 0
		if buckets > 0:
			_add_action("Spent Yeast (1 of %d buckets) — %s" % [buckets, _fert_blurb(FarmPlot.Fertilizer.SPENT_YEAST)],
				func(): _do(fs.apply_fertilizer(cell_index, FarmPlot.Fertilizer.SPENT_YEAST), "Worked in a bucket of spent yeast."))
		else:
			_add_label("Spent Yeast — free +15% yield. Bucket it when you waste out a fermentor's yeast.")
		var guano: int = int(ci.get_count(FarmPlot.BAT_GUANO_ITEM)) if ci else 0
		if guano > 0:
			_add_action("Bat Guano (1 of %d) — %s" % [guano, _fert_blurb(FarmPlot.Fertilizer.BAT_GUANO)],
				func(): _do(fs.apply_fertilizer(cell_index, FarmPlot.Fertilizer.BAT_GUANO), "Worked in a load of bat guano."))
	else:
		_add_label("Amendment: %s (worked in)" % FarmPlot.fertilizer_name(int(cell.get("amendment", 0))))

# GROW-TIME care — Quick-Grow (added while growing) + water. The pre-plant
# amendment is shown read-only.
func _build_care(fs, cell: Dictionary) -> void:
	if int(cell.get("amendment", 0)) != FarmPlot.Fertilizer.NONE:
		_add_label("Amendment: %s" % FarmPlot.fertilizer_name(int(cell.get("amendment", 0))))
	if int(cell.get("grow_fert", 0)) == FarmPlot.Fertilizer.NONE:
		var cost: int = int(FarmPlot.FERT_COST.get(FarmPlot.Fertilizer.QUICK_GROW, 0.0))
		_add_action("Quick-Grow (%s) — %s" % [_fert_price(fs, FarmPlot.Fertilizer.QUICK_GROW, cost), _fert_blurb(FarmPlot.Fertilizer.QUICK_GROW)],
			func(): _do(fs.apply_fertilizer(cell_index, FarmPlot.Fertilizer.QUICK_GROW), "Applied Quick-Grow."))
	else:
		_add_label("Fertilizer: %s" % FarmPlot.fertilizer_name(int(cell.get("grow_fert", 0))))
	_add_action("Water now", func(): fs.water(cell_index); _flash("Watered."); _rebuild())

func _fert_blurb(fert: int) -> String:
	match fert:
		FarmPlot.Fertilizer.QUICK_GROW:   return "-25% grow time"
		FarmPlot.Fertilizer.BULK_BLOOM:   return "+30% yield"
		FarmPlot.Fertilizer.PREMIUM_FEED: return "+1 quality"
		FarmPlot.Fertilizer.SPENT_YEAST:  return "+15% yield, free"
		FarmPlot.Fertilizer.BAT_GUANO:    return "+35% yield, from the cave"
		_:                                return ""


# ─── Helpers ─────────────────────────────────────────────────────────────────
func _do(ok: bool, success_msg: String) -> void:
	_flash(success_msg if ok else "Can't do that (cost / season / state).")
	_rebuild()

func _add_title(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 18)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(l)

func _add_label(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(380, 0)
	_content.add_child(l)

func _add_action(text: String, on_press: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(on_press)
	_content.add_child(b)

func _flash(msg: String) -> void:
	if _toast:
		_toast.text = msg

func _close() -> void:
	queue_free()

## "Logged 85 lbs · 5 lbs off the books" (or "nothing extra to skim").
static func _skim_text(logged: float, skimmed: float) -> String:
	if skimmed <= 0.0:
		return "Harvested %.0f lbs — nothing extra to skim this time." % logged
	return "Logged %.0f lbs · %.0f lbs kept off the books." % [logged, skimmed]
