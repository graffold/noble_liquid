# brewhouse_menu.gd
# Small popup menu shown when the player clicks/interacts with the Brewhouse.
# Shows:
#   - "Recipe Creation" button (always available)
#   - "Brew" button (disabled for now — feature not built yet)
#   - "Close" button
#
# Pass the brewhouse size when instancing:
#   var menu = preload("res://scenes/brewhouse_menu.tscn").instantiate()
#   menu.brewhouse_size_bbl = 5
#   add_child(menu)
extends CanvasLayer

@export var brewhouse_size_bbl: int = 5
@export var mill_type: String = "2-roller"
@export var is_brewing: bool = false   # if true, Recipe Creation + Brew are both disabled

## The BrewhouseManager for the rig this menu controls. Set by whoever opens the
## menu (from the clicked brewhouse's site). Falls back to the first manager for
## the single-brewhouse case. Keeps concurrent brews on separate rigs isolated.
var brew_manager: BrewhouseManager = null

func _manager() -> BrewhouseManager:
	if brew_manager != null and is_instance_valid(brew_manager):
		return brew_manager
	var nodes = get_tree().get_nodes_in_group("brewhouse_manager")
	return nodes[0] as BrewhouseManager if not nodes.is_empty() else null

signal opened_recipe_creation
signal started_weigh_malt
signal started_weigh_hops
signal started_brew(recipe_name: String)
signal closed

var recipe_scene: PackedScene = preload("res://scenes/recipe_creation.tscn")
var weigh_grain_scene: PackedScene = null   # loaded at runtime in _ready()

func _ready() -> void:
	# Keep processing while the tree is paused so WASD nav still works.
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	# Load the weigh grain scene at runtime (safe if file doesn't exist yet)
	if ResourceLoader.exists("res://scenes/weigh_grain_minigame.tscn"):
		weigh_grain_scene = load("res://scenes/weigh_grain_minigame.tscn")
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()
	MenuStack.focus_first_control(self)

func _build_ui() -> void:
	# Dimmed background
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	# Centered panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 320)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -210
	panel.offset_top    = -160
	panel.offset_right  = 210
	panel.offset_bottom = 160
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "BREWHOUSE (%d BBL)" % brewhouse_size_bbl
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var recipe_btn := Button.new()
	recipe_btn.text = "Recipe Creation"
	recipe_btn.custom_minimum_size = Vector2(0, 44)
	recipe_btn.disabled = is_brewing
	recipe_btn.pressed.connect(_open_recipe_creation)
	vbox.add_child(recipe_btn)

	# Weighing malt/hops is done at the scales / computer, NOT from the brewhouse.

	# Grain Out — offered from the brewhouse menu whenever THIS rig's mash tun
	# still holds spent grain, so it works from anywhere on the rig (mash tun,
	# boil kettle, whirlpool) instead of only when the tun itself wins the click.
	var grain_tun := _spent_grain_mash_tun()
	if grain_tun != null:
		var size_label := "Rake by Hand" if brewhouse_size_bbl <= 5 else ("Open Man Way" if brewhouse_size_bbl <= 15 else "Power Rakes")
		var grain_btn := Button.new()
		grain_btn.text = "Grain Out (%s)" % size_label
		grain_btn.custom_minimum_size = Vector2(0, 44)
		grain_btn.tooltip_text = "Clear the spent grain out of the mash tun"
		var tun_ref = grain_tun
		grain_btn.pressed.connect(func(): _start_grain_out(tun_ref))
		vbox.add_child(grain_btn)

	var brew_btn := Button.new()
	brew_btn.text = "Brew"
	brew_btn.custom_minimum_size = Vector2(0, 44)
	var brew_reason := _brew_block_reason()
	brew_btn.disabled = brew_reason != ""
	if brew_reason != "":
		brew_btn.tooltip_text = brew_reason
	brew_btn.pressed.connect(_open_brew)
	vbox.add_child(brew_btn)

	# When Brew is greyed out, spell out WHY right under the button — a tooltip
	# alone is invisible when the menu is navigated by keyboard.
	if brew_reason != "":
		var reason_lbl := Label.new()
		reason_lbl.text = "⚠ " + brew_reason
		reason_lbl.add_theme_font_size_override("font_size", 12)
		reason_lbl.add_theme_color_override("font_color", Color(1.0, 0.7, 0.4))
		reason_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		reason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reason_lbl.custom_minimum_size = Vector2(380, 0)
		vbox.add_child(reason_lbl)

	# "Attach Hose to Outlet" / "Detach Hose" — only if the brewhouse has a vessel with an output valve
	var outlet_vessel = _find_output_valve_vessel()
	if outlet_vessel != null:
		var has_hose = _vessel_has_hose(outlet_vessel)
		if not has_hose:
			var hose_btn := Button.new()
			hose_btn.text = "Attach Hose to Outlet"
			hose_btn.custom_minimum_size = Vector2(0, 44)
			hose_btn.tooltip_text = "Connect a hose to the boil kettle outlet"
			var vessel_ref = outlet_vessel  # capture for lambda
			hose_btn.pressed.connect(func():
				_start_hose_from_outlet(vessel_ref)
			)
			vbox.add_child(hose_btn)

		var detach_btn := Button.new()
		detach_btn.text = "Detach Hose"
		detach_btn.custom_minimum_size = Vector2(0, 44)
		detach_btn.disabled = not has_hose
		detach_btn.tooltip_text = "Disconnect the hose from the boil kettle" if has_hose else "No hose attached"
		var vessel_ref2 = outlet_vessel
		detach_btn.pressed.connect(func():
			_detach_hose_from_vessel(vessel_ref2)
			_on_close()
		)
		vbox.add_child(detach_btn)

	_add_move_sell_buttons(vbox)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(_on_close)
	vbox.add_child(close_btn)

## Move / sell this rig. Selling is blocked when it would leave 0 brewhouses.
func _add_move_sell_buttons(vbox: VBoxContainer) -> void:
	var site := _menu_site()
	var move_btn := Button.new()
	move_btn.text = "Move Brewhouse"
	move_btn.custom_minimum_size = Vector2(0, 40)
	var move_why := BrewhouseCommerce.move_block_reason(site)
	move_btn.disabled = site == null or move_why != ""
	move_btn.tooltip_text = "Pick up and reposition this whole brewhouse" if not move_btn.disabled else move_why
	move_btn.pressed.connect(func() -> void:
		var why := BrewhouseCommerce.move_block_reason(site)
		if why != "":
			var gm = get_node_or_null("/root/GameManager")
			if gm and gm.has_method("show_toast"):
				gm.show_toast(why, 3.0)
			return
		_on_close()
		var vmm = get_node_or_null("/root/VesselMoveManager")
		if vmm and site != null and vmm.has_method("start_move"):
			var b = vmm.brewery_bounds() if vmm.has_method("brewery_bounds") else Rect2()
			vmm.start_move(site, b)
	)
	vbox.add_child(move_btn)

	var sell_btn := Button.new()
	var price := int(BrewhouseCommerce.sell_value(site)) if site != null else 0
	sell_btn.text = "Sell Brewhouse ($%d)" % price
	sell_btn.custom_minimum_size = Vector2(0, 40)
	var sell_why := BrewhouseCommerce.sell_block_reason(get_tree(), site)
	sell_btn.disabled = sell_why != ""
	sell_btn.tooltip_text = "Sell this brewhouse and keep at least one" if sell_why == "" else sell_why
	sell_btn.pressed.connect(func() -> void:
		var why := BrewhouseCommerce.sell(site)
		if why != "":
			var gm = get_node_or_null("/root/GameManager")
			if gm and gm.has_method("show_toast"):
				gm.show_toast(why, 3.0)
			return
		_on_close()
	)
	vbox.add_child(sell_btn)

	if sell_why != "":
		var sell_note := Label.new()
		sell_note.text = sell_why
		sell_note.add_theme_font_size_override("font_size", 12)
		sell_note.add_theme_color_override("font_color", Color(1.0, 0.7, 0.4))
		sell_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sell_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(sell_note)

func _menu_site() -> Node2D:
	var mgr := _manager()
	if mgr != null and mgr.get("active_site") is Node2D:
		return mgr.active_site as Node2D
	for s in get_tree().get_nodes_in_group("brewhouse_site"):
		if s.get("is_primary") and s is Node2D:
			return s as Node2D
	return null

func _open_recipe_creation() -> void:
	var page = recipe_scene.instantiate()
	page.set_brewhouse(brewhouse_size_bbl, mill_type)
	get_tree().current_scene.add_child(page)
	opened_recipe_creation.emit()
	_pop_menu_stack()
	queue_free()

func _open_weigh_malt() -> void:
	# Check if the player has any saved recipes to weigh from
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null or lib.recipes.is_empty():
		var toast := Label.new()
		toast.text = "No recipes saved yet — create one first!"
		toast.add_theme_font_size_override("font_size", 18)
		toast.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
		toast.position = Vector2(80, 120)
		add_child(toast)
		await get_tree().create_timer(2.0).timeout
		if is_instance_valid(toast): toast.queue_free()
		return

	# Launch recipe picker, then start the weighing mini game
	var picker = _build_recipe_picker(lib.recipes)
	add_child(picker)

func _build_recipe_picker(recipes: Array) -> Control:
	# Full-screen solid background so the brewhouse menu behind is hidden
	var overlay := ColorRect.new()
	overlay.name = "RecipePickerOverlay"
	overlay.color = Color(0.05, 0.04, 0.03, 1.0)
	overlay.anchor_right = 1.0
	overlay.anchor_bottom = 1.0
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 420)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -320
	panel.offset_top    = -210
	panel.offset_right  = 320
	panel.offset_bottom = 210
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "SELECT RECIPE TO WEIGH"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Split: recipe list on left, grain detail on right
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	vbox.add_child(split)

	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size = Vector2(280, 0)
	for r in recipes:
		# Show grain SCALED to this brewhouse (what you'll actually weigh here).
		var fit0: Dictionary = recipe_fits(r, brewhouse_size_bbl, mill_type)
		var line = "%s — %s | %.0f lbs%s" % [
			r.get("name", "Unnamed"),
			r.get("style", "?"),
			float(fit0["needed"]),
			"  ⚠ too big" if not fit0["fits"] else "",
		] if not Seltzer.is_seltzer(r) else "%s — no malt in a seltzer" % r.get("name", "Unnamed")
		list.add_item(line)
	split.add_child(list)

	var detail := Label.new()
	detail.text = "(select a recipe)"
	detail.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.custom_minimum_size = Vector2(280, 0)
	split.add_child(detail)

	# When a recipe is selected, show its grain bill
	list.item_selected.connect(func(index: int):
		if index < 0 or index >= recipes.size():
			return
		var r_design: Dictionary = recipes[index]
		# Scale to THIS brewhouse (size + mill) so the grain bill shown is real.
		var fit: Dictionary = recipe_fits(r_design, brewhouse_size_bbl, mill_type)
		var r: Dictionary = scale_recipe_data(r_design, brewhouse_size_bbl, mill_type, not fit["fits"])
		var grain_bill: Array = _build_grain_bill_from_recipe(r)
		if grain_bill.is_empty():
			detail.text = "No grain bill saved."
			return

		var lines: Array = []
		lines.append("Scaled to %d BBL · mill %d%% eff" % [
			brewhouse_size_bbl, int(round(_mill_eff(mill_type) * 100.0))])
		if not fit["fits"]:
			lines.append("⚠ Too big — needs %.0f lbs, mash tun holds %.0f.\n   Brewing weaker to fit (grain clamped)." % [
				float(fit["needed"]), float(fit["max"])])
		lines.append("")
		var total: float = 0.0
		for g in grain_bill:
			var gname: String = g.get("grain_name", "?")
			var lbs: float = g.get("weight_lbs", 0.0)
			var is_base: bool = g.get("is_base", false)
			var bags = int(floor(lbs / 50.0))
			var rem = fmod(lbs, 50.0)
			var tag = "BASE" if is_base else "SPEC"
			var line = "[%s] %s — %.1f lbs" % [tag, gname, lbs]
			if bags > 0 and rem > 0.1:
				line += "\n    %d bags + %.1f lbs to weigh" % [bags, rem]
			elif bags > 0:
				line += "\n    %d bags (no remainder)" % bags
			else:
				line += "\n    weigh %.1f lbs" % lbs
			lines.append(line)
			total += lbs
		lines.append("\nTotal: %.1f lbs" % total)
		detail.text = "\n".join(lines)
		detail.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))
	)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var weigh_btn := Button.new()
	weigh_btn.text = "Start Weighing"
	weigh_btn.custom_minimum_size = Vector2(180, 44)
	btn_row.add_child(weigh_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 44)
	btn_row.add_child(cancel_btn)

	cancel_btn.pressed.connect(func(): overlay.queue_free())

	weigh_btn.pressed.connect(func():
		var sel = list.get_selected_items()
		if sel.is_empty() or Seltzer.is_seltzer(recipes[sel[0]]): return
		var design_recipe: Dictionary = recipes[sel[0]]
		# Pick which brewhouse to weigh this beer for (only rigs in the building).
		_pick_brewhouse_then(func(bbl: int, mill: String):
			var fit: Dictionary = recipe_fits(design_recipe, bbl, mill)
			if not fit["fits"]:
				# Too big for that brewhouse — offer a weaker (clamped) version.
				_prompt_brew_weaker(design_recipe, fit, bbl, mill, overlay)
				return
			var recipe_data: Dictionary = scale_recipe_data(design_recipe, bbl, mill)
			overlay.queue_free()
			_launch_weigh_minigame(recipe_data, bbl))
	)

	return overlay

## Show a picker of the brewhouses currently in the building, then call
## on_pick(size_bbl, mill_type) with the chosen rig. Auto-picks if there's only one.
func _pick_brewhouse_then(on_pick: Callable) -> void:
	var sites: Array = get_tree().get_nodes_in_group("brewhouse_site")
	if sites.is_empty():
		on_pick.call(brewhouse_size_bbl, mill_type)
		return
	if sites.size() == 1:
		on_pick.call(int(sites[0].size_bbl), _site_mill(sites[0]))
		return
	sites.sort_custom(func(a, b): return int(a.size_bbl) < int(b.size_bbl))
	var overlay := ColorRect.new()
	overlay.name = "BrewhousePicker"
	overlay.color = WorldPickHighlight.BACKDROP   # see the rigs (user 12-08)
	overlay.set_meta("pad_modal", true)
	overlay.anchor_right = 1.0
	overlay.anchor_bottom = 1.0
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5
	panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -210; panel.offset_top = -30 - 26 * sites.size()
	panel.offset_right = 210; panel.offset_bottom = 60 + 26 * sites.size()
	overlay.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	var title := Label.new()
	title.text = "Which brewhouse?"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	var hint := Label.new()
	hint.text = "Weigh this beer for which rig?"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)
	var pick_btns: Array = []
	var pick_names: Array = []
	for s in sites:
		var b := Button.new()
		b.text = _brewhouse_label(s)
		b.custom_minimum_size = Vector2(0, 40)
		var cap_bbl: int = int(s.size_bbl)
		var cap_mill: String = _site_mill(s)
		b.pressed.connect(func():
			overlay.queue_free()
			on_pick.call(cap_bbl, cap_mill))
		vbox.add_child(b)
		pick_btns.append(b)
		pick_names.append(b.text)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(0, 34)
	cancel.pressed.connect(func(): overlay.queue_free())
	vbox.add_child(cancel)
	# The recipe screens under this are opaque — hide them while picking so the
	# rigs themselves show, and bring them back when the picker closes.
	var hidden: Array = []
	for c in get_children():
		if c is CanvasItem and (c as CanvasItem).visible:
			(c as CanvasItem).visible = false
			hidden.append(c)
	overlay.tree_exiting.connect(func():
		for h in hidden:
			if is_instance_valid(h):
				(h as CanvasItem).visible = true)
	add_child(overlay)
	# Menu moves off the rigs; the highlighted rig glows gold.
	WorldPickHighlight.attach(overlay, panel, sites, pick_btns, pick_names)

func _site_mill(site) -> String:
	if site != null and site.has_method("effective_mill_type"):
		return String(site.effective_mill_type())
	return mill_type

func _brewhouse_label(site) -> String:
	var nm: String = "Primary Brewhouse" if site.get("is_primary") else "Brewhouse"
	return "%s — %d BBL (%s)" % [nm, int(site.size_bbl), _site_mill(site)]

## Too-big → offer a weaker (grain-clamped) version that fits the chosen brewhouse.
func _prompt_brew_weaker(design_recipe: Dictionary, fit: Dictionary, bbl: int, mill: String, picker_overlay: Control) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Too Big for This Brewhouse"
	dlg.dialog_text = "%s needs %.0f lbs of grain, but the %d BBL brewhouse's mash tun holds %.0f lbs.\n\nBrew a weaker version that fits?" % [
		str(design_recipe.get("name", "This recipe")), float(fit["needed"]),
		bbl, float(fit["max"])]
	dlg.ok_button_text = "Brew Weaker"
	dlg.get_cancel_button().text = "Cancel"
	add_child(dlg)
	dlg.confirmed.connect(func():
		var recipe_data: Dictionary = scale_recipe_data(design_recipe, bbl, mill, true)
		if is_instance_valid(picker_overlay):
			picker_overlay.queue_free()
		_launch_weigh_minigame(recipe_data, bbl)
	)
	dlg.canceled.connect(func(): dlg.queue_free())
	dlg.popup_centered()

func _launch_weigh_minigame(recipe_data: Dictionary, target_bbl: int = -1) -> void:
	if target_bbl < 0:
		target_bbl = brewhouse_size_bbl
	# Reconstruct grain_bill from saved recipe format
	var grain_bill: Array = _build_grain_bill_from_recipe(recipe_data)
	var has_silo = _has_silo_placed()

	# Try loading the scene, or create the minigame from code
	var minigame: WeighGrainMinigame
	if weigh_grain_scene != null:
		minigame = weigh_grain_scene.instantiate()
	else:
		minigame = WeighGrainMinigame.new()
		minigame.name = "WeighGrainMinigame"

	get_tree().current_scene.add_child(minigame)
	# Remember the brewhouse this malt is weighed for → the brew warns on a mismatch.
	minigame.start(grain_bill, has_silo, recipe_data.get("name", ""), target_bbl)

	minigame.all_grain_weighed.connect(func(avg_accuracy: float):
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("set_last_grain_accuracy"):
			gm.set_last_grain_accuracy(avg_accuracy)
	)

	started_weigh_malt.emit()
	_pop_menu_stack()
	queue_free()

## Reconstruct a grain_bill Array from the saved recipe Dictionary.
## Recipes store grain_total_lbs, base_malt, base_malt_pct, specialty_malts
## but NOT a grain_bill key.
static func _build_grain_bill_from_recipe(r: Dictionary) -> Array:
	var entries: Array = []
	var total_lbs: float = float(r.get("grain_total_lbs", 0.0))
	if total_lbs <= 0.0:
		return entries
	var base_name: String = r.get("base_malt", "American 2-Row")
	var base_pct: float = float(r.get("base_malt_pct", 100.0)) / 100.0
	var base_lbs: float = total_lbs * base_pct
	if base_lbs > 0.0:
		entries.append({"grain_name": base_name, "weight_lbs": base_lbs, "is_base": true})
	var specialties: Array = r.get("specialty_malts", [])
	for s in specialties:
		var spec_name = s.get("name", "Unknown Specialty")
		var spec_pct = float(s.get("pct", 0.0)) / 100.0
		if spec_pct > 0.0:
			entries.append({"grain_name": spec_name, "weight_lbs": total_lbs * spec_pct, "is_base": false})
	return entries

# ─── Recipe scaling to this brewhouse (size + mill efficiency) ───────────────
# A saved recipe carries the size + mill it was DESIGNED at. Brewing it here
# rescales grain (with volume, and INVERSELY with mill efficiency — a better
# mill needs less grain for the same OG), hops (with volume) and water so one
# recipe works on any brewhouse.

static func _mill_eff(mt: String) -> float:
	return float(Mill.data(mt).get("eff", 0.70))

## Grain (lbs) this recipe needs at target size/mill, and whether it fits the
## mash tun. Returns { fits, needed, max }.
static func recipe_fits(r: Dictionary, target_bbl: int, target_mill: String) -> Dictionary:
	var design_bbl: float = maxf(float(r.get("brewhouse_size", target_bbl)), 0.1)
	var design_eff: float = _mill_eff(str(r.get("mill_type", "2-roller")))
	var target_eff: float = maxf(_mill_eff(target_mill), 0.1)
	var gscale: float = (float(target_bbl) / design_bbl) * (design_eff / target_eff)
	var needed: float = float(r.get("grain_total_lbs", 0.0)) * gscale
	var maxl: float = float(BrewhouseSpec.for_size(target_bbl).grain_max_lbs)
	return {"fits": needed <= maxl, "needed": needed, "max": maxl}

## A scaled COPY of a saved recipe dict for target size/mill. Never mutates the
## original (deep-copies). clamp_to_fit → if grain overflows the mash tun it is
## clamped down to the max (a weaker version that fits).
static func scale_recipe_data(r: Dictionary, target_bbl: int, target_mill: String, clamp_to_fit: bool = false) -> Dictionary:
	var out: Dictionary = r.duplicate(true)
	var design_bbl: float = maxf(float(r.get("brewhouse_size", target_bbl)), 0.1)
	var design_eff: float = _mill_eff(str(r.get("mill_type", "2-roller")))
	var target_eff: float = maxf(_mill_eff(target_mill), 0.1)
	var vol_ratio: float = float(target_bbl) / design_bbl
	var gscale: float = vol_ratio * (design_eff / target_eff)
	var grain: float = float(r.get("grain_total_lbs", 0.0)) * gscale
	if clamp_to_fit:
		var maxl: float = float(BrewhouseSpec.for_size(target_bbl).grain_max_lbs)
		if grain > maxl and grain > 0.0:
			grain = maxl
	out["grain_total_lbs"] = grain
	out["water_bbl"] = float(target_bbl)
	out["brewhouse_size"] = target_bbl
	out["mill_type"] = target_mill
	# Actual beer output (drives the brew's bbl volume + OG) scales with the
	# brewhouse — NOT the mill. est_abv stays: it's the target the grain hits.
	if out.has("est_volume"):
		out["est_volume"] = "%.1f BBL" % (str(out["est_volume"]).to_float() * vol_ratio)
	if out.has("bbl"):
		out["bbl"] = float(out["bbl"]) * vol_ratio
	if out.has("sugar_lbs"):      # hard seltzer
		out["sugar_lbs"] = float(out["sugar_lbs"]) * vol_ratio
	# Hops scale with volume only (keeps IBU roughly constant across sizes).
	if not is_equal_approx(vol_ratio, 1.0):
		for add in out.get("hop_additions", []):
			if add is Dictionary:
				for row in add.get("rows", []):
					if row is Dictionary and row.has("weight"):
						row["weight"] = "%.2f lbs" % (str(row["weight"]).to_float() * vol_ratio)
		for dh in out.get("dry_hops", []):
			if dh is Dictionary and dh.has("lbs"):
				dh["lbs"] = float(dh["lbs"]) * vol_ratio
	return out

## ── Brew ────────────────────────────────────────────────────────────────────

## Why the player can't start a brew right now, or "" if they can. Drives both
## the greyed-out Brew button and its visible reason label. Checked here so the
## reason is shown up front, not only as a toast after a click.
func _brew_block_reason() -> String:
	# A brew already running ON THIS RIG (the flag passed in, or this rig's manager).
	# Other brewhouses brewing concurrently must NOT block this one.
	if is_brewing:
		return "This brewhouse is already brewing — finish it before starting another."
	var bm = _manager()
	if bm and bm.is_brewing:
		return "This brewhouse is already brewing — finish it before starting another."
	# Today's plan (📅 Week Plan on the computer) caps how many batches you brew.
	var dp = get_node_or_null("/root/DayPlan")
	if dp and dp.has_method("can_start_brew"):
		var plan_reason: String = dp.can_start_brew()
		if plan_reason != "":
			return plan_reason

	# Mash tun still holds spent grain / wort from a previous brew — check only THIS
	# brewhouse's mash tun (a busy tun on another rig must not block this one).
	for v in _active_vessels():
		if v is Vessel and v.vessel_key == "mash_tun" and not v.is_empty():
			if v.contents_type == Vessel.ContentsType.SPENT_GRAIN:
				return "The Mash Tun is full of spent grain — Grain Out before brewing."
			return "The Mash Tun is still occupied — clean it out before brewing."

	# No recipe to brew.
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null or lib.recipes.is_empty():
		return "No recipes yet — make one in Recipe Creation first."

	return ""

func _open_brew() -> void:
	# Safety net: the Brew button is already greyed out for any of these, but if we
	# somehow got here anyway, show the reason instead of opening the picker.
	var reason := _brew_block_reason()
	if reason != "":
		_show_toast(reason)
		return

	var lib = get_node_or_null("/root/RecipeLibrary")
	var picker = _build_brew_picker(lib.recipes)
	add_child(picker)

func _build_brew_picker(recipes: Array) -> Control:
	var wb = get_node_or_null("/root/WeighedBatches")

	# Full-screen solid background so the brewhouse menu behind is hidden
	var overlay := ColorRect.new()
	overlay.name = "BrewPickerOverlay"
	overlay.color = Color(0.05, 0.04, 0.03, 1.0)
	overlay.anchor_right = 1.0
	overlay.anchor_bottom = 1.0
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(860, 500)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -430
	panel.offset_top    = -250
	panel.offset_right  = 430
	panel.offset_bottom = 250
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "SELECT RECIPE TO BREW"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "Recipes with malt weighed out are green.  LB / RB (or [ ]) switch lists."
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.65, 0.6, 0.5))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)

	# Split: category rail | recipe list | detail
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	vbox.add_child(split)

	var rail := VBoxContainer.new()
	rail.custom_minimum_size = Vector2(150, 0)
	rail.add_theme_constant_override("separation", 4)
	split.add_child(rail)

	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size = Vector2(280, 0)
	split.add_child(list)

	# shown[row] = index into `recipes` (mutated in place so lambdas see it)
	var shown: Array = []
	var cat_buttons: Dictionary = {}
	var rail_group := ButtonGroup.new()
	for c in BREW_PICKER_CATS:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = rail_group
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(150, 30)
		rail.add_child(b)
		cat_buttons[c[0]] = b

	var fill_list := func(cat: String) -> void:
		_picker_cat = cat
		shown.clear()
		shown.append_array(_brew_cat_members(recipes, cat))
		list.clear()
		for row in range(shown.size()):
			var r: Dictionary = recipes[shown[row]]
			var rname: String = r.get("name", "Unnamed")
			var style: String = r.get("style", "?")
			var malt_count: int = _malt_count(rname)
			var line: String
			if Seltzer.is_seltzer(r):
				malt_count = _seltzer_ready(r)
				line = "%s%s — %s" % ["[READY] " if malt_count > 0 else "", rname, style]
			elif malt_count > 0:
				line = "[READY] %s — %s  (%d batch%s)" % [
					rname, style, malt_count, "" if malt_count == 1 else "es"]
			else:
				line = "%s — %s" % [rname, style]
			list.add_item(line)
			list.set_item_custom_fg_color(row,
				Color(0.4, 1.0, 0.4) if malt_count > 0 else Color(0.75, 0.7, 0.6))
		if shown.is_empty():
			list.add_item("(nothing here)")
			list.set_item_disabled(0, true)
		# refresh counts + which rail button is lit
		for c in BREW_PICKER_CATS:
			var b: Button = cat_buttons[c[0]]
			var n: int = _brew_cat_members(recipes, c[0]).size()
			b.text = "%s (%d)" % [c[1], n]
			b.set_pressed_no_signal(c[0] == cat)
			# Retired stays tucked away until something's in it
			b.visible = c[0] != "retired" or n > 0 or cat == "retired"
	_picker_fill = fill_list
	for c in BREW_PICKER_CATS:
		var key: String = c[0]
		(cat_buttons[key] as Button).pressed.connect(func():
			fill_list.call(key)
			if list.item_count > 0 and not shown.is_empty():
				list.select(0)
				list.item_selected.emit(0))

	# Right detail panel
	var detail := Label.new()
	detail.text = "(select a recipe)"
	detail.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.custom_minimum_size = Vector2(300, 0)
	split.add_child(detail)

	# When a recipe is selected, show brew details
	list.item_selected.connect(func(row: int):
		if row < 0 or row >= shown.size():
			return
		var r_design: Dictionary = recipes[shown[row]]
		# Scale to THIS brewhouse so grain/water shown match what actually brews.
		var fit: Dictionary = recipe_fits(r_design, brewhouse_size_bbl, mill_type)
		var r: Dictionary = scale_recipe_data(r_design, brewhouse_size_bbl, mill_type, not fit["fits"])
		var rname: String = r.get("name", "Unnamed")
		var style: String = r.get("style", "?")
		var grain_lbs: float = float(r.get("grain_total_lbs", 0.0))
		detail.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))
		if Seltzer.is_seltzer(r):
			detail.text = _seltzer_detail(r)
			return

		# Look up mash profile for the style
		var profile = BeerStyleDatabase.get_mash_profile(style)

		var lines: Array = []
		lines.append("Recipe: %s" % rname)
		lines.append("Style: %s" % style)
		lines.append("Brewing at %d BBL · mill %d%% eff" % [
			brewhouse_size_bbl, int(round(_mill_eff(mill_type) * 100.0))])
		if not fit["fits"]:
			lines.append("⚠ Too big — brewing weaker (grain clamped to %.0f lbs)." % float(fit["max"]))
		lines.append("")
		lines.append("Grain: %.1f lbs" % grain_lbs)
		lines.append("Mash Temp: %.0f°F" % profile.recommended_temp_f)
		lines.append("Thickness: %.2f qt/lb" % profile.mash_thickness_qt_lb)
		var vol_gal = (profile.mash_thickness_qt_lb * grain_lbs) / 4.0
		lines.append("Strike Water: %.1f gal" % vol_gal)

		# Show malt/hop status
		lines.append("")
		if wb:
			var malt_entry = wb.malt_batches.get(rname, {})
			var malt_count = malt_entry.get("count", 0) if malt_entry is Dictionary else 0
			var malt_acc = malt_entry.get("accuracy", 0.0) if malt_entry is Dictionary else 0.0
			if malt_count > 0:
				lines.append("Malt: WEIGHED (%.0f%% accuracy)" % (malt_acc * 100.0))
				var w_bbl: int = wb.get_malt_bbl(rname)
				if w_bbl >= 0 and w_bbl != brewhouse_size_bbl:
					lines.append("⛔ Weighed for %d BBL — can't brew on this %d BBL rig." % [w_bbl, brewhouse_size_bbl])
			else:
				lines.append("Malt: Not weighed — will weigh during brew")

			var hop_entry = wb.hop_batches.get(rname, {})
			var hop_count = hop_entry.get("count", 0) if hop_entry is Dictionary else 0
			if hop_count > 0:
				lines.append("Hops: WEIGHED")
			else:
				lines.append("Hops: Not weighed yet")
		else:
			lines.append("Malt: (status unavailable)")

		detail.text = "\n".join(lines)
	)

	# Pre-highlight a recipe so the player can just hit Start Brew: open the
	# category that holds it (Newest for a never-brewed one, else Flagship).
	var pick: int = _default_brew_pick(recipes) if recipes.size() > 0 else -1
	var open_cat := "all"
	for c in ["newest", "flagship", "skus", "seasonal", "all"]:
		if pick >= 0 and _brew_cat_members(recipes, c).has(pick):
			open_cat = c
			break
	fill_list.call(open_cat)
	var pick_row: int = shown.find(pick)
	if pick_row < 0 and not shown.is_empty():
		pick_row = 0
	if pick_row >= 0:
		list.select(pick_row)
		list.ensure_current_is_visible()
		list.item_selected.emit(pick_row)

	# Button row
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var brew_btn := Button.new()
	brew_btn.text = "Start Brew — Mash In"
	brew_btn.custom_minimum_size = Vector2(220, 48)
	btn_row.add_child(brew_btn)

	# Retire / bring back: retired recipes leave every list except Retired.
	var retire_btn := Button.new()
	retire_btn.custom_minimum_size = Vector2(140, 44)
	btn_row.add_child(retire_btn)
	var sync_retire := func() -> void:
		var s = list.get_selected_items()
		retire_btn.disabled = s.is_empty() or s[0] >= shown.size()
		var is_ret: bool = not retire_btn.disabled and bool(recipes[shown[s[0]]].get("retired", false))
		retire_btn.text = "Bring Back" if is_ret else "Retire Recipe"
	list.item_selected.connect(func(_r: int): sync_retire.call())
	sync_retire.call()
	retire_btn.pressed.connect(func():
		var s = list.get_selected_items()
		if s.is_empty() or s[0] >= shown.size():
			return
		var r: Dictionary = recipes[shown[s[0]]]
		var now_retired: bool = not bool(r.get("retired", false))
		r["retired"] = now_retired
		_show_toast(("'%s' retired — find it under Retired." if now_retired else "'%s' is back in your lists.") % r.get("name", "Unnamed"))
		var row: int = s[0]
		fill_list.call(_picker_cat)
		if not shown.is_empty():
			row = clampi(row, 0, shown.size() - 1)
			list.select(row)
			list.item_selected.emit(row)
		sync_retire.call()
	)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 44)
	btn_row.add_child(cancel_btn)

	cancel_btn.pressed.connect(func(): overlay.queue_free())

	brew_btn.pressed.connect(func():
		var sel = list.get_selected_items()
		if sel.is_empty() or sel[0] >= shown.size(): return
		var design_recipe: Dictionary = recipes[shown[sel[0]]]
		var rname_check: String = design_recipe.get("name", "Unnamed")
		if Seltzer.is_seltzer(design_recipe):
			var short := Seltzer.missing(scale_recipe_data(design_recipe, brewhouse_size_bbl, mill_type), get_node_or_null("/root/IngredientInventory"))
			if short != "":
				_show_toast("Not enough sugar. See the list on the right.")
				return
		# Check that malt has been weighed out for this recipe
		elif wb:
			var malt_entry = wb.malt_batches.get(rname_check, {})
			var malt_count = malt_entry.get("count", 0) if malt_entry is Dictionary else 0
			if malt_count <= 0:
				_show_toast("Weigh out the malt for '%s' first!" % rname_check)
				return
			# HARD BLOCK: malt weighed for a different-size brewhouse can't be brewed
			# here — a 5 BBL grain bill won't make a 50 BBL batch. Brew it on the rig
			# it was weighed for, or re-weigh it for this one.
			var weighed_bbl: int = wb.get_malt_bbl(rname_check)
			if weighed_bbl >= 0 and weighed_bbl != brewhouse_size_bbl:
				_show_toast("'%s' was weighed for the %d BBL brewhouse — brew it there, or re-weigh the malt for this %d BBL rig." % [
					rname_check, weighed_bbl, brewhouse_size_bbl])
				return
		_begin_brew_from_recipe(design_recipe, overlay)
	)

	return overlay

## ── Brew picker categories (left rail) ──────────────────────────────────────
## [key, label]. LB/RB (or [ / ]) step through these while the picker is open.
const BREW_PICKER_CATS := [
	["ready", "Ready to Brew"], ["flagship", "Flagship"], ["skus", "SKUs"],
	["newest", "Newest"], ["seasonal", "Seasonal"], ["all", "All"], ["retired", "Retired"],
]
const BREW_NEWEST_COUNT := 8

var _picker_cat: String = "all"
var _picker_fill: Callable = Callable()

func _malt_count(rname: String) -> int:
	var wb = get_node_or_null("/root/WeighedBatches")
	if wb == null:
		return 0
	var e = wb.malt_batches.get(rname, {})
	return int(e.get("count", 0)) if e is Dictionary else 0

## Is there sugar in stock to brew this seltzer here? 1 or 0.
func _seltzer_ready(r: Dictionary) -> int:
	return 1 if Seltzer.missing(scale_recipe_data(r, brewhouse_size_bbl, mill_type), get_node_or_null("/root/IngredientInventory")) == "" else 0

## What the picker says about a seltzer: no malt, no mash, no hops.
func _seltzer_detail(r: Dictionary) -> String:
	var short := Seltzer.missing(r, get_node_or_null("/root/IngredientInventory"))
	var og := Seltzer.og_for(str(r.get("est_abv", "5")).to_float())
	return "\n".join(["Recipe: %s" % r.get("name", "Unnamed"), "Style: %s" % Seltzer.STYLE, "Brewing at %d BBL" % brewhouse_size_bbl, "",
		"Dextrose: %.0f lb" % float(r.get("sugar_lbs", 0.0)), "Yeast: Turbo (any other needs %.0f oz of yeast nutrient)" % (Seltzer.NUTRIENT_OZ_PER_BBL * brewhouse_size_bbl),
		"ABV: %s" % r.get("est_abv", "?"), "Calories: %d per 12 oz, before any fruit" % Seltzer.calories(og, og * (1.0 - Seltzer.ATTENUATION)), "",
		"No malt to weigh, no mash and no hops. The sugar goes straight in the boil kettle for %d minutes. Flavor goes in cold, once the yeast is done." % int(Seltzer.BOIL_MIN),
		"", "Everything's in stock." if short == "" else short])

## Brand names that are flagships: FlagshipTracker's earned ones, else the
## beer in SKU slot 1 (the flagship / main beer slot).
func _flagship_names() -> Dictionary:
	var out: Dictionary = {}
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and ft.get("flagships") != null:
		for f in ft.flagships:
			out[str(f.get("brand", ""))] = true
	if out.is_empty():
		var sl = get_node_or_null("/root/SkuLineup")
		if sl:
			var lu: Array = sl.lineup()
			if not lu.is_empty():
				out[str(lu[0])] = true
	out.erase("")
	return out

## Indices into `recipes` that belong in a rail category, in display order.
func _brew_cat_members(recipes: Array, cat: String) -> Array:
	var out: Array = []
	var flag := _flagship_names()
	var sl = get_node_or_null("/root/SkuLineup")
	# newest first (RecipeLibrary appends)
	for i in range(recipes.size() - 1, -1, -1):
		var r: Dictionary = recipes[i]
		var rname := str(r.get("name", ""))
		var retired := bool(r.get("retired", false))
		if cat == "retired":
			if retired:
				out.append(i)
			continue
		if retired:
			continue
		match cat:
			"ready":
				if (_seltzer_ready(r) if Seltzer.is_seltzer(r) else _malt_count(rname)) > 0: out.append(i)
			"flagship":
				if flag.has(rname): out.append(i)
			"skus":
				if sl and sl.is_sku(rname) and not flag.has(rname): out.append(i)
			"newest":
				if out.size() < BREW_NEWEST_COUNT: out.append(i)
			"seasonal":
				if SkuLineup.style_season(str(r.get("style", ""))) != "": out.append(i)
			"all":
				out.append(i)
	if cat == "all" or cat == "retired":
		out.sort_custom(func(a, b): return str(recipes[a].get("name", "")).naturalnocasecmp_to(str(recipes[b].get("name", ""))) < 0)
	return out

## LB/RB (and [ / ]) flip the picker's category rail.
func _input(event: InputEvent) -> void:
	if not _picker_fill.is_valid() or get_node_or_null("BrewPickerOverlay") == null:
		return
	var dir := 0
	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER: dir = -1
		elif event.button_index == JOY_BUTTON_RIGHT_SHOULDER: dir = 1
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_BRACKETLEFT: dir = -1
		elif event.keycode == KEY_BRACKETRIGHT: dir = 1
	if dir == 0:
		return
	get_viewport().set_input_as_handled()
	var keys: Array = BREW_PICKER_CATS.map(func(c): return c[0])
	var lib = get_node_or_null("/root/RecipeLibrary")
	var i: int = keys.find(_picker_cat)
	# skip Retired when it's empty, like the rail does
	for _n in keys.size():
		i = posmod(i + dir, keys.size())
		if keys[i] != "retired" or (lib and not _brew_cat_members(lib.recipes, "retired").is_empty()):
			break
	var overlay = get_node_or_null("BrewPickerOverlay")
	var btn: Button = _find_rail_button(overlay, i)
	if btn:
		btn.pressed.emit()
		btn.grab_focus()

func _find_rail_button(overlay: Node, idx: int) -> Button:
	if overlay == null:
		return null
	var hits := overlay.find_children("*", "Button", true, false)
	var rail_btns: Array = hits.filter(func(b): return (b as Button).button_group != null)
	return rail_btns[idx] if idx < rail_btns.size() else null

## Which recipe the picker opens on: the NEWEST recipe that's never been brewed
## (BrewLog has no batch of it), else the flagship, else the top of the list.
func _default_brew_pick(recipes: Array) -> int:
	var brewed: Dictionary = {}
	var bl = get_node_or_null("/root/BrewLog")
	if bl:
		for b in bl.all_brews:
			brewed[str(b.get("beer_name", ""))] = true
	# RecipeLibrary appends, so the end of the list is the newest.
	for i in range(recipes.size() - 1, -1, -1):
		if not brewed.has(str(recipes[i].get("name", "Unnamed"))):
			return i
	var flagship := ""
	var sl = get_node_or_null("/root/SkuLineup")
	if sl:
		flagship = sl.earned_flagship()
		if flagship == "":
			var lu: Array = sl.lineup()   # slot 1 = flagship / main beer
			if not lu.is_empty():
				flagship = str(lu[0])
	if flagship != "":
		for i in range(recipes.size()):
			if str(recipes[i].get("name", "")) == flagship:
				return i
	return 0

## Scale the picked recipe to THIS brewhouse (grain, wort volume, OG all match the
## rig being used — not the size it was designed at) and start the brew.
func _begin_brew_from_recipe(design_recipe: Dictionary, picker_overlay: Control) -> void:
	var fit: Dictionary = recipe_fits(design_recipe, brewhouse_size_bbl, mill_type)
	var recipe_data: Dictionary = scale_recipe_data(design_recipe, brewhouse_size_bbl, mill_type, not fit["fits"])
	if is_instance_valid(picker_overlay):
		picker_overlay.queue_free()
	# Wrong water in the hot liquor tank for this style? Ask BEFORE the yeast is
	# chosen (WaterCheckPopup) — nothing is used up yet, so Cancel just backs out.
	var style: String = str(recipe_data.get("style", ""))
	var bbl: float = float(recipe_data.get("water_bbl", recipe_data.get("target_bbl", brewhouse_size_bbl)))
	# Then brewing salts (if you have any), the yeast selection popup, then mash-in
	WaterCheckPopup.check_then(self, style, bbl, func():
		if Seltzer.is_seltzer(recipe_data):      # no malt or hops for salts to work on
			_launch_yeast_selection(recipe_data)
			return
		BrewSaltsPopup.ask_then(self, recipe_data, func(): _launch_yeast_selection(recipe_data)))

## ── Yeast Selection ─────────────────────────────────────────────────────────
## Shows a popup listing all available yeast sources for the chosen recipe.
## Player picks a yeast source, then proceeds to mash-in.
func _launch_yeast_selection(recipe_data: Dictionary) -> void:
	var style_name: String = recipe_data.get("style", "")
	var recipe_yeast: String = recipe_data.get("yeast", "")
	var recipe_name: String = recipe_data.get("name", "Unnamed")

	# Gather all available yeast sources
	var sources: Array = []  # Array of { "label", "sublabel", "yeast_name", "yeast_family", "source_type", "source_ref", "penalty", "generation", "viability" }

	# ── 1. Purchased packets in IngredientInventory ──
	var inv = get_node_or_null("/root/IngredientInventory")
	for yeast in YeastDatabase.all_yeasts():
		var packet_count: int = 0
		if inv:
			var val = inv.get(yeast.inventory_var)
			if val != null:
				packet_count = int(val)
		if packet_count <= 0:
			continue
		var penalty: float = BeerStyleDatabase.get_yeast_penalty(style_name, yeast.family)
		if penalty < 0:
			continue  # Incompatible — don't show
		var sublabel: String = "%d packets" % packet_count
		if yeast.display_name == recipe_yeast:
			sublabel += "  (recipe default)"
		elif penalty > 0:
			sublabel += "  — " + BeerStyleDatabase.get_yeast_sub_message(style_name, yeast.family)
		sources.append({
			"label": yeast.display_name,
			"sublabel": sublabel,
			"yeast_name": yeast.display_name,
			"yeast_family": yeast.family,
			"source_type": "packet",
			"source_ref": yeast.inventory_var,
			"penalty": penalty,
			"generation": 1,
			"viability": 0.99,
		})

	# ── 2. Yeast kegs with harvested yeast (from YeastInventory) ──
	var need_b: float = _recipe_cells_needed(recipe_data)
	var yi = get_node_or_null("/root/YeastInventory")
	if yi:
		for batch in yi.get_available_batches():
			if batch.was_pitched or batch.is_expired:
				continue
			var penalty: float = BeerStyleDatabase.get_yeast_penalty(style_name, batch.yeast_family)
			if penalty < 0:
				continue
			var sublabel: String = "Gen %d — %.0f%% viable" % [batch.generation, batch.viability * 100.0]
			var health: String = YeastBatch.generation_health_label(batch.generation)
			sublabel += " (%s)" % health
			if batch.cell_count_known:
				sublabel += "\n  %.0f B live · this beer needs %.0f B (%.1f×)" % [
					batch.cell_count_billions * batch.viability, need_b,
					batch.cell_count_billions * batch.viability / maxf(need_b, 0.001)]
			else:
				sublabel += "\n  %.0f pints, NOT counted — whole keg only" % batch.slurry_pints
			if batch.yeast_name == recipe_yeast:
				sublabel += "  (recipe default)"
			elif penalty > 0:
				sublabel += "  — " + BeerStyleDatabase.get_yeast_sub_message(style_name, batch.yeast_family)
			sources.append({
				"label": "%s (Harvested)" % batch.yeast_name,
				"sublabel": sublabel,
				"yeast_name": batch.yeast_name,
				"yeast_family": batch.yeast_family,
				"source_type": "keg",
				"source_ref": batch,
				"penalty": penalty,
				"generation": batch.generation,
				"viability": batch.viability,
			})

	# ── 3. Fermentors ready for harvest (same-day harvest) ──
	var fermentors = get_tree().get_nodes_in_group("fermentor_tanks")
	for fmt in fermentors:
		if not is_instance_valid(fmt):
			continue
		if not fmt.has_method("is_ready_for_harvest"):
			continue
		if not fmt.is_ready_for_harvest():
			continue
		if fmt.yeast_already_harvested:
			continue
		var yeast_str: String = fmt.batch_data.get("yeast_name", "")
		if yeast_str == "":
			yeast_str = fmt.batch_data.get("yeast", "")
		if yeast_str == "":
			continue
		var yeast_data = YeastDatabase.get_yeast_by_display(yeast_str)
		if yeast_data == null:
			continue
		var penalty: float = BeerStyleDatabase.get_yeast_penalty(style_name, yeast_data.family)
		if penalty < 0:
			continue
		var gen: int = fmt.yeast_generation + 1
		var sublabel: String = "FMT #%d — %s — Gen %d" % [fmt.tank_id, fmt.recipe_name, gen]
		sublabel += " (harvest before pitching)"
		if yeast_str == recipe_yeast:
			sublabel += "  (recipe default)"
		elif penalty > 0:
			sublabel += "  — " + BeerStyleDatabase.get_yeast_sub_message(style_name, yeast_data.family)
		sources.append({
			"label": "%s (Harvest FMT #%d)" % [yeast_str, fmt.tank_id],
			"sublabel": sublabel,
			"yeast_name": yeast_str,
			"yeast_family": yeast_data.family,
			"source_type": "harvest",
			"source_ref": fmt,
			"penalty": penalty,
			"generation": gen,
			"viability": YeastBatch.base_viability_for_generation(gen),
		})

	# Sort: recipe default first, then by penalty (lowest first)
	sources.sort_custom(func(a, b):
		# Recipe default yeast always on top
		var a_default = (a["yeast_name"] == recipe_yeast)
		var b_default = (b["yeast_name"] == recipe_yeast)
		if a_default and not b_default: return true
		if b_default and not a_default: return false
		# Then by penalty
		if a["penalty"] != b["penalty"]: return a["penalty"] < b["penalty"]
		# Then packets before kegs before harvest
		var type_order = {"packet": 0, "keg": 1, "harvest": 2}
		return type_order.get(a["source_type"], 9) < type_order.get(b["source_type"], 9)
	)

	if sources.is_empty():
		_show_toast("No yeast available! Buy packets or harvest yeast first.")
		return

	# ── Build the popup UI ──
	var layer := CanvasLayer.new()
	layer.name = "YeastSelectionPopup"
	layer.layer = 91
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	get_tree().current_scene.add_child(layer)

	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()

	# Solid background so nothing behind is visible
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 340)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title_label := Label.new()
	title_label.text = "Select Yeast — %s" % recipe_name
	title_label.add_theme_font_size_override("font_size", 16)
	title_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.7))
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_label)

	var hint_label := Label.new()
	hint_label.text = "Recipe calls for: %s" % recipe_yeast
	hint_label.add_theme_font_size_override("font_size", 11)
	hint_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.65))
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint_label)

	# Scrollable list of yeast sources
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(440, 200)
	vbox.add_child(scroll)

	var list_vbox := VBoxContainer.new()
	list_vbox.add_theme_constant_override("separation", 4)
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_vbox)

	var selected_idx: int = -1
	var buttons: Array = []

	for i in range(sources.size()):
		var src = sources[i]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(420, 44)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

		# Color-code by penalty
		var penalty_val: float = src["penalty"]
		var label_color: Color
		if penalty_val == 0.0:
			label_color = Color(0.7, 0.95, 0.7)  # green — ideal
		elif penalty_val <= 0.05:
			label_color = Color(1.0, 0.95, 0.5)  # yellow — minor
		elif penalty_val <= 0.10:
			label_color = Color(1.0, 0.75, 0.35) # orange — noticeable
		else:
			label_color = Color(1.0, 0.5, 0.4)   # red — major

		btn.text = "%s\n  %s" % [src["label"], src["sublabel"]]
		btn.add_theme_color_override("font_color", label_color)
		btn.add_theme_font_size_override("font_size", 12)
		list_vbox.add_child(btn)
		buttons.append(btn)

		var idx_capture = i
		btn.pressed.connect(func():
			# Highlight selected
			for b in buttons:
				b.add_theme_color_override("font_color",
					Color(0.7, 0.95, 0.7) if sources[buttons.find(b)]["penalty"] == 0.0
					else Color(1.0, 0.95, 0.5) if sources[buttons.find(b)]["penalty"] <= 0.05
					else Color(1.0, 0.75, 0.35) if sources[buttons.find(b)]["penalty"] <= 0.10
					else Color(1.0, 0.5, 0.4))
			btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
			selected_idx = idx_capture
		)

	# Bottom buttons
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var confirm_btn := Button.new()
	confirm_btn.text = "Confirm & Mash In"
	confirm_btn.custom_minimum_size = Vector2(180, 44)
	btn_row.add_child(confirm_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 44)
	btn_row.add_child(cancel_btn)

	# Auto-select the first (best) option
	if not sources.is_empty():
		selected_idx = 0
		buttons[0].add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))

	var layer_ref = layer
	cancel_btn.pressed.connect(func():
		if ms and ms.has_method("pop"):
			ms.pop()
		layer_ref.queue_free()
	)

	confirm_btn.pressed.connect(func():
		if selected_idx < 0 or selected_idx >= sources.size():
			return
		var chosen = sources[selected_idx]
		if Seltzer.is_seltzer(recipe_data):
			var short := Seltzer.missing(recipe_data.merged({"yeast_name": chosen["yeast_name"]}, true), inv)
			if short != "":
				hint_label.text = "%s can't live on sugar alone. %s Or pick Turbo." % [chosen["yeast_name"], short]
				return

		# Store yeast info in recipe_data so it flows through the brew
		recipe_data["yeast_name"] = chosen["yeast_name"]
		recipe_data["yeast_family"] = chosen["yeast_family"]
		recipe_data["yeast_source_type"] = chosen["source_type"]
		recipe_data["yeast_substitution_penalty"] = chosen["penalty"]
		recipe_data["yeast_generation"] = chosen["generation"]
		recipe_data["yeast_viability"] = chosen["viability"]

		# Consume the yeast source
		if chosen["source_type"] == "packet":
			if inv:
				inv.consume(chosen["source_ref"], 1)
				print("[BrewhouseMenu] Consumed 1x %s" % chosen["source_ref"])
		elif chosen["source_type"] == "keg":
			var batch = chosen["source_ref"]
			if batch:
				# Pitch from keg: use the harvested generation + viability
				recipe_data["yeast_generation"] = batch.generation
				recipe_data["yeast_viability"] = batch.viability
				recipe_data["harvested_yeast"] = true
				recipe_data["yeast_off_flavor_burden"] = batch.off_flavor_burden
				if batch.contaminated and batch.source_brew_id >= 0:     # it went through dirty pipe
					recipe_data["yeast_infected"] = true
				if ms and ms.has_method("pop"):
					ms.pop()
				layer_ref.queue_free()
				if batch.cell_count_known:
					# Counted → choose how much to pitch; the rest stays in the keg.
					_show_pitch_amount(recipe_data, batch)
				else:
					_pitch_from_keg(recipe_data, batch, batch.cell_count_billions)
					_launch_mash_in(recipe_data)
				return
		elif chosen["source_type"] == "harvest":
			var fmt = chosen["source_ref"]
			if fmt and is_instance_valid(fmt):
				recipe_data["harvested_yeast"] = true
				print("[BrewhouseMenu] Will harvest from FMT #%d before pitching" % fmt.tank_id)

		if ms and ms.has_method("pop"):
			ms.pop()
		layer_ref.queue_free()
		_launch_mash_in(recipe_data)
	)

## ── Pitch sizing ────────────────────────────────────────────────────────────
## Starting gravity from the grain bill — the same math the recipe screen uses:
## OG = 1 + Σ(lbs × ppg × extract efficiency) / (gallons × 1000), efficiency
## lerped between each malt's min/max by how good the mill is. Falls back to
## the ABV the player designed for if the recipe has no grain bill.
## Lager = the Old Country yeast family.
func _recipe_og(recipe_data: Dictionary) -> float:
	if recipe_data.has("og"):
		return float(recipe_data["og"])
	var og_grain: float = _og_from_grain(recipe_data)
	if og_grain > 1.0:
		return og_grain
	var abv_text: String = str(recipe_data.get("est_abv", recipe_data.get("abv", "")))
	var abv: float = abv_text.replace("%", "").replace("ABV", "").strip_edges().to_float()
	if abv <= 0.0:
		return YeastBatch.STANDARD_OG
	return 1.0 + abv / (131.25 * 0.75)

static func _og_from_grain(r: Dictionary) -> float:
	var total: float = float(r.get("grain_total_lbs", 0.0))
	var vol_gal: float = float(r.get("water_bbl", r.get("brewhouse_size", 0.0))) * 31.0
	if total <= 0.0 or vol_gal <= 0.0:
		return 0.0
	var mill_norm: float = clampf((_mill_eff(str(r.get("mill_type", "2-roller"))) - 0.65) / 0.20, 0.0, 1.0)
	var points: float = 0.0
	var base_pct: float = float(r.get("base_malt_pct", 100.0)) / 100.0
	var base = _grain_by_name(str(r.get("base_malt", "")))
	if base != null:
		points += total * base_pct * base.ppg * lerpf(base.efficiency_min, base.efficiency_max, mill_norm)
	for s in r.get("specialty_malts", []):
		var g = _grain_by_name(str(s.get("name", "")))
		if g == null:
			continue
		var lbs: float = total * float(s.get("pct", 0.0)) / 100.0
		points += lbs * g.ppg * lerpf(g.efficiency_min, g.efficiency_max, mill_norm)
	return 1.0 + points / (vol_gal * 1000.0)

static func _grain_by_name(grain_name: String):
	for g in GrainDatabase.base_malts():
		if g.display_name == grain_name:
			return g
	for g in GrainDatabase.all_additions():
		if g.display_name == grain_name:
			return g
	return null

func _recipe_is_lager(recipe_data: Dictionary) -> bool:
	if recipe_data.has("is_lager"):
		return bool(recipe_data["is_lager"])
	var y = YeastDatabase.get_yeast_by_display(str(recipe_data.get("yeast", "")))
	return y != null and y.family == BeerStyleDatabase.YeastFamily.OLD_COUNTRY

func _recipe_bbl(recipe_data: Dictionary) -> float:
	return float(recipe_data.get("bbl", recipe_data.get("water_bbl", brewhouse_size_bbl)))

## Live cells (billions) this brew needs for an optimal pitch.
func _recipe_cells_needed(recipe_data: Dictionary) -> float:
	return YeastBatch.ideal_cell_count_billions(_recipe_bbl(recipe_data),
		_recipe_og(recipe_data), _recipe_is_lager(recipe_data))

## Take `billions` cells from a harvested keg into this brew.
func _pitch_from_keg(recipe_data: Dictionary, batch: YeastBatch, billions: float) -> void:
	var yi = get_node_or_null("/root/YeastInventory")
	var res: Dictionary = {}
	if yi and yi.has_method("pitch_portion"):
		res = yi.pitch_portion(batch, billions, _recipe_bbl(recipe_data),
			_recipe_og(recipe_data), _recipe_is_lager(recipe_data))
	else:
		res = { "billions": batch.take_cells(billions), "status": "Optimal" }
	recipe_data["pitched_cell_count"] = float(res.get("billions", 0.0))
	recipe_data["pitch_rate_status"] = String(res.get("status", "Optimal"))
	print("[BrewhouseMenu] Pitched %.0f B from harvested keg (Gen %d) — %s" % [
		recipe_data["pitched_cell_count"], batch.generation, recipe_data["pitch_rate_status"]])

## Counted yeast: slider for how much to pitch, live Under/Optimal/Over grade.
func _show_pitch_amount(recipe_data: Dictionary, batch: YeastBatch) -> void:
	var need: float = _recipe_cells_needed(recipe_data)
	var live_total: float = batch.cell_count_billions * batch.viability
	var bbl: float = _recipe_bbl(recipe_data)
	var og: float = _recipe_og(recipe_data)
	var lager: bool = _recipe_is_lager(recipe_data)

	var layer := CanvasLayer.new()
	layer.name = "PitchAmountPopup"
	layer.layer = 91
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	get_tree().current_scene.add_child(layer)
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Pitch Amount — %s" % batch.yeast_name
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1.0, 0.92, 0.7))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var info := Label.new()
	info.text = "%s: %.1f BBL at %.3f%s → needs %.0f B live cells.\nKeg has %.0f B live (Gen %d, %.0f%% alive)." % [
		recipe_data.get("name", "This brew"), bbl, og, " (lager)" if lager else "",
		need, live_total, batch.generation, batch.viability * 100.0]
	info.add_theme_font_size_override("font_size", 12)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(info)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = clampf(need / maxf(live_total, 0.001) * 100.0, 1.0, 100.0)
	slider.custom_minimum_size = Vector2(420, 28)
	vbox.add_child(slider)

	var readout := Label.new()
	readout.add_theme_font_size_override("font_size", 13)
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(readout)

	var refresh := func():
		var live: float = live_total * slider.value / 100.0
		var status: String = _status_for(live, need)
		readout.text = "Pitch %d%% of the keg → %.0f B live (%.0f%% of need) — %s\nLeft in keg: %.0f B live" % [
			int(slider.value), live, live / maxf(need, 0.001) * 100.0, status, live_total - live]
		readout.add_theme_color_override("font_color",
			Color(0.5, 0.95, 0.5) if status == "Optimal" else Color(1.0, 0.7, 0.35))
	slider.value_changed.connect(func(_v): refresh.call())
	refresh.call()

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	vbox.add_child(row)
	var ok := Button.new()
	ok.text = "Pitch & Mash In"
	ok.custom_minimum_size = Vector2(180, 44)
	row.add_child(ok)
	var all_btn := Button.new()
	all_btn.text = "Pitch Whole Keg"
	all_btn.custom_minimum_size = Vector2(150, 44)
	row.add_child(all_btn)

	var finish := func(fraction: float):
		if ms and ms.has_method("pop"):
			ms.pop()
		layer.queue_free()
		_pitch_from_keg(recipe_data, batch, batch.cell_count_billions * fraction)
		_launch_mash_in(recipe_data)
	ok.pressed.connect(func(): finish.call(slider.value / 100.0))
	all_btn.pressed.connect(func(): finish.call(1.0))
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(layer)

func _status_for(live: float, need: float) -> String:
	var ratio: float = live / maxf(need, 0.001)
	if ratio < 0.75:
		return "Under"
	elif ratio > 1.50:
		return "Over"
	return "Optimal"

func _launch_mash_in(recipe_data: Dictionary) -> void:
	var rname: String = recipe_data.get("name", "Unnamed")
	if Seltzer.is_seltzer(recipe_data):
		var mgr := _manager()
		var say := "The brew couldn't start. It needs an empty fermenter."
		if mgr and mgr.start_seltzer(recipe_data):
			Seltzer.use_up(recipe_data, get_node_or_null("/root/IngredientInventory"))
			say = "%.0f lb of sugar is in the boil kettle. Heat it to a boil." % float(recipe_data.get("sugar_lbs", 0.0))
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):      # this menu is about to close
			gm.show_toast(say, 4.0)
		started_brew.emit(rname)
		_pop_menu_stack()
		queue_free()
		return
	var style: String = recipe_data.get("style", "American IPA")
	var grain_lbs: float = float(recipe_data.get("grain_total_lbs", 0.0))

	# Consume one malt batch if available (already weighed). Remember its size so a
	# cancelled mash-in can restore the batch without losing the weighed-for size.
	var wb = get_node_or_null("/root/WeighedBatches")
	var batch_bbl: int = -1
	if wb:
		batch_bbl = wb.get_malt_bbl(rname)
		# The weighed malt's grade rides along on the recipe → FV batch → beer score.
		recipe_data["malt_quality"] = wb.get_malt_quality(rname)
		recipe_data["used_homegrown_malt"] = wb.get_malt_homegrown(rname)
		wb.use_malt_batch(rname)

	# Look up recipe mash temp — use style default or override if recipe stores one
	var override_temp: float = -1.0
	if recipe_data.has("mash_temp_f"):
		override_temp = float(recipe_data["mash_temp_f"])

	# Capture references BEFORE this menu gets freed (queue_free below).
	# Lambdas fire later when the minigame finishes — by then this node is gone,
	# so get_tree() / get_node_or_null() would fail on a freed instance.
	var scene_tree: SceneTree = get_tree()
	var gm_ref = get_node_or_null("/root/GameManager")
	var bm_ref: BrewhouseManager = _manager()   # THIS rig's manager (concurrent-safe)

	# Create and launch the mash-in mini game
	var minigame := MashInMinigame.new()
	minigame.name = "MashInMinigame"
	minigame._bm = bm_ref              # bind to THIS rig's manager (concurrent brews)
	scene_tree.current_scene.add_child(minigame)
	minigame.start(grain_lbs, style, rname, override_temp)

	# Listen for completion — uses captured references, not self
	minigame.mash_in_complete.connect(func(temp_acc: float, flow_acc: float, overall: float):
		print("[BrewhouseMenu] Mash-in done! Temp: %.0f%%  Flow: %.0f%%  Overall: %.0f%%" % [
			temp_acc * 100.0, flow_acc * 100.0, overall * 100.0])

		# Store mash-in accuracy on GameManager if available
		if gm_ref and gm_ref.has_method("set_last_mash_accuracy"):
			gm_ref.set_last_mash_accuracy(overall)

		# Tell BrewhouseManager to start the brew and advance through phases
		if bm_ref:
			if not bm_ref.is_brewing:
				bm_ref.start_brew(recipe_data)
			# Advances MASH_IN → MASH_REST → auto timer → LAUTER
			bm_ref.on_mash_in_complete()
		else:
			push_warning("[BrewhouseMenu] No BrewhouseManager found — brew cannot proceed!")
	)

	minigame.mash_in_cancelled.connect(func():
		print("[BrewhouseMenu] Mash-in cancelled.")
		# Give the malt batch back since they cancelled
		if wb:
			var malt_acc = 0.9  # restore with reasonable default
			var entry = wb.malt_batches.get(rname, {})
			if entry is Dictionary and entry.has("accuracy"):
				malt_acc = entry["accuracy"]
			wb.add_malt_batch(rname, malt_acc, batch_bbl,
				float(recipe_data.get("malt_quality", MaltQuality.PURCHASED)),
				bool(recipe_data.get("used_homegrown_malt", false)))
	)

	started_brew.emit(rname)
	_pop_menu_stack()
	queue_free()

## ── Weigh Out Hops ──────────────────────────────────────────────────────────

func _open_weigh_hops() -> void:
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null or lib.recipes.is_empty():
		_show_toast("No recipes saved yet — create one first!")
		return

	var picker = _build_hop_recipe_picker(lib.recipes)
	add_child(picker)

func _build_hop_recipe_picker(recipes: Array) -> Control:
	# Full-screen solid background so the brewhouse menu behind is hidden
	var overlay := ColorRect.new()
	overlay.name = "HopRecipePickerOverlay"
	overlay.color = Color(0.05, 0.04, 0.03, 1.0)
	overlay.anchor_right = 1.0
	overlay.anchor_bottom = 1.0
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(600, 400)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -300
	panel.offset_top    = -200
	panel.offset_right  = 300
	panel.offset_bottom = 200
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "SELECT RECIPE — Weigh Hops"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	vbox.add_child(split)

	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size = Vector2(260, 0)
	for r in recipes:
		list.add_item("%s — %s" % [r.get("name", "Unnamed"), r.get("style", "?") if not Seltzer.is_seltzer(r) else "no hops in a seltzer"])
	split.add_child(list)

	var detail := Label.new()
	detail.text = "(select a recipe)"
	detail.add_theme_color_override("font_color", Color(0.6, 0.75, 0.6))
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.custom_minimum_size = Vector2(260, 0)
	split.add_child(detail)

	list.item_selected.connect(func(index: int):
		if index < 0 or index >= recipes.size():
			return
		var r: Dictionary = recipes[index]
		var hop_bill: Array = WeighHopsMinigame.build_hop_bill_from_recipe(r)
		if hop_bill.is_empty():
			detail.text = "No hops in this recipe."
			detail.add_theme_color_override("font_color", Color(0.7, 0.5, 0.4))
			return
		var lines: Array = []
		for h in hop_bill:
			lines.append("%s — %.2f oz  (%s)" % [h.get("hop", "?"), h.get("oz", 0.0), h.get("timing", "")])
		detail.text = "\n".join(lines)
		detail.add_theme_color_override("font_color", Color(0.8, 0.9, 0.8))
	)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var go_btn := Button.new()
	go_btn.text = "Start Weighing"
	go_btn.custom_minimum_size = Vector2(180, 44)
	btn_row.add_child(go_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 44)
	btn_row.add_child(cancel_btn)

	cancel_btn.pressed.connect(func(): overlay.queue_free())
	go_btn.pressed.connect(func():
		var sel = list.get_selected_items()
		if sel.is_empty() or Seltzer.is_seltzer(recipes[sel[0]]): return
		var design_recipe: Dictionary = recipes[sel[0]]
		# Pick which brewhouse to weigh hops for — scales hops to that rig's volume.
		_pick_brewhouse_then(func(bbl: int, mill: String):
			var recipe_data: Dictionary = scale_recipe_data(design_recipe, bbl, mill)
			overlay.queue_free()
			_launch_hop_weigh_minigame(recipe_data))
	)

	return overlay

func _launch_hop_weigh_minigame(recipe_data: Dictionary) -> void:
	var hop_bill: Array = WeighHopsMinigame.build_hop_bill_from_recipe(recipe_data)

	var minigame := WeighHopsMinigame.new()
	minigame.name = "WeighHopsMinigame"
	get_tree().current_scene.add_child(minigame)
	minigame.start(hop_bill, recipe_data.get("name", ""))

	minigame.all_hops_weighed.connect(func(avg_accuracy: float):
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("set_last_hop_accuracy"):
			gm.set_last_hop_accuracy(avg_accuracy)
	)

	started_weigh_hops.emit()
	_pop_menu_stack()
	queue_free()

## ── Hose Management ────────────────────────────────────────────────────────

## Find the brewhouse vessel that has an output valve (typically the boil kettle) —
## scoped to the ACTIVE brewhouse so knockout targets the rig you're brewing on.
func _find_output_valve_vessel():
	for v in _active_vessels():
		if v is Vessel and v.has_output_valve:
			return v
	return null

## The Vessels belonging to the brewhouse this menu is operating on — the manager's
## active site if one is set (multi-brewhouse), else every vessel (single-brewhouse
## fallback). Keeps prereq checks + knockout scoped to the rig in use.
func _active_vessels() -> Array:
	var mgr = _manager()
	var site = mgr.active_site if mgr != null else null
	if site != null and is_instance_valid(site):
		var out: Array = []
		for v in site.get_children():
			if v is Vessel:
				out.append(v)
		return out
	return get_tree().get_nodes_in_group("vessels")

## Check if a vessel has any hose connected to it.
func _vessel_has_hose(vessel: Node) -> bool:
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.get("source_owner") == vessel or hose.get("target_owner") == vessel:
			return true
	return false

## Start a hose drag from the outlet valve of a vessel.
## Captures references before closing the menu (which queue_free's this node).
func _start_hose_from_outlet(vessel: Vessel) -> void:
	var valve = vessel.get_node_or_null("OutputValve") as TankValve
	if valve == null:
		_show_toast("No output valve found on this vessel")
		return
	if valve.port_connected:
		_show_toast("Valve already has a hose connected")
		return
	var scene = get_tree().current_scene
	var existing = scene.find_child("HoseDrag", true, false)
	if existing != null and not existing.is_queued_for_deletion():
		_show_toast("A hose drag is already in progress")
		return

	# Capture scene tree ref before closing menu (queue_free kills this node)
	var scene_ref = scene

	# Close the menu first
	_pop_menu_stack()

	# Create and start the drag (added to scene, not to this dying node)
	var drag = HoseDrag.new()
	drag.name = "HoseDrag"
	scene_ref.add_child(drag)
	drag.start_drag(valve, vessel)
	print("[BrewhouseMenu] Started hose drag from outlet")

	# Now free this menu
	queue_free()

## Detach all hoses connected to a vessel.
func _detach_hose_from_vessel(vessel: Node) -> void:
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.get("source_owner") == vessel or hose.get("target_owner") == vessel:
			hose.disconnect_hose()
			print("[BrewhouseMenu] Detached hose from vessel")
			return

## ── Helpers ────────────────────────────────────────────────────────────────

## Check if the player has placed a Hop Scale in cold storage.
func _has_hop_scale_placed() -> bool:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi == null: return true
	return fi.placed("hop_scale") > 0

## Check if the player has placed a Grain Scale on the floor.
func _has_scale_placed() -> bool:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi == null: return true   # if no FloorInventory loaded yet, allow (dev mode)
	return fi.placed("grain_scale") > 0

## Check if the player has placed a Malt Silo on the floor.
func _has_silo_placed() -> bool:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi == null: return false
	return fi.total("malt_silo") > 0

func _show_toast(msg: String) -> void:
	var toast := Label.new()
	toast.text = msg
	toast.add_theme_font_size_override("font_size", 18)
	toast.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
	toast.position = Vector2(80, 120)
	add_child(toast)
	await get_tree().create_timer(2.5).timeout
	if is_instance_valid(toast):
		toast.queue_free()

## This rig's mash tun if it still holds spent grain, else null.
func _spent_grain_mash_tun() -> Vessel:
	for v in _active_vessels():
		if v is Vessel and v.vessel_key == "mash_tun" and v.contents_type == Vessel.ContentsType.SPENT_GRAIN:
			return v as Vessel
	return null

## Close this menu, then hand off to the mash tun's VesselInteraction (it owns
## the minigame launch + clean-up wiring). Deferred so the menu is gone first.
func _start_grain_out(tun: Vessel) -> void:
	var vi: VesselInteraction = null
	for c in tun.get_children():
		if c is VesselInteraction:
			vi = c
			break
	_on_close()
	if vi == null:
		push_warning("[BrewhouseMenu] Mash tun has no VesselInteraction — can't grain out")
		return
	vi.call_deferred("start_grain_out")

func _on_close() -> void:
	closed.emit()
	_pop_menu_stack()
	queue_free()

func _pop_menu_stack() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
