# prop_tank_menu.gd — look after a yeast prop tank by hand: what's in it, warmth and air, wort and
# yeast in, yeast out, wash it.      PropTankMenu.open(tank)
class_name PropTankMenu
extends CanvasLayer

const ZOOM := 4.4
const POUR := 5.0              # gallons at a time

var _tank: PropTank
var _s: Dictionary
var _what: Label
var _yeast: Label
var _enough: Label
var _bar: ProgressBar
var _eta: Label
var _hint: Label
var _msg: Label
var _temp: Label
var _air: Button
var _reserve: Button
var _extract: Button
var _from: OptionButton
var _pitch: Button
var _take: Button
var _dump: Button
var _wash: Button
var _sources: Array = []       # what each line of _from is: a YeastBatch, or "lab"

static func open(tank: PropTank) -> PropTankMenu:
	var scene := (Engine.get_main_loop() as SceneTree).current_scene
	if scene == null or scene.get_node_or_null("PropTankMenu") != null:
		return null
	var m := PropTankMenu.new()
	m.name = "PropTankMenu"
	m._tank = tank
	m._s = tank.entry[4]
	scene.add_child(m)
	return m

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_node("/root/MenuStack").push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -500; panel.offset_right = 500
	panel.offset_top = -310; panel.offset_bottom = 310
	add_child(panel)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	panel.add_child(cols)
	var view := Control.new()
	view.custom_minimum_size = Vector2(390, 0)
	view.clip_contents = true
	cols.add_child(view)
	var art := PropTankArt.new()
	art.state = _s
	art.with_tank = true
	art.scale = Vector2.ONE * ZOOM
	art.position = Vector2(200, 372)
	view.add_child(art)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	cols.add_child(v)
	_label(v, _tank.get_display_name(), 24, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_what = _label(v, "", 15)
	_yeast = _label(v, "", 15)
	_enough = _label(v, "", 15, NLStyle.CHALK_SOFT)
	_bar = ProgressBar.new()
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.custom_minimum_size.y = 20
	v.add_child(_bar)
	_eta = _label(v, "", 14, NLStyle.CHALK_SOFT)
	_hint = _label(v, "", 15, NLStyle.PEACH)
	_hint.custom_minimum_size.y = 44
	v.add_child(HSeparator.new())

	var warm := _row(v)
	_temp = _label(warm, "", 15)
	_temp.size_flags_horizontal = Control.SIZE_FILL
	_temp.custom_minimum_size.x = 150
	var sl := HSlider.new()
	sl.min_value = PropTank.SET_MIN
	sl.max_value = PropTank.SET_MAX
	sl.value = _s["set"]
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.value_changed.connect(func(x: float) -> void:
		_s["set"] = x
		_refresh())
	warm.add_child(sl)
	_air = _button(v, "", func() -> void: _s["air"] = not _s["air"])
	var wort := _row(v)
	_reserve = _button(wort, "", _pour.bind(true))
	_extract = _button(wort, "", _pour.bind(false))
	var pitch := _row(v)
	_from = OptionButton.new()
	_from.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_from.clip_text = true
	_from.add_theme_font_size_override("font_size", 14)
	pitch.add_child(_from)
	_pitch = _button(pitch, "Pour it in", _on_pitch)
	_pitch.size_flags_horizontal = Control.SIZE_SHRINK_END
	_msg = _label(v, "", 14, NLStyle.GOLD)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	var foot := _row(v)
	_take = _button(foot, "Put the yeast by", _on_take)
	_take.tooltip_text = "It goes with your stored yeast, ready for a brew day."
	_dump = _button(foot, "Pour it all away", func() -> void: PropTank.empty(_s))
	_wash = _button(foot, "", _on_wash)
	_button(foot, "Close", _close)
	_list_yeast()
	_refresh()
	get_node("/root/MenuStack").focus_first_control(v)

func _label(to: Control, text: String, size: int, col := NLStyle.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _row(to: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	to.add_child(h)
	return h

func _button(to: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 34)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(func() -> void:
		action.call()
		_refresh())
	to.add_child(b)
	return b

## The yeast that could go in: what's put by, and what's in the lab's flask.
func _list_yeast() -> void:
	_from.clear()
	_sources.clear()
	var lab := get_node("/root/YeastPropagation")
	if lab.is_busy() and float(lab.culture["cells_b"]) > 0.0:
		_from.add_item("The lab's %s: %s" % [lab.culture_stage_name(), lab.culture["strain"]])
		_sources.append("lab")
	for b: YeastBatch in get_node("/root/YeastInventory").get_available_batches():
		_from.add_item("%s, generation %d, %s" % [b.yeast_name, b.generation, "%d%% alive" % roundi(b.viability * 100.0) if b.cell_count_known else "not counted"])
		_sources.append(b)
	if _sources.is_empty():
		_from.add_item("No yeast put by, and none in the lab")
	_from.disabled = _sources.is_empty()

func _on_pitch() -> void:
	var from: Variant = _sources[_from.selected]
	var batch: YeastBatch
	if from is YeastBatch:
		batch = from
		get_node("/root/YeastInventory").discard_batch(batch)
		for keg: YeastKeg in get_tree().get_nodes_in_group("yeast_kegs"):
			if keg.stored_batch == batch:
				keg.remove_yeast()
	else:
		batch = get_node("/root/YeastPropagation").withdraw_batch()
	PropTank.pitch(_s, batch)
	_msg.text = "%s is in the tank." % batch.yeast_name
	_list_yeast()

func _pour(reserve: bool) -> void:
	var gal := minf(POUR, PropTank.room(_s))
	if reserve:
		var lab := get_node("/root/YeastPropagation")
		gal = minf(gal, lab.wort_reserve_gal)
		lab.consume_wort_reserve(gal)
	else:
		get_node("/root/EconomyManager").spend_money(ceilf(gal * PropTank.EXTRACT_PER_GAL))
	PropTank.pour_in(_s, "wort", gal, 75.0)
	_msg.text = "%.0f gallons of wort poured in." % gal

func _on_take() -> void:
	var b := PropTank.batch_of(_s, _s["live"], _s["dead"], minf(float(_s["gal"]), PropTank.cells(_s) / PropTank.SLURRY_B))
	get_node("/root/YeastInventory").add_batch(b)
	PropTank.empty(_s)
	_msg.text = "%s is put by, enough for %.0f BBL of ale." % [b.yeast_name, b.pitchable_bbl_at(YeastPropModel.REF_OG, false)]
	_list_yeast()

static func _wash_needs() -> Dictionary:
	return {"caustic": CipSession.target_caustic_oz(PropTank.WASH_GAL, CipSession.CAUSTIC_PCT_AMBIENT), "sani": CipSession.target_sani_oz(PropTank.WASH_GAL)}

func _on_wash() -> void:
	var cs := get_node("/root/CipSupplies")
	var need := _wash_needs()
	cs.consume_caustic(need["caustic"])
	cs.consume_sani(need["sani"])
	get_node("/root/TimeManager").spend_minutes(PropTank.WASH_MIN)
	_s["dirty"] = false
	_msg.text = "It's clean."

func _refresh() -> void:
	var gal: float = _s["gal"]
	var has_yeast := PropTank.cells(_s) > 0.0
	_what.text = "%s, %d°F." % ["%.1f of %d gallons" % [gal, int(PropTank.CAPACITY)] if gal > 0.0 else "Empty", roundi(_s["temp"])]
	_yeast.visible = has_yeast
	_enough.visible = has_yeast
	_yeast.text = "%s, generation %d. %s billion cells, %d%% alive." % [_s["strain"], _s["gen"], _commas(int(PropTank.cells(_s))), roundi(PropTank.alive(_s) * 100.0)]
	_enough.text = "Enough for %.1f BBL of ale, or %.1f BBL of lager." % [PropTank.pitches(_s), PropTank.pitches(_s, true)]
	_bar.value = PropTank.grown(_s)
	var h := PropTank.hours_left(_s)
	_eta.text = "About %d hour%s to go." % [maxi(roundi(h), 1), "" if roundi(h) <= 1 else "s"] if h < 96.0 else "Not growing." if gal > 0.0 else ""
	var hint := PropTank.hint(_s)
	_hint.text = hint if hint != "" else "It's ready to use." if h == INF else "It's growing well."
	_hint.add_theme_color_override("font_color", NLStyle.PEACH if hint != "" else NLStyle.MINT)
	_temp.text = "Keep it at %d°F" % int(_s["set"])
	_air.text = "Stop the air" if _s["air"] else "Blow air in"
	var room := PropTank.room(_s)
	var reserve: float = get_node("/root/YeastPropagation").wort_reserve_gal
	_reserve.text = "%d gal from the wort reserve (%d gal)" % [int(POUR), int(reserve)]
	_reserve.disabled = reserve < 0.1 or room < 0.1
	var price := ceilf(minf(POUR, room) * PropTank.EXTRACT_PER_GAL)
	_extract.text = "%d gal from malt extract ($%d)" % [int(POUR), int(price)]
	_extract.disabled = room < 0.1 or not get_node("/root/EconomyManager").can_afford(price)
	_pitch.disabled = _sources.is_empty()
	_take.disabled = float(_s["live"]) < 1.0
	_dump.disabled = gal <= 0.0 and not has_yeast
	var need := _wash_needs()
	var cs := get_node("/root/CipSupplies")
	_wash.text = "Wash it (%d min)" % int(PropTank.WASH_MIN)
	_wash.disabled = not _s["dirty"] or not _dump.disabled or cs.caustic_oz < need["caustic"] or cs.sani_oz < need["sani"]
	_wash.tooltip_text = "Takes %d oz caustic and %d oz sanitizer. It has to be empty." % [ceili(need["caustic"]), ceili(need["sani"])]

static func _commas(n: int) -> String:
	var t := str(n)
	for i in range(t.length() - 3, 0, -3):
		t = t.insert(i, ",")
	return t

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	get_node("/root/MenuStack").pop()
	queue_free()
