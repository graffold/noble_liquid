# qa_lab_line.gd
# One reusable Area2D interaction for every QA-lab station. The `station` export
# picks which panel [E] (via VesselInteractionManager) or a click opens:
#   "bank"       — Yeast Bank fridge: bank/buy slants, start a culture.
#   "bench"      — Stir-plate bench: monitor the active culture, raise its
#                  target, withdraw the finished slurry.
#   "microscope" — QA: cell count + viability, and a contamination plate check.
#
# All logic lives in the YeastPropagation autoload + YeastPropModel; this is UI.
extends Area2D

@export var station: String = "bank"   # "bank" | "bench" | "microscope"

const PANEL_NAME := "QALabPanel"
const SLANT_COST := 90.0                # buy a lab culture of any strain

const ACCENT   := Color(0.55, 0.82, 0.85)   # lab teal
const GOLD      := Color(0.9, 0.82, 0.45)
const GREEN     := Color(0.5, 1.0, 0.55)
const WARN       := Color(0.95, 0.75, 0.4)
const CONTAM     := Color(0.85, 0.45, 0.7)

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _station_label() -> String:
	match station:
		"bank":       return "Yeast Bank"
		"bench":      return "Stir-Plate Bench"
		"microscope": return "Microscope (QA)"
	return "QA Lab"

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, _station_label())

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_vp, event: InputEvent, _idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_panel()

func interact_from_manager() -> void:
	_open_panel()

func _panel_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	return get_tree().current_scene.find_child(PANEL_NAME, true, false) != null

# ─── Panel scaffold ───────────────────────────────────────────────────────────
func _open_panel() -> void:
	if _panel_open():
		return
	var yp = get_node_or_null("/root/YeastPropagation")
	if yp == null:
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var overlay := CanvasLayer.new()
	overlay.name = PANEL_NAME
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.06, 0.93)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(600, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	outer.custom_minimum_size = Vector2(560, 0)
	panel.add_child(outer)

	var title := Label.new()
	title.text = _station_label().to_upper()
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(title)
	outer.add_child(HSeparator.new())

	# `body` is rebuilt in place after each action so the panel stays live.
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	outer.add_child(body)

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	# rebuild refreshes the body in place without closing the whole panel.
	# GDScript lambdas capture by value, so a self-referencing closure needs an
	# indirection (a Dictionary held by reference) to see its own final value.
	var rb := {}
	var rebuild := func():
		for c in body.get_children():
			body.remove_child(c)
			c.queue_free()
		_populate(body, yp, close, rb["fn"])
	rb["fn"] = rebuild

	_populate(body, yp, close, rebuild)

	get_tree().current_scene.add_child(overlay)
	if ms:
		ms.focus_first_control(overlay)

func _populate(body: VBoxContainer, yp, close: Callable, rebuild: Callable) -> void:
	match station:
		"bank":       _build_bank(body, yp, close, rebuild)
		"bench":      _build_bench(body, yp, close, rebuild)
		"microscope": _build_microscope(body, yp, close, rebuild)
		_:            _build_bank(body, yp, close, rebuild)
	# Every panel gets a Close button.
	var cb := Button.new()
	cb.text = "Close"
	cb.custom_minimum_size = Vector2(0, 34)
	cb.pressed.connect(func(): close.call())
	body.add_child(cb)

# ─── Yeast Bank ───────────────────────────────────────────────────────────────
func _build_bank(body: VBoxContainer, yp, _close: Callable, rebuild: Callable) -> void:
	body.add_child(_hint("Slants keep for months. Start a culture from one, or bank a new strain.", ACCENT))

	# Banked slants.
	body.add_child(_section("Banked slants"))
	if yp.slant_bank.is_empty():
		body.add_child(_hint("— empty — bank a harvest or buy a culture below.", Color(0.7, 0.7, 0.7)))
	else:
		for slant in yp.slant_bank:
			body.add_child(_slant_row(slant, yp, rebuild))

	body.add_child(HSeparator.new())

	# Bank from a harvested batch in storage.
	var yi = get_node_or_null("/root/YeastInventory")
	var harvests: Array = yi.get_available_batches() if yi else []
	if not harvests.is_empty():
		body.add_child(_section("Bank from a harvest (re-isolate → fresh Gen 1)"))
		for b in harvests:
			var row := HBoxContainer.new()
			var lbl := Label.new()
			lbl.text = "%s  Gen %d · %d%% viable" % [b.yeast_name, b.generation, int(round(b.viability * 100.0))]
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(lbl)
			var bt := Button.new()
			bt.text = "Bank"
			bt.pressed.connect(func():
				yp.bank_slant_from_batch(b)
				_toast("Banked %s as a fresh slant." % b.yeast_name)
				rebuild.call()
			)
			row.add_child(bt)
			body.add_child(row)
		body.add_child(HSeparator.new())

	# Buy a lab culture of any strain — so you can always get started.
	body.add_child(_section("Buy a lab culture  ($%d each)" % int(SLANT_COST)))
	var buy := OptionButton.new()
	for y in YeastDatabase.all_yeasts():
		buy.add_item(y.display_name)
	body.add_child(buy)
	var buy_btn := Button.new()
	buy_btn.text = "Buy slant  ($%d)" % int(SLANT_COST)
	buy_btn.custom_minimum_size = Vector2(0, 38)
	buy_btn.pressed.connect(func():
		var idx: int = buy.selected
		var list: Array = YeastDatabase.all_yeasts()
		if idx < 0 or idx >= list.size():
			return
		var em = get_node_or_null("/root/EconomyManager")
		if em and not em.spend_money(SLANT_COST):
			_toast("Not enough cash for a culture.")
			return
		var y = list[idx]
		yp.bank_slant(y.display_name, y.family)
		_toast("Bought a %s slant." % y.display_name)
		rebuild.call()
	)
	body.add_child(buy_btn)

## One banked-slant row: identity + Start-a-culture picker + Discard.
func _slant_row(slant: Dictionary, yp, rebuild: Callable) -> Control:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 3)

	var head := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = "%s  ·  Gen %d · %d%% viable" % [
		String(slant["strain"]), int(slant["gen"]), int(round(float(slant["viability"]) * 100.0))]
	lbl.add_theme_color_override("font_color", GOLD)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(lbl)
	var disc := Button.new()
	disc.text = "Discard"
	disc.pressed.connect(func():
		yp.discard_slant(int(slant["id"]))
		rebuild.call()
	)
	head.add_child(disc)
	wrap.add_child(head)

	if yp.is_busy():
		wrap.add_child(_hint("Bench busy — one culture at a time.", Color(0.65, 0.65, 0.65)))
		return wrap

	# Target picker: grow to the 5 L flask, or all the way to a sized prop tank.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# index 0 = lab flask; indices 1..N = one per tank in the catalog.
	opt.add_item("Grow to 5 L flask")
	var catalog: Array = YeastPropModel.tank_catalog()
	for i in catalog.size():
		opt.add_item("→ %s" % String(catalog[i]["name"]))
	row.add_child(opt)
	var start := Button.new()
	start.text = "Start"
	start.pressed.connect(func():
		var sel: int = opt.selected
		var target: int = YeastPropModel.Stage.FLASK_5L
		var rated: float = 0.0
		if sel >= 1 and sel - 1 < catalog.size():
			target = YeastPropModel.Stage.PROP_TANK
			rated = float(catalog[sel - 1]["rated_bbl"])
		var err: String = yp.start_from_slant(int(slant["id"]), target, rated)
		if err == "":
			_toast("Started a %s culture — it climbs one step each night. Check it at the microscope." % String(slant["strain"]))
			rebuild.call()
		else:
			_toast(err)
	)
	row.add_child(start)
	wrap.add_child(row)
	return wrap

# ─── Stir-Plate Bench ─────────────────────────────────────────────────────────
func _build_bench(body: VBoxContainer, yp, close: Callable, rebuild: Callable) -> void:
	if not yp.is_busy():
		body.add_child(_hint("No culture on the bench.\nStart one at the Yeast Bank.", Color(0.75, 0.7, 0.5)))
		return

	var c: Dictionary = yp.culture
	var known: bool = bool(c.get("count_known", false))

	var head := Label.new()
	head.text = "%s  ·  Gen %d" % [String(c["strain"]), int(c["gen"])]
	head.add_theme_font_size_override("font_size", 18)
	head.add_theme_color_override("font_color", GOLD)
	body.add_child(head)

	body.add_child(_kv("Stage", yp.culture_stage_name()))
	body.add_child(_kv("Cells", "%s%s B" % ["" if known else "≈", _fmt(float(c["cells_b"]))], WARN if not known else Color(0.85, 0.85, 0.85)))
	body.add_child(_kv("Viability", "%s%d%%" % ["" if known else "≈", int(round(float(c["viability"]) * 100.0))], WARN if not known else Color(0.85, 0.85, 0.85)))
	body.add_child(_kv("Target", YeastPropModel.stage_name(int(c["target_stage"]))))
	# What it can pitch right now (standard 1.050 ale reference).
	var pb: float = yp.culture_pitchable_bbl(1.050, false)
	body.add_child(_kv("Pitchable now", "~%d BBL of 1.050 ale" % int(pb), ACCENT))
	body.add_child(_kv("Wort reserve", "%d gal" % int(yp.wort_reserve_gal), ACCENT))
	if bool(c.get("wort_blocked", false)):
		var need_gal: int = int(round(yp.wort_needed_for_prop(float(c.get("rated_bbl", 0.0)))))
		body.add_child(_hint("⚠ Waiting on wort — the prop tank needs %d gal. Reserve wort at knockout when you brew." % need_gal, WARN))

	if yp.at_target():
		var s := Label.new()
		s.text = "✓ At target — ready to withdraw."
		s.add_theme_color_override("font_color", GREEN)
		body.add_child(s)
	else:
		var prog := ProgressBar.new()
		prog.min_value = 0.0
		prog.max_value = 1.0
		prog.value = yp.step_progress()
		prog.show_percentage = false
		prog.custom_minimum_size = Vector2(0, 16)
		body.add_child(prog)
		var s := Label.new()
		s.text = "Next step ready tomorrow morning (%d%%)." % int(round(yp.step_progress() * 100.0))
		s.add_theme_color_override("font_color", WARN)
		s.add_theme_font_size_override("font_size", 12)
		body.add_child(s)

	body.add_child(HSeparator.new())

	# Raise the target so a 5 L flask keeps climbing into a sized prop tank.
	if int(c["stage"]) < YeastPropModel.Stage.PROP_TANK:
		body.add_child(_section("Continue into a propagation tank"))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var opt := OptionButton.new()
		opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var catalog: Array = YeastPropModel.tank_catalog()
		for i in catalog.size():
			var wneed: int = int(round(yp.wort_needed_for_prop(float(catalog[i]["rated_bbl"]))))
			opt.add_item("%s · %d gal wort" % [String(catalog[i]["name"]), wneed], i)
		row.add_child(opt)
		var apply := Button.new()
		apply.text = "Set target"
		apply.pressed.connect(func():
			var i: int = opt.selected
			if i >= 0 and i < catalog.size():
				yp.set_target(YeastPropModel.Stage.PROP_TANK, float(catalog[i]["rated_bbl"]))
				_toast("Target set — keep sleeping to grow it up.")
				rebuild.call()
		)
		row.add_child(apply)
		body.add_child(row)

	# Withdraw the finished slurry into storage (a normal YeastBatch). Available
	# at target, or any time the culture has reached a usable 5 L flask or beyond
	# — so a wort-blocked culture is never trapped on the bench.
	if yp.at_target() or int(c["stage"]) >= YeastPropModel.Stage.FLASK_5L:
		var wbtn := Button.new()
		wbtn.text = "Withdraw to yeast storage"
		wbtn.custom_minimum_size = Vector2(0, 42)
		wbtn.add_theme_color_override("font_color", GREEN)
		wbtn.pressed.connect(func():
			if bool(yp.culture.get("infected", false)) and not bool(yp.culture.get("plated", false)):
				_toast("Plate it at the microscope first — don't store a blind batch.")
				return
			if yp.withdraw_to_inventory():
				_toast("Withdrew slurry to storage.")
				close.call()
		)
		body.add_child(wbtn)

	var dbtn := Button.new()
	dbtn.text = "Discard culture"
	dbtn.pressed.connect(func():
		yp.discard_culture()
		_toast("Culture discarded.")
		rebuild.call()
	)
	body.add_child(dbtn)

# ─── Microscope (QA) ──────────────────────────────────────────────────────────
func _build_microscope(body: VBoxContainer, yp, _close: Callable, rebuild: Callable) -> void:
	_build_keg_counts(body, rebuild)
	if not yp.is_busy():
		body.add_child(_hint("No culture to inspect.\nStart one at the Yeast Bank.", Color(0.75, 0.7, 0.5)))
		return

	var c: Dictionary = yp.culture
	body.add_child(_hint("Confirm the cell count before you size a pitch, and plate for contamination before you store or ship.", ACCENT))

	# Cell count.
	body.add_child(_section("Cell count & viability"))
	if bool(c.get("count_known", false)):
		body.add_child(_kv("Counted", "%s B · %d%% viable" % [_fmt(float(c["cells_b"])), int(round(float(c["viability"]) * 100.0))], Color(0.85, 0.85, 0.85)))
	else:
		var cbtn := Button.new()
		cbtn.text = "🔬 Run cell count"
		cbtn.custom_minimum_size = Vector2(0, 38)
		cbtn.pressed.connect(func():
			var r: Dictionary = yp.run_cell_count()
			_toast("Counted %s B · %d%% viable." % [_fmt(float(r.get("cells_b", 0.0))), int(round(float(r.get("viability", 0.0)) * 100.0))])
			rebuild.call()
		)
		body.add_child(cbtn)

	body.add_child(HSeparator.new())

	# Contamination plate.
	body.add_child(_section("Contamination plate"))
	if bool(c.get("plated", false)):
		if bool(c.get("infected", false)):
			body.add_child(_kv("Result", "⚠ WILD COLONIES — contaminated", CONTAM))
			body.add_child(_hint("Don't pitch or ship this. Discard and re-bank from a slant.", CONTAM))
		else:
			body.add_child(_kv("Result", "✓ Clean plate — cleared", GREEN))
	else:
		var pbtn := Button.new()
		pbtn.text = "🧫 Streak a plate"
		pbtn.custom_minimum_size = Vector2(0, 38)
		pbtn.pressed.connect(func():
			var clean: bool = yp.run_plate()
			_toast("Plate clean — cleared to pitch/ship." if clean else "⚠ Contaminated — wild colonies found.")
			rebuild.call()
		)
		body.add_child(pbtn)

## Harvested yeast kegs: count a small sample so the yeast can be split
## across tanks on brew day (uncounted yeast can only be pitched whole).
func _build_keg_counts(body: VBoxContainer, rebuild: Callable) -> void:
	var yi = get_node_or_null("/root/YeastInventory")
	if yi == null:
		return
	var kegs: Array = yi.get_vessel_batches()
	if kegs.is_empty():
		return
	body.add_child(_section("Harvested yeast — cell counts"))
	for b in kegs:
		var batch: YeastBatch = b
		var name_text: String = "%s · Gen %d · %.0f pints" % [batch.yeast_name, batch.generation, batch.slurry_pints]
		if batch.cell_count_known:
			var ml: float = maxf(batch.slurry_pints * 473.176, 1.0)
			var density_m: float = batch.cell_count_billions * 1000.0 / ml   # million cells per mL
			body.add_child(_kv(name_text, "%.0f M/mL · %d%% alive" % [density_m, int(round(batch.viability * 100.0))], Color(0.85, 0.85, 0.85)))
			body.add_child(_hint("%.0f B live cells — enough for %.1f × %.0f BBL normal-gravity ales." % [
				batch.cell_count_billions * batch.viability,
				batch.tanks_at(batch.source_bbl, YeastBatch.STANDARD_OG, false), batch.source_bbl], GREEN))
		else:
			var row := HBoxContainer.new()
			row.add_child(_hint(name_text, Color(0.85, 0.85, 0.85)))
			var btn := Button.new()
			btn.text = "🔬 Count a sample"
			btn.custom_minimum_size = Vector2(0, 34)
			btn.pressed.connect(func():
				yi.count_batch(batch)
				_toast("Counted: %.0f B live cells (%d%% alive)." % [batch.cell_count_billions * batch.viability, int(round(batch.viability * 100.0))])
				rebuild.call()
			)
			row.add_child(btn)
			body.add_child(row)
	body.add_child(HSeparator.new())

# ─── Small UI helpers ─────────────────────────────────────────────────────────
func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.62, 0.72, 0.72))
	return l

func _hint(text: String, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", col)
	return l

func _kv(k: String, v: String, vcol: Color = Color(0.9, 0.9, 0.9)) -> Control:
	var row := HBoxContainer.new()
	var kl := Label.new()
	kl.text = k
	kl.add_theme_color_override("font_color", Color(0.6, 0.62, 0.6))
	kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(kl)
	var vl := Label.new()
	vl.text = v
	vl.add_theme_color_override("font_color", vcol)
	row.add_child(vl)
	return row

static func _fmt(n: float) -> String:
	if n >= 1000.0:
		return "%.1fk" % (n / 1000.0)
	return "%d" % int(round(n))

func _toast(msg: String) -> void:
	if msg == "":
		return
	var layer := CanvasLayer.new()
	layer.layer = 128
	var lbl := Label.new()
	lbl.text = msg
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.95, 0.95))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	lbl.add_theme_constant_override("outline_size", 6)
	lbl.anchor_left = 0.5
	lbl.anchor_right = 0.5
	lbl.anchor_top = 0.12
	lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	layer.add_child(lbl)
	get_tree().current_scene.add_child(layer)
	get_tree().create_timer(2.2).timeout.connect(func(): layer.queue_free())
