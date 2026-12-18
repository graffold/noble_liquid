# farm_plot_menu.gd
# The popup shown when the player presses E (or clicks) a farm plot. Built
# entirely in code (no .tscn). Reads/writes the FarmState autoload. Contents
# depend on the plot's state:
#   EMPTY / FALLOW   → seed picker (season-legal crops) + Build Trellis
#   PLANTED/GROWING  → status + Fertilize (one per cycle) + Water Now
#   HARVESTABLE      → Harvest
extends CanvasLayer
class_name FarmPlotMenu

var plot_index: int = 0

var _panel: PanelContainer
var _content: VBoxContainer
var _toast: Label

func _ready() -> void:
	layer = 50
	name = "FarmPlotMenu"

	# Click-blocking dim background.
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	_panel = PanelContainer.new()
	_panel.anchor_left = 0.5; _panel.anchor_right = 0.5
	_panel.anchor_top = 0.5;  _panel.anchor_bottom = 0.5
	_panel.offset_left = -190; _panel.offset_right = 190
	_panel.offset_top = -170;  _panel.offset_bottom = 170
	add_child(_panel)

	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 8)
	_panel.add_child(_content)

	_rebuild()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()


# ─── Build content for the current state ─────────────────────────────────────
func _rebuild() -> void:
	for c in _content.get_children():
		c.queue_free()

	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		_close()
		return
	var p: Dictionary = fs.get_plot(plot_index)
	if p.is_empty():
		_close()
		return

	_add_title("Plot %d" % (plot_index + 1))
	_add_label(fs.status_text(plot_index))

	match int(p.state):
		FarmPlot.PlotState.EMPTY, FarmPlot.PlotState.FALLOW:
			_build_plant_section(fs, p)
		FarmPlot.PlotState.PLANTED, FarmPlot.PlotState.GROWING:
			_build_care_section(fs, p)
		FarmPlot.PlotState.HARVESTABLE:
			_add_action("Harvest %s" % FarmPlot.crop_display_name(p.crop_type), func():
				var amt: float = fs.harvest(plot_index)
				_flash("Harvested %.0f %s!" % [amt * FarmPlot.inventory_mult_for(p.crop_type), _unit(p.crop_type)])
				_rebuild())
			if p.crop_type != FarmPlot.CropType.HOPS:
				_add_action("Harvest — log the usual %d lb, skim any extra" % int(FarmPlot.yield_for(p.crop_type)), func():
					var amt: float = fs.harvest(plot_index, "extra")
					_flash(FarmCellMenu._skim_text(amt, fs.last_skim_lbs))
					_rebuild())
				_add_action("Harvest — skim 5% off the top (risky)", func():
					var amt: float = fs.harvest(plot_index, "pct5")
					_flash(FarmCellMenu._skim_text(amt, fs.last_skim_lbs))
					_rebuild())

	_toast = Label.new()
	_toast.add_theme_font_size_override("font_size", 11)
	_toast.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_content.add_child(_toast)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(_close)
	_content.add_child(close_btn)

func _build_plant_section(fs, p: Dictionary) -> void:
	if fs.can_build_trellis(plot_index):
		_add_action("Build Trellis ($%d)" % int(FarmPlot.TRELLIS_COST), func():
			if fs.build_trellis(plot_index):
				_flash("Trellis built — this plot now grows hops.")
			else:
				_flash("Can't afford the trellis.")
			_rebuild())

	var crops: Array = fs.plantable_crops(plot_index)
	if crops.is_empty():
		_add_label("Nothing can be planted here this season.")
		return
	for crop in crops:
		var info := FarmPlot.crop_info(crop)
		var grow_txt := "%dd" % FarmPlot.grow_days_for(crop)
		var label := "Plant %s  ($%d, %s)" % [info.get("name", "?"), int(FarmPlot.seed_cost_for(crop)), grow_txt]
		var c: int = crop
		_add_action(label, func():
			if fs.plant(plot_index, c):
				_flash("Planted %s." % FarmPlot.crop_display_name(c))
			else:
				_flash("Can't plant that (cost or season).")
			_rebuild())

func _build_care_section(fs, p: Dictionary) -> void:
	if int(p.fertilizer) == FarmPlot.Fertilizer.NONE:
		_add_label("Fertilize (one per cycle):")
		for fert in [FarmPlot.Fertilizer.QUICK_GROW, FarmPlot.Fertilizer.BULK_BLOOM, FarmPlot.Fertilizer.PREMIUM_FEED]:
			var f: int = fert
			var cost: int = int(FarmPlot.FERT_COST.get(fert, 0.0))
			_add_action("%s ($%d) — %s" % [FarmPlot.fertilizer_name(fert), cost, _fert_blurb(fert)], func():
				if fs.apply_fertilizer(plot_index, f):
					_flash("Applied %s." % FarmPlot.fertilizer_name(f))
				else:
					_flash("Can't apply (cost or already fertilized).")
				_rebuild())
	else:
		_add_label("Fertilizer: %s" % FarmPlot.fertilizer_name(p.fertilizer))

	_add_action("Water now", func():
		fs.water(plot_index)
		_flash("Watered.")
		_rebuild())

func _fert_blurb(fert: int) -> String:
	match fert:
		FarmPlot.Fertilizer.QUICK_GROW:   return "-25% grow time"
		FarmPlot.Fertilizer.BULK_BLOOM:   return "+30% yield"
		FarmPlot.Fertilizer.PREMIUM_FEED: return "+1 quality"
		_:                                return ""

func _unit(crop: int) -> String:
	return "oz" if crop == FarmPlot.CropType.HOPS else "lbs"


# ─── Small UI helpers ────────────────────────────────────────────────────────
func _add_title(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 20)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(l)

func _add_label(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(360, 0)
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
