# recipe_creation.gd
# ─────────────────────────────────────────────────────────────────────────────
# The Recipe Creation page — TWO MODES.
#
# EASY MODE
#   1. Pick a Beer Style → everything auto-fills to the middle of spec.
#   2. Player tweaks bitterness % and picks hop varieties.
#   3. Yeast is auto-selected for the style family.
#   4. Sliders are clamped so the recipe can't leave the style's ABV/SRM range.
#
# ADVANCED MODE
#   Full control: grain slider, water slider, base malt, specialty malts,
#   individual hop additions with boil times, dry hops, manual yeast pick.
#   Pop-up tips + SRM color box + style warnings are present.
#
# Attach to the root node of recipe_creation.tscn (a CanvasLayer).
# UI is built entirely in code.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer

signal recipe_saved(recipe: Dictionary)
signal closed

# ─── Brewhouse context ──────────────────────────────────────────────────────
var brewhouse_size_bbl: int = 5
var mill_type: String = "2-roller"

# ─── Mode ───────────────────────────────────────────────────────────────────
enum Mode { NONE, EASY, ADVANCED, SELTZER }
var current_mode: int = Mode.NONE

# ─── Currently selected style spec ──────────────────────────────────────────
var style_abv_min: float = 0.0
var style_abv_max: float = 0.0
var style_ibu_min: int = 0
var style_ibu_max: int = 0
var style_srm_min: int = 0
var style_srm_max: int = 0

# ─── Shared UI refs ─────────────────────────────────────────────────────────
var mode_picker_panel: Control
var recipe_panel: Control     # the actual recipe form (either mode)
var scroll: ScrollContainer
var root_vbox: VBoxContainer
var name_edit: LineEdit
var style_dropdown: OptionButton

var est_srm_label: Label
var srm_color_rect: ColorRect
var flavor_chart: FlavorRadarChart   # live "what will it taste like" spider chart
## The last resolved target profile (+ its structural inputs), cached whenever
## the chart refreshes so it can be saved with the recipe — the batch, tank
## reads, kegs, and taps all read it back to show the flavor chart downstream.
var _last_flavor_profile: FlavorProfile = null
var _last_flavor_ibu: float = -1.0
var _last_flavor_body: float = -1.0
var est_abv_label: Label
var est_volume_label: Label
var est_hop_load_label: Label
var style_warning_label: Label

var save_button: Button
var close_button: Button

## Guards against a recipe being saved more than once from the same page (e.g.
## the player clicking Save repeatedly), which used to add duplicate copies.
var _has_saved: bool = false

## Shared color picker — shown in both Easy and Advanced modes right below the
## recipe name. The chosen color travels with the beer: keg body, tap handle,
## cases/6-packs, and the small swatch next to the beer name in all UIs.
var label_color_picker: ColorSwatchButton

## Warning bar shown below the color row when the chosen color is too similar
## to an existing recipe's label color. Player can dismiss it to keep the color.
var _color_warning_bar: HBoxContainer
var _color_warning_label: Label
## Set to true when the player explicitly dismisses a color clash warning.
## Prevents the warning from re-appearing until the color changes again.
var _color_warning_dismissed: bool = false
## How close two colors need to be (0–1 RGB distance) to trigger the warning.
const COLOR_CLASH_THRESHOLD: float = 0.22

# ─── Easy-mode specific refs ────────────────────────────────────────────────
var easy_body_label: Label      # shows the auto-calculated grain/water
var easy_ibu_slider: HSlider
var easy_ibu_pct_label: Label
var easy_ibu_value_label: Label
var easy_hop_container: VBoxContainer
var easy_hop_rows: Array = []
var easy_dry_hop_container: VBoxContainer
var easy_dry_hop_rows: Array = []
var easy_yeast_label: Label
var easy_enzyme_checks: Dictionary = {}  # enzyme id -> CheckBox
var easy_base_malt_dropdown: OptionButton
var easy_clone_specialties: Array = []   # populated from StyleCloneDatabase
var easy_specialty_label: Label          # shows auto-filled specialty malts

# ─── Advanced-mode specific refs ────────────────────────────────────────────
var adv_enzyme_checks: Dictionary = {}   # enzyme id -> CheckBox
var abv_hint_label: Label
var ibu_hint_label: Label
var srm_hint_label: Label
var yeast_hint_label: Label
var water_hint_label: Label      # best brewing water for the style (WaterState)
var easy_water_label: Label

var grain_slider: HSlider
var grain_value_label: Label
var grain_range_label: Label
var grain_tip: Label

var water_slider: HSlider
var water_value_label: Label
var water_range_label: Label
var water_tip: Label

var base_malt_dropdown: OptionButton
var base_malt_slider: HSlider
var base_malt_pct_label: Label

var specialty_container: VBoxContainer
var specialty_rows: Array = []

var ibu_pct_slider: HSlider
var ibu_pct_label: Label
var ibu_value_label: Label
var hop_addition_container: VBoxContainer
var hop_additions: Array = []

var dry_hop_container: VBoxContainer
var dry_hop_rows: Array = []

var yeast_dropdown: OptionButton
var yeast_sub_hint_label: Label

# ─── Sticky estimates bar (Advanced) ────────────────────────────────────────
var adv_estimates_bar: PanelContainer
var _adv_hud_present: bool = false
var _prev_est_srm: String = ""
var _prev_est_abv: String = ""
var _prev_est_vol: String = ""
var _prev_est_ibu: String = ""

# Boil-time constants
const STEP_BITTER:    int = 60
const STEP_LATE:      int = 10
const STEP_WHIRLPOOL: int = 0
const GALS_PER_BBL: float = 31.0


# ─── Pending recipe load (set before _ready via load_recipe) ────────────────
var _pending_recipe: Dictionary = {}

# ─── Changes that came from FEST notes (RecipeAdvice) ───────────────────────
var easy_abv_pct: float = 50.0       # Easy Mode aims here in the style's ABV range
var _mash_temp_f: float = -1.0       # −1 = the usual mash for the style
var _notes_box: VBoxContainer
var _notes: Array = []               # what judges and drinkers said about this beer
var _tried: Dictionary = {}          # fix → the change made

# =============================================================================
#  READY
# =============================================================================
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	if not _pending_recipe.is_empty():
		_open_from_saved_recipe(_pending_recipe)
	else:
		_build_mode_picker()
	MenuStack.focus_first_control(self)

## BrewMilling AND BrewMash Efficiency skill trees: less malt needed for the
## same result — both are "less malt used," so both feed the same small bump
## to the mill's own extraction-efficiency number (the value this file
## already uses to look up grain efficiency): Milling grinds it finer,
## Mash converts more of the starch it gets, same end result either way.
func _effective_mill_eff(mill_type: String) -> float:
	var base: float = BrewhouseSpec.mill_efficiency(mill_type)
	var eff_pct: float = SkillTreeDatabase.max_effect("BrewMilling", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
	eff_pct += SkillTreeDatabase.max_effect("BrewMash", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
	if eff_pct <= 0.0:
		return base
	return clampf(base + 0.20 * (eff_pct / 100.0), 0.0, 0.95)

func set_brewhouse(size_bbl: int, mill: String = "2-roller") -> void:
	brewhouse_size_bbl = size_bbl
	mill_type = mill
	if is_inside_tree() and current_mode == Mode.ADVANCED:
		_refresh_grain_range()
		_recalculate_advanced()


## Call this BEFORE adding the node to the tree to open a saved recipe for editing.
## The mode picker will be skipped and the recipe's fields will be pre-populated.
func load_recipe(recipe: Dictionary) -> void:
	# Apply brewhouse context from the saved recipe
	brewhouse_size_bbl = int(recipe.get("brewhouse_size", brewhouse_size_bbl))
	mill_type = str(recipe.get("mill_type", mill_type))
	_pending_recipe = recipe


## Internal: builds the correct mode UI and populates it from saved data.
func _open_from_saved_recipe(r: Dictionary) -> void:
	var mode_str = str(r.get("mode", "easy"))
	if mode_str == "seltzer":
		current_mode = Mode.SELTZER
		_build_seltzer_ui(r)
	elif mode_str == "advanced":
		current_mode = Mode.ADVANCED
		_build_advanced_ui()
		_load_advanced_recipe(r)
		_find_notes()
	else:
		current_mode = Mode.EASY
		_build_easy_ui()
		_load_easy_recipe(r)
		_find_notes()


## Populate the Easy-mode UI from a saved recipe dictionary.
func _load_easy_recipe(r: Dictionary) -> void:
	_load_plan_checks(r)
	# Recipe name
	if name_edit: name_edit.text = str(r.get("name", "My New Brew"))
	# Label color
	if label_color_picker and r.has("label_color"):
		var c := Color(str(r["label_color"]))
		label_color_picker.color = c
		_check_color_similarity(c)

	# Style — find and select the matching style
	var saved_style = str(r.get("style", ""))
	if style_dropdown and saved_style != "":
		for i in range(style_dropdown.item_count):
			if style_dropdown.get_item_text(i) == saved_style:
				style_dropdown.select(i)
				_on_easy_style_selected(i)
				break

	# Malts, strength and mash can differ from the style's usual ones (FEST notes)
	if r.get("specialty_malts") is Array:
		easy_clone_specialties = (r["specialty_malts"] as Array).duplicate(true)
		_show_easy_specialties()
	easy_abv_pct = float(r.get("abv_pct", 50.0))
	_mash_temp_f = float(r.get("mash_temp_f", -1.0))

	# Base malt
	var saved_base = str(r.get("base_malt", ""))
	if easy_base_malt_dropdown and saved_base != "":
		for i in range(easy_base_malt_dropdown.item_count):
			if easy_base_malt_dropdown.get_item_text(i) == saved_base:
				easy_base_malt_dropdown.select(i)
				break

	# IBU slider
	if easy_ibu_slider:
		easy_ibu_slider.value = float(r.get("ibu_pct", 50.0))

	# Hop rows — clear the style defaults and rebuild from saved data
	var saved_hops: Array = r.get("hop_additions", [])
	if saved_hops.size() > 0:
		# Easy mode stores hops as [{boil_min, ibu, rows: [{hop, weight}]}]
		var first_addition = saved_hops[0]
		var hop_rows_data: Array = first_addition.get("rows", [])
		# Clear existing hop rows
		for row in easy_hop_rows:
			if is_instance_valid(row.get("outer", null)):
				row["outer"].queue_free()
		easy_hop_rows.clear()
		# Rebuild from saved
		for h in hop_rows_data:
			var hop_name = str(h.get("hop", ""))
			if hop_name != "":
				_add_easy_hop_row_with_hop(hop_name)
			else:
				_add_easy_hop_row()

	# Dry hops
	var saved_dry: Array = r.get("dry_hops", [])
	for row in easy_dry_hop_rows:
		if is_instance_valid(row.get("hbox", null)):
			row["hbox"].queue_free()
	easy_dry_hop_rows.clear()
	for d in saved_dry:
		var hop_name = str(d.get("hop", ""))
		if hop_name != "":
			_add_easy_dry_hop_row_with_hop(hop_name)
			# Set the lbs amount on the last added row
			if easy_dry_hop_rows.size() > 0:
				var last_row = easy_dry_hop_rows[easy_dry_hop_rows.size() - 1]
				if last_row.has("lb_spin"):
					last_row["lb_spin"].value = float(d.get("lbs", 1.0))

	_recalculate_easy()


## Populate the Advanced-mode UI from a saved recipe dictionary.
func _load_advanced_recipe(r: Dictionary) -> void:
	_load_plan_checks(r)
	# Recipe name
	if name_edit: name_edit.text = str(r.get("name", "My New Brew"))
	# Label color
	if label_color_picker and r.has("label_color"):
		var c := Color(str(r["label_color"]))
		label_color_picker.color = c
		_check_color_similarity(c)

	# Style
	var saved_style = str(r.get("style", ""))
	if style_dropdown and saved_style != "":
		for i in range(style_dropdown.item_count):
			if style_dropdown.get_item_text(i) == saved_style:
				style_dropdown.select(i)
				_on_adv_style_selected(i)
				break

	# Grain + water sliders
	_refresh_grain_range()
	if grain_slider:
		grain_slider.value = float(r.get("grain_total_lbs", grain_slider.value))
	if water_slider:
		water_slider.value = float(r.get("water_bbl", float(brewhouse_size_bbl)))

	# Base malt
	var saved_base = str(r.get("base_malt", ""))
	if base_malt_dropdown and saved_base != "":
		for i in range(base_malt_dropdown.item_count):
			if base_malt_dropdown.get_item_text(i) == saved_base:
				base_malt_dropdown.select(i)
				break
	if base_malt_slider:
		base_malt_slider.value = float(r.get("base_malt_pct", 90.0))

	# Specialty malts — clear defaults, add from saved data
	for row in specialty_rows:
		if is_instance_valid(row.get("hbox", null)):
			row["hbox"].queue_free()
	specialty_rows.clear()
	var saved_specialties: Array = r.get("specialty_malts", [])
	for s in saved_specialties:
		_add_adv_specialty_row()
		var last = specialty_rows[specialty_rows.size() - 1]
		# Select the right grain in the dropdown
		var spec_name = str(s.get("name", ""))
		for i in range(last["dropdown"].item_count):
			var item_text = last["dropdown"].get_item_text(i)
			if item_text.find(spec_name) >= 0:
				last["dropdown"].select(i)
				break
		last["slider"].value = float(s.get("pct", 5.0))

	# Hop additions — clear defaults and rebuild from saved data
	for addition in hop_additions:
		if is_instance_valid(addition.get("panel", null)):
			addition["panel"].queue_free()
	hop_additions.clear()
	var saved_hop_additions: Array = r.get("hop_additions", [])
	for ha in saved_hop_additions:
		var boil_min: int = int(ha.get("boil_min", 60))
		var addition_name: String = "Custom"
		if boil_min == STEP_BITTER: addition_name = "Bitter"
		elif boil_min == STEP_LATE: addition_name = "Late"
		elif boil_min == STEP_WHIRLPOOL: addition_name = "Whirlpool"
		_add_adv_hop_addition(addition_name, boil_min)
		var last_addition = hop_additions[hop_additions.size() - 1]
		# Set IBU share
		last_addition["share_spin"].value = float(ha.get("ibu_share", last_addition["share_spin"].value))
		# Populate hop rows
		var saved_rows: Array = ha.get("rows", [])
		# Remove the default blank hop row that _add_adv_hop_addition creates
		if last_addition["hop_rows"].size() > 0 and saved_rows.size() > 0:
			var default_row = last_addition["hop_rows"][0]
			if is_instance_valid(default_row.get("hbox", null)):
				default_row["hbox"].queue_free()
			last_addition["hop_rows"].clear()
		for hr in saved_rows:
			_add_adv_hop_row(last_addition)
			var last_hr = last_addition["hop_rows"][last_addition["hop_rows"].size() - 1]
			var hop_name = str(hr.get("hop", ""))
			for i in range(last_hr["dropdown"].item_count):
				if last_hr["dropdown"].get_item_text(i) == hop_name:
					last_hr["dropdown"].select(i)
					break
			last_hr["share_slider"].value = float(hr.get("share", 100.0))

	# Dry hops
	for row in dry_hop_rows:
		if is_instance_valid(row.get("hbox", null)):
			row["hbox"].queue_free()
	dry_hop_rows.clear()
	var saved_dry: Array = r.get("dry_hops", [])
	for d in saved_dry:
		_add_adv_dry_hop_row()
		var last = dry_hop_rows[dry_hop_rows.size() - 1]
		var hop_name = str(d.get("hop", ""))
		for i in range(last["dropdown"].item_count):
			if last["dropdown"].get_item_text(i) == hop_name:
				last["dropdown"].select(i)
				break
		last["lb_spin"].value = float(d.get("lbs", 1.0))

	# Yeast
	var saved_yeast = str(r.get("yeast", ""))
	if yeast_dropdown and saved_yeast != "":
		for i in range(yeast_dropdown.item_count):
			if yeast_dropdown.get_item_text(i) == saved_yeast:
				yeast_dropdown.select(i)
				break

	# IBU slider
	if ibu_pct_slider:
		ibu_pct_slider.value = float(r.get("ibu_pct", 50.0))
	_mash_temp_f = float(r.get("mash_temp_f", -1.0))

	_recalculate_advanced()


# =============================================================================
#  MODE PICKER
# =============================================================================
func _build_mode_picker() -> void:
	# Full-screen dimmed background
	var bg := ColorRect.new()
	bg.color = Color(0.1, 0.08, 0.06, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	mode_picker_panel = Control.new()
	mode_picker_panel.anchor_right = 1.0
	mode_picker_panel.anchor_bottom = 1.0
	add_child(mode_picker_panel)

	var frame := PanelContainer.new()
	frame.anchor_left = 0.5; frame.anchor_top = 0.5
	frame.anchor_right = 0.5; frame.anchor_bottom = 0.5
	frame.offset_left = -260; frame.offset_top = -250
	frame.offset_right = 260;  frame.offset_bottom = 250
	mode_picker_panel.add_child(frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	frame.add_child(vbox)

	var title := Label.new()
	title.text = "RECIPE CREATION"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.85, 0.7, 0.4))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Choose how you'd like to build your recipe:"
	subtitle.add_theme_color_override("font_color", Color(0.8, 0.75, 0.55))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	# ── Easy Mode button ──
	var easy_btn := Button.new()
	easy_btn.text = "Easy Mode"
	easy_btn.custom_minimum_size = Vector2(400, 50)
	easy_btn.pressed.connect(_start_easy_mode)
	vbox.add_child(easy_btn)

	var easy_desc := Label.new()
	easy_desc.text = "Pick a beer style and get a ready-to-go starting recipe.\nTweak hops and bitterness, everything else is handled for you."
	easy_desc.add_theme_color_override("font_color", Color(0.65, 0.6, 0.5))
	easy_desc.add_theme_font_size_override("font_size", 12)
	easy_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(easy_desc)

	# ── Advanced Mode button ──
	var adv_btn := Button.new()
	adv_btn.text = "Advanced Mode"
	adv_btn.custom_minimum_size = Vector2(400, 50)
	adv_btn.pressed.connect(_start_advanced_mode)
	vbox.add_child(adv_btn)

	var adv_desc := Label.new()
	adv_desc.text = "Full control over grain, water, malt bill, hop additions,\nboil times, dry hops, and yeast. For experienced brewers."
	adv_desc.add_theme_color_override("font_color", Color(0.65, 0.6, 0.5))
	adv_desc.add_theme_font_size_override("font_size", 12)
	adv_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(adv_desc)

	# ── Hard Seltzer button ──
	var seltzer_btn := Button.new()
	seltzer_btn.text = "Hard Seltzer"
	seltzer_btn.custom_minimum_size = Vector2(400, 50)
	seltzer_btn.pressed.connect(func():
		current_mode = Mode.SELTZER
		mode_picker_panel.queue_free()
		_build_seltzer_ui()
	)
	vbox.add_child(seltzer_btn)

	var seltzer_desc := Label.new()
	seltzer_desc.text = "Sugar, water and yeast: no malt, no hops, a short brew day.\nFlavor it cold with real fruit, flavorings, or your own creation."
	seltzer_desc.add_theme_color_override("font_color", Color(0.65, 0.6, 0.5))
	seltzer_desc.add_theme_font_size_override("font_size", 12)
	seltzer_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(seltzer_desc)

	# ── Cancel button ──
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(160, 36)
	cancel_btn.pressed.connect(_on_close_pressed)
	vbox.add_child(cancel_btn)

func _start_easy_mode() -> void:
	current_mode = Mode.EASY
	mode_picker_panel.queue_free()
	_build_easy_ui()

func _start_advanced_mode() -> void:
	current_mode = Mode.ADVANCED
	mode_picker_panel.queue_free()
	_build_advanced_ui()


# =============================================================================
#  SHARED HELPERS
# =============================================================================
func _label(text: String, min_w: float = 0.0) -> Label:
	var l := Label.new()
	l.text = text
	if min_w > 0.0:
		l.custom_minimum_size = Vector2(min_w, 0)
	return l

func _section_header(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", Color(0.85, 0.7, 0.4))
	return l

func _make_tip_label(tip_text: String) -> Label:
	var tip := Label.new()
	tip.text = tip_text
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(600, 0)
	tip.add_theme_color_override("font_color", Color(1.0, 0.95, 0.6))
	tip.add_theme_font_size_override("font_size", 13)
	tip.visible = false
	return tip

## Builds the "Brand Color" row and attaches it to parent.
## Single compact row: label + color button + tiny hint.
## This one color is the beer's brand color — used on tap handles, kegs & cases.
## A second row appears beneath it only when a color clash is detected.
## Sets label_color_picker so save functions can read it.
# ── What this beer is for: a bottle release, the coolship, both or neither ─────
const BIG_ABV := 7.5
var release_check: CheckBox = null
var coolship_check: CheckBox = null
var _plan_note: Label = null

func _build_plan_checks(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("Special Plans (optional)"))
	release_check = CheckBox.new()
	release_check.text = "Bottle release: sell it at the table, to a line of fans"
	parent.add_child(release_check)
	coolship_check = CheckBox.new()
	coolship_check.text = "Coolship: real sour beer, cooled overnight in the open air"
	parent.add_child(coolship_check)
	_plan_note = Label.new()
	_plan_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_plan_note.custom_minimum_size = Vector2(700, 0)
	_plan_note.add_theme_color_override("font_color", Color(1.0, 0.75, 0.30))
	parent.add_child(_plan_note)
	for cb: CheckBox in [release_check, coolship_check]:
		cb.toggled.connect(func(_on): _refresh_plan_note())
	_refresh_plan_note()

func _refresh_plan_note() -> void:
	if _plan_note == null or style_dropdown == null or style_dropdown.selected < 0:
		return
	_plan_note.text = plan_note(style_dropdown.get_item_text(style_dropdown.selected),
			est_abv_label.text.to_float() if est_abv_label else 0.0, release_check.button_pressed, coolship_check.button_pressed)
	_plan_note.visible = _plan_note.text != ""

## A friendly word about the plans they ticked. Never stops anyone.
static func plan_note(style: String, abv: float, release: bool, coolship: bool) -> String:
	var fam := StyleSimilarity.family_of(style)
	var out: Array = []
	if release and not coolship and abv < BIG_ABV and fam not in ["strong", "sour"]:
		out.append("People usually line up for big, rare beers: imperial stouts, barleywines, real sours. A %.1f%% %s may draw a smaller crowd. But you do you!" % [abv, style])
	if coolship:
		if fam != "sour":
			out.append("A coolship makes any beer go sour and wild. A sour %s would be a first, but you do you!" % style)
		out.append("On brew day, run the kettle hose to the Outside Transfer Panel instead of a fermentor. The hot wort goes to the coolship in the Sour Warehouse.")
	return "\n".join(PackedStringArray(out))

func _load_plan_checks(r: Dictionary) -> void:
	release_check.button_pressed = bool(r.get("bottle_release", false))
	coolship_check.button_pressed = bool(r.get("coolship", false))

func _apply_plan_flags(recipe: Dictionary) -> void:
	recipe["bottle_release"] = release_check.button_pressed
	recipe["coolship"] = coolship_check.button_pressed


func _build_label_color_row(parent: VBoxContainer) -> void:
	# ── Picker row ────────────────────────────────────────────────────────────
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	row.add_child(_label("Brand Color:", 140))

	label_color_picker = ColorSwatchButton.new()
	label_color_picker.dialog_title = "Brand Colour"
	label_color_picker.color = Color(0.83, 0.66, 0.20)
	label_color_picker.custom_minimum_size = Vector2(64, 28)
	row.add_child(label_color_picker)
	# Share the brewery's saved color palette + eyedropper, so the brand color
	# can reuse the same colors as the brewery logo (and vice-versa).

	var hint := Label.new()
	hint.text = "Tap handles, kegs & cases — shares your saved brewery colors"
	hint.add_theme_color_override("font_color", Color(0.55, 0.50, 0.42))
	hint.add_theme_font_size_override("font_size", 11)
	row.add_child(hint)

	# ── Color clash warning bar (hidden until needed) ─────────────────────────
	_color_warning_bar = HBoxContainer.new()
	_color_warning_bar.add_theme_constant_override("separation", 8)
	_color_warning_bar.visible = false
	parent.add_child(_color_warning_bar)

	var warn_icon := Label.new()
	warn_icon.text = "⚠"
	warn_icon.add_theme_color_override("font_color", Color(1.0, 0.70, 0.15))
	warn_icon.add_theme_font_size_override("font_size", 14)
	_color_warning_bar.add_child(warn_icon)

	_color_warning_label = Label.new()
	_color_warning_label.text = ""
	_color_warning_label.add_theme_color_override("font_color", Color(1.0, 0.75, 0.30))
	_color_warning_label.add_theme_font_size_override("font_size", 12)
	_color_warning_bar.add_child(_color_warning_label)

	var keep_btn := Button.new()
	keep_btn.text = "Keep it"
	keep_btn.custom_minimum_size = Vector2(72, 24)
	keep_btn.add_theme_font_size_override("font_size", 11)
	keep_btn.pressed.connect(func():
		_color_warning_dismissed = true
		_color_warning_bar.visible = false
	)
	_color_warning_bar.add_child(keep_btn)

	# ── Signals ───────────────────────────────────────────────────────────────
	label_color_picker.color_changed.connect(func(c: Color):
		_color_warning_dismissed = false   # new color — re-enable checking
		_check_color_similarity(c)
	)

## Checks all saved recipes for a label color too close to `chosen`.
## Shows the warning bar if a clash is found; hides it otherwise.
func _check_color_similarity(chosen: Color) -> void:
	if _color_warning_dismissed or _color_warning_bar == null:
		return

	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null:
		return

	# Get the name of the recipe currently being edited so we don't warn against itself
	var current_name := name_edit.text.strip_edges() if name_edit else ""

	var clash_name := ""
	for recipe in lib.get_all_recipes():
		var r_name := str(recipe.get("name", ""))
		if r_name == current_name:
			continue   # skip self when editing an existing recipe
		var hex := str(recipe.get("label_color", ""))
		if hex.is_empty():
			continue
		var other := Color(hex)
		if _color_distance(chosen, other) < COLOR_CLASH_THRESHOLD:
			clash_name = r_name
			break

	if clash_name.is_empty():
		_color_warning_bar.visible = false
	else:
		_color_warning_label.text = "Too close to \"%s\" — customers may mix them up." % clash_name
		_color_warning_bar.visible = true

## Euclidean distance between two colors in RGB space (ignores alpha). Range 0–√3 ≈ 1.73.
func _color_distance(a: Color, b: Color) -> float:
	return sqrt((a.r - b.r) * (a.r - b.r)
			  + (a.g - b.g) * (a.g - b.g)
			  + (a.b - b.b) * (a.b - b.b))

func _connect_tip_visibility(slider: HSlider, tip: Label) -> void:
	slider.focus_entered.connect(func(): tip.visible = true)
	slider.focus_exited.connect(func(): tip.visible = false)
	slider.mouse_entered.connect(func(): tip.visible = true)
	slider.mouse_exited.connect(func():
		if not slider.has_focus(): tip.visible = false
	)

func _srm_to_color(srm: float) -> Color:
	var s = clamp(srm, 1.0, 40.0)
	var r_val = 1.0; var g_val = 1.0; var b_val = 0.0
	if s <= 10.0: r_val = 1.0
	elif s <= 20.0: r_val = 1.0 - (s - 10.0) * 0.03
	elif s <= 30.0: r_val = 0.7 - (s - 20.0) * 0.04
	else: r_val = max(0.3 - (s - 30.0) * 0.025, 0.08)
	if s <= 6.0: g_val = 0.95 - (s - 1.0) * 0.04
	elif s <= 12.0: g_val = 0.75 - (s - 6.0) * 0.06
	elif s <= 20.0: g_val = 0.39 - (s - 12.0) * 0.03
	elif s <= 30.0: g_val = 0.15 - (s - 20.0) * 0.012
	else: g_val = max(0.03 - (s - 30.0) * 0.003, 0.02)
	if s <= 5.0: b_val = 0.15 - (s - 1.0) * 0.02
	else: b_val = max(0.07 - (s - 5.0) * 0.002, 0.01)
	return Color(clamp(r_val, 0.0, 1.0), clamp(g_val, 0.0, 1.0), clamp(b_val, 0.0, 1.0), 1.0)

func _show_srm_popup() -> void:
	var popup := PanelContainer.new()
	popup.anchor_left = 0.5; popup.anchor_top = 0.5
	popup.anchor_right = 0.5; popup.anchor_bottom = 0.5
	popup.offset_left = -200; popup.offset_top = -160
	popup.offset_right = 200;  popup.offset_bottom = 160
	add_child(popup)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	popup.add_child(vbox)
	var title := Label.new()
	title.text = "What is SRM?"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.85, 0.7, 0.4))
	vbox.add_child(title)
	var desc := Label.new()
	desc.text = "SRM (Standard Reference Method) measures beer color.\n\n  1-3  = Pale Straw\n  4-6  = Gold\n  7-10 = Amber\n 11-18 = Copper / Brown\n 19-30 = Dark Brown\n 30+   = Black\n\nGrain type and amount drive the SRM.\nMore dark specialty malt = higher SRM.\nMore water dilutes the color."
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(360, 0)
	vbox.add_child(desc)
	var strip := HBoxContainer.new()
	strip.custom_minimum_size = Vector2(360, 24)
	vbox.add_child(strip)
	for i in range(1, 41):
		var swatch := ColorRect.new()
		swatch.color = _srm_to_color(float(i))
		swatch.custom_minimum_size = Vector2(9, 24)
		strip.add_child(swatch)
	var ok_btn := Button.new()
	ok_btn.text = "Got it!"
	ok_btn.pressed.connect(func(): popup.queue_free())
	vbox.add_child(ok_btn)


# =============================================================================
#  ██████  EASY MODE  ██████
# =============================================================================
func _build_easy_ui() -> void:
	# Push content below the Brew Day HUD (72px) if a brew is running
	var hud_present := get_tree().current_scene.find_child("HudBG", true, false) != null
	var top_offset: int = 80 if hud_present else 30

	scroll = ScrollContainer.new()
	scroll.anchor_right = 1.0; scroll.anchor_bottom = 1.0
	scroll.offset_left = 40; scroll.offset_top = top_offset
	scroll.offset_right = -40; scroll.offset_bottom = -30
	add_child(scroll)

	root_vbox = VBoxContainer.new()
	root_vbox.custom_minimum_size = Vector2(900, 0)
	root_vbox.add_theme_constant_override("separation", 12)
	scroll.add_child(root_vbox)

	# Title + Close
	var title_row := HBoxContainer.new()
	root_vbox.add_child(title_row)
	var title := Label.new()
	title.text = "RECIPE CREATION — Easy Mode"
	title.add_theme_font_size_override("font_size", 24)
	title_row.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(spacer)
	close_button = Button.new()
	close_button.text = "X  Close"
	close_button.pressed.connect(_on_close_pressed)
	title_row.add_child(close_button)
	NextFestStrip.add_to(root_vbox, _pick_style)
	_notes_box = VBoxContainer.new()
	root_vbox.add_child(_notes_box)

	# Recipe name
	var name_row := HBoxContainer.new()
	root_vbox.add_child(name_row)
	name_row.add_child(_label("Recipe Name:", 140))
	name_edit = LineEdit.new()
	name_edit.text = "My New Brew"
	name_edit.custom_minimum_size = Vector2(300, 0)
	name_row.add_child(name_edit)

	# Label color
	_build_label_color_row(root_vbox)

	# 1) Beer Style
	root_vbox.add_child(_section_header("1) Pick a Beer Style"))
	var style_note := Label.new()
	style_note.text = "The grain bill, water, and yeast are automatically set to hit the middle of this style's spec."
	style_note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	style_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_vbox.add_child(style_note)

	var style_row := HBoxContainer.new()
	root_vbox.add_child(style_row)
	style_row.add_child(_label("Style:", 140))
	style_dropdown = OptionButton.new()
	style_dropdown.custom_minimum_size = Vector2(280, 0)
	style_dropdown.item_selected.connect(_on_easy_style_selected)
	style_row.add_child(style_dropdown)

	# Base malt choice (optional tweak)
	var base_row := HBoxContainer.new()
	root_vbox.add_child(base_row)
	base_row.add_child(_label("Base Malt:", 140))
	easy_base_malt_dropdown = OptionButton.new()
	easy_base_malt_dropdown.custom_minimum_size = Vector2(220, 0)
	for g in GrainDatabase.base_malts():
		easy_base_malt_dropdown.add_item(g.display_name)
	easy_base_malt_dropdown.item_selected.connect(func(_i): _recalculate_easy())
	base_row.add_child(easy_base_malt_dropdown)

	# Specialty malts (auto-filled from clone)
	var spec_row := HBoxContainer.new()
	root_vbox.add_child(spec_row)
	spec_row.add_child(_label("Specialty Malts:", 140))
	easy_specialty_label = _label("(auto-selected)", 500)
	easy_specialty_label.add_theme_color_override("font_color", Color(0.8, 0.7, 0.5))
	easy_specialty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	spec_row.add_child(easy_specialty_label)

	# Auto-filled body info
	easy_body_label = Label.new()
	easy_body_label.text = ""
	easy_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	easy_body_label.custom_minimum_size = Vector2(700, 0)
	easy_body_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7))
	root_vbox.add_child(easy_body_label)

	# Yeast (auto-selected, display only)
	var yeast_row := HBoxContainer.new()
	root_vbox.add_child(yeast_row)
	yeast_row.add_child(_label("Yeast:", 140))
	easy_yeast_label = _label("(auto-selected)", 300)
	easy_yeast_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	yeast_row.add_child(easy_yeast_label)
	var water_row := HBoxContainer.new()
	root_vbox.add_child(water_row)
	water_row.add_child(_label("Water:", 140))
	easy_water_label = _label("—", 420)
	easy_water_label.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	water_row.add_child(easy_water_label)

	# Brewing enzyme additives — flag which ones this recipe calls for
	_build_enzyme_checks(root_vbox, easy_enzyme_checks)

	# 2) Estimates (SRM + ABV + Volume)
	_build_easy_estimates(root_vbox)

	# 3) Bitterness
	root_vbox.add_child(_section_header("2) Bitterness"))
	var ibu_note := Label.new()
	ibu_note.text = "Slide to set how bitter your beer is within this style's IBU range."
	ibu_note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	root_vbox.add_child(ibu_note)

	var ibu_row := HBoxContainer.new()
	ibu_row.add_theme_constant_override("separation", 8)
	root_vbox.add_child(ibu_row)
	ibu_row.add_child(_label("Bitterness:", 100))
	easy_ibu_slider = HSlider.new()
	easy_ibu_slider.min_value = 0.0
	easy_ibu_slider.max_value = 100.0
	easy_ibu_slider.step = 1.0
	easy_ibu_slider.value = 50.0
	easy_ibu_slider.custom_minimum_size = Vector2(350, 0)
	easy_ibu_slider.value_changed.connect(func(_v): _recalculate_easy())
	ibu_row.add_child(easy_ibu_slider)
	easy_ibu_pct_label = _label("50 %", 60)
	ibu_row.add_child(easy_ibu_pct_label)
	easy_ibu_value_label = _label("= 0 IBU", 120)
	easy_ibu_value_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	ibu_row.add_child(easy_ibu_value_label)

	# 4) Hop varieties — pick by FLAVOR
	root_vbox.add_child(_section_header("3) Hop Varieties"))
	var hop_note := Label.new()
	hop_note.text = "Pick a flavor, then choose a hop from that category. Amounts are auto-calculated."
	hop_note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	root_vbox.add_child(hop_note)

	easy_hop_container = VBoxContainer.new()
	root_vbox.add_child(easy_hop_container)
	# Start with one hop row.
	_add_easy_hop_row()

	var add_hop_btn := Button.new()
	add_hop_btn.text = "+ Add Another Hop"
	add_hop_btn.pressed.connect(_add_easy_hop_row)
	root_vbox.add_child(add_hop_btn)

	# 5) Dry hops (optional)
	root_vbox.add_child(_section_header("4) Dry Hops (optional)"))
	easy_dry_hop_container = VBoxContainer.new()
	root_vbox.add_child(easy_dry_hop_container)
	var add_dry_btn := Button.new()
	add_dry_btn.text = "+ Add Dry Hop"
	add_dry_btn.pressed.connect(_add_easy_dry_hop_row)
	root_vbox.add_child(add_dry_btn)

	_build_plan_checks(root_vbox)

	# Save
	save_button = Button.new()
	save_button.text = "Save Recipe"
	save_button.custom_minimum_size = Vector2(180, 40)
	save_button.pressed.connect(_on_easy_save)
	root_vbox.add_child(save_button)

	# Populate + initial calc
	_populate_easy_styles()
	MenuStack.focus_first_control(self)


func _build_easy_estimates(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("Live Estimates"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	row.add_child(_label("Color (SRM):", 100))
	est_srm_label = _label("—", 50)
	est_srm_label.add_theme_font_size_override("font_size", 16)
	row.add_child(est_srm_label)
	srm_color_rect = ColorRect.new()
	srm_color_rect.custom_minimum_size = Vector2(36, 24)
	srm_color_rect.color = Color(1.0, 0.9, 0.4)
	row.add_child(srm_color_rect)
	var srm_help := Button.new()
	srm_help.text = "?"
	srm_help.custom_minimum_size = Vector2(28, 28)
	srm_help.pressed.connect(_show_srm_popup)
	row.add_child(srm_help)

	var sep1 := Control.new()
	sep1.custom_minimum_size = Vector2(16, 0)
	row.add_child(sep1)
	row.add_child(_label("Est. ABV:", 80))
	est_abv_label = _label("—", 80)
	est_abv_label.add_theme_font_size_override("font_size", 16)
	row.add_child(est_abv_label)

	var sep2 := Control.new()
	sep2.custom_minimum_size = Vector2(16, 0)
	row.add_child(sep2)
	row.add_child(_label("Beer Out:", 80))
	est_volume_label = _label("—", 80)
	est_volume_label.add_theme_font_size_override("font_size", 16)
	row.add_child(est_volume_label)

	# Second row for hop load
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	parent.add_child(row2)
	row2.add_child(_label("Hop Load:", 100))
	est_hop_load_label = _label("— lb/bbl", 160)
	est_hop_load_label.add_theme_font_size_override("font_size", 16)
	est_hop_load_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	row2.add_child(est_hop_load_label)

	# Flavor spider chart — updates live as the recipe changes.
	parent.add_child(_section_header("Flavor Preview — what it'll taste like"))
	flavor_chart = FlavorRadarChart.new()
	flavor_chart.custom_minimum_size = Vector2(360, 340)
	parent.add_child(flavor_chart)


func _populate_easy_styles() -> void:
	style_dropdown.clear()
	for style in BeerStyleDatabase.all_styles():
		style_dropdown.add_item(style.style_name)
	_on_easy_style_selected(0)

## Best water, and the salt that does a smaller version of the same job.
func _water_hint(style_name: String) -> String:
	var salt := BrewSalts.hint_for(style_name) + SourFinish.hint_for(style_name)      # one or the other
	return Waters.hint_for(style_name) + ("" if salt == "" else "\n" + salt) + "\n" + PeakFreshness.line(style_name)

func _on_easy_style_selected(_index: int) -> void:
	var style_name = style_dropdown.get_item_text(style_dropdown.selected)
	var style = BeerStyleDatabase.get_style(style_name)
	if style == null: return

	style_abv_min = style.abv_min; style_abv_max = style.abv_max
	style_ibu_min = style.ibu_min; style_ibu_max = style.ibu_max
	style_srm_min = style.srm_min; style_srm_max = style.srm_max

	# ── Clone data: base malt ──
	var clone_base = StyleCloneDatabase.base_malt_for(style_name)
	if easy_base_malt_dropdown:
		for i in range(easy_base_malt_dropdown.item_count):
			if easy_base_malt_dropdown.get_item_text(i) == clone_base:
				easy_base_malt_dropdown.select(i)
				break

	# ── Clone data: specialty malts ──
	easy_clone_specialties = StyleCloneDatabase.specialties_for(style_name)
	_show_easy_specialties()
	easy_abv_pct = 50.0
	_mash_temp_f = -1.0

	# ── Clone data: auto-fill hop rows ──
	var clone_hops = StyleCloneDatabase.hops_for(style_name)
	# Remove all existing hop rows.
	for row in easy_hop_rows:
		if is_instance_valid(row["outer"]):
			row["outer"].queue_free()
	easy_hop_rows.clear()
	# Add one row per clone hop, pre-selecting the correct hop.
	for hop_name in clone_hops:
		_add_easy_hop_row_with_hop(hop_name)
	# If clone had no hops (shouldn't happen), add a blank row.
	if easy_hop_rows.is_empty():
		_add_easy_hop_row()

	# ── Clone data: auto-fill dry hops ──
	var clone_dry = StyleCloneDatabase.dry_hops_for(style_name)
	for row in easy_dry_hop_rows:
		if is_instance_valid(row["hbox"]):
			row["hbox"].queue_free()
	easy_dry_hop_rows.clear()
	for hop_name in clone_dry:
		_add_easy_dry_hop_row_with_hop(hop_name)

	# ── Auto-select best yeast for this style family ──
	var family_yeasts = YeastDatabase.get_yeasts_for_family(style.yeast)
	if family_yeasts.size() > 0:
		easy_yeast_label.text = family_yeasts[0].display_name
	else:
		easy_yeast_label.text = "(none available)"
	if easy_water_label:
		easy_water_label.text = _water_hint(style_name)

	if easy_ibu_slider:
		easy_ibu_slider.value = 50.0

	_recalculate_easy()


func _show_easy_specialties() -> void:
	if easy_specialty_label == null:
		return
	if easy_clone_specialties.is_empty():
		easy_specialty_label.text = "(none)"
		return
	var parts: Array = []
	for s in easy_clone_specialties:
		parts.append("%s (%d%%)" % [str(s["name"]), int(float(s["pct"]))])
	easy_specialty_label.text = ", ".join(PackedStringArray(parts))

## Easy mode auto-calculates grain + water to hit mid-ABV for the style.
## Now uses clone specialty malts in the gravity / color calculations.
func _recalculate_easy() -> void:
	if style_dropdown == null or style_dropdown.selected < 0 or style_dropdown.item_count == 0:
		return
	var style_name = style_dropdown.get_item_text(style_dropdown.selected)
	var style = BeerStyleDatabase.get_style(style_name)
	if style == null: return

	var target_abv = lerpf(style_abv_min, style_abv_max, easy_abv_pct / 100.0)

	var water_bbl = DefaultRecipes.water_bbl_for_ko(brewhouse_size_bbl)
	var vol_gal = water_bbl * GALS_PER_BBL

	# Get yeast attenuation.
	var attenuation = 0.77
	var family_yeasts = YeastDatabase.get_yeasts_for_family(style.yeast)
	if family_yeasts.size() > 0:
		attenuation = family_yeasts[0].attenuation

	var mill_eff = _effective_mill_eff(mill_type)
	var mill_norm = clamp((mill_eff - 0.65) / 0.20, 0.0, 1.0)

	# Base malt stats.
	var base_idx = easy_base_malt_dropdown.selected if easy_base_malt_dropdown else 0
	var base_grain: GrainDatabase.Grain = GrainDatabase.base_malts()[max(base_idx, 0)]
	var base_ppg = base_grain.ppg
	var base_eff = lerp(base_grain.efficiency_min, base_grain.efficiency_max, mill_norm)

	# Specialty malt % total.
	var spec_pct_total = 0.0
	for s in easy_clone_specialties:
		spec_pct_total += float(s["pct"])
	var base_pct = (100.0 - spec_pct_total) / 100.0

	# Solve for total grain (account for weighted PPG*eff across base + specialties).
	# We need:  ABV ≈ (OG-1) * att * 131.25
	#           (OG-1) = gravity_points / (vol_gal * 1000)
	#           gravity_points = Σ(weight_i * ppg_i * eff_i)
	# Where weight_i = grain_total * pct_i.
	# So gravity_points = grain_total * Σ(pct_i * ppg_i * eff_i) = grain_total * weighted_ppg_eff
	var weighted_ppg_eff = base_pct * base_ppg * base_eff
	for s in easy_clone_specialties:
		var sg = _lookup_grain_by_name(str(s["name"]))
		if sg != null:
			var s_eff = lerp(sg.efficiency_min, sg.efficiency_max, mill_norm)
			weighted_ppg_eff += (float(s["pct"]) / 100.0) * sg.ppg * s_eff

	var needed_og_minus_1 = target_abv / (attenuation * 131.25)
	var grain_lbs = 0.0
	if weighted_ppg_eff > 0.0:
		grain_lbs = (needed_og_minus_1 * vol_gal * 1000.0) / weighted_ppg_eff

	# Clamp to brewhouse capacity. Overflow gravity is made up with dextrose
	# in the boil so a 4.5+ BBL knockout still fits the mash tun.
	var bh_spec = BrewhouseSpec.for_size(brewhouse_size_bbl)
	var sized: Dictionary = DefaultRecipes.cap_grain_and_sugar(grain_lbs, brewhouse_size_bbl, weighted_ppg_eff)
	grain_lbs = float(sized["grain_total_lbs"])
	grain_lbs = clamp(grain_lbs, minf(float(bh_spec.grain_min_lbs), grain_lbs), float(bh_spec.grain_max_lbs))
	var sugar_lbs: float = float(sized["sugar_lbs"])

	# Recalculate actual values with clamped grain.
	var gravity_points := 0.0
	var mcu := 0.0

	# Base malt contribution.
	var base_lbs = grain_lbs * base_pct
	gravity_points += base_lbs * base_ppg * base_eff
	mcu += (base_lbs * base_grain.lovibond) / vol_gal

	# Specialty malt contributions.
	var spec_parts: Array = []
	for s in easy_clone_specialties:
		var sg = _lookup_grain_by_name(str(s["name"]))
		if sg == null: continue
		var s_lbs = grain_lbs * (float(s["pct"]) / 100.0)
		var s_eff = lerp(sg.efficiency_min, sg.efficiency_max, mill_norm)
		gravity_points += s_lbs * sg.ppg * s_eff
		mcu += (s_lbs * sg.lovibond) / vol_gal
		spec_parts.append("%d lbs %s" % [int(s_lbs), sg.display_name])

	if sugar_lbs > 0.05:
		gravity_points += sugar_lbs * DefaultRecipes.DEXTROSE_PPG
		spec_parts.append("%.1f lbs %s (boil)" % [sugar_lbs, DefaultRecipes.DEXTROSE_NAME])

	var og = 1.0 + gravity_points / (vol_gal * 1000.0)
	var fg = og - (og - 1.0) * attenuation
	var actual_abv = (og - fg) * 131.25
	var srm = 1.4922 * pow(max(mcu, 0.01), 0.6859)

	var grain_loss_bbl = (grain_lbs * 0.12) / GALS_PER_BBL
	var out_bbl = max(water_bbl - grain_loss_bbl, DefaultRecipes.min_ko_bbl(brewhouse_size_bbl))

	# Update the body info label.
	if easy_body_label:
		var body_text = "Auto-filled: %d lbs %s (%d%%)" % [int(base_lbs), base_grain.display_name, int(base_pct * 100)]
		if not spec_parts.is_empty():
			body_text += " + " + ", ".join(PackedStringArray(spec_parts))
		body_text += "  |  %.1f BBL water  |  %s yeast" % [water_bbl, easy_yeast_label.text]
		easy_body_label.text = body_text

	# Update estimates.
	if est_srm_label:
		est_srm_label.text = "%.1f" % srm
	if srm_color_rect:
		srm_color_rect.color = _srm_to_color(srm)
	if est_abv_label:
		est_abv_label.text = "%.2f %%" % actual_abv
		_refresh_plan_note()
	if est_volume_label:
		est_volume_label.text = "%.1f BBL" % out_bbl

	# IBU
	var target_ibu = lerp(float(style_ibu_min), float(style_ibu_max), easy_ibu_slider.value / 100.0)
	if easy_ibu_pct_label:
		easy_ibu_pct_label.text = "%d %%" % int(easy_ibu_slider.value)
	if easy_ibu_value_label:
		easy_ibu_value_label.text = "= %d IBU" % int(target_ibu)

	# Calculate hop weights for each easy hop row (all at 60-min bitter addition).
	_recalculate_easy_hops(target_ibu, vol_gal)

	# Live flavor spider chart — assemble a recipe from the current state and
	# resolve its target flavor profile (malt + hops + yeast).
	if flavor_chart:
		var recipe_obj := _build_easy_recipe_obj(grain_lbs, base_grain, base_pct)
		var profile := FlavorResolver.resolve(recipe_obj)
		var body := recipe_obj.get_body_score()
		var rd := FlavorRadar.from_profile(profile, target_ibu, body)
		flavor_chart.set_data(rd)
		_last_flavor_profile = profile
		_last_flavor_ibu = target_ibu
		_last_flavor_body = body

	# ── Hop Load (lb/bbl) ──
	# Sum boil hops (from weight labels, in lbs) + dry hops (from lb_spin, in lbs)
	var total_hop_oz_est: float = 0.0
	for row in easy_hop_rows:
		var wt_text: String = row["weight_label"].text
		var lbs_str = wt_text.replace(" lbs", "").replace("lbs", "").strip_edges()
		if lbs_str.is_valid_float():
			total_hop_oz_est += lbs_str.to_float() * 16.0  # lbs → oz
	for row in easy_dry_hop_rows:
		if row.has("lb_spin"):
			total_hop_oz_est += row["lb_spin"].value * 16.0  # lbs → oz
	var hop_load_est := HopYield.calculate_hop_load_lb_per_bbl(total_hop_oz_est, float(brewhouse_size_bbl))
	if est_hop_load_label:
		var yk = get_node_or_null("/root/YeastKnowledge")
		if yk and yk.has_yield_knowledge():
			var yield_est := HopYield.calculate_yield(hop_load_est, false)
			est_hop_load_label.text = "%.2f lb/bbl  (yield est. %.0f%%)" % [hop_load_est, yield_est * 100.0]
		else:
			est_hop_load_label.text = "%.2f lb/bbl" % hop_load_est


## Look up a grain from any category (base, crystal, roasted, specialty) by display name.
func _lookup_grain_by_name(grain_name: String):
	for g in GrainDatabase.base_malts():
		if g.display_name == grain_name:
			return g
	for g in GrainDatabase.all_additions():
		if g.display_name == grain_name:
			return g
	return null


func _recalculate_easy_hops(target_ibu: float, vol_gal: float) -> void:
	if easy_hop_rows.is_empty(): return
	var util = (1.0 - exp(-0.04 * STEP_BITTER)) / 4.15
	if util <= 0.0001: return

	# Equal split across all hop rows.
	var count = easy_hop_rows.size()
	var ibu_each = target_ibu / float(count)

	for row in easy_hop_rows:
		var dd: OptionButton = row["dropdown"]
		if dd.selected < 0 or dd.item_count == 0:
			row["weight_label"].text = "0.00 lbs"
			continue
		# Look up the hop by its display name (since the dropdown is filtered).
		var hop_name = dd.get_item_text(dd.selected)
		var hop = HopDatabase.get_hop_by_display(hop_name)
		if hop == null:
			row["weight_label"].text = "0.00 lbs"
			continue
		var aa = hop.alpha_acid_pct()
		var oz = 0.0
		if aa > 0.0 and util > 0.0:
			oz = (ibu_each * vol_gal) / (aa * util * 74.89)
		row["weight_label"].text = "%.2f lbs" % (oz / 16.0)


## Assemble a BeerRecipe from the current EASY-mode UI state, so the flavor
## resolver / radar can read a real grain bill, hop schedule, and yeast. Weights
## come straight off the live rows (hop labels are in lbs, dry hops in lbs).
func _build_easy_recipe_obj(grain_lbs: float, base_grain, base_pct: float) -> BeerRecipe:
	var r := BeerRecipe.new()
	r.brewhouse_size_bbl = brewhouse_size_bbl
	r.design_mill_eff = float(Mill.data(mill_type).get("eff", 0.70))
	r.mash_temp_f = _mash_temp_now()

	# Grain bill: base malt + specialty malts (share of the total grain weight).
	if base_grain != null:
		var ga := BeerRecipe.GrainAddition.new()
		ga.grain_name = base_grain.display_name
		ga.weight_lbs = grain_lbs * base_pct
		r.grain_bill.append(ga)
	for s in easy_clone_specialties:
		var sg = _lookup_grain_by_name(str(s["name"]))
		if sg == null:
			continue
		var gs := BeerRecipe.GrainAddition.new()
		gs.grain_name = sg.display_name
		gs.weight_lbs = grain_lbs * (float(s["pct"]) / 100.0)
		r.grain_bill.append(gs)

	# Bittering hops (easy mode adds them all at the 60-min charge).
	for row in easy_hop_rows:
		var dd: OptionButton = row["dropdown"]
		if dd == null or dd.selected < 0:
			continue
		var oz := _lbs_text_to_oz(row["weight_label"].text)
		if oz <= 0.0:
			continue
		var ha := BeerRecipe.HopAddition.new()
		ha.hop_variety = dd.get_item_text(dd.selected)
		ha.weight_oz = oz
		ha.step = BeerRecipe.HopAddition.HopStep.BOIL_60
		r.hop_schedule.append(ha)

	# Dry hops (spinner is in lbs).
	for row in easy_dry_hop_rows:
		var dd2: OptionButton = row["dropdown"]
		if dd2 == null or dd2.selected < 0:
			continue
		var oz2: float = float(row["lb_spin"].value) * 16.0
		if oz2 <= 0.0:
			continue
		var hd := BeerRecipe.HopAddition.new()
		hd.hop_variety = dd2.get_item_text(dd2.selected)
		hd.weight_oz = oz2
		hd.step = BeerRecipe.HopAddition.HopStep.DRY_HOP
		r.hop_schedule.append(hd)

	# Yeast — drives the ester / phenol character (and its temp expression).
	var yname: String = easy_yeast_label.text if easy_yeast_label else ""
	var y = YeastDatabase.get_yeast_by_display(yname)
	if y != null:
		r.yeast.yeast_name = y.display_name
		r.yeast.pitch_temp_f = y.pitch_temp_f
		r.yeast.attenuation = y.attenuation
	return r

## Parse a "%.2f lbs" weight label back into ounces.
func _lbs_text_to_oz(text: String) -> float:
	var parts := text.strip_edges().split(" ", false)
	if parts.is_empty():
		return 0.0
	return parts[0].to_float() * 16.0

## Assemble a BeerRecipe from the current ADVANCED-mode UI state — full grain
## bill, per-addition hop schedule (with boil steps), dry hops, and yeast — so
## the resolver / radar reads exactly what the player built.
func _build_adv_recipe_obj() -> BeerRecipe:
	var r := BeerRecipe.new()
	r.brewhouse_size_bbl = brewhouse_size_bbl
	r.design_mill_eff = float(Mill.data(mill_type).get("eff", 0.70))
	r.mash_temp_f = _mash_temp_now()
	var total_grain: float = grain_slider.value if grain_slider else 0.0

	# Base malt share is clamped by however much the specialty malts already take.
	var spec_total: float = 0.0
	for sr in specialty_rows:
		spec_total += sr["slider"].value / 100.0
	var base_pct: float = clamp((base_malt_slider.value / 100.0) if base_malt_slider else 0.0, 0.0, 1.0 - spec_total)

	var bidx: int = base_malt_dropdown.selected if base_malt_dropdown else -1
	if bidx >= 0:
		var bg: GrainDatabase.Grain = GrainDatabase.base_malts()[bidx]
		var ga := BeerRecipe.GrainAddition.new()
		ga.grain_name = bg.display_name
		ga.weight_lbs = total_grain * base_pct
		r.grain_bill.append(ga)
	for sr in specialty_rows:
		var di: int = sr["dropdown"].selected
		if di < 0:
			continue
		var g: GrainDatabase.Grain = GrainDatabase.all_additions()[di]
		var gs := BeerRecipe.GrainAddition.new()
		gs.grain_name = g.display_name
		gs.weight_lbs = total_grain * (sr["slider"].value / 100.0)
		r.grain_bill.append(gs)

	# Boil hop additions — each addition has its own boil time (→ hop step).
	for add in hop_additions:
		var step: int = _boil_min_to_step(int(add["boil_min"]))
		for hr in add["hop_rows"]:
			var dd: OptionButton = hr["dropdown"]
			if dd == null or dd.selected < 0:
				continue
			var oz := _lbs_text_to_oz(hr["weight_label"].text)
			if oz <= 0.0:
				continue
			var ha := BeerRecipe.HopAddition.new()
			ha.hop_variety = dd.get_item_text(dd.selected)
			ha.weight_oz = oz
			ha.step = step
			ha.boil_minutes = int(add["boil_min"])
			r.hop_schedule.append(ha)

	# Dry hops (spinner is in lbs).
	for dr in dry_hop_rows:
		var dd2: OptionButton = dr["dropdown"]
		if dd2 == null or dd2.selected < 0:
			continue
		var oz2: float = float(dr["lb_spin"].value) * 16.0
		if oz2 <= 0.0:
			continue
		var hd := BeerRecipe.HopAddition.new()
		hd.hop_variety = dd2.get_item_text(dd2.selected)
		hd.weight_oz = oz2
		hd.step = BeerRecipe.HopAddition.HopStep.DRY_HOP
		r.hop_schedule.append(hd)

	# Yeast — the ester / phenol character (and its temperature expression).
	var yi: int = yeast_dropdown.selected if yeast_dropdown else -1
	if yi >= 0:
		var y: YeastDatabase.Yeast = YeastDatabase.all_yeasts()[yi]
		r.yeast.yeast_name = y.display_name
		r.yeast.pitch_temp_f = y.pitch_temp_f
		r.yeast.attenuation = y.attenuation
	return r

## Build one checkbox per enzyme into `into_dict` (id -> CheckBox), under a header.
func _build_enzyme_checks(parent: VBoxContainer, into_dict: Dictionary) -> void:
	parent.add_child(_section_header("Brewing Additives (Enzymes & Finings)"))
	var note := Label.new()
	note.text = "Optional. Flag any this recipe calls for — you'll dose it in at its brewing stage (needs stock)."
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.7, 0.7, 0.55))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(note)
	for e in EnzymeDatabase.all_enzymes():
		var cb := CheckBox.new()
		cb.text = "%s (%s) — %s stage" % [e["brand"], e["real_name"], String(e["stage"]).capitalize()]
		cb.tooltip_text = String(e["blurb"])
		parent.add_child(cb)
		into_dict[e["id"]] = cb

## Write use_<id> onto the recipe dict for each enzyme checkbox.
func _apply_enzyme_flags(recipe: Dictionary, checks: Dictionary) -> void:
	for enzyme_id in checks.keys():
		recipe[EnzymeDatabase.recipe_key(enzyme_id)] = (checks[enzyme_id] as CheckBox).button_pressed

## Embed the cached target flavor profile into a saved recipe dict so it travels
## with the beer (batch → tank read → keg → tap). No-op if nothing resolved yet.
func _attach_flavor(recipe: Dictionary) -> void:
	if _last_flavor_profile != null:
		recipe["flavor_profile"] = _last_flavor_profile.to_dict()
		recipe["flavor_ibu"] = _last_flavor_ibu
		recipe["flavor_body"] = _last_flavor_body

## Map a boil time (minutes) to the closest HopAddition step.
func _boil_min_to_step(boil_min: int) -> int:
	if boil_min <= 0:
		return BeerRecipe.HopAddition.HopStep.WHIRLPOOL
	elif boil_min >= 60:
		return BeerRecipe.HopAddition.HopStep.BOIL_60
	elif boil_min >= 30:
		return BeerRecipe.HopAddition.HopStep.BOIL_30
	elif boil_min >= 15:
		return BeerRecipe.HopAddition.HopStep.BOIL_15
	elif boil_min >= 10:
		return BeerRecipe.HopAddition.HopStep.BOIL_10
	elif boil_min >= 5:
		return BeerRecipe.HopAddition.HopStep.BOIL_5
	return BeerRecipe.HopAddition.HopStep.BOIL_0


## Collect the unique flavor categories from all hops and sort them.
func _get_flavor_categories() -> Array:
	var cats := {}
	for h in HopDatabase.all_hops():
		# Split multi-slash categories so "Citrus/Tropical" registers as both
		# "Citrus" and "Tropical" (and also the combined label).
		cats[h.category] = true
	var arr = cats.keys()
	arr.sort()
	return arr

## Populate (or repopulate) a hop dropdown filtered by the given category.
func _filter_hop_dropdown(dd: OptionButton, category: String) -> void:
	# Match if the hop's category contains the chosen flavor word; listed under
	# family headings, A–Z.
	var hops: Array = HopDatabase.all_hops().filter(func(h):
		return category == "All" or h.category.find(category) != -1)
	if hops.is_empty():
		dd.clear()
		return
	HopDatabase.fill_dropdown(dd, hops)

func _add_easy_hop_row() -> void:
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 4)
	easy_hop_container.add_child(outer)

	# ── Flavor button row ──
	var flavor_row := HBoxContainer.new()
	flavor_row.add_theme_constant_override("separation", 4)
	outer.add_child(flavor_row)

	var flavor_label := _label("Flavor:", 60)
	flavor_label.add_theme_font_size_override("font_size", 13)
	flavor_row.add_child(flavor_label)

	# Build flavor buttons from the hop categories.
	# Simplify the slash-categories into core flavor words.
	var flavor_words := ["All", "Citrus", "Tropical", "Floral", "Pine", "Dank",
		"Earthy", "Herbal", "Spicy", "Berry", "Fruit"]

	var dd := OptionButton.new()
	dd.custom_minimum_size = Vector2(220, 0)

	# Start with "All" showing every hop.
	_filter_hop_dropdown(dd, "All")

	for fw in flavor_words:
		var btn := Button.new()
		btn.text = fw
		btn.custom_minimum_size = Vector2(0, 28)
		btn.add_theme_font_size_override("font_size", 12)
		# Capture `fw` and `dd` in the lambda.
		var captured_fw = fw
		var captured_dd = dd
		btn.pressed.connect(func():
			_filter_hop_dropdown(captured_dd, captured_fw)
			_recalculate_easy()
		)
		flavor_row.add_child(btn)

	# ── Hop dropdown + weight + remove ──
	var hop_row := HBoxContainer.new()
	hop_row.add_theme_constant_override("separation", 8)
	outer.add_child(hop_row)

	hop_row.add_child(dd)

	var weight_label := _label("0.00 lbs", 80)
	weight_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	hop_row.add_child(weight_label)

	var remove_btn := Button.new()
	remove_btn.text = "X"
	hop_row.add_child(remove_btn)

	var entry = { "outer": outer, "dropdown": dd, "weight_label": weight_label }
	easy_hop_rows.append(entry)

	dd.item_selected.connect(func(_i): _recalculate_easy())
	remove_btn.pressed.connect(func():
		outer.queue_free()
		easy_hop_rows.erase(entry)
		_recalculate_easy()
	)
	_recalculate_easy()


## Same as _add_easy_hop_row but pre-selects a specific hop by display name.
func _add_easy_hop_row_with_hop(hop_name: String) -> void:
	_add_easy_hop_row()
	if easy_hop_rows.is_empty(): return
	var entry = easy_hop_rows[easy_hop_rows.size() - 1]
	var dd: OptionButton = entry["dropdown"]
	# Find and select the hop in the (currently "All") dropdown.
	for i in range(dd.item_count):
		if dd.get_item_text(i) == hop_name:
			dd.select(i)
			break


func _add_easy_dry_hop_row_with_hop(hop_name: String) -> void:
	_add_easy_dry_hop_row()
	if easy_dry_hop_rows.is_empty(): return
	var entry = easy_dry_hop_rows[easy_dry_hop_rows.size() - 1]
	var dd: OptionButton = entry["dropdown"]
	for i in range(dd.item_count):
		if dd.get_item_text(i) == hop_name:
			dd.select(i)
			break


func _add_easy_dry_hop_row() -> void:
	var row := HBoxContainer.new()
	easy_dry_hop_container.add_child(row)
	var dd := OptionButton.new()
	dd.custom_minimum_size = Vector2(200, 0)
	HopDatabase.fill_dropdown(dd)   # family headings, A–Z
	row.add_child(dd)
	row.add_child(_label("Amount (lbs):", 100))
	var lb_spin := SpinBox.new()
	lb_spin.min_value = 0.0; lb_spin.max_value = 40.0
	lb_spin.step = 0.25
	# Default lbs based on style's dry_hop_lb_per_bbl and brewhouse size,
	# split evenly across the number of dry hop varieties for this style.
	var cur_style: String = ""
	if style_dropdown and style_dropdown.selected >= 0:
		cur_style = style_dropdown.get_item_text(style_dropdown.selected)
	var rate := StyleCloneDatabase.dry_hop_lb_per_bbl_for(cur_style)
	var num_hops := maxi(1, StyleCloneDatabase.dry_hops_for(cur_style).size())
	var default_lbs := (rate * float(brewhouse_size_bbl)) / float(num_hops)
	lb_spin.value = maxf(0.25, snapped(default_lbs, 0.25))
	row.add_child(lb_spin)
	var remove_btn := Button.new()
	remove_btn.text = "X"
	row.add_child(remove_btn)
	var entry = { "hbox": row, "dropdown": dd, "lb_spin": lb_spin }
	easy_dry_hop_rows.append(entry)
	remove_btn.pressed.connect(func():
		row.queue_free()
		easy_dry_hop_rows.erase(entry)
	)


func _on_easy_save() -> void:
	if _has_saved:
		return
	_has_saved = true
	var recipe := _easy_recipe()
	recipe_saved.emit(recipe)
	print("[RecipeCreation-Easy] Saved: ", recipe)
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib: lib.add_recipe(recipe)
	_open_label_editor(recipe)
	# Saving is done — close the recipe page (and, via recipe_saved, the computer)
	# so the player can't accidentally save the same recipe several times.
	_on_close_pressed()


## The recipe on the page right now.
func _easy_recipe() -> Dictionary:
	var style_name = style_dropdown.get_item_text(style_dropdown.selected)
	var target_ibu = lerp(float(style_ibu_min), float(style_ibu_max), easy_ibu_slider.value / 100.0)

	# Reconstruct grain amount for save (same logic as _recalculate_easy).
	var style = BeerStyleDatabase.get_style(style_name)
	var water_bbl = DefaultRecipes.water_bbl_for_ko(brewhouse_size_bbl)
	var vol_gal = water_bbl * GALS_PER_BBL
	var attenuation = 0.77
	var family_yeasts = YeastDatabase.get_yeasts_for_family(style.yeast) if style else []
	if family_yeasts.size() > 0:
		attenuation = family_yeasts[0].attenuation
	var mill_eff = _effective_mill_eff(mill_type)
	var mill_norm = clamp((mill_eff - 0.65) / 0.20, 0.0, 1.0)
	var base_idx = easy_base_malt_dropdown.selected if easy_base_malt_dropdown else 0
	var base_grain: GrainDatabase.Grain = GrainDatabase.base_malts()[max(base_idx, 0)]

	var spec_pct_total = 0.0
	for s in easy_clone_specialties:
		spec_pct_total += float(s["pct"])
	var base_pct = (100.0 - spec_pct_total) / 100.0

	var weighted_ppg_eff = base_pct * base_grain.ppg * lerp(base_grain.efficiency_min, base_grain.efficiency_max, mill_norm)
	for s in easy_clone_specialties:
		var sg = _lookup_grain_by_name(str(s["name"]))
		if sg != null:
			weighted_ppg_eff += (float(s["pct"]) / 100.0) * sg.ppg * lerp(sg.efficiency_min, sg.efficiency_max, mill_norm)

	var target_abv = lerpf(style_abv_min, style_abv_max, easy_abv_pct / 100.0)
	var needed_og = target_abv / (attenuation * 131.25)
	var grain_lbs = 0.0
	if weighted_ppg_eff > 0.0:
		grain_lbs = (needed_og * vol_gal * 1000.0) / weighted_ppg_eff
	var spec = BrewhouseSpec.for_size(brewhouse_size_bbl)
	var sized_save: Dictionary = DefaultRecipes.cap_grain_and_sugar(grain_lbs, brewhouse_size_bbl, weighted_ppg_eff)
	grain_lbs = clampf(float(sized_save["grain_total_lbs"]), minf(float(spec.grain_min_lbs), float(sized_save["grain_total_lbs"])), float(spec.grain_max_lbs))
	var sugar_lbs_save: float = float(sized_save["sugar_lbs"])

	var hops_arr = []
	for row in easy_hop_rows:
		hops_arr.append({
			"hop": row["dropdown"].get_item_text(row["dropdown"].selected),
			"weight": row["weight_label"].text,
		})

	var dry_arr = []
	for row in easy_dry_hop_rows:
		dry_arr.append({
			"hop": row["dropdown"].get_item_text(row["dropdown"].selected),
			"lbs": row["lb_spin"].value,
		})

	var recipe = {
		"name":            name_edit.text,
		"mode":            "easy",
		"style":           style_name,
		"brewhouse_size":  brewhouse_size_bbl,
		"mill_type":       mill_type,
		"grain_total_lbs": grain_lbs,
		"water_bbl":       water_bbl,
		"base_malt":       base_grain.display_name,
		"base_malt_pct":   base_pct * 100.0,
		"specialty_malts": easy_clone_specialties.duplicate(),
		"hop_additions":   [{ "boil_min": STEP_BITTER, "ibu": int(target_ibu), "rows": hops_arr }],
		"dry_hops":        dry_arr,
		"yeast":           easy_yeast_label.text,
		"target_ibu":      int(target_ibu),
		"ibu_pct":         easy_ibu_slider.value,
		"est_srm":         est_srm_label.text,
		"est_abv":         est_abv_label.text,
		"est_volume":      est_volume_label.text,
		# Label color stored as HTML hex so it survives JSON serialization
		"label_color":     label_color_picker.color.to_html() if label_color_picker else "d4a832ff",
	}
	if sugar_lbs_save > 0.05:
		recipe["boil_sugars"] = [{ "name": DefaultRecipes.DEXTROSE_NAME, "lbs": sugar_lbs_save }]
	DefaultRecipes.apply_defaults(recipe, brewhouse_size_bbl)
	_apply_enzyme_flags(recipe, easy_enzyme_checks)
	_apply_plan_flags(recipe)
	_attach_flavor(recipe)
	if easy_abv_pct != 50.0:
		recipe["abv_pct"] = easy_abv_pct
	_keep_history(recipe)
	return recipe


# =============================================================================
#  HARD SELTZER  (Seltzer): a name, a color and a strength. The flavor goes in cold, later.
# =============================================================================
func _build_seltzer_ui(saved: Dictionary = {}) -> void:
	var nb = get_node_or_null("/root/BrewersNotebook")
	if nb:
		nb.unlock_entry("hard_seltzer")
	var hud_present := get_tree().current_scene.find_child("HudBG", true, false) != null
	scroll = ScrollContainer.new()
	scroll.anchor_right = 1.0; scroll.anchor_bottom = 1.0
	scroll.offset_left = 40; scroll.offset_top = 80 if hud_present else 30
	scroll.offset_right = -40; scroll.offset_bottom = -30
	add_child(scroll)
	root_vbox = VBoxContainer.new()
	root_vbox.custom_minimum_size = Vector2(900, 0)
	root_vbox.add_theme_constant_override("separation", 12)
	scroll.add_child(root_vbox)

	var title_row := HBoxContainer.new()
	root_vbox.add_child(title_row)
	var title := Label.new()
	title.text = "RECIPE CREATION — Hard Seltzer"
	title.add_theme_font_size_override("font_size", 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	close_button = Button.new()
	close_button.text = "X  Close"
	close_button.pressed.connect(_on_close_pressed)
	title_row.add_child(close_button)

	var name_row := HBoxContainer.new()
	root_vbox.add_child(name_row)
	name_row.add_child(_label("Recipe Name:", 140))
	name_edit = LineEdit.new()
	name_edit.text = str(saved.get("name", "My New Seltzer"))
	name_edit.custom_minimum_size = Vector2(300, 0)
	name_row.add_child(name_edit)
	_build_label_color_row(root_vbox)
	if saved.has("label_color"):
		label_color_picker.color = Color(str(saved["label_color"]))

	root_vbox.add_child(_section_header("How strong?"))
	var abv_row := HBoxContainer.new()
	root_vbox.add_child(abv_row)
	abv_row.add_child(_label("ABV:", 140))
	var abv := HSlider.new()
	abv.min_value = Seltzer.ABV_MIN
	abv.max_value = Seltzer.ABV_MAX
	abv.step = 0.1
	abv.custom_minimum_size = Vector2(320, 24)
	abv_row.add_child(abv)
	est_abv_label = _label("", 90)
	abv_row.add_child(est_abv_label)

	root_vbox.add_child(_section_header("What goes in the kettle"))
	var info := Label.new()
	info.add_theme_font_size_override("font_size", 15)
	root_vbox.add_child(info)
	root_vbox.add_child(_section_header("What happens next"))
	var next := Label.new()
	next.text = "Brew day is short: boil the sugar water %d minutes, cool it and pitch the Turbo yeast at knockout.\nWhen the yeast is done, click the tank and give it a flavor:\n   •  Real fruit adds color and calories.\n   •  Flavorings stay clear with no calories. Buy them at the computer (Order tab).\n   •  Mix your own blends, or steep your own flavor from fruit, in the Flavors tab." % int(Seltzer.BOIL_MIN)
	next.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	root_vbox.add_child(next)

	var show_it := func(v: float) -> void:
		var r := Seltzer.recipe("", v, brewhouse_size_bbl, "")
		var og := Seltzer.og_for(v)
		est_abv_label.text = "%.1f %%" % v
		info.text = "Batch: %d BBL\nDextrose (corn sugar): %.0f lb\nYeast: %s, one packet. It lives on sugar alone.\nCalories: about %d per 12 oz, before any fruit\n%s" % [
			brewhouse_size_bbl, r["sugar_lbs"], Seltzer.YEAST, Seltzer.calories(og, og * (1.0 - Seltzer.ATTENUATION)), Waters.hint_for(Seltzer.STYLE)]
	abv.value_changed.connect(show_it)
	abv.value = str(saved.get("est_abv", "5.0")).to_float()
	show_it.call(abv.value)

	save_button = Button.new()
	save_button.text = "Save Recipe"
	save_button.custom_minimum_size = Vector2(240, 44)
	save_button.pressed.connect(func():
		if _has_saved:
			return
		_has_saved = true
		var recipe := Seltzer.recipe(name_edit.text, abv.value, brewhouse_size_bbl, label_color_picker.color.to_html())
		_keep_history(recipe)
		recipe_saved.emit(recipe)
		var lib = get_node_or_null("/root/RecipeLibrary")
		if lib: lib.add_recipe(recipe)
		_open_label_editor(recipe)
		_on_close_pressed()
	)
	root_vbox.add_child(save_button)


# =============================================================================
#  ██████  ADVANCED MODE  ██████
# =============================================================================
func _build_advanced_ui() -> void:
	# Push content below the Brew Day HUD (72px) if a brew is running
	var hud_present := get_tree().current_scene.find_child("HudBG", true, false) != null
	_adv_hud_present = hud_present

	# ── Sticky estimates bar at the top (outside scroll) ──
	_build_adv_sticky_estimates()

	# ── Scrollable content below the sticky bar ──
	var scroll_top: int = 182 if hud_present else 110
	scroll = ScrollContainer.new()
	scroll.anchor_right = 1.0; scroll.anchor_bottom = 1.0
	scroll.offset_left = 40; scroll.offset_top = scroll_top
	scroll.offset_right = -40; scroll.offset_bottom = -30
	add_child(scroll)

	root_vbox = VBoxContainer.new()
	root_vbox.custom_minimum_size = Vector2(900, 0)
	root_vbox.add_theme_constant_override("separation", 12)
	scroll.add_child(root_vbox)

	# Title + Close
	var title_row := HBoxContainer.new()
	root_vbox.add_child(title_row)
	var title := Label.new()
	title.text = "RECIPE CREATION — Advanced Mode"
	title.add_theme_font_size_override("font_size", 24)
	title_row.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(spacer)
	close_button = Button.new()
	close_button.text = "X  Close"
	close_button.pressed.connect(_on_close_pressed)
	title_row.add_child(close_button)
	NextFestStrip.add_to(root_vbox, _pick_style)
	_notes_box = VBoxContainer.new()
	root_vbox.add_child(_notes_box)

	# Recipe name
	var name_row := HBoxContainer.new()
	root_vbox.add_child(name_row)
	name_row.add_child(_label("Recipe Name:", 140))
	name_edit = LineEdit.new()
	name_edit.text = "My New Brew"
	name_edit.custom_minimum_size = Vector2(300, 0)
	name_row.add_child(name_edit)

	# Label color
	_build_label_color_row(root_vbox)

	_build_adv_style_section(root_vbox)
	_build_adv_grain_section(root_vbox)
	_build_adv_base_malt_section(root_vbox)
	_build_adv_specialty_section(root_vbox)
	_build_adv_hop_section(root_vbox)
	_build_adv_dry_hop_section(root_vbox)
	_build_adv_yeast_section(root_vbox)

	# Flavor spider chart — live "what will it taste like" preview.
	root_vbox.add_child(_section_header("Flavor Preview — what it'll taste like"))
	flavor_chart = FlavorRadarChart.new()
	flavor_chart.custom_minimum_size = Vector2(360, 340)
	root_vbox.add_child(flavor_chart)

	_build_plan_checks(root_vbox)

	save_button = Button.new()
	save_button.text = "Save Recipe"
	save_button.custom_minimum_size = Vector2(180, 40)
	save_button.pressed.connect(_on_adv_save)
	root_vbox.add_child(save_button)

	_populate_adv_style_dropdown()
	_populate_adv_base_malt_dropdown()
	_populate_adv_yeast_dropdown()
	_add_adv_default_hop_additions()
	_refresh_grain_range()
	# Reset previous values so first calc doesn't trigger shake
	_prev_est_srm = ""; _prev_est_abv = ""; _prev_est_vol = ""; _prev_est_ibu = ""
	_recalculate_advanced()
	MenuStack.focus_first_control(self)


# --- Adv: Style ---
func _build_adv_style_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("1) Beer Style"))
	var note := Label.new()
	note.text = "Pick a style — warnings appear if your recipe drifts outside its spec."
	note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(note)
	var row := HBoxContainer.new()
	parent.add_child(row)
	row.add_child(_label("Style:", 140))
	style_dropdown = OptionButton.new()
	style_dropdown.custom_minimum_size = Vector2(260, 0)
	style_dropdown.item_selected.connect(_on_adv_style_selected)
	row.add_child(style_dropdown)
	var hint_row := HBoxContainer.new()
	hint_row.add_theme_constant_override("separation", 8)
	parent.add_child(hint_row)
	hint_row.add_child(_label("ABV:", 50))
	abv_hint_label = _label("—", 110)
	abv_hint_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	hint_row.add_child(abv_hint_label)
	hint_row.add_child(_label("IBU:", 40))
	ibu_hint_label = _label("—", 100)
	ibu_hint_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	hint_row.add_child(ibu_hint_label)
	hint_row.add_child(_label("SRM:", 40))
	srm_hint_label = _label("—", 100)
	srm_hint_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	hint_row.add_child(srm_hint_label)
	hint_row.add_child(_label("Yeast:", 60))
	yeast_hint_label = _label("—", 160)
	yeast_hint_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	hint_row.add_child(yeast_hint_label)
	var water_row := HBoxContainer.new()
	parent.add_child(water_row)
	water_row.add_child(_label("Water:", 140))
	water_hint_label = _label("—", 420)
	water_hint_label.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	water_row.add_child(water_hint_label)

# --- Adv: Grain + Water ---
func _build_adv_grain_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("2) Total Grain + Water"))
	var grow := HBoxContainer.new()
	parent.add_child(grow)
	grow.add_child(_label("Grain:", 140))
	grain_slider = HSlider.new()
	grain_slider.custom_minimum_size = Vector2(400, 0)
	grain_slider.step = 5
	grain_slider.value_changed.connect(func(_v): _recalculate_advanced())
	grow.add_child(grain_slider)
	grain_value_label = _label("0 lbs", 90)
	grow.add_child(grain_value_label)
	grain_range_label = _label("(range: —)", 200)
	grow.add_child(grain_range_label)
	grain_tip = _make_tip_label("GRAIN: More grain = higher ABV and darker color, but uses more of your brewhouse capacity. Less grain = lighter, session-style beers.")
	parent.add_child(grain_tip)
	_connect_tip_visibility(grain_slider, grain_tip)

	var wrow := HBoxContainer.new()
	parent.add_child(wrow)
	wrow.add_child(_label("Water:", 140))
	water_slider = HSlider.new()
	water_slider.custom_minimum_size = Vector2(400, 0)
	water_slider.step = 0.1
	water_slider.value_changed.connect(func(_v): _recalculate_advanced())
	wrow.add_child(water_slider)
	water_value_label = _label("0.0 BBL", 90)
	wrow.add_child(water_value_label)
	water_range_label = _label("(range: —)", 200)
	wrow.add_child(water_range_label)
	water_tip = _make_tip_label("WATER: More water = more beer produced, but dilutes the wort (lower ABV, lighter color). Less water = stronger, more concentrated brew with less output.")
	parent.add_child(water_tip)
	_connect_tip_visibility(water_slider, water_tip)

# --- Adv: Base Malt ---
func _build_adv_base_malt_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("3) Base Malt"))
	var row := HBoxContainer.new()
	parent.add_child(row)
	row.add_child(_label("Base malt:", 140))
	base_malt_dropdown = OptionButton.new()
	base_malt_dropdown.custom_minimum_size = Vector2(220, 0)
	base_malt_dropdown.item_selected.connect(func(_i): _recalculate_advanced())
	row.add_child(base_malt_dropdown)
	var row2 := HBoxContainer.new()
	parent.add_child(row2)
	row2.add_child(_label("% of grain bill:", 140))
	base_malt_slider = HSlider.new()
	base_malt_slider.min_value = 50.0; base_malt_slider.max_value = 100.0
	base_malt_slider.step = 1.0; base_malt_slider.value = 90.0
	base_malt_slider.custom_minimum_size = Vector2(350, 0)
	base_malt_slider.value_changed.connect(func(_v): _recalculate_advanced())
	row2.add_child(base_malt_slider)
	base_malt_pct_label = _label("90 %", 60)
	row2.add_child(base_malt_pct_label)

# --- Adv: Specialty Malts ---
func _build_adv_specialty_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("4) Specialty Malts"))
	specialty_container = VBoxContainer.new()
	parent.add_child(specialty_container)
	var add_btn := Button.new()
	add_btn.text = "+ Add Specialty Malt"
	add_btn.pressed.connect(_add_adv_specialty_row)
	parent.add_child(add_btn)

func _add_adv_specialty_row() -> void:
	var row_hbox := HBoxContainer.new()
	specialty_container.add_child(row_hbox)
	var dd := OptionButton.new()
	dd.custom_minimum_size = Vector2(260, 0)
	for g in GrainDatabase.all_additions():
		dd.add_item("[%s] %s" % [g.category_label(), g.display_name])
	row_hbox.add_child(dd)
	var pct_slider := HSlider.new()
	pct_slider.min_value = 1.0; pct_slider.max_value = 40.0
	pct_slider.step = 1.0; pct_slider.value = 5.0
	pct_slider.custom_minimum_size = Vector2(250, 0)
	row_hbox.add_child(pct_slider)
	var pct_label := _label("5 %", 50)
	row_hbox.add_child(pct_label)
	var remove_btn := Button.new()
	remove_btn.text = "Remove"
	row_hbox.add_child(remove_btn)
	var row_entry = { "hbox": row_hbox, "dropdown": dd, "slider": pct_slider, "label": pct_label }
	specialty_rows.append(row_entry)
	dd.item_selected.connect(func(_i): _recalculate_advanced())
	pct_slider.value_changed.connect(func(_v): _recalculate_advanced())
	remove_btn.pressed.connect(func():
		row_hbox.queue_free()
		specialty_rows.erase(row_entry)
		_recalculate_advanced()
	)
	_recalculate_advanced()

# --- Adv: Sticky Estimates Bar (frozen at top, outside scroll) ---
func _build_adv_sticky_estimates() -> void:
	var est_top: int = 80 if _adv_hud_present else 8
	var est_bottom: int = est_top + 92
	adv_estimates_bar = PanelContainer.new()
	adv_estimates_bar.anchor_left = 0.0; adv_estimates_bar.anchor_right = 1.0
	adv_estimates_bar.offset_left = 20; adv_estimates_bar.offset_right = -20
	adv_estimates_bar.offset_top = est_top; adv_estimates_bar.offset_bottom = est_bottom
	add_child(adv_estimates_bar)

	# Styled background — dark panel with gold/amber border
	var style_box := StyleBoxFlat.new()
	style_box.bg_color = Color(0.12, 0.10, 0.08, 0.95)
	style_box.border_color = Color(0.85, 0.65, 0.15)
	style_box.set_border_width_all(2)
	style_box.set_corner_radius_all(8)
	style_box.set_content_margin_all(10)
	adv_estimates_bar.add_theme_stylebox_override("panel", style_box)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 4)
	adv_estimates_bar.add_child(outer_vbox)

	# Header row: title on left
	var header_lbl := Label.new()
	header_lbl.text = "LIVE ESTIMATES"
	header_lbl.add_theme_font_size_override("font_size", 13)
	header_lbl.add_theme_color_override("font_color", Color(0.85, 0.65, 0.15))
	header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(header_lbl)

	# Stats row
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	outer_vbox.add_child(row)

	# -- SRM --
	row.add_child(_est_stat_label("SRM:"))
	est_srm_label = _est_value_label("—")
	row.add_child(est_srm_label)
	srm_color_rect = ColorRect.new()
	srm_color_rect.custom_minimum_size = Vector2(30, 20)
	srm_color_rect.color = Color(1.0, 0.9, 0.4)
	row.add_child(srm_color_rect)
	var srm_help := Button.new()
	srm_help.text = "?"
	srm_help.custom_minimum_size = Vector2(24, 24)
	srm_help.pressed.connect(_show_srm_popup)
	row.add_child(srm_help)

	row.add_child(_est_divider())

	# -- ABV --
	row.add_child(_est_stat_label("ABV:"))
	est_abv_label = _est_value_label("—")
	row.add_child(est_abv_label)

	row.add_child(_est_divider())

	# -- IBU --
	row.add_child(_est_stat_label("IBU:"))
	ibu_value_label = _est_value_label("= 0")
	row.add_child(ibu_value_label)

	row.add_child(_est_divider())

	# -- Volume --
	row.add_child(_est_stat_label("Beer Out:"))
	est_volume_label = _est_value_label("—")
	row.add_child(est_volume_label)

	row.add_child(_est_divider())

	# -- Hop Load --
	row.add_child(_est_stat_label("Hop lb/bbl:"))
	est_hop_load_label = _est_value_label("—")
	est_hop_load_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	row.add_child(est_hop_load_label)

	# Warning label below stats
	style_warning_label = Label.new()
	style_warning_label.text = ""
	style_warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	style_warning_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3))
	style_warning_label.add_theme_font_size_override("font_size", 13)
	style_warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(style_warning_label)


# Helper: small stat name label for the estimates bar
func _est_stat_label(txt: String) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.7, 0.65, 0.5))
	return lbl

# Helper: big value label for the estimates bar
func _est_value_label(txt: String) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.95, 0.75))
	lbl.pivot_offset = Vector2(30, 12)  # center pivot for scale animation
	return lbl

# Helper: thin vertical divider between stats
func _est_divider() -> Control:
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(1, 22)
	sep.color = Color(0.4, 0.35, 0.25, 0.6)
	return sep


# ── Shake / pop animation for a label when its value changes ──
func _shake_label(lbl: Label) -> void:
	# Kill any running tween on this label first
	if lbl.has_meta("_shake_tween"):
		var old_tw = lbl.get_meta("_shake_tween")
		if old_tw != null and old_tw.is_valid():
			old_tw.kill()

	var tw := create_tween()
	tw.set_ease(Tween.EASE_OUT)
	tw.set_trans(Tween.TRANS_ELASTIC)
	lbl.set_meta("_shake_tween", tw)

	# Scale pop: 1.0 → 1.35 → 1.0 (elastic bounce)
	lbl.scale = Vector2(1.0, 1.0)
	tw.tween_property(lbl, "scale", Vector2(1.35, 1.35), 0.15).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(lbl, "scale", Vector2(1.0, 1.0), 0.4).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_ELASTIC)

	# Color flash: bright gold → back to normal
	var original_color := Color(1.0, 0.95, 0.75)
	var flash_color := Color(1.0, 0.8, 0.1)
	lbl.add_theme_color_override("font_color", flash_color)

	var tw2 := create_tween()
	tw2.tween_interval(0.1)
	tw2.tween_callback(func(): lbl.add_theme_color_override("font_color", original_color))


# Fire shakes one at a time with a staggered delay between each
func _fire_staggered_shakes(queue: Array) -> void:
	var delay := 0.0
	for lbl in queue:
		if delay <= 0.0:
			_shake_label(lbl)
		else:
			# Use a tween to delay the shake
			var dtw := create_tween()
			var captured_lbl = lbl  # capture for lambda
			dtw.tween_interval(delay)
			dtw.tween_callback(func():
				if is_instance_valid(captured_lbl):
					_shake_label(captured_lbl)
			)
		delay += 0.25

# --- Adv: Hops ---
func _build_adv_hop_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("5) Hops — Bitterness"))
	var ibu_note := Label.new()
	ibu_note.text = "Set how bitter your beer is as a % of this style's IBU range, then split across additions."
	ibu_note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	ibu_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(ibu_note)
	var ibu_row := HBoxContainer.new()
	ibu_row.add_theme_constant_override("separation", 8)
	parent.add_child(ibu_row)
	ibu_row.add_child(_label("Bitterness:", 100))
	ibu_pct_slider = HSlider.new()
	ibu_pct_slider.min_value = 0.0; ibu_pct_slider.max_value = 100.0
	ibu_pct_slider.step = 1.0; ibu_pct_slider.value = 50.0
	ibu_pct_slider.custom_minimum_size = Vector2(350, 0)
	ibu_pct_slider.value_changed.connect(func(_v): _recalculate_advanced())
	ibu_row.add_child(ibu_pct_slider)
	ibu_pct_label = _label("50 %", 60)
	ibu_row.add_child(ibu_pct_label)
	# IBU value now shown in the sticky estimates bar at top

	parent.add_child(_section_header("   Hop Additions (split the IBUs)"))
	hop_addition_container = VBoxContainer.new()
	hop_addition_container.add_theme_constant_override("separation", 8)
	parent.add_child(hop_addition_container)
	var add_btn := Button.new()
	add_btn.text = "+ Add Hop Addition"
	add_btn.pressed.connect(func(): _add_adv_hop_addition("Custom", 30))
	parent.add_child(add_btn)

func _add_adv_default_hop_additions() -> void:
	_add_adv_hop_addition("Bitter",    STEP_BITTER)
	_add_adv_hop_addition("Late",      STEP_LATE)
	_add_adv_hop_addition("Whirlpool", STEP_WHIRLPOOL)

func _add_adv_hop_addition(addition_name: String, boil_min: int) -> void:
	var panel := PanelContainer.new()
	hop_addition_container.add_child(panel)
	var inner := VBoxContainer.new()
	panel.add_child(inner)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	inner.add_child(header)
	var title_label := _label("%s @ %d min" % [addition_name, boil_min], 160)
	title_label.add_theme_font_size_override("font_size", 16)
	header.add_child(title_label)
	header.add_child(_label("IBU share %:", 90))
	var share_spin := SpinBox.new()
	share_spin.min_value = 0; share_spin.max_value = 100; share_spin.step = 5
	if boil_min == STEP_BITTER: share_spin.value = 70
	elif boil_min == STEP_LATE: share_spin.value = 25
	else: share_spin.value = 5
	header.add_child(share_spin)
	var ibu_label := _label("= 0 IBU", 80)
	ibu_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	header.add_child(ibu_label)
	var total_weight_label := _label("0.00 lbs total", 140)
	header.add_child(total_weight_label)
	var remove_btn := Button.new()
	remove_btn.text = "Remove"
	header.add_child(remove_btn)
	var hop_rows_container := VBoxContainer.new()
	inner.add_child(hop_rows_container)
	var add_row_btn := Button.new()
	add_row_btn.text = "+ Add Hop to This Addition"
	inner.add_child(add_row_btn)
	var addition_entry = {
		"panel": panel, "boil_min": boil_min, "share_spin": share_spin,
		"ibu_label": ibu_label, "total_label": total_weight_label,
		"rows_container": hop_rows_container, "hop_rows": [],
	}
	hop_additions.append(addition_entry)
	share_spin.value_changed.connect(func(_v): _recalculate_advanced())
	add_row_btn.pressed.connect(func(): _add_adv_hop_row(addition_entry))
	remove_btn.pressed.connect(func():
		panel.queue_free()
		hop_additions.erase(addition_entry)
		_recalculate_advanced()
	)
	_add_adv_hop_row(addition_entry)

func _add_adv_hop_row(addition_entry: Dictionary) -> void:
	var row := HBoxContainer.new()
	addition_entry["rows_container"].add_child(row)
	var dd := OptionButton.new()
	dd.custom_minimum_size = Vector2(180, 0)
	HopDatabase.fill_dropdown(dd)   # family headings, A–Z
	row.add_child(dd)
	row.add_child(_label("Share %:", 60))
	var share_slider := HSlider.new()
	share_slider.min_value = 1.0; share_slider.max_value = 100.0
	share_slider.value = 100.0; share_slider.step = 1.0
	share_slider.custom_minimum_size = Vector2(200, 0)
	row.add_child(share_slider)
	var share_label := _label("100 %", 50)
	row.add_child(share_label)
	var weight_label := _label("0.00 lbs", 80)
	row.add_child(weight_label)
	var remove_btn := Button.new()
	remove_btn.text = "X"
	row.add_child(remove_btn)
	var row_entry = { "hbox": row, "dropdown": dd, "share_slider": share_slider,
		"share_label": share_label, "weight_label": weight_label }
	addition_entry["hop_rows"].append(row_entry)
	dd.item_selected.connect(func(_i): _recalculate_advanced())
	share_slider.value_changed.connect(func(_v): _recalculate_advanced())
	remove_btn.pressed.connect(func():
		row.queue_free()
		addition_entry["hop_rows"].erase(row_entry)
		_recalculate_advanced()
	)
	_recalculate_advanced()

# --- Adv: Dry Hops ---
func _build_adv_dry_hop_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("6) Dry Hops"))
	dry_hop_container = VBoxContainer.new()
	parent.add_child(dry_hop_container)
	var add_btn := Button.new()
	add_btn.text = "+ Add Dry Hop"
	add_btn.pressed.connect(_add_adv_dry_hop_row)
	parent.add_child(add_btn)

func _add_adv_dry_hop_row() -> void:
	var row := HBoxContainer.new()
	dry_hop_container.add_child(row)
	var dd := OptionButton.new()
	dd.custom_minimum_size = Vector2(200, 0)
	HopDatabase.fill_dropdown(dd)   # family headings, A–Z
	row.add_child(dd)
	row.add_child(_label("Amount (lbs):", 100))
	var lb_spin := SpinBox.new()
	lb_spin.min_value = 0.0; lb_spin.max_value = 40.0
	lb_spin.step = 0.25; lb_spin.value = 1.0
	row.add_child(lb_spin)
	var remove_btn := Button.new()
	remove_btn.text = "X"
	row.add_child(remove_btn)
	var entry = { "hbox": row, "dropdown": dd, "lb_spin": lb_spin }
	dry_hop_rows.append(entry)
	remove_btn.pressed.connect(func():
		row.queue_free()
		dry_hop_rows.erase(entry)
	)

# --- Adv: Yeast ---
func _build_adv_yeast_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("7) Yeast"))
	var row := HBoxContainer.new()
	parent.add_child(row)
	row.add_child(_label("Yeast:", 140))
	yeast_dropdown = OptionButton.new()
	yeast_dropdown.custom_minimum_size = Vector2(280, 0)
	row.add_child(yeast_dropdown)
	yeast_dropdown.item_selected.connect(_on_adv_yeast_selected)

	# Substitution hint label (shown when using a backup yeast)
	yeast_sub_hint_label = Label.new()
	yeast_sub_hint_label.text = ""
	yeast_sub_hint_label.add_theme_font_size_override("font_size", 13)
	yeast_sub_hint_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	parent.add_child(yeast_sub_hint_label)

	# Brewing enzyme additives — flag which ones this recipe calls for
	_build_enzyme_checks(parent, adv_enzyme_checks)


# --- Adv: Population ---
func _populate_adv_style_dropdown() -> void:
	style_dropdown.clear()
	for style in BeerStyleDatabase.all_styles():
		style_dropdown.add_item(style.style_name)
	_on_adv_style_selected(0)

func _populate_adv_base_malt_dropdown() -> void:
	base_malt_dropdown.clear()
	for g in GrainDatabase.base_malts():
		base_malt_dropdown.add_item(g.display_name)

func _populate_adv_yeast_dropdown() -> void:
	yeast_dropdown.clear()
	for y in YeastDatabase.all_yeasts():
		yeast_dropdown.add_item(y.display_name)


# --- Adv: Style Selected ---
func _on_adv_style_selected(_index: int) -> void:
	var style_name = style_dropdown.get_item_text(style_dropdown.selected)
	var style = BeerStyleDatabase.get_style(style_name)
	if style == null: return
	style_abv_min = style.abv_min; style_abv_max = style.abv_max
	style_ibu_min = style.ibu_min; style_ibu_max = style.ibu_max
	style_srm_min = style.srm_min; style_srm_max = style.srm_max
	var ls = get_node_or_null("/root/LearnedStyles")
	var learned = ls != null and ls.is_learned(style_name)
	if learned:
		abv_hint_label.text   = "%.1f – %.1f %%" % [style.abv_min, style.abv_max]
		ibu_hint_label.text   = "%d – %d" % [style.ibu_min, style.ibu_max]
		srm_hint_label.text   = "%d – %d" % [style.srm_min, style.srm_max]
		yeast_hint_label.text = YeastDatabase.family_name(style.yeast)
	else:
		abv_hint_label.text   = "? (unlearned)"
		ibu_hint_label.text   = "? (unlearned)"
		srm_hint_label.text   = "? (unlearned)"
		yeast_hint_label.text = "? (unlearned)"
	_mash_temp_f = -1.0
	if ibu_pct_slider:
		ibu_pct_slider.value = 50.0
	if water_hint_label:
		water_hint_label.text = _water_hint(style_name)
	_update_yeast_sub_hint()
	_recalculate_advanced()
	_refresh_plan_note()

func _on_adv_yeast_selected(_index: int) -> void:
	_update_yeast_sub_hint()
	_recalculate_advanced()

## Update the yeast substitution hint label based on the current style + yeast selection.
func _update_yeast_sub_hint() -> void:
	if yeast_sub_hint_label == null or yeast_dropdown == null or style_dropdown == null:
		return
	var style_name = style_dropdown.get_item_text(style_dropdown.selected)
	var yeast_name = yeast_dropdown.get_item_text(yeast_dropdown.selected)
	var yeast = YeastDatabase.get_yeast_by_display(yeast_name)
	if yeast == null:
		yeast_sub_hint_label.text = ""
		return
	var msg = BeerStyleDatabase.get_yeast_sub_message(style_name, yeast.family)
	yeast_sub_hint_label.text = msg
	# Color code: green for ideal, yellow for minor, orange for major, red for not allowed
	var penalty = BeerStyleDatabase.get_yeast_penalty(style_name, yeast.family)
	if penalty == 0.0:
		yeast_sub_hint_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	elif penalty <= 0.05:
		yeast_sub_hint_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4))
	elif penalty <= 0.10:
		yeast_sub_hint_label.add_theme_color_override("font_color", Color(1.0, 0.75, 0.3))
	elif penalty <= 0.15:
		yeast_sub_hint_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.2))
	elif penalty > 0.15:
		yeast_sub_hint_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	else:
		yeast_sub_hint_label.add_theme_color_override("font_color", Color(0.8, 0.3, 0.3))

func _refresh_grain_range() -> void:
	var spec = BrewhouseSpec.for_size(brewhouse_size_bbl)
	grain_slider.min_value = spec.grain_min_lbs
	grain_slider.max_value = spec.grain_max_lbs
	if grain_slider.value < spec.grain_min_lbs or grain_slider.value > spec.grain_max_lbs:
		grain_slider.value = (spec.grain_min_lbs + spec.grain_max_lbs) / 2.0
	grain_range_label.text = "(range: %d – %d lbs)" % [spec.grain_min_lbs, spec.grain_max_lbs]
	if water_slider != null:
		var wmin = brewhouse_size_bbl * 0.5
		var wmax = brewhouse_size_bbl * 1.5
		water_slider.min_value = wmin; water_slider.max_value = wmax
		if water_slider.value < wmin or water_slider.value > wmax:
			water_slider.value = float(brewhouse_size_bbl)
		water_range_label.text = "(range: %.1f – %.1f BBL)" % [wmin, wmax]


# --- Adv: Calculations ---
func _recalculate_advanced() -> void:
	if base_malt_pct_label != null:
		base_malt_pct_label.text = "%d %%" % int(base_malt_slider.value)
	for r in specialty_rows:
		r["label"].text = "%d %%" % int(r["slider"].value)
	if grain_value_label != null:
		grain_value_label.text = "%d lbs" % int(grain_slider.value)

	var total_grain = grain_slider.value
	var base_pct = base_malt_slider.value / 100.0
	var specialty_total_pct = 0.0
	for r in specialty_rows:
		specialty_total_pct += r["slider"].value / 100.0
	var used_base_pct = clamp(base_pct, 0.0, 1.0 - specialty_total_pct)

	var water_bbl = water_slider.value if water_slider != null else float(brewhouse_size_bbl)
	if water_value_label != null:
		water_value_label.text = "%.1f BBL" % water_bbl
	var vol_gal = water_bbl * GALS_PER_BBL

	var mill_eff = _effective_mill_eff(mill_type)
	var mill_norm = clamp((mill_eff - 0.65) / 0.20, 0.0, 1.0)

	var mcu := 0.0
	var gravity_points := 0.0
	var base_idx = base_malt_dropdown.selected
	if base_idx >= 0:
		var base_grain: GrainDatabase.Grain = GrainDatabase.base_malts()[base_idx]
		var weight = total_grain * used_base_pct
		mcu += (weight * base_grain.lovibond) / vol_gal
		var eff_base = lerp(base_grain.efficiency_min, base_grain.efficiency_max, mill_norm)
		gravity_points += weight * base_grain.ppg * eff_base
	for r in specialty_rows:
		var di = r["dropdown"].selected
		if di < 0: continue
		var g: GrainDatabase.Grain = GrainDatabase.all_additions()[di]
		var weight = total_grain * (r["slider"].value / 100.0)
		mcu += (weight * g.lovibond) / vol_gal
		var eff_s = lerp(g.efficiency_min, g.efficiency_max, mill_norm)
		gravity_points += weight * g.ppg * eff_s

	var srm = 1.4922 * pow(max(mcu, 0.01), 0.6859)
	var new_srm_text = "%.1f" % srm
	if srm_color_rect:
		srm_color_rect.color = _srm_to_color(srm)

	var og = 1.0 + gravity_points / (vol_gal * 1000.0)
	var attenuation = 0.75
	var yi = yeast_dropdown.selected if yeast_dropdown != null else -1
	if yi >= 0:
		var y: YeastDatabase.Yeast = YeastDatabase.all_yeasts()[yi]
		attenuation = y.attenuation
	var fg = og - (og - 1.0) * attenuation
	var est_abv = (og - fg) * 131.25
	var new_abv_text = "%.2f %%" % est_abv

	var grain_loss_bbl = (total_grain * 0.12) / GALS_PER_BBL
	var out_bbl = max(water_bbl - grain_loss_bbl, 0.1)
	var new_vol_text = "%.1f BBL" % out_bbl

	_update_adv_style_warnings(est_abv, srm)

	var target_ibu = lerp(float(style_ibu_min), float(style_ibu_max), ibu_pct_slider.value / 100.0)
	if ibu_pct_label:
		ibu_pct_label.text = "%d %%" % int(ibu_pct_slider.value)
	var new_ibu_text = "= %d IBU" % int(target_ibu)

	# ── Staggered shake queue: collect changed labels, fire one at a time ──
	var shake_queue: Array = []  # [{label, text, prev_key}]
	# Order: SRM → ABV → IBU → Beer Out
	if est_srm_label and new_srm_text != _prev_est_srm:
		est_srm_label.text = new_srm_text
		if _prev_est_srm != "":
			shake_queue.append(est_srm_label)
		_prev_est_srm = new_srm_text
	if est_abv_label and new_abv_text != _prev_est_abv:
		est_abv_label.text = new_abv_text
		_refresh_plan_note()
		if _prev_est_abv != "":
			shake_queue.append(est_abv_label)
		_prev_est_abv = new_abv_text
	if ibu_value_label and new_ibu_text != _prev_est_ibu:
		ibu_value_label.text = new_ibu_text
		if _prev_est_ibu != "":
			shake_queue.append(ibu_value_label)
		_prev_est_ibu = new_ibu_text
	if est_volume_label and new_vol_text != _prev_est_vol:
		est_volume_label.text = new_vol_text
		if _prev_est_vol != "":
			shake_queue.append(est_volume_label)
		_prev_est_vol = new_vol_text

	# Fire shakes with staggered delays (0.0s, 0.25s, 0.5s, 0.75s)
	if shake_queue.size() > 0:
		_fire_staggered_shakes(shake_queue)

	var total_addition_share := 0.0
	for addition in hop_additions:
		total_addition_share += addition["share_spin"].value
	if total_addition_share <= 0.0:
		total_addition_share = 1.0
	for addition in hop_additions:
		var addition_pct = addition["share_spin"].value / total_addition_share
		var addition_ibu = target_ibu * addition_pct
		addition["ibu_label"].text = "= %d IBU" % int(addition_ibu)
		var total_oz = _ibu_to_total_oz(addition_ibu, addition["boil_min"], addition)
		_distribute_adv_hop_weights(addition, total_oz)
		addition["total_label"].text = "%.2f lbs total" % (total_oz / 16.0)

	# ── Hop Load (lb/bbl) — sum all boil addition lbs + dry hop lbs ──
	var adv_total_hop_oz: float = 0.0
	for addition in hop_additions:
		for hr in addition.get("hop_rows", []):
			var wt: String = hr["weight_label"].text
			var lbs_str = wt.replace(" lbs", "").replace("lbs", "").strip_edges()
			if lbs_str.is_valid_float():
				adv_total_hop_oz += lbs_str.to_float() * 16.0  # lbs → oz
	for row in dry_hop_rows:
		if row.has("lb_spin"):
			adv_total_hop_oz += row["lb_spin"].value * 16.0
	var adv_hop_load := HopYield.calculate_hop_load_lb_per_bbl(adv_total_hop_oz, float(brewhouse_size_bbl))
	if est_hop_load_label:
		var new_hop_text: String
		var yk = get_node_or_null("/root/YeastKnowledge")
		if yk and yk.has_yield_knowledge():
			var adv_yield := HopYield.calculate_yield(adv_hop_load, false)
			new_hop_text = "%.2f (yield est. %.0f%%)" % [adv_hop_load, adv_yield * 100.0]
		else:
			new_hop_text = "%.2f" % adv_hop_load
		if new_hop_text != est_hop_load_label.text:
			est_hop_load_label.text = new_hop_text

	# Live flavor spider chart — full advanced grain bill + hop schedule + yeast.
	if flavor_chart:
		var recipe_obj := _build_adv_recipe_obj()
		var profile := FlavorResolver.resolve(recipe_obj)
		var body := recipe_obj.get_body_score()
		var rd := FlavorRadar.from_profile(profile, target_ibu, body)
		flavor_chart.set_data(rd)
		_last_flavor_profile = profile
		_last_flavor_ibu = target_ibu
		_last_flavor_body = body


func _update_adv_style_warnings(est_abv: float, est_srm: float) -> void:
	if style_warning_label == null: return
	var warnings: Array = []
	if est_abv < style_abv_min - 0.1:
		warnings.append("ABV (%.1f%%) is below style minimum (%.1f%%). Add more grain or reduce water." % [est_abv, style_abv_min])
	elif est_abv > style_abv_max + 0.1:
		warnings.append("ABV (%.1f%%) is above style maximum (%.1f%%). Reduce grain or add more water." % [est_abv, style_abv_max])
	if est_srm < style_srm_min - 0.5:
		warnings.append("Color (SRM %.0f) is lighter than style spec (%d). Add dark specialty malt." % [est_srm, style_srm_min])
	elif est_srm > style_srm_max + 0.5:
		warnings.append("Color (SRM %.0f) is darker than style spec (%d). Reduce dark malt or add more water." % [est_srm, style_srm_max])
	if warnings.is_empty():
		style_warning_label.text = ""
	else:
		style_warning_label.text = " | ".join(PackedStringArray(warnings))


func _ibu_to_total_oz(target_ibu: float, boil_min: int, addition: Dictionary) -> float:
	if target_ibu <= 0.0 or addition["hop_rows"].is_empty(): return 0.0
	var util = (1.0 - exp(-0.04 * boil_min)) / 4.15
	if util <= 0.0001: return 0.0
	var vol_gal = brewhouse_size_bbl * GALS_PER_BBL
	var total_share := 0.0
	for r in addition["hop_rows"]:
		total_share += r["share_slider"].value
	if total_share <= 0.0: return 0.0
	var weighted_aa := 0.0
	for r in addition["hop_rows"]:
		var dd_idx = r["dropdown"].selected
		if dd_idx < 0: continue
		var hop = HopDatabase.get_hop_by_display(r["dropdown"].get_item_text(dd_idx))   # list is grouped, not all_hops() order
		if hop == null: continue
		weighted_aa += hop.alpha_acid_pct() * (r["share_slider"].value / total_share)
	if weighted_aa <= 0.0: return 0.0
	return (target_ibu * vol_gal) / (weighted_aa * util * 74.89)

func _distribute_adv_hop_weights(addition: Dictionary, total_oz: float) -> void:
	var total_share := 0.0
	for r in addition["hop_rows"]:
		total_share += r["share_slider"].value
	for r in addition["hop_rows"]:
		var share = 0.0 if total_share <= 0.0 else r["share_slider"].value / total_share
		var oz = total_oz * share
		r["share_label"].text  = "%d %%" % int(r["share_slider"].value)
		r["weight_label"].text = "%.2f lbs" % (oz / 16.0)


# --- Adv: Save ---
func _on_adv_save() -> void:
	if _has_saved:
		return
	_has_saved = true
	var recipe := _adv_recipe()
	recipe_saved.emit(recipe)
	print("[RecipeCreation-Advanced] Saved: ", recipe)
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib: lib.add_recipe(recipe)
	_open_label_editor(recipe)
	# Saving is done — close the recipe page (and, via recipe_saved, the computer)
	# so the player can't accidentally save the same recipe several times.
	_on_close_pressed()

## The recipe on the page right now.
func _adv_recipe() -> Dictionary:
	var target_ibu = lerp(float(style_ibu_min), float(style_ibu_max), ibu_pct_slider.value / 100.0)
	var recipe = {
		"name":              name_edit.text,
		"mode":              "advanced",
		"style":             style_dropdown.get_item_text(style_dropdown.selected),
		"brewhouse_size":    brewhouse_size_bbl,
		"mill_type":         mill_type,
		"grain_total_lbs":   grain_slider.value,
		"water_bbl":         water_slider.value if water_slider != null else float(brewhouse_size_bbl),
		"base_malt":         base_malt_dropdown.get_item_text(base_malt_dropdown.selected),
		"base_malt_pct":     base_malt_slider.value,
		"specialty_malts":   _serialize_adv_specialty(),
		"hop_additions":     _serialize_adv_hops(),
		"dry_hops":          _serialize_adv_dry_hops(),
		"yeast":             yeast_dropdown.get_item_text(yeast_dropdown.selected),
		"target_ibu":        int(target_ibu),
		"ibu_pct":           ibu_pct_slider.value,
		"est_srm":           est_srm_label.text,
		"est_abv":           est_abv_label.text,
		"est_volume":        est_volume_label.text,
		# Label color stored as HTML hex so it survives JSON serialization
		"label_color":       label_color_picker.color.to_html() if label_color_picker else "d4a832ff",
	}
	_apply_enzyme_flags(recipe, adv_enzyme_checks)
	_apply_plan_flags(recipe)
	_attach_flavor(recipe)
	_keep_history(recipe)
	return recipe

# Opens the Livery Editor in label mode for the just-saved recipe. The design is
# written back onto the recipe dict (the same instance RecipeLibrary stores), so
# it rides along into the save file. Seeds the body color from the label color.
func _open_label_editor(recipe: Dictionary) -> void:
	var editor_script: Script = load("res://scripts/ui/livery/livery_editor.gd")
	if editor_script == null:
		return
	var seed_design: Dictionary = recipe.get("livery", {})
	if seed_design.is_empty():
		seed_design = { "base_color": str(recipe.get("label_color", "d4a832ff")) }
		if bool(recipe.get("bottle_release", false)):      # a release beer starts out in the big bottle, dipped
			seed_design["container"] = LiveryDesign.ContainerType.BOTTLE_22
			seed_design["waxed"] = true
	# The beer seen through a clear bottle is THIS recipe's colour (est. SRM).
	seed_design = seed_design.duplicate(true)
	var srm_txt := str(recipe.get("est_srm", "")).strip_edges()
	if srm_txt.is_valid_float():
		seed_design["beer_srm"] = srm_txt.to_float()
	var editor: CanvasLayer = CanvasLayer.new()
	editor.set_script(editor_script)
	editor.setup(1, seed_design, str(recipe.get("name", "")))   # 1 = Mode.LABEL
	editor.design_saved.connect(func(d: Dictionary):
		recipe["livery"] = d
	)
	var host := get_tree().current_scene
	if host:
		host.add_child(editor)

func _serialize_adv_specialty() -> Array:
	var out = []
	for r in specialty_rows:
		out.append({ "name": r["dropdown"].get_item_text(r["dropdown"].selected), "pct": r["slider"].value })
	return out

func _serialize_adv_hops() -> Array:
	var out = []
	for addition in hop_additions:
		var rows = []
		for r in addition["hop_rows"]:
			rows.append({ "hop": r["dropdown"].get_item_text(r["dropdown"].selected),
				"share": r["share_slider"].value, "weight": r["weight_label"].text })
		out.append({ "boil_min": addition["boil_min"], "ibu_share": addition["share_spin"].value,
			"ibu": addition["ibu_label"].text, "total": addition["total_label"].text, "rows": rows })
	return out

func _serialize_adv_dry_hops() -> Array:
	var out = []
	for r in dry_hop_rows:
		out.append({ "hop": r["dropdown"].get_item_text(r["dropdown"].selected), "lbs": r["lb_spin"].value })
	return out


# =============================================================================
#  NEXT FEST + WHAT PEOPLE SAID (shared)
# =============================================================================
## A style from the "Next FEST" list.
func _pick_style(style_name: String) -> void:
	for i in style_dropdown.item_count:
		if style_dropdown.get_item_text(i) == style_name:
			style_dropdown.select(i)
			if current_mode == Mode.ADVANCED:
				_on_adv_style_selected(i)
			else:
				_on_easy_style_selected(i)
			return

func _mash_temp_now() -> float:
	if _mash_temp_f > 0.0:
		return _mash_temp_f
	return RecipeAdvice.mash_temp({"style": style_dropdown.get_item_text(style_dropdown.selected)} if style_dropdown.selected >= 0 else {})

## What a recipe keeps from the one it was made from.
func _keep_history(recipe: Dictionary) -> void:
	if _mash_temp_f > 0.0:
		recipe["mash_temp_f"] = _mash_temp_f
	if _pending_recipe.is_empty():
		return
	var was := str(_pending_recipe.get("name", ""))
	recipe["based_on"] = was if was != str(recipe["name"]) else str(_pending_recipe.get("based_on", ""))
	if not (_pending_recipe.get("livery", {}) as Dictionary).is_empty():
		recipe["livery"] = (_pending_recipe["livery"] as Dictionary).duplicate(true)     # the new version starts with the same label

## A new version shows the notes of the beer it came from until it has its own.
func _find_notes() -> void:
	var fd = get_node_or_null("/root/FestDay")
	if fd == null:
		return
	_notes = fd.notes_on(str(_pending_recipe.get("name", "")))
	if _notes.is_empty():
		_notes = fd.notes_on(str(_pending_recipe.get("based_on", "")))
	_fill_notes()
	if not _notes.is_empty():
		_show_notes_first.call_deferred()

## Open at the top of the page, on the first change to try.
func _show_notes_first() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	for b in _notes_box.find_children("*", "Button", true, false):
		b.grab_focus()
		break
	await get_tree().process_frame
	scroll.scroll_vertical = 0

func _fill_notes() -> void:
	for c in _notes_box.get_children():
		_notes_box.remove_child(c)
		c.queue_free()
	if _notes.is_empty():
		return
	_notes_box.add_theme_constant_override("separation", 10)
	_notes_box.add_child(_section_header("💬 What people said at %s" % str(_notes[-1]["fest"])))
	_notes_box.add_child(_label("Press a change to try it. Nothing is saved until you press Save Recipe."))
	var now := _easy_recipe() if current_mode == Mode.EASY else _adv_recipe()
	for row in RecipeAdvice.review(now, _notes):
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 12)
		_notes_box.add_child(line)
		var said := _label("%s\n%s" % [row["text"], ", ".join(row["who"])], 520)
		said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_child(said)
		var fix := str(row["fix"])
		if row["can"] and not _tried.has(fix):
			var b := Button.new()
			b.text = str(row["change"])
			b.custom_minimum_size = Vector2(340, 40)
			b.pressed.connect(_try_change.bind(fix))
			line.add_child(b)
		else:
			var tip := _label("✔ " + str(_tried[fix]) if _tried.has(fix) else str(row["change"]), 340)
			tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			tip.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6) if _tried.has(fix) else Color(0.75, 0.7, 0.55))
			line.add_child(tip)

## Make one suggested change to the recipe on the page. The beer they tasted stays as it
## was: this becomes a new version of it.
func _try_change(fix: String) -> void:
	var easy := current_mode == Mode.EASY
	var c := RecipeAdvice.change_for(_easy_recipe() if easy else _adv_recipe(), fix)
	if not c["can"]:
		return
	_tried[fix] = c["text"]
	var r: Dictionary = c["recipe"]
	if str(r["name"]) == str(_pending_recipe.get("name", "")):
		var lib = get_node_or_null("/root/RecipeLibrary")
		r["name"] = RecipeAdvice.next_name(str(r["name"]), lib.get_names() if lib else [])
	if easy:
		_load_easy_recipe(r)
	else:
		_load_advanced_recipe(r)
	_fill_notes()
	for b in _notes_box.find_children("*", "Button", true, false):      # the pressed one is gone
		b.grab_focus()
		return
	save_button.grab_focus()


# =============================================================================
#  CLOSE / TOAST (shared)
# =============================================================================
func _on_close_pressed() -> void:
	closed.emit()
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	queue_free()

func _show_toast(msg: String) -> void:
	var l := Label.new()
	l.text = msg
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
	l.position = Vector2(get_viewport().get_visible_rect().size.x / 2.0 - 80, 80)
	add_child(l)
	await get_tree().create_timer(2.0).timeout
	if is_instance_valid(l):
		l.queue_free()
