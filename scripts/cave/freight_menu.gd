# freight_menu.gd — the menu for the cave's Band 3 cold storage (CaveFreight):
#   mode "freight" (cave mouth): build the Freight Lift; with the forklift on it,
#     send the pallet on the forks down to a Band 3 gallery, or bring one up.
#   mode "bridge" (outside): upgrade the old wooden bridge with Manganese Steel.
class_name FreightMenu
extends CanvasLayer

var mode: String = "freight"
var _body: VBoxContainer
var _msg: Label

func _cf():
	return get_node_or_null("/root/CaveFreight")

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
	panel.offset_left = -330; panel.offset_right = 330; panel.offset_top = -300; panel.offset_bottom = 300
	add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 7)
	scroll.add_child(v)
	v.add_child(_lbl("Steel Bridge" if mode == "bridge" else ("Cave Elevator — Band 3 cold storage" if mode == "elevator" else "Freight Lift — Band 3 cold storage"), 20, Color(0.9, 0.75, 0.45)))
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
	var cf = _cf()
	if cf == null:
		return
	if mode == "elevator":
		_elevator(cf)
	elif mode == "bridge":
		_bridge(cf)
	else:
		_freight(cf)

func _bridge(cf) -> void:
	if cf.bridge_upgraded:
		_body.add_child(_lbl("Riveted Manganese Steel — a forklift can drive across to the cave now. Drive it out of the brewery's front door with a pallet on the forks.",
				13, Color(0.85, 0.82, 0.75)))
		return
	_body.add_child(_lbl("The old wooden bridge creaks under a person — it'd never take a loaded forklift. Rebuild it in Manganese Steel (Manganese Ore is only found in the cave's Flooded Galleries, Band 3), and you can drive pallets to the cave for cold storage.",
			13, Color(0.85, 0.82, 0.75)))
	var why: String = cf.cost_missing(cf.BRIDGE_COST)
	var txt := "Upgrade the bridge (%s — a full day of work)" % cf.cost_text(cf.BRIDGE_COST)
	if why != "":
		txt += " — " + why
	_body.add_child(_btn(txt, _do_bridge, why != ""))

func _freight(cf) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if not cf.freight_lift_built:
		_body.add_child(_lbl("A wide cage on cables, big enough for a loaded pallet. It drops pallets straight into the cold galleries you clear in the Flooded Galleries (Band 3) — no cooling units, kegs keep, cases age at half speed.",
				13, Color(0.85, 0.82, 0.75)))
		var why: String = cf.cost_missing(cf.FREIGHT_COST)
		var txt := "Build the Freight Lift (%s)" % cf.cost_text(cf.FREIGHT_COST)
		if why != "":
			txt += " — " + why
		_body.add_child(_btn(txt, _do_build, why != ""))
		return
	var rows: Array = cf.gallery_rows()
	if rows.is_empty():
		_body.add_child(_lbl("No cold galleries yet: break into the Flooded Galleries (Band 3, Lower Levels 20-29) and clear squares there — every cleared square is a bay for %d stacked pallets." % cf.PER_BAY,
				13, Color(0.85, 0.82, 0.75)))
	var at_lift: bool = cf.forklift_at_lift
	if not cf.carried.is_empty():
		_body.add_child(_lbl("On the forks: %s" % String(cf.carried.get("label", cf.payload_label(cf.carried))), 14, Color(0.95, 0.9, 0.7)))
		if not at_lift:
			_body.add_child(_lbl("Drive the forklift onto the Freight Lift to send it down.", 12, Color(0.8, 0.8, 0.75)))
		for row in rows:
			var free: int = cf.free_slots(row)
			_body.add_child(_btn("Send down to %s  (%d of %d spaces free)" % [cs.floor_name(row), maxi(free, 0), cf.capacity(row)],
				_do_send.bind(row), not at_lift or free <= 0))
	# what's stored
	var any := false
	for row in rows:
		var list: Array = cf.stored_on(row)
		_body.add_child(_lbl("%s — %d of %d spaces used (%d cleared squares)" % [cs.floor_name(row), list.size(), cf.capacity(row), cf.bay_cells(row).size()],
				14, Color(0.95, 0.85, 0.55)))
		for i in list.size():
			any = true
			var can: bool = at_lift and cf.carried.is_empty()
			_body.add_child(_btn("Bring up: %s" % String(list[i].get("label", cf.payload_label(list[i]))), _do_bring.bind(row, i), not can))
	if any and not at_lift:
		_body.add_child(_lbl("Drive the forklift onto the lift (empty forks) to bring a pallet up.", 12, Color(0.8, 0.8, 0.75)))

## (12-02) The cooler's cave elevator — straight down to Band 3.
func _elevator(cf) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if not cf.elevator_built:
		_body.add_child(_lbl("The Flooded Galleries (Band 3) run under the whole farm — under this cooler too. Sink a shaft here with a Manganese Steel cage and the forklift can send pallets straight down to the cold galleries, no drive over the bridge.",
				13, Color(0.85, 0.82, 0.75)))
		var why: String = cf.elevator_block_reason()
		var txt := "Build the cave elevator (%s)" % cf.cost_text(cf.ELEVATOR_COST)
		if why != "":
			txt += " — " + why
		_body.add_child(_btn(txt, _do_build_elevator, why != ""))
		return
	var rows: Array = cf.gallery_rows()
	if rows.is_empty():
		_body.add_child(_lbl("No cold galleries yet: clear squares on the Band 3 floors you've reached — every cleared square is a bay for %d stacked pallets." % cf.PER_BAY,
				13, Color(0.85, 0.82, 0.75)))
	var at: bool = cf.forklift_at_elevator
	var fl = cf.get("_forklift")
	var pal = fl.get("carried_pallet") if fl and is_instance_valid(fl) else null
	if not at:
		_body.add_child(_lbl("Drive the forklift onto the elevator to send a pallet down or bring one up.", 12, Color(0.8, 0.8, 0.75)))
	if pal != null and is_instance_valid(pal):
		_body.add_child(_lbl("On the forks: %s" % cf.payload_label(cf._pack(pal)), 14, Color(0.95, 0.9, 0.7)))
		for row in rows:
			var free: int = cf.free_slots(row)
			_body.add_child(_btn("Send down to %s  (%d of %d spaces free)" % [cs.floor_name(row), maxi(free, 0), cf.capacity(row)],
				_do_esend.bind(row), not at or free <= 0))
	for row in rows:
		var list: Array = cf.stored_on(row)
		_body.add_child(_lbl("%s — %d of %d spaces used" % [cs.floor_name(row), list.size(), cf.capacity(row)], 14, Color(0.95, 0.85, 0.55)))
		for i in list.size():
			_body.add_child(_btn("Bring up: %s" % String(list[i].get("label", cf.payload_label(list[i]))), _do_ebring.bind(row, i),
					not at or (pal != null and is_instance_valid(pal))))

func _do_build_elevator() -> void:
	var e: String = _cf().build_elevator()
	_msg.text = e if e != "" else "The cave elevator is in — pallets can go straight down to Band 3 from the cooler."
	_refresh()

func _do_esend(row: int) -> void:
	var e: String = _cf().elevator_send(row)
	var cs = get_node_or_null("/root/CaveState")
	_msg.text = e if e != "" else "Sent down to %s." % cs.floor_name(row)
	_refresh()

func _do_ebring(row: int, i: int) -> void:
	var e: String = _cf().elevator_bring(row, i)
	_msg.text = e if e != "" else "It's coming up onto the forks."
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

func _do_bridge() -> void:
	var e: String = _cf().upgrade_bridge()
	_msg.text = e if e != "" else "Done — a steel bridge. Forklifts can cross now."
	_refresh()

func _do_build() -> void:
	var e: String = _cf().build_freight_lift()
	_msg.text = e if e != "" else "The Freight Lift is built."
	_refresh()

func _do_send(row: int) -> void:
	var e: String = _cf().send_down(row)
	var cs = get_node_or_null("/root/CaveState")
	_msg.text = e if e != "" else "Sent down to %s." % cs.floor_name(row)
	_refresh()

func _do_bring(row: int, i: int) -> void:
	var e: String = _cf().bring_up(row, i)
	_msg.text = e if e != "" else "It's on the forks — drive it back to the brewery."
	_refresh()
