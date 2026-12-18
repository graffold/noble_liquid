extends SceneTree
# On-screen keyboard: keys show lower case with SHIFT off, X = backspace,
# B = space. Hop dropdowns: a heading per family, A–Z inside, every hop once,
# family tint, and the recipe page / Order Hops still read the right hop.
var fails := 0

func _frames(n: int) -> void:
	for i in n: await process_frame
func _press(b: int) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = true
	Input.parse_input_event(e); await _frames(1)
	var u := InputEventJoypadButton.new(); u.button_index = b; u.pressed = false
	Input.parse_input_event(u); await _frames(1)
func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1

func _init() -> void:
	await process_frame
	root.get_node("/root/PadUI").using_pad = true
	var s := Node.new(); root.add_child(s); current_scene = s

	print("=== keyboard")
	var vk := VirtualKeyboard.open(s, "", "Beer name")
	await _frames(3)
	var q: Button = vk._letter_keys[0]
	_ok("SHIFT on: keys show capitals ('%s')" % q.text, q.text == "Q")
	vk._toggle_caps()
	_ok("SHIFT off: keys show lower case ('%s')" % q.text, q.text == "q")
	q.pressed.emit()
	_ok("lower-case key types lower case ('%s')" % vk._buffer, vk._buffer == "q")
	await _press(JOY_BUTTON_B)
	_ok("B types a space ('%s')" % vk._buffer, vk._buffer == "q ")
	await _press(JOY_BUTTON_X)
	await _press(JOY_BUTTON_X)
	_ok("X backspaces ('%s')" % vk._buffer, vk._buffer == "")
	_ok("B didn't close the keyboard", is_instance_valid(vk) and not vk.is_queued_for_deletion())
	vk.queue_free(); await _frames(2)

	print("=== hop dropdown")
	var dd := OptionButton.new()
	s.add_child(dd)
	HopDatabase.fill_dropdown(dd)
	var heads := []
	var names := []
	var sorted_ok := true
	var prev := ""
	var fam_ok := true
	var cur_head := ""
	for i in dd.item_count:
		if dd.is_item_separator(i):
			cur_head = dd.get_item_text(i)
			heads.append(cur_head)
			prev = ""
			continue
		var t := dd.get_item_text(i)
		var h = dd.get_item_metadata(i)
		names.append(t)
		if prev != "" and prev.naturalnocasecmp_to(t) > 0: sorted_ok = false
		if not cur_head.contains(h.family): fam_ok = false
		prev = t
	print("     headings: ", heads)
	_ok("a heading per family (%d)" % heads.size(), heads.size() == HopDatabase.FAMILIES.size())
	_ok("every hop listed once (%d of %d)" % [names.size(), HopDatabase.all_hops().size()], names.size() == HopDatabase.all_hops().size())
	_ok("A–Z inside each family", sorted_ok)
	_ok("each hop sits under its own family's heading", fam_ok)
	_ok("Saaz is a Noble hop", HopDatabase.get_hop_by_display("Saaz").family == "Noble")
	_ok("first selection is a hop, not a heading", dd.selected >= 0 and not dd.is_item_separator(dd.selected))
	_ok("rows have a family colour swatch", dd.get_item_icon(dd.selected) != null)

	print("=== recipe page reads the grouped list")
	var rc = load("res://scenes/recipe_creation.tscn").instantiate()
	s.add_child(rc)
	await _frames(4)
	rc._start_easy_mode()
	await _frames(4)
	if rc.has_method("_add_easy_dry_hop_row"): rc._add_easy_dry_hop_row()
	await _frames(2)
	var hop_dds: Array = rc.find_children("*", "OptionButton", true, false).filter(func(o):
		for i in o.item_count:
			if o.get_item_metadata(i) is HopDatabase.Hop: return true
		return false)
	_ok("recipe page hop dropdowns are grouped (%d found)" % hop_dds.size(), not hop_dds.is_empty())
	if not hop_dds.is_empty():
		var o: OptionButton = hop_dds[0]
		for i in o.item_count:
			if o.get_item_text(i) == "Saaz": o.select(i)
		_ok("picking Saaz reads back as Saaz", o.get_item_text(o.selected) == "Saaz")

	print("=== computer Order Hops")
	var cm = load("res://scenes/computer_menu.tscn").instantiate()
	s.add_child(cm)
	await _frames(4)
	var order: OptionButton = null
	for o in cm.find_children("*", "OptionButton", true, false):
		if o.item_count > 0 and o.get_item_text(maxi(o.selected, 0)).contains("/lb"): order = o
	_ok("Order Hops dropdown found", order != null)
	if order != null:
		var target := -1
		for i in order.item_count:
			if not order.is_item_separator(i) and order.get_item_text(i).begins_with("Cascade"): target = i
		if target >= 0:
			order.select(target); order.item_selected.emit(target)
			_ok("choosing Cascade orders cascade_oz (%s)" % cm._hop_var_sel, cm._hop_var_sel == "cascade_oz")
		_ok("Order Hops has family headings", range(order.item_count).any(func(i): return order.is_item_separator(i)))
	print("=== keyboard + hop lists: %d fail(s)" % fails)
	quit(fails)
