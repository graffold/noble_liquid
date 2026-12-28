# inventory_panel.gd
# ─────────────────────────────────────────────────────────────────────────────
# Reusable TabContainer-based inventory panel. Six tabs:
#   1. Ingredients        (malt / hops / yeast / water / adjuncts)
#   2. Packaged Beer      (kegs / cans / bottles per recipe)
#   3. Crafting           (raw materials + crafted parts)
#   4. Brewhouse          (current vessels, size, mill, upgrades)
#   5. Floor Items        (tanks, furniture, taps, glassware — placed vs storage)
#   6. Parts              (connectable brewing parts — ready to use vs on the floor)
#
# Attach this to a root Control. Both the Computer Menu and the Pause Menu
# can instance this panel — it builds itself in code, no shared tscn needed.
# ─────────────────────────────────────────────────────────────────────────────
extends Control

var tabs: TabContainer
var ing_tabs: TabContainer       # sub-tabs inside Ingredients: Malt, Hops, Yeast, Specialty
var malt_list: ItemList
var hops_list: ItemList
var yeast_list: ItemList
var specialty_list: ItemList
var pkg_list: ItemList
var craft_list: ItemList
var bh_container: VBoxContainer
var floor_list: ItemList
var floor_rule_label: Label
var parts_list: ItemList

# Adjunct variable names — everything else in _lbs/_oz that isn't malt/hops
const ADJUNCT_VARS: Array = [
	"lactose_lbs", "honey_lbs",
	"coriander_oz", "orange_peel_oz", "vanilla_oz",
	"dextrose_lbs", "yeast_nutrient_oz", "extract_alcohol_oz",
]


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical   = Control.SIZE_EXPAND_FILL
	_build()
	_refresh_all()
	_connect_signals()


# =============================================================================
#  BUILD
# =============================================================================
func _build() -> void:
	tabs = TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	tabs.anchor_right  = 1.0
	tabs.anchor_bottom = 1.0
	add_child(tabs)

	_build_ingredients_tab()
	_build_packaged_tab()
	_build_crafting_tab()
	_build_brewhouse_tab()
	_build_floor_tab()
	_build_parts_tab()


# --- Tab 1: Ingredients (with sub-tabs: Malt, Hops, Yeast, Specialty) ------
func _build_ingredients_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Ingredients"
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Ingredients On Hand"
	title.add_theme_font_size_override("font_size", 18)
	page.add_child(title)

	ing_tabs = TabContainer.new()
	ing_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ing_tabs.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	page.add_child(ing_tabs)

	# Sub-tab: Malt
	var malt_page := VBoxContainer.new()
	malt_page.name = "Malt"
	ing_tabs.add_child(malt_page)
	malt_list = ItemList.new()
	malt_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	malt_page.add_child(malt_list)

	# Sub-tab: Hops
	var hops_page := VBoxContainer.new()
	hops_page.name = "Hops"
	ing_tabs.add_child(hops_page)
	hops_list = ItemList.new()
	hops_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hops_page.add_child(hops_list)

	# Sub-tab: Yeast
	var yeast_page := VBoxContainer.new()
	yeast_page.name = "Yeast"
	ing_tabs.add_child(yeast_page)
	yeast_list = ItemList.new()
	yeast_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	yeast_page.add_child(yeast_list)

	# Sub-tab: Specialty Ingredients
	var spec_page := VBoxContainer.new()
	spec_page.name = "Specialty"
	ing_tabs.add_child(spec_page)
	specialty_list = ItemList.new()
	specialty_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spec_page.add_child(specialty_list)

func _refresh_ingredients() -> void:
	if malt_list == null or hops_list == null or yeast_list == null or specialty_list == null:
		return
	malt_list.clear()
	hops_list.clear()
	yeast_list.clear()
	specialty_list.clear()

	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null: return

	# ── Collect hops separately so we can sort alphabetically ──
	var hop_entries: Array = []   # Array of { "display": String, "lbs": float }

	for p in inv.get_property_list():
		var n: String = p.get("name", "")
		if n == "water_bbl":
			continue   # water is always on demand — skip it
		if not (n.ends_with("_lbs") or n.ends_with("_oz") or n.ends_with("_packets")):
			continue

		var val = inv.get(n)

		# raw_grain_lbs / wet_hops_oz are DICTIONARIES (homegrown stock keyed by
		# crop/variety) whose names also end in _lbs/_oz. Skip any non-numeric
		# property so float()/int() below never receives a Dictionary and crashes.
		if not (val is float or val is int):
			continue

		if n.ends_with("_packets"):
			# Yeast
			var display = n.replace("_packets","").replace("_"," ").capitalize()
			var text = "%s: %d packets" % [display, int(val)]
			yeast_list.add_item(text)
		elif ADJUNCT_VARS.has(n):
			# Specialty / Adjunct
			var unit = "lbs" if n.ends_with("_lbs") else "oz"
			var display = n.replace("_lbs","").replace("_oz","").replace("_"," ").capitalize()
			var text = "%s: %.1f %s" % [display, float(val), unit]
			specialty_list.add_item(text)
		elif n.ends_with("_lbs"):
			# Malt / Grain — yellow font
			var display = n.replace("_lbs","").replace("_"," ").capitalize()
			var text = "%s: %.1f lbs" % [display, float(val)]
			malt_list.add_item(text)
			malt_list.set_item_custom_fg_color(malt_list.item_count - 1, Color(1.0, 0.9, 0.4))
		elif n.ends_with("_oz") and not ADJUNCT_VARS.has(n):
			# Hops — collect for sorting
			var display = n.replace("_oz","").replace("_"," ").capitalize()
			# Use HopDatabase display name if available for cleaner look
			var db_name = display
			var aa := 0.0
			for hop in HopDatabase.all_hops():
				if hop.inventory_var == n:
					db_name = hop.display_name
					aa = float(hop.alpha_acid_pct())
					break
			var lbs_val: float = float(val) / 16.0
			hop_entries.append({"display": db_name, "lbs": lbs_val, "aa": aa})

	# ── Flavorings for hard seltzer, bought and your own ──
	var fss = get_node_or_null("/root/FlavorSupplyState")
	if fss:
		for l in fss.lots():
			specialty_list.add_item("%s flavoring %s: %.1f oz" % [l["name"], fss.stars_text(l["star"]), l["oz"]])

	# Sort hops alphabetically by display name
	hop_entries.sort_custom(func(a, b): return a["display"].to_lower() < b["display"].to_lower())

	# ── Show weighed-out hop batches at the top of the hops list ──
	var wb = get_node_or_null("/root/WeighedBatches")
	if wb:
		var hop_batch_list = wb.get_hop_list()
		if not hop_batch_list.is_empty():
			hops_list.add_item("── WEIGHED OUT (ready to brew) ──")
			hops_list.set_item_selectable(hops_list.item_count - 1, false)
			hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.4, 1.0, 0.4))
			for b in hop_batch_list:
				var batch_text = "  %s — weighed x%d (%.0f%% acc)" % [b["name"], b["count"], b["accuracy"] * 100.0]
				hops_list.add_item(batch_text)
				hops_list.set_item_selectable(hops_list.item_count - 1, false)
				hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.6, 1.0, 0.6))
			hops_list.add_item("── ON HAND ──")
			hops_list.set_item_selectable(hops_list.item_count - 1, false)
			hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.5, 0.9, 0.4))

	# ── Add sorted hops to the list (display as lbs with bag count) ──
	const BAG_LBS: float = 11.0
	for entry in hop_entries:
		var bags_full: int = int(floor(entry["lbs"] / BAG_LBS))
		var remainder_lbs: float = fmod(entry["lbs"], BAG_LBS)
		var text: String
		if entry["lbs"] <= 0.0:
			continue  # skip empty hops
		elif remainder_lbs < 0.01:
			# Exact bag count
			text = "%s (Pellet - T90) - %.1f%% AA: %.1f lbs (%d bags)" % [entry["display"], float(entry["aa"]), entry["lbs"], bags_full]
		elif bags_full > 0:
			text = "%s (Pellet - T90) - %.1f%% AA: %.1f lbs (%d bags + %.1f lbs)" % [entry["display"], float(entry["aa"]), entry["lbs"], bags_full, remainder_lbs]
		else:
			text = "%s (Pellet - T90) - %.1f%% AA: %.1f lbs (partial bag)" % [entry["display"], float(entry["aa"]), entry["lbs"]]
		hops_list.add_item(text)
		hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.5, 0.9, 0.4))

	# ── Home-processed hops, by form (Pellet / Whole Cone) ──
	if inv.home_hops != null and not inv.home_hops.is_empty():
		var home_header := false
		for hv in inv.home_hops.keys():
			var forms: Dictionary = inv.home_hops[hv]
			var hdisp: String = PelletizerState.hop_display(hv)
			var haa := float(PelletizerState.hop_aa(hv))
			for gk in forms.keys():
				var ozf := float(forms[gk])
				if ozf <= 0.5:
					continue
				if not home_header:
					hops_list.add_item("── HOME-PROCESSED HOPS ──")
					hops_list.set_item_selectable(hops_list.item_count - 1, false)
					hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.5, 0.9, 0.5))
					home_header = true
				var fform: String = PelletizerState.form_label(String(inv.grade_form(String(gk))))
				var fstar := int(inv.grade_star(String(gk)))
				hops_list.add_item("  %s (%s) %s — %.1f%% AA: %d oz" % [hdisp, fform, MaltQuality.stars(MaltQuality.quality_for_star(fstar)), haa, int(round(ozf))])
				hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.6, 0.95, 0.6))

	# ── Wet cones waiting for the pelletizer, by star band ──
	if inv.wet_hops_bands != null and not inv.wet_hops_bands.is_empty():
		var wet_header := false
		for hv in inv.wet_hops_bands.keys():
			var wbands: Dictionary = inv.wet_hops_bands[hv]
			var wtotal := 0.0
			for wv in wbands.values():
				wtotal += float(wv)
			if wtotal <= 0.5:
				continue
			if not wet_header:
				hops_list.add_item("── WET CONES (pelletize or dry — spoil in 7 days) ──")
				hops_list.set_item_selectable(hops_list.item_count - 1, false)
				hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.7, 0.85, 0.45))
				wet_header = true
			var wparts: Array = []
			for ws in [5, 4, 3, 2, 1]:
				var wbl := float(wbands.get(str(ws), 0.0))
				if wbl > 0.5:
					wparts.append("%d★ %d" % [ws, int(round(wbl))])
			hops_list.add_item("  %s (Wet Cone, %d oz):   %s" % [PelletizerState.hop_display(hv), int(round(wtotal)), "    ".join(wparts)])
			hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.75, 0.9, 0.5))

	# ── CO₂ hop extract (high-AA concentrate) ──
	if inv.hop_extract != null and not inv.hop_extract.is_empty():
		var ex_header := false
		for hv in inv.hop_extract.keys():
			var ex_oz := float(inv.extract_total_oz(hv))
			if ex_oz <= 0.05:
				continue
			if not ex_header:
				hops_list.add_item("── HOP EXTRACT (CO₂ — high AA) ──")
				hops_list.set_item_selectable(hops_list.item_count - 1, false)
				hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.55, 0.85, 0.95))
				ex_header = true
			var cans: Dictionary = inv.extract_cans(hv)
			var parts: Array = []
			for s in IngredientInventory.EXTRACT_CAN_SIZES:
				var n: int = int(cans.get(str(s), 0))
				if n > 0:
					parts.append("%doz×%d" % [int(s), n])
			var open_oz: float = float(inv.extract_open_oz(hv))
			if open_oz > 0.05:
				parts.append("opened %.1foz" % open_oz)
			var raw_oz: float = float(inv.extract_raw_oz(hv))
			if raw_oz > 0.05:
				parts.append("uncanned %.1foz" % raw_oz)
			hops_list.add_item("  %s Extract — %.0f%% AA:  %s" % [
				PelletizerState.hop_display(hv), float(inv.hop_extract_aa(hv)),
				"  ".join(parts) if not parts.is_empty() else "%.1f oz" % ex_oz])
			hops_list.set_item_custom_fg_color(hops_list.item_count - 1, Color(0.6, 0.9, 1.0))

	# ── Raw grain from the farm, by star band (the harvest spread) ──
	if inv.raw_grain_bands != null and not inv.raw_grain_bands.is_empty():
		var raw_header := false
		for crop in inv.raw_grain_bands.keys():
			var bands: Dictionary = inv.raw_grain_bands[crop]
			var total := 0.0
			for sv in bands.values():
				total += float(sv)
			if total <= 0.5:
				continue
			if not raw_header:
				malt_list.add_item("── RAW GRAIN (unmalted — malt it at the malt house) ──")
				malt_list.set_item_selectable(malt_list.item_count - 1, false)
				malt_list.set_item_custom_fg_color(malt_list.item_count - 1, Color(0.85, 0.75, 0.5))
				raw_header = true
			var parts: Array = []
			for s in [5, 4, 3, 2, 1]:
				var bl := float(bands.get(str(s), 0.0))
				if bl > 0.5:
					parts.append("%d★ %d lbs" % [s, int(round(bl))])
			malt_list.add_item("  %s  (%d lbs):   %s" % [String(crop).capitalize(), int(round(total)), "    ".join(parts)])
			malt_list.set_item_custom_fg_color(malt_list.item_count - 1, Color(0.92, 0.83, 0.55))

	# ── Farm-grown malt (your own, kept separate from purchased) ──
	if inv.farm_malt_lbs != null and not inv.farm_malt_lbs.is_empty():
		var farm_header_added := false
		for mv in inv.farm_malt_lbs.keys():
			var flbs := float(inv.farm_malt_lbs[mv])
			if flbs <= 0.0:
				continue
			if not farm_header_added:
				malt_list.add_item("── FARM-GROWN (your malt) ──")
				malt_list.set_item_selectable(malt_list.item_count - 1, false)
				malt_list.set_item_custom_fg_color(malt_list.item_count - 1, Color(0.5, 0.9, 0.5))
				farm_header_added = true
			var fdisp := String(mv).replace("_lbs", "").replace("_", " ").capitalize()
			for gr in GrainDatabase.all_grains():
				if gr.inventory_var == mv:
					fdisp = gr.display_name
					break
			var fparts: Array = []
			var fbands: Dictionary = inv.farm_malt_bands.get(mv, {})
			for fs in [5, 4, 3, 2, 1]:
				var fbl := float(fbands.get(str(fs), 0.0))
				if fbl > 0.5:
					fparts.append("%d★ %d lbs" % [fs, int(round(fbl))])
			malt_list.add_item("  %s  (%d lbs):   %s" % [fdisp, int(round(flbs)), "    ".join(fparts)])
			malt_list.set_item_custom_fg_color(malt_list.item_count - 1, Color(0.6, 0.95, 0.6))

	# ── Silo contents (bulk malt stored in the silos outside) ──
	var sm = get_node_or_null("/root/SiloManager")
	if sm and not sm.silos.is_empty():
		malt_list.add_item("── SILOS ──")
		malt_list.set_item_selectable(malt_list.item_count - 1, false)
		malt_list.set_item_custom_fg_color(malt_list.item_count - 1, Color(0.55, 0.8, 1.0))
		for silo in sm.silos:
			var gv := String(silo["grain_var"])
			var cap := int(sm.capacity_of(silo))
			var nm: String = sm.display_name_for(int(silo["id"]))
			var line := ""
			if gv == "":
				line = "  %s — empty  (%d lbs capacity)" % [nm, cap]
			else:
				var sid: int = int(silo["id"])
				var band_parts: Array = []
				var sbands: Dictionary = sm.bands_of(sid)
				for st in [5, 4, 3, 2, 1]:
					var bl := float(sbands.get(str(st), 0.0))
					if bl > 0.5:
						band_parts.append("%d★ %d" % [st, int(round(bl))])
				line = "  %s — %s: %d / %d lbs   [%s]   next out: %s" % [
					nm, SiloManager.grain_display(gv), int(round(float(silo["lbs"]))), cap,
					"  ".join(band_parts), MaltQuality.stars(float(sm.next_quality(sid)))]
			malt_list.add_item(line)
			malt_list.set_item_selectable(malt_list.item_count - 1, false)
			malt_list.set_item_custom_fg_color(malt_list.item_count - 1, Color(0.6, 0.85, 1.0))

	if malt_list.item_count == 0:
		malt_list.add_item("(no malt in stock)")
	if hops_list.item_count == 0:
		hops_list.add_item("(no hops in stock)")
	if yeast_list.item_count == 0:
		yeast_list.add_item("(no yeast in stock)")
	if specialty_list.item_count == 0:
		specialty_list.add_item("(no specialty ingredients in stock)")


# --- Tab 2: Packaged Beer ---------------------------------------------------
func _build_packaged_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Packaged Beer"
	tabs.add_child(page)
	var title := Label.new()
	title.text = "Finished / Packaged Beer"
	title.add_theme_font_size_override("font_size", 18)
	page.add_child(title)
	var note := Label.new()
	note.text = "Full kegs and case pallets in the brewery, per beer — plus what's out on the truck and the delivery car. Beer leaves the brewery when the truck is loaded and is gone for good once it's delivered."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	page.add_child(note)
	pkg_list = ItemList.new()
	pkg_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(pkg_list)

func _refresh_packaged() -> void:
	if pkg_list == null: return
	pkg_list.clear()
	# REAL stock: the case pallets + full kegs in the brewery (VenueAccounts.stock_detail), then the
	# beer that has left the brewery for today's deliveries (DeliveryRoutes: the truck + the car's pallet).
	var va = get_node_or_null("/root/VenueAccounts")
	var stock: Dictionary = va.stock_detail() if va and va.has_method("stock_detail") else {}
	_pkg_header("IN THE BREWERY")
	for beer in stock:
		var e: Dictionary = stock[beer]
		pkg_list.add_item("   %s — %s" % [beer, _pkg_counts(int(e["can_cases"]), int(e["bottle_cases"]), int(e["half_kegs"]), int(e["sixtel_kegs"]))])
	if stock.is_empty():
		pkg_list.add_item("   (nothing packaged yet)")
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr == null:
		return
	var truck_lines: Array = []
	for beer in dr.truck:
		var t: Dictionary = dr.truck[beer]
		var ks: Dictionary = dr.keg_split(float(t.get("bbl", 0.0)))
		var cans: int = int(t.get("can_cases", 0))
		var bottles: int = int(t.get("bottle_cases", 0))
		cans += maxi(0, int(t.get("cases", 0)) - cans - bottles)
		if cans + bottles + int(ks["half"]) + int(ks["sixtel"]) > 0:
			truck_lines.append("   %s — %s" % [beer, _pkg_counts(cans, bottles, int(ks["half"]), int(ks["sixtel"]))])
	if not truck_lines.is_empty():
		_pkg_header("ON THE TRUCK — today's deliveries, not delivered yet")
		for l in truck_lines:
			pkg_list.add_item(l)
	var van := {}
	for d in dr.van_pallets:
		for it in d.get("items", []):
			var b: String = str(it.get("brand", ""))
			if not van.has(b):
				van[b] = { "can_case_full": 0, "bottle_case_full": 0, "keg_half_full": 0, "keg_sixth_full": 0 }
			var cv: String = str(it.get("cargo_var", ""))
			van[b][cv] = int(van[b].get(cv, 0)) + 1
	if not van.is_empty():
		_pkg_header("PACKED ON THE DELIVERY CAR (part of the truck load above)")
		for b in van:
			pkg_list.add_item("   %s — %s" % [b, _pkg_counts(int(van[b]["can_case_full"]), int(van[b]["bottle_case_full"]),
				int(van[b]["keg_half_full"]), int(van[b]["keg_sixth_full"]))])

func _pkg_header(t: String) -> void:
	var i: int = pkg_list.add_item(t)
	pkg_list.set_item_selectable(i, false)
	pkg_list.set_item_custom_fg_color(i, Color(1.0, 0.85, 0.45))

static func _pkg_counts(cans: int, bottles: int, halves: int, sixtels: int) -> String:
	var parts: Array = []
	if cans > 0:
		parts.append("%d can cases" % cans)
	if bottles > 0:
		parts.append("%d bottle cases" % bottles)
	if halves > 0:
		parts.append("%d × 1/2 bbl kegs" % halves)
	if sixtels > 0:
		parts.append("%d × 1/6 bbl kegs" % sixtels)
	return " · ".join(parts) if not parts.is_empty() else "none"


# --- Tab 3: Crafting --------------------------------------------------------
func _build_crafting_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Crafting"
	tabs.add_child(page)
	var title := Label.new()
	title.text = "Crafting Materials"
	title.add_theme_font_size_override("font_size", 18)
	page.add_child(title)
	var note := Label.new()
	note.text = "Raw materials + crafted parts (pipes, valves, gaskets, hoops, …)."
	note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	page.add_child(note)
	craft_list = ItemList.new()
	craft_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(craft_list)

func _refresh_crafting() -> void:
	if craft_list == null: return
	craft_list.clear()
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null: return
	# Group by category for readability.
	var by_cat := {}
	for it in CraftingDatabase.all_items():
		if not by_cat.has(it.category):
			by_cat[it.category] = []
		by_cat[it.category].append(it)
	for cat in by_cat.keys():
		craft_list.add_item("── %s ──" % CraftingDatabase.category_label(cat))
		craft_list.set_item_selectable(craft_list.item_count - 1, false)
		for it in by_cat[cat]:
			var n = inv.get_count(it.inventory_var)
			craft_list.add_item("  %s: %d" % [it.display_name, n])


# --- Tab 4: Current Brewhouse -----------------------------------------------
func _build_brewhouse_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Brewhouse"
	tabs.add_child(page)
	var title := Label.new()
	title.text = "Current Brewhouse"
	title.add_theme_font_size_override("font_size", 18)
	page.add_child(title)
	bh_container = VBoxContainer.new()
	bh_container.add_theme_constant_override("separation", 4)
	page.add_child(bh_container)

func _refresh_brewhouse() -> void:
	if bh_container == null: return
	for c in bh_container.get_children():
		c.queue_free()
	var bh = get_node_or_null("/root/BrewhouseLoadout")
	if bh == null: return
	for row in bh.as_rows():
		var hb := HBoxContainer.new()
		var k := Label.new()
		k.text = row[0]
		k.custom_minimum_size = Vector2(180, 0)
		k.add_theme_color_override("font_color", Color(0.85, 0.7, 0.4))
		hb.add_child(k)
		var v := Label.new()
		v.text = row[1]
		hb.add_child(v)
		bh_container.add_child(hb)


# --- Tab 5: Floor Items -----------------------------------------------------
func _build_floor_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Floor Items"
	tabs.add_child(page)
	var title := Label.new()
	title.text = "Tanks, Furniture, Taps, Glassware"
	title.add_theme_font_size_override("font_size", 18)
	page.add_child(title)
	var note := Label.new()
	note.text = "[placed]  /  [in storage]  items"
	note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	page.add_child(note)

	# --- Seating / Glassware Rule Reminder ---
	var rule_panel := PanelContainer.new()
	page.add_child(rule_panel)
	var rule_vbox := VBoxContainer.new()
	rule_vbox.add_theme_constant_override("separation", 4)
	rule_panel.add_child(rule_vbox)

	var rule_reminder := Label.new()
	rule_reminder.text = "RULE — Every seat in the taproom needs at least 2 pint glasses. When adding tables, benches, stools, or chairs, make sure you also stock pint glasses (Shaker or Nonic) in the Glass Storage cabinet."
	rule_reminder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rule_reminder.add_theme_color_override("font_color", Color(0.95, 0.85, 0.45))
	rule_vbox.add_child(rule_reminder)

	floor_rule_label = Label.new()
	floor_rule_label.text = ""
	floor_rule_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	floor_rule_label.add_theme_color_override("font_color", Color(0.75, 0.95, 0.7))
	rule_vbox.add_child(floor_rule_label)

	floor_list = ItemList.new()
	floor_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(floor_list)

func _refresh_floor() -> void:
	if floor_list == null: return
	floor_list.clear()
	var inv = get_node_or_null("/root/FloorInventory")
	if inv == null: return
	# Refresh the live rule status / shortage line.
	if floor_rule_label:
		floor_rule_label.text = inv.rule_status_text()
		if inv.pint_glass_shortage() > 0:
			floor_rule_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
		else:
			floor_rule_label.add_theme_color_override("font_color", Color(0.75, 0.95, 0.7))
	# Group by category for readability.
	var by_cat := {}
	for it in FloorItemsDatabase.all_items():
		if not by_cat.has(it.category):
			by_cat[it.category] = []
		by_cat[it.category].append(it)
	for cat in by_cat.keys():
		floor_list.add_item("── %s ──" % FloorItemsDatabase.category_label(cat))
		floor_list.set_item_selectable(floor_list.item_count - 1, false)
		for it in by_cat[cat]:
			var p = inv.placed(it.inventory_var)
			var s = inv.in_storage(it.inventory_var)
			if p == 0 and s == 0:
				continue   # hide items the player doesn't own any of
			floor_list.add_item("  %s  —  placed: %d  /  storage: %d" % [it.display_name, p, s])


# --- Tab 6: Connectable Parts -------------------------------------------------
func _build_parts_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Parts"
	tabs.add_child(page)
	var title := Label.new()
	title.text = "Connectable Brewing Parts"
	title.add_theme_font_size_override("font_size", 18)
	page.add_child(title)
	var note := Label.new()
	note.text = "1.5\" tri-clamp parts — [ready to use]  /  [on the floor]"
	note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	page.add_child(note)
	parts_list = ItemList.new()
	parts_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(parts_list)

func _refresh_parts() -> void:
	if parts_list == null: return
	parts_list.clear()
	var pi = get_node_or_null("/root/PartsInventory")
	if pi == null: return
	for data in pi.get_all_parts_with_counts():
		var part = data["part"]
		var ready_count: int = data["count"]
		var floor_ct: int = data["floor"]
		var total: int = ready_count + floor_ct
		if total == 0:
			continue  # hide parts the player doesn't own any of

		var status_text: String
		if ready_count > 0 and floor_ct > 0:
			status_text = "ready: %d  /  on floor: %d" % [ready_count, floor_ct]
		elif ready_count > 0:
			status_text = "ready to use: %d" % ready_count
		else:
			status_text = "on the floor: %d" % floor_ct

		var line = "  %s  —  %s" % [part.display_name, status_text]
		parts_list.add_item(line)

		# Color: green if some are ready, orange-ish if all on floor
		if ready_count > 0:
			parts_list.set_item_custom_fg_color(parts_list.item_count - 1, Color(0.5, 0.9, 0.55))
		else:
			parts_list.set_item_custom_fg_color(parts_list.item_count - 1, Color(0.9, 0.7, 0.35))

	if parts_list.item_count == 0:
		parts_list.add_item("(no parts in inventory)")


# =============================================================================
#  REFRESH / SIGNALS
# =============================================================================
func _refresh_all() -> void:
	_refresh_ingredients()
	_refresh_packaged()
	_refresh_crafting()
	_refresh_brewhouse()
	_refresh_floor()
	_refresh_parts()

func _connect_signals() -> void:
	var ing = get_node_or_null("/root/IngredientInventory")
	if ing and ing.has_signal("inventory_changed"):
		ing.inventory_changed.connect(_refresh_ingredients)
	var wb = get_node_or_null("/root/WeighedBatches")
	if wb:
		if wb.has_signal("hop_batches_changed"):
			wb.hop_batches_changed.connect(_refresh_ingredients)
		if wb.has_signal("malt_batches_changed"):
			wb.malt_batches_changed.connect(_refresh_ingredients)
	var pkg = get_node_or_null("/root/PackagedBeerInventory")
	if pkg: pkg.changed.connect(_refresh_packaged)
	var drm = get_node_or_null("/root/DeliveryRoutes")
	if drm and drm.has_signal("manifest_changed"):
		drm.manifest_changed.connect(_refresh_packaged)
	var cr = get_node_or_null("/root/CraftingInventory")
	if cr: cr.changed.connect(_refresh_crafting)
	var bh = get_node_or_null("/root/BrewhouseLoadout")
	if bh: bh.changed.connect(_refresh_brewhouse)
	var fi = get_node_or_null("/root/FloorInventory")
	if fi: fi.changed.connect(_refresh_floor)
	var pi = get_node_or_null("/root/PartsInventory")
	if pi: pi.changed.connect(_refresh_parts)
	var sm = get_node_or_null("/root/SiloManager")
	if sm and sm.has_signal("changed"): sm.changed.connect(_refresh_ingredients)
