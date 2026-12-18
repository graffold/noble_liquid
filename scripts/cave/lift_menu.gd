# lift_menu.gd — E at the cave's lift shaft (CaveState.LIFT_COL/LIFT_DEPTH, the
# same shaft on every floor). One lift per BAND: build it once you've reached
# that band on foot, then ride from Floor 1 straight to any floor of the band
# you've already stood on (and back up to Floor 1 from any landing).
# (user 12-02) The same shaft is the OG's old lift UP to the top floors: broken
# until Theo fixes it on the first cave trip, then upgradable (barrel cage →
# cart deck) so it carries barrels and a loaded wheelbarrow.
class_name LiftMenu
extends CanvasLayer

var ctrl: Node = null   # cave_dig_controller (does the actual ride)
var _body: VBoxContainer
var _msg: Label

func _cs():
	return get_node_or_null("/root/CaveState")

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
	panel.offset_left = -320; panel.offset_right = 320; panel.offset_top = -300; panel.offset_bottom = 300
	add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 7)
	scroll.add_child(v)
	v.add_child(_lbl("Mine Lift", 20, Color(0.9, 0.75, 0.45)))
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
	var cs = _cs()
	if cs == null:
		return
	var here: int = int(ctrl.current_floor()) if ctrl else cs.ENTRY_ROW
	_body.add_child(_lbl("You're on %s." % cs.floor_name(here), 13, Color(0.85, 0.82, 0.75)))
	# ── the OG's lift: Main Entrance Floor ↔ the top floors (user 12-02) ──
	_body.add_child(_lbl("The OG's lift — up to the top floors", 14, Color(0.95, 0.85, 0.55)))
	_body.add_child(_lbl(String(cs.OG_LIFT_TIER_TEXT.get(cs.og_lift_tier, "")), 12, Color(0.8, 0.8, 0.72)))
	if cs.og_lift_running():
		var up := GridContainer.new()
		up.columns = 3
		for row in [cs.ENTRY_ROW, cs.ENTRY_ROW - 1, cs.ENTRY_ROW - 2]:
			if row != here:
				up.add_child(_btn(cs.floor_name(row), _ride.bind(row)))
		_body.add_child(up)
		for tier in [2, 3]:
			if cs.og_lift_tier >= tier:
				continue
			var u: Dictionary = cs.OG_LIFT_UPGRADES[tier]
			var parts: Array = []
			for item in u["cost"]:
				parts.append("%d %s" % [int(u["cost"][item]), String(item).replace("_", " ")])
			var why: String = cs.og_lift_upgrade_block(tier)
			_body.add_child(_lbl("Theo's idea: " + String(u["why"]), 11, Color(0.75, 0.85, 0.7)))
			_body.add_child(_btn("Add the %s (%s)%s" % [String(u["name"]), ", ".join(parts), (" — " + why) if why != "" else ""],
					_upgrade.bind(tier), why != ""))
			break   # one idea at a time
	else:
		_body.add_child(_lbl("Rusted solid. You can climb the ladder beside it (Z / hold B). Somebody who fixes things might get it going.",
				12, Color(0.85, 0.7, 0.55)))
	if here < cs.ENTRY_ROW:
		return   # the band lifts are down the main shaft, from the Main Entrance Floor
	_body.add_child(_lbl("Band lifts — down the same shaft, stopping at the LANDINGS (Lower Level 5, 10, 15 …). One per band: build it once you've reached that band's first landing on foot.",
			12, Color(0.85, 0.82, 0.75)))
	if here != cs.ENTRY_ROW:
		_body.add_child(_btn("Ride up to the Main Entrance Floor", _ride.bind(cs.ENTRY_ROW)))
	var dests: Array = cs.lift_destinations()
	for band in range(1, cs.BANDS.size() + 1):
		_body.add_child(_lbl("Band %d — %s (%s)" % [band, cs.band_name(band), cs.band_range_text(band)],
				14, Color(0.95, 0.85, 0.55)))
		if cs.lift_built(band):
			var grid := GridContainer.new()
			grid.columns = 5
			var any := false
			for row in dests:
				if row == cs.ENTRY_ROW or cs.band_of_row(row) != band:
					continue
				any = true
				var b := _btn(cs.floor_name(row), _ride.bind(row), row == here)
				grid.add_child(b)
			if any:
				_body.add_child(grid)
			else:
				_body.add_child(_lbl("Lift built — it stops at this band's LANDINGS (every 5th floor) once you've reached them on foot.", 12, Color(0.75, 0.75, 0.7)))
		else:
			var why: String = cs.lift_block_reason(band)
			var cost: Dictionary = cs.lift_cost(band)
			var parts: Array = []
			for item in cost:
				parts.append("%d %s" % [int(cost[item]), String(item).replace("_", " ")])
			var txt := "Build this band's lift (%s)" % ", ".join(parts)
			if why != "":
				txt += " — " + why
			_body.add_child(_btn(txt, _build.bind(band), why != ""))

func _ride(row: int) -> void:
	if ctrl and ctrl.has_method("ride_lift"):
		_close()
		ctrl.ride_lift(row)

func _build(band: int) -> void:
	var cs = _cs()
	var why: String = cs.build_lift(band)
	if why != "":
		_msg.text = why
	else:
		_msg.text = "Band %d's lift is built." % band
		var tm = get_node_or_null("/root/TimeManager")
		if tm and tm.has_method("spend_minutes"):
			tm.spend_minutes(180.0)
	_refresh()

func _upgrade(tier: int) -> void:
	var cs = _cs()
	var why: String = cs.upgrade_og_lift(tier)
	if why != "":
		_msg.text = why
	else:
		_msg.text = "The %s is on — the OG's lift carries more now." % String(cs.OG_LIFT_UPGRADES[tier]["name"]).to_lower()
		var tm = get_node_or_null("/root/TimeManager")
		if tm and tm.has_method("spend_minutes"):
			tm.spend_minutes(float(cs.OG_LIFT_UPGRADES[tier]["minutes"]))
	_refresh()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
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
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	return b
