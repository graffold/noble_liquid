# cellar_menu.gd — T in the cave: the cellar at the cell you're standing in
# (CaveCellarState). Shows how this spot ages (steady ↔ wild swings, draft,
# damp/dry, pocket size); rack a barrel of a spirit; pull the nail to sample;
# wipe mold; empty a barrel into "Barrel-aged …" jars; build a chimney up to the
# surface; build / open / shut a draft door on an opening.
class_name CellarMenu
extends CanvasLayer

var cell: Vector3i = Vector3i.ZERO
var _body: VBoxContainer
var _pick := {}                  # the empty barrel chosen to fill (CaveAging.barrel_choices)
var _msg: Label

func _cc():
	return get_node_or_null("/root/CaveCellarState")

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -300; panel.offset_right = 300; panel.offset_top = -320; panel.offset_bottom = 320
	add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 7)
	scroll.add_child(v)
	v.add_child(_lbl("Cave cellar", 20, Color(0.9, 0.75, 0.45)))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	v.add_child(_body)
	_msg = _lbl("", 12, Color(1.0, 0.7, 0.45))
	v.add_child(_msg)
	v.add_child(_btn("Close", _close))
	_refresh()

func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	_yeast_section()
	var cc = _cc()
	var cond: Dictionary = cc.conditions(cell)
	var hum: String = str(cond.humidity)
	var hum_txt := {"damp": "damp (proof drifts down, little lost — but mold grows)",
			"dry": "dry (proof creeps up, the angels take more)", "normal": "neither damp nor dry"}
	_body.add_child(_lbl("This spot: %s%s — %s. Pocket: %d open cells round here." % [
			cond.word, " · in a DRAFT" if bool(cond.draft) else "", hum_txt.get(hum, hum), int(cond.pocket)],
			13, Color(0.85, 0.82, 0.75)))
	# barrels on this rack
	var rack: Array = cc.rack(cell)
	_body.add_child(_lbl("Rack: %d of %d spaces used  (a 5-gal cask takes 1, a 15-gal 2, a 53-gal barrel all 4)" % [cc.slots_used(cell), CaveAging.RACK_SLOTS],
			11, Color(0.7, 0.68, 0.6)))
	for i in rack.size():
		var st: Dictionary = cc.barrel_state(cell, i)
		var idx := i
		var size: int = int(st.size_gal)
		var cap: int = CaveAging.capacity_quarts(size)
		var in_q: int = int((rack[i] as Dictionary).jars)
		var part := "" if float(st.fill) >= 0.99 else " · part-full"
		_body.add_child(_lbl("%d. %s · %s %d★ · %d of %d qt (%.1f gal)%s · %d days · oak %d%%%s%s" % [i + 1, CaveAging.size_name(size),
				Moonshine.style_name(str(st.style)), int(st.star), in_q, cap, float(in_q) * Moonshine.QUART_GAL,
				part + (" · %d qt drawn off" % int(rack[i].drawn) if rack[i].has("drawn") else ""),
				int(st.days), int(round(float(st.extraction) * 100.0)), " · HARSH" if bool(st.harsh) else "", (" · musty" if bool(st.musty) else "") + (" · barrel %s" % BarrelWood.text(st.wood) if BarrelWood.fills(st.wood) > 0 else "")],
				13, Color(0.9, 0.8, 0.6)))
		_body.add_child(_lbl("    Angels' share so far: %d%% (%d qt, %.1f gal) · now ~%.1f%% a month here  →  %d qt left to bottle" % [
				int(round(float(st.angels) * 100.0)), int(st.angel_jars), float(st.angel_jars) * Moonshine.QUART_GAL,
				float(st.angels_per_30) * 100.0, int(st.jars_left)], 11, Color(0.75, 0.78, 0.88)))
		var row := HBoxContainer.new()
		row.add_child(_btn("Pull the nail (sample)", func():
			var s: Dictionary = cc.sample(cell, idx)
			_msg.text = "Oak %d%% · %.0f proof · %d%% gone to the angels · %d quarts if you empty it now%s" % [
					int(round(float(s.extraction) * 100.0)), float(s.proof), int(round(float(s.angels) * 100.0)), int(s.jars_left),
					" · tastes like plank — too much swing" if bool(s.harsh) else ""]
			_refresh()))
		row.add_child(_btn("Empty into glass", func():
			var r: Dictionary = cc.empty_barrel(cell, idx)
			_msg.text = "%d quarts (%.1f gal) of %s %d★." % [int(r.jars), float(r.jars) * Moonshine.QUART_GAL, Moonshine.style_name(str(r.style)), int(r.star)]
			_refresh()))
		_body.add_child(row)
	_beer_section(cc)
	if not rack.is_empty() or cc.beer_racks.has(CaveAging.key(cell)):
		_body.add_child(_btn("Wipe the barrel heads (mold) · 10 min", func(): _do(cc.wipe(cell), "Wiped clean.")))
	_body.add_child(_btn("Blending Vat: blend barrels and jars" if cc.has_vat() else "Blending Vat: build one to blend barrels and jars", _open_vat))
	# rack a new barrel — per spirit + barrel size you've got; stars blend (user 11-27/30)
	if cc.slots_free(cell) > 0:
		var ms = get_node_or_null("/root/MoonshineState")
		var any := false
		var seen := {}
		var have_barrel := _barrel_picker(cc)
		if ms and have_barrel:
			var size2: int = int(_pick.size_gal)
			var used: int = int(_pick.used)
			for e in ms.jar_entries():
				var style: String = str(e.style)
				if seen.has(style) or not CaveAging.ageable(style):
					continue
				seen[style] = true
				var have: int = cc.jars_of_style(style)
				if have < CaveAging.min_fill_quarts(size2):
					continue
				any = true
				var plan: Dictionary = cc.fill_plan(style, -1, -1, size2)
				var lots := ", ".join(PackedStringArray((plan.take as Array).map(func(t): return "%d×%d★" % [int(t[1]), int(t[0])])))
				var full: bool = int(plan.n) >= int(plan.capacity)
				var out: String = CaveAging.aged_style(style, _pick.wood)
				var t := "Fill it with %s — %d qt (%.1f gal: %s → %d★)%s%s" % [
						Moonshine.style_name(style), int(plan.n), float(plan.n) * Moonshine.QUART_GAL, lots, int(plan.star),
						"" if full else " · PART-FULL: angels take more",
						"" if out == style else " · comes out as %s: bourbon needs a new barrel" % Moonshine.style_name(out).to_lower()]
				var why: String = cc.fill_block_reason(cell, style, -1, -1, size2, used)
				_body.add_child(_btn(t, _fill.bind(style, size2, used), why != ""))
				if why != "":
					_body.add_child(_lbl(why, 11, Color(0.85, 0.65, 0.45)))
		if not any:
			var need := "You need a barrel: a 5-gal small cask, a 15-gal quarter barrel or a 53-gal barrel (wood bench)." if not have_barrel \
					else "Not enough of one spirit to fill this barrel (a barrel needs at least a quarter full, 5 quarts minimum)."
			_body.add_child(_lbl("%s  Anything off the still ages except vodka and gin. Charring a new one takes 1–2 charred wood." % need, 11, Color(0.72, 0.7, 0.62)))
	if not CaveAging.is_pantry_cell(cell):   # the OG's pantry: no chimneys or draft doors — air comes in by the hatch
		_chimney_and_door_rows(cc)
	var m2 = get_node_or_null("/root/MenuStack")
	if m2 and m2.has_method("focus_first_control"):
		m2.focus_first_control(_body)
	_scroll_top.call_deferred()

## Your empty barrels, new and used. The chosen one is what the fill buttons below it fill.
func _barrel_picker(cc) -> bool:
	var choices: Array = cc.barrel_choices()
	if choices.is_empty():
		return false
	var still := choices.filter(func(o): return not _pick.is_empty() and int(o.size_gal) == int(_pick.size_gal) and BarrelWood.same(o.wood, _pick.wood))
	_pick = still[0] if not still.is_empty() else choices[0]
	_body.add_child(_lbl("Pick an empty barrel to fill:", 12, Color(0.85, 0.82, 0.75)))
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	for o in choices:
		var on: bool = o == _pick
		var b := _btn("%s%s, %s ×%d" % ["✓ " if on else "", CaveAging.size_name(int(o.size_gal)), BarrelWood.text(o.wood), int(o.n)], func():
			_pick = o
			_refresh())
		b.autowrap_mode = TextServer.AUTOWRAP_OFF
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		row.add_child(b)
	_body.add_child(row)
	if BarrelWood.fills(_pick.wood) > 0:
		_body.add_child(_lbl("Used: oak comes %d%% as fast, no charring, and some of the %s comes through. Barrels that held a spirit are good for a stout." % [
				roundi(BarrelWood.oak_speed(_pick.wood) * 100.0), str(_pick.wood.held)], 11, Color(0.72, 0.7, 0.62)))
	return true

## Stout in the barrel (BeerBarrels): the one on this rack, and the ones waiting by the door.
func _beer_section(cc) -> void:
	for b in cc.beer_racks.get(CaveAging.key(cell), []):
		var st: Dictionary = BeerBarrels.now(cc, b, cell)
		_body.add_child(_lbl("Stout, " + BeerBarrels.line(st), 13, Color(0.9, 0.8, 0.6)))
		var row := HBoxContainer.new()
		row.add_child(_btn("Pull the nail (sample)", func():
			cc._spend(5.0)
			_msg.text = "The stout: %s." % BeerBarrels.taste(BeerBarrels.now(cc, b, cell))
			_refresh()))
		row.add_child(_btn("Take it down to the cellar door", func():
			_do(BeerBarrels.take_down(cc, cell), "It's by the cellar door. Pour it into an empty bright tank, or rack it somewhere else.")))
		_body.add_child(row)
	if cc.beer_waiting.is_empty():
		return
	var why := BeerBarrels.rack_block_reason(cc, cell)
	_body.add_child(_lbl("By the cellar door: %d barrel%s of stout.%s" % [cc.beer_waiting.size(), "" if cc.beer_waiting.size() == 1 else "s", " " + why if why != "" else ""],
			12, Color(0.85, 0.82, 0.75)))
	if why != "":
		return
	for w in BeerBarrels.waiting_rows(cc):
		_body.add_child(_btn(w.text, func(): _do(BeerBarrels.rack_it(cc, cell, w.i), "Racked. Come back in a few months.")))

func _chimney_and_door_rows(cc) -> void:
	# chimney
	var ck: String = CaveAging.key(cell)
	if cc.chimneys.has(ck):
		var shut: bool = not cc.is_open("chimney:" + ck)
		_body.add_child(_lbl("A chimney runs up from here to the forest floor%s." % (" — spotted near a trail!" if cc.chimney_spotted(ck) else ""), 12,
				Color(1.0, 0.6, 0.45) if cc.chimney_spotted(ck) else Color(0.75, 0.75, 0.7)))
		if cc.has_door("chimney:" + ck):
			_body.add_child(_btn("Open the damper" if shut else "Shut the damper", func(): cc.set_door("chimney:" + ck, not shut); _refresh()))
		else:
			_body.add_child(_btn("Fit a damper (%d oak)" % CaveAging.DOOR_OAK, func(): _do(cc.build_door("chimney:" + ck), "Damper fitted (shut).")))
		_body.add_child(_btn("Take the chimney out", func(): cc.remove_chimney(cell); _refresh()))
	else:
		var why2: String = cc.chimney_block_reason(cell)
		_body.add_child(_btn("Build a chimney to the surface (%d ft of pipe · 2 h) — air circulates; its cap can be spotted near trails" % cc.chimney_cost(cell),
				func(): _do(cc.build_chimney(cell), "Chimney built — feel that draft?"), why2 != ""))
	# door on an opening
	var op: String = cc.opening_at(cell)
	if op != "" and not op.begins_with("chimney:"):
		var nm := "the entrance" if op == "entrance" else "the back exit"
		if cc.has_door(op):
			var shut2: bool = not cc.is_open(op)
			_body.add_child(_btn("Open the draft door on %s" % nm if shut2 else "Shut the draft door on %s" % nm, func(): cc.set_door(op, not shut2); _refresh()))
		else:
			_body.add_child(_btn("Hang a draft door on %s (%d oak)" % [nm, CaveAging.DOOR_OAK], func(): _do(cc.build_door(op), "Door hung (shut) — the draft stops.")))

## Keep the title + this spot's conditions in view (focus would scroll past them).
func _scroll_top() -> void:
	var s := find_child("Scroll", true, false) as ScrollContainer
	if s:
		s.scroll_vertical = 0

func _do(err: String, ok_text: String) -> void:
	_msg.text = err if err != "" else ok_text
	_refresh()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("track_menu"):
		get_viewport().set_input_as_handled()
		_close()

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _btn(t: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 30)
	b.disabled = disabled
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # side-by-side buttons share the row instead of wrapping to nothing
	b.pressed.connect(cb)
	return b

func _fill(style: String, size: int, used: int) -> void:
	_do(_cc().fill_barrel(cell, style, -1, -1, size, used), "Filled and racked." if used >= 0 else "Charred, filled and racked.")

# ─── Wild yeast here (cave seasons, CaveSeasons) ─────────────────────────────
## Standing in a Wild Yeast Cavern: how the walls look today, set out a settle
## plate (it develops over 2-3 days), and the Cave Log.
func _yeast_section() -> void:
	var cs = get_node_or_null("/root/CaveState")
	var sea = get_node_or_null("/root/CaveSeasons")
	var inv = get_node_or_null("/root/CraftingInventory")
	if cs == null or sea == null:
		return
	var cid: int = cs.cavern_id_at(cell.x, cell.y, cell.z)
	if cid >= 0:
		var c: Dictionary = cs._cavern_defs()[cid]
		var note := String(c.note_key).replace("_", " ")
		var act: float = sea.activity(cid, sea._today())
		_body.add_child(_lbl("Wild Yeast Cavern — %s. The bloom on the walls looks %s today." % [note, sea.activity_word(act).to_lower()],
				14, Color(0.8, 0.95, 0.6)))
		_body.add_child(_lbl("That's only a rough look — a settle plate gives a real count (it develops over 2-3 days). 30 minutes is ideal; past an hour the agar dries and reads low.",
				11, Color(0.7, 0.7, 0.65)))
		for kind in sea.PLATE_KINDS:
			var have: int = int(inv.get_count(String(kind))) if inv else 0
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 4)
			for mins in [15, 30, 60, 120]:
				row.add_child(_btn("%s · %d min" % ["Lin's plate" if kind == "lcsm_plate" else "Plain plate", mins],
						_set_plate.bind(cid, String(kind), float(mins)), have <= 0))
			_body.add_child(_lbl("%s — you have %d" % [String(sea.PLATE_KINDS[kind].name), have], 11, Color(0.8, 0.78, 0.7)))
			_body.add_child(row)
	var waiting := 0
	var ready := 0
	for p in sea.plates:
		if bool(p.read):
			continue
		if sea.plate_ready(p):
			ready += 1
		else:
			waiting += 1
	_body.add_child(_btn("Cave Log (%d plates ready to read, %d developing)" % [ready, waiting], _open_log))

func _set_plate(cid: int, kind: String, mins: float) -> void:
	var sea = get_node_or_null("/root/CaveSeasons")
	_do(sea.set_plate(cid, kind, mins), "Plate set out for %d min and sealed — it'll be ready to read in %d days." % [int(mins), int(sea.PLATE_KINDS[kind].develop)])

func _open_vat() -> void:
	var m := VatMenu.new()
	m.name = "VatMenu"
	m.tree_exited.connect(func():
		if is_inside_tree():
			_refresh())
	get_tree().current_scene.add_child(m)

func _open_log() -> void:
	var m := CaveLogMenu.new()
	m.name = "CaveLogMenu"
	get_tree().current_scene.add_child(m)
