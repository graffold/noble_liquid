# release_recap.gd — the card shown when a bottle release ends: how it went, and what
# it did to the hype for the next one. Built from TaproomEventsState.last_release.
extends CanvasLayer
class_name ReleaseRecap

const NLS := preload("res://scripts/ui/nl_style.gd")
const GOOD := Color(0.62, 0.88, 0.58)
const BAD := Color(0.96, 0.62, 0.50)

static func open(host: Node, st: Dictionary) -> ReleaseRecap:
	var r := ReleaseRecap.new()
	r.name = "ReleaseRecap"
	r.layer = 96
	r.process_mode = Node.PROCESS_MODE_ALWAYS      # the menu stack pauses the game
	host.add_child(r)
	r._build(st)
	var ms = r.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	return r

func close() -> void:
	if is_queued_for_deletion():
		return
	queue_free()

func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

func _build(st: Dictionary) -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.6)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(mid)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 0)
	mid.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)

	var title := Label.new()
	title.text = "SOLD OUT!" if bool(st.get("sold_out", false)) else "Bottle release over"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(title, NLS.hand_font(), 30)
	box.add_child(title)
	_text(box, str(st.get("beer", "")), 15).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(HSeparator.new())

	_row(box, "%s sold" % _cap(str(st.get("units", "bottles"))), "%d" % int(st.get("sold", 0)))
	_row(box, "Money made", "$%.0f" % float(st.get("revenue", 0.0)))
	if int(st.get("line_pints", 0)) > 0:
		_row(box, "Pints sold in line", "%d ($%.0f)" % [int(st["line_pints"]), float(st.get("line_money", 0.0))])
	if bool(st.get("sold_out", false)):
		_row(box, "Sold out in", ReleaseHype.clock(float(st.get("took", 0.0))))
	if int(st.get("buyers", 0)) > 0:
		_row(box, "Average wait", ReleaseHype.clock(ReleaseHype.average_wait(st)))
	var best := ReleaseHype.best_part(st)
	_row(box, "Best part of the line", "%s (%d liked it)" % [best[0], best[1]] if not best.is_empty() else "nothing to see yet")
	if int(st.get("to_taproom", 0)) > 0:
		_row(box, "Had a pint instead", "%d" % int(st["to_taproom"]))
	box.add_child(HSeparator.new())

	_text(box, "What people are saying", 15, Color(0.95, 0.86, 0.60))
	for r in st.get("reasons", []):
		_row(box, str(r[1]), "%+d" % int(r[0]), GOOD if int(r[0]) > 0 else BAD)
	if (st.get("reasons", []) as Array).is_empty():
		_text(box, "Not much. Hardly anyone noticed.", 14)
	var was := float(st.get("hype_before", 0.0))
	var now := float(st.get("hype_after", 0.0))
	_row(box, "Release hype", "%d → %d" % [roundi(was), roundi(now)], GOOD if now > was else (BAD if now < was else Color.WHITE))
	var bar := ProgressBar.new()
	bar.value = now
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	box.add_child(bar)
	_text(box, ReleaseHype.word(now) + ".", 14).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(HSeparator.new())
	_text(box, "Next time: " + ReleaseHype.tip(st), 14)

	var ok := Button.new()
	ok.text = "Cheers!"
	ok.custom_minimum_size = Vector2(0, 40)
	ok.pressed.connect(close)
	box.add_child(ok)
	ok.grab_focus.call_deferred()

func _cap(s: String) -> String:
	return s.left(1).to_upper() + s.substr(1)

func _text(box: Node, t: String, size: int, c: Color = Color(0.93, 0.93, 0.90)) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	box.add_child(l)
	return l

func _row(box: Node, left: String, right: String, c: Color = Color(0.93, 0.93, 0.90)) -> void:
	var row := HBoxContainer.new()
	box.add_child(row)
	var a := _text(row, left, 14)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := _text(row, right, 14, c)
	b.autowrap_mode = TextServer.AUTOWRAP_OFF
