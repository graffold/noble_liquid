# nursery_bench.gd — the Breeding Bench in scenes/hop_nursery.tscn.
# Area2D the player walks into; E (via VesselInteractionManager) opens the
# breeding panel. All state lives in the NurseryState autoload. The panel lets
# you: start a CROSS (pick two parents → seedling into a free slot), and per
# slot rename / cull / release a matured seedling to production.
extends Area2D

const PANEL_NAME := "NurseryBenchPanel"
const SEASONS := ["Winter", "Spring", "Summer", "Fall"]

var _overlay: CanvasLayer = null
var _body: VBoxContainer = null
var _mode: String = "slots"     # "slots" | "cross"
var _renaming: int = -1
var _releasing: int = -1

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Breeding Bench")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_panel()

func interact_from_manager() -> void:
	_open_panel()

func _panel_is_open() -> bool:
	return _overlay != null and is_instance_valid(_overlay)

# ─── Panel shell ──────────────────────────────────────────────────────────────
func _open_panel() -> void:
	if _panel_is_open():
		return
	if get_node_or_null("/root/NurseryState") == null:
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	_overlay = CanvasLayer.new()
	_overlay.name = PANEL_NAME
	_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.06, 0.04, 0.93)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(bg)

	var center := CenterContainer.new()
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(620, 620)
	center.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(600, 600)
	panel.add_child(scroll)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_body)

	get_tree().root.add_child(_overlay)
	_mode = "slots"
	_rebuild()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	if _panel_is_open():
		_overlay.queue_free()
	_overlay = null
	_body = null

# ─── Rebuild ──────────────────────────────────────────────────────────────────
func _rebuild() -> void:
	if _body == null:
		return
	for c in _body.get_children():
		c.queue_free()
	if _mode == "cross":
		_build_cross()
	else:
		_build_slots()

func _ns():
	return get_node_or_null("/root/NurseryState")

# ── Slots view ────────────────────────────────────────────────────────────────
func _build_slots() -> void:
	var ns = _ns()
	_title("Hop Breeding Bench")
	_note("Dr. Aris Thorne: hops are dioecious. Cross an XX cone plant with an XY pollen donor. Isolated nursery — %d of %d slots in use." % [ns.occupied_count(), ns.slot_count()])
	_note(_nursery_skill_line())
	_note(_fruit_boost_line())

	var cross_btn := Button.new()
	cross_btn.text = "＋  New Cross" if ns.can_cross() else "＋  New Cross  (all slots full)"
	cross_btn.disabled = not ns.can_cross()
	cross_btn.pressed.connect(func(): _mode = "cross"; _rebuild())
	_body.add_child(cross_btn)

	_body.add_child(HSeparator.new())
	_build_pollen_bank()
	_body.add_child(HSeparator.new())

	for i in range(NurseryState.MAX_SLOT_COUNT):
		_build_slot_row(i)

	_body.add_child(HSeparator.new())
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(_close)
	_body.add_child(close)

func _build_pollen_bank() -> void:
	var ns = _ns()
	var head := Label.new()
	head.text = "Male pollen bank"
	head.add_theme_font_size_override("font_size", 14)
	head.add_theme_color_override("font_color", Color(0.75, 0.85, 0.55))
	_body.add_child(head)
	if ns.pollen_bank.is_empty():
		_note("No pollen banked yet. Bank an XY donor to reuse his alleles later.")
	else:
		for lot in ns.pollen_bank:
			_note("• %s" % String(lot.get("name", lot.get("id", "pollen"))))
	var males: Array = ns.available_fathers()
	if males.is_empty():
		return
	var opt := _parent_dropdown(males)
	var bank := Button.new()
	bank.text = "Bank pollen from selected XY donor"
	bank.pressed.connect(func():
		ns.bank_pollen(str(opt.get_item_metadata(opt.selected)))
		_rebuild())
	_labeled("Donor XY:", opt)
	_body.add_child(bank)


func _build_slot_row(i: int) -> void:
	var ns = _ns()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_body.add_child(box)

	if i >= ns.slot_count():
		var locked := Label.new()
		locked.text = "Slot %d —  🔒 locked (grow your nursery skill to unlock)" % (i + 1)
		locked.add_theme_color_override("font_color", Color(0.45, 0.4, 0.32))
		box.add_child(locked)
		return

	var cv: Cultivar = ns.slots[i]
	if cv == null:
		var empty := Label.new()
		empty.text = "Slot %d —  [empty]" % (i + 1)
		empty.add_theme_color_override("font_color", Color(0.5, 0.55, 0.5))
		box.add_child(empty)
		return

	var days: int = ns.slot_days_growing(i)
	var mature: bool = ns.slot_is_mature(i)

	var head := Label.new()
	head.text = "Slot %d —  %s" % [i + 1, cv.display_name()]
	head.add_theme_color_override("font_color", Color(0.7, 0.9, 0.65))
	head.add_theme_font_size_override("font_size", 14)
	box.add_child(head)

	var info := Label.new()
	info.text = _summary(cv, days, mature)
	info.add_theme_font_size_override("font_size", 11)
	info.add_theme_color_override("font_color", Color(0.75, 0.78, 0.72))
	box.add_child(info)

	# Inline rename field.
	if _renaming == i:
		var edit := LineEdit.new()
		edit.text = cv.working_name
		edit.custom_minimum_size = Vector2(300, 0)
		box.add_child(edit)
		var save := Button.new()
		save.text = "Save name"
		save.pressed.connect(func(): ns.rename_seedling(i, edit.text); _renaming = -1; _rebuild())
		box.add_child(save)
	# Inline release (final name) field.
	elif _releasing == i:
		var edit := LineEdit.new()
		edit.text = cv.final_name if cv.final_name != "" else cv.working_name
		edit.custom_minimum_size = Vector2(300, 0)
		box.add_child(edit)
		var confirm := Button.new()
		confirm.text = "Release to production"
		confirm.pressed.connect(func():
			ns.release(i, edit.text, {})   # TODO: open livery editor → logo dict
			_releasing = -1
			_rebuild())
		box.add_child(confirm)
	else:
		var row := HBoxContainer.new()
		box.add_child(row)
		var rn := Button.new()
		rn.text = "Rename"
		rn.pressed.connect(func(): _renaming = i; _releasing = -1; _rebuild())
		row.add_child(rn)
		var cull := Button.new()
		cull.text = "Cull (discard)"
		cull.tooltip_text = "Discard this seedling and free the slot. Breeders cull the ones that didn't make the cut — you cross far more than you keep."
		cull.pressed.connect(func(): ns.cull(i); _rebuild())
		row.add_child(cull)
		if mature:
			var rel := Button.new()
			rel.text = "Release ▸"
			rel.pressed.connect(func(): _releasing = i; _renaming = -1; _rebuild())
			row.add_child(rel)
		if cv.karyotype == "XY":
			var bank := Button.new()
			bank.text = "Bank pollen"
			bank.pressed.connect(func(): ns.bank_pollen(cv.id); _rebuild())
			row.add_child(bank)

	_attach_spider(box, cv)
	box.add_child(HSeparator.new())

func _summary(cv: Cultivar, days: int, mature: bool) -> String:
	var season: String = SEASONS[clampi(cv.ideal_season, 0, 3)]
	var mdays: int = _ns().mature_days()
	var status: String = "MATURE — true traits confirmed" if mature \
		else "growing (day %d/%d) — ESTIMATES ONLY" % [days, mdays]
	# Until it matures the numbers are fuzzy estimates that can mislead.
	var p: float = clampf(float(days) / float(maxi(1, mdays)), 0.0, 1.0)
	if mature:
		p = 1.0
	cv.ensure_genome()
	var profile: Dictionary = HopFlavorProfile.from_cultivar(cv)
	return "F%d · %s %s · best season: %s · %s\nAA%% %s  ·  X-Flavor %+d  ·  aroma %s  ·  yield %s  ·  HSI %s  ·  hardiness %.2f  ·  stability %d%%\n%s" % [
		cv.generation, cv.karyotype, cv.sex, season, status,
		cv.gene_display("alpha", p), int(profile.get("x_flavor", 0)),
		cv.gene_display("aroma", p),
		cv.gene_display("yield", p), cv.gene_display("hsi", p),
		cv.hardiness, int(round((1.0 - cv.instability) * 100.0)),
		_notes_text(cv, mature),
	]

## Flavor notes. You can tell the character early, but not how strong it is
## until the plant matures — so intensities stay hidden while it's growing.
func _notes_text(cv: Cultivar, mature: bool) -> String:
	if cv.note_profile.is_empty():
		return "notes: —"
	var parts: Array = []
	for c in cv.note_profile:
		var nm: String = String(c["note"]).capitalize()
		if mature:
			parts.append("%s %.2f" % [nm, float(c["weight"])])
		else:
			parts.append(nm)
	return "notes: " + "  ·  ".join(parts)

## One-line nursery-skill readout: current XP and what the next unlock is.
func _nursery_skill_line() -> String:
	var hk = get_node_or_null("/root/HopKnowledge")
	if hk == null:
		return "Nursery skill: —"
	var xp: float = hk.nursery_xp
	var next_at: float = -1.0
	for threshold in hk.NURSERY_SLOT_UNLOCKS:
		if xp < float(threshold) and (next_at < 0.0 or float(threshold) < next_at):
			next_at = float(threshold)
	var hint: String = ""
	if next_at >= 0.0:
		hint = "  ·  next slot at %d nursery skill" % int(next_at)
	elif xp < 100.0:
		hint = "  ·  still speeding up maturity toward mastery"
	return "Nursery skill: %d/100%s" % [int(xp), hint]


# ── Cross view ────────────────────────────────────────────────────────────────
func _build_cross() -> void:
	var ns = _ns()
	_title("New Cross")
	_note("Dr. Aris Thorne: pick an XX mother (cones) and an XY father (pollen). Each locus takes one allele from each parent; a dominant flavor allele masks a recessive one. Sex is XX or XY — never both pollen and cones.")
	_note("MOTHER XX passes more of what's IN THE CONE:  aroma 3/4  ·  flavour notes 3/4  ·  alpha 2/3  ·  season 2/3")
	_note("FATHER XY passes more of HOW IT GROWS:  hardiness 3/4  ·  yield 2/3  ·  vigour 2/3.   Storage (HSI) is even. F1 landrace × landrace gets hybrid vigor.")
	_note("FLAVOUR: a note only ONE parent has gets diluted — a note BOTH parents share CONCENTRATES. Fruit growing in this Breeding House lifts matching spider spokes — how much depends on how far along each plant is when you cross: trees give the most in full bloom, bushes before any fruit shows.")
	_note(_fruit_boost_line())

	var mothers: Array = ns.available_mothers()
	var fathers: Array = ns.available_fathers()
	for lot in ns.pollen_bank:
		var dummy: Cultivar = ns.get_cultivar_by_id(String(lot.get("id", "")))
		if dummy != null:
			fathers.append(dummy)
	var opt_a := _parent_dropdown(mothers)
	var opt_b := _parent_dropdown(fathers)

	_labeled("Mother XX (cone):", opt_a)
	_labeled("Father XY (pollen):", opt_b)

	# preview: what the fruit growing right now would add (gold) on the mother's spider
	var preview_box := VBoxContainer.new()
	_body.add_child(preview_box)
	var show_preview := func():
		for ch in preview_box.get_children():
			ch.queue_free()
		if opt_a.selected < 0:
			return
		var mom: Cultivar = ns.get_cultivar_by_id(str(opt_a.get_item_metadata(opt_a.selected)))
		_attach_boost_preview(preview_box, mom)
	opt_a.item_selected.connect(func(_i): show_preview.call())
	show_preview.call()

	var go := Button.new()
	go.text = "Cross  →  grow seedling"
	go.pressed.connect(func():
		var a_id: String = str(opt_a.get_item_metadata(opt_a.selected))
		var b_id: String = str(opt_b.get_item_metadata(opt_b.selected))
		var slot: int = ns.cross(a_id, b_id)
		_mode = "slots"
		_rebuild())
	_body.add_child(go)

	var back := Button.new()
	back.text = "◂ Back"
	back.pressed.connect(func(): _mode = "slots"; _rebuild())
	_body.add_child(back)

func _parent_dropdown(parents: Array) -> OptionButton:
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(340, 0)
	# Group parents by ideal season (Spring→Summer→Fall→Winter), alphabetical within.
	# Season headers are disabled items (not selectable), so .selected is always a hop.
	for s in HopDatabase.SEASON_UI_ORDER:
		var group: Array = []
		for cv in parents:
			if cv.ideal_season == s:
				group.append(cv)
		if group.is_empty():
			continue
		group.sort_custom(func(a, b): return a.display_name().to_lower() < b.display_name().to_lower())
		opt.add_item("—  %s  —" % SEASONS[clampi(s, 0, 3)])
		opt.set_item_disabled(opt.item_count - 1, true)
		for cv in group:
			opt.add_item(cv.display_name())
			opt.set_item_metadata(opt.item_count - 1, cv.id)
	_select_nth_selectable(opt, 0)
	return opt

## Select the Nth non-header (enabled) item in an OptionButton.
func _select_nth_selectable(opt: OptionButton, n: int) -> void:
	var count: int = 0
	for i in range(opt.item_count):
		if not opt.is_item_disabled(i):
			if count == n:
				opt.select(i)
				return
			count += 1

# ─── Small UI helpers ─────────────────────────────────────────────────────────
func _fruit_boost_line() -> String:
	var plants: Array = FruitCoculture.growing_plants()
	if plants.is_empty():
		return "Co-cultivation: no fruit in the Breeding House right now."
	var lines: Array = []
	for p in plants:
		var fruit: String = String(p["fruit"])
		var axis: String = FruitCoculture.axis_for(fruit)
		if axis == "":
			continue
		var stage: String = String(p["stage"])
		var strength: float = float(p["strength"])
		var tag := ""
		if stage == FruitCoculture.peak_stage(fruit) or strength >= 1.0:
			tag = "  ★ at its peak"
		elif stage == FruitCoculture.low_stage(fruit):
			tag = "  ▼ at its lowest — " + FruitCoculture.habit_tip(fruit)
		else:
			tag = "  (" + FruitCoculture.habit_tip(fruit) + ")"
		lines.append("  • %s — %s: +%.1f %s%s" % [FruitCoculture.fruit_label(fruit),
				FruitCoculture.stage_word(fruit, stage), FruitCoculture.points_for(strength),
				HopFlavorProfile.axis_label(axis), tag])
	if lines.is_empty():
		return "Co-cultivation: fruit is growing, but none of it maps to a hop spoke."
	return "Co-cultivation boost (locked in when you cross):\n" + "\n".join(lines)


## Spider of `mom` with today's fruit boost on top (gold), before you cross.
func _attach_boost_preview(box: VBoxContainer, mom: Cultivar) -> void:
	if mom == null:
		return
	mom.ensure_genome()
	var profile: Dictionary = HopFlavorProfile.from_cultivar(mom)
	var base: Dictionary = HopFlavorProfile.clamp_axes(profile.get("axes", {}))
	var result: Dictionary = FruitCoculture.apply_boosts(base, FruitCoculture.growing_plants())
	profile["axes"] = result["axes"]
	profile["boost_axes"] = result["boosts"]
	profile["x_flavor"] = HopFlavorProfile.x_flavor_from_axes(result["axes"])
	profile["name"] = "%s + today's fruit" % mom.display_name()
	var head := Label.new()
	head.text = "Fruit boost preview — on the mother's profile (the seedling's own spokes will differ)"
	head.add_theme_font_size_override("font_size", 12)
	head.add_theme_color_override("font_color", Color(0.95, 0.82, 0.4))
	box.add_child(head)
	var chart := HopSpiderChart.new()
	chart.custom_minimum_size = Vector2(500, 300)
	chart.set_profile(profile)
	box.add_child(chart)
	if (result["boosts"] as Dictionary).is_empty():
		_note_in(box, "No boost right now: nothing growing matches a hop spoke, or it's at a stage that gives nothing.")


func _note_in(box: Container, txt: String) -> void:
	var l := Label.new()
	l.text = txt
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(580, 0)
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(0.6, 0.66, 0.6))
	box.add_child(l)


func _attach_spider(box: VBoxContainer, cv: Cultivar) -> void:
	cv.ensure_genome()
	var chart := HopSpiderChart.new()
	chart.custom_minimum_size = Vector2(500, 300)
	var profile: Dictionary = HopFlavorProfile.from_cultivar(cv)
	var parent_profile: Dictionary = {}
	var ns = _ns()
	if ns and cv.parent_a != "":
		var mother = ns.get_cultivar_by_id(cv.parent_a)
		if mother:
			parent_profile = HopFlavorProfile.from_cultivar(mother)
	chart.set_profile(profile, parent_profile)
	box.add_child(chart)
	var aa := Label.new()
	aa.text = "AA%% %.1f   ·   X-Flavor %+d" % [float(profile.get("aa_pct", 0.0)), int(profile.get("x_flavor", 0))]
	aa.add_theme_font_size_override("font_size", 12)
	aa.add_theme_color_override("font_color", Color(0.85, 0.9, 0.7))
	box.add_child(aa)
	for note in cv.boost_notes:
		var badge := Label.new()
		badge.text = str(note)
		badge.add_theme_font_size_override("font_size", 11)
		badge.add_theme_color_override("font_color", Color(0.95, 0.82, 0.4))
		box.add_child(badge)


func _title(txt: String) -> void:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	_body.add_child(l)

func _note(txt: String) -> void:
	var l := Label.new()
	l.text = txt
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(580, 0)
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(0.6, 0.66, 0.6))
	_body.add_child(l)

func _labeled(label: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
	row.add_child(control)
	_body.add_child(row)
