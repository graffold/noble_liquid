# fest_morning_ui.gd — start-of-day Fest/Cup modal and cross-area beer picker.
class_name FestMorningUI
extends CanvasLayer

const COL_HEAD := Color(1.0, 0.85, 0.45)
const COL_DIM := Color(0.72, 0.70, 0.64)
const COL_GOOD := Color(0.55, 0.9, 0.55)

var mode := "prompt"   # prompt / picker
var _picked: Dictionary = {}   # brand -> beer dict
var _going := true              # false = send the beer, stay at the brewery

var _panel: PanelContainer
var _head: Label
var _body: VBoxContainer

func _fm():
	return get_node_or_null("/root/FestMorning")

func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(640, 0)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_panel.add_child(box)
	_head = Label.new()
	_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_head.add_theme_font_size_override("font_size", 24)
	_head.add_theme_color_override("font_color", COL_HEAD)
	box.add_child(_head)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(600, 360)
	box.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)

func open_mode(m: String) -> void:
	mode = m
	refresh()
	_recenter.call_deferred()

func refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	var fm = _fm()
	var ev: Dictionary = fm.todays_event() if fm else {}
	if mode == "picker":
		_build_picker(ev)
	else:
		_build_prompt(ev)
	_recenter.call_deferred()
	_focus_first.call_deferred()

func _build_prompt(ev: Dictionary) -> void:
	var kind := str(ev.get("kind", "FEST"))
	var nm := str(ev.get("name", "Competition"))
	_head.text = "🏆 %s is today" % nm
	if str(ev.get("host", "")) == "player" and kind == "FEST":
		_text("It's your turn to host! Pick a spot, choose a beer to pour, and open the gate.", COL_DIM)
	else:
		_text("The %s is on. You can go and enter a beer, or send the beer and stay home to brew." % kind.to_lower(), COL_DIM)
	if str(ev.get("host", "")) != "":
		var host := str(ev["host"])
		_text("Held at %s." % ("your brewery" if host == "player" else host), COL_HEAD)
		var ft = get_node_or_null("/root/FlagshipTracker")
		if host == "player" and kind == "FEST" and ft:
			_text("💰 You're the host! Expect about %s in tickets, food and beer tonight." % ft.dollars(ft.hosting_income()), COL_HEAD)
	if kind == "FEST" and str(ev.get("host", "")) == "player":
		_build_spots()
	var go_label := "Go to Fest" if kind == "FEST" else "Enter Cup"
	_btn(go_label, func():
		var fm = _fm()
		if fm:
			fm.begin_entry())
	if kind == "FEST" and str(ev.get("host", "")) != "player":
		_btn("Send beer, stay at the brewery", func():
			_going = false
			open_mode("picker"))
	_btn("Skip it this year" if kind == "FEST" else "Stay at brewery", func():
		var fm = _fm()
		if fm:
			fm.skip())

## You're hosting: which of your places, and where in it?
func _build_spots() -> void:
	var fd = get_node_or_null("/root/FestDay")
	if fd == null or fd.set_up_today():
		return
	_text("Where will you hold it?", COL_HEAD)
	var now: String = fd.hosting_spot().get("id", "")
	for s in FestVenues.spots():
		_btn("%s  %s\n      %s" % ["◉" if s["id"] == now else "○", s["title"], s["note"]], func():
			fd.choose_spot(s["id"])
			refresh(), not s["ok"])

func _build_picker(ev: Dictionary) -> void:
	var kind := str(ev.get("kind", "FEST"))
	var nm := str(ev.get("name", "Competition"))
	_head.text = ("Bring beer — %s" if _going else "Send beer — %s") % nm
	_text("Everything you have in stock. Each beer you enter uses up one case (or the same from a keg or tank).", COL_DIM)
	var styles: Array = []
	var event = ev.get("event", null)
	if event != null and event.get("styles") != null:
		styles = event.styles
	if not styles.is_empty():
		_text("Crowned styles: %s" % ", ".join(CupsFestsDatabase.style_labels(nm, styles)), COL_HEAD)
	var fm = _fm()
	# FestInventory lists beers stored outside the current room too.
	var beers: Array = fm.available_beers() if fm else []
	if beers.is_empty():
		_text("No stored beer found. You can still go and watch.", COL_DIM)
	var cap := 6 if kind == "CUP" else maxi(1, styles.size())
	_text("Select up to %d beer%s to enter." % [cap, "" if cap == 1 else "s"], COL_DIM)
	for beer in beers:
		var brand := str(beer.get("brand", ""))
		var on: bool = _picked.has(brand)
		var areas: Array = beer.get("areas", [])
		var eligible := styles.is_empty() or str(beer.get("style", "")) in styles
		var mark := "☑" if on else "☐"
		var tag := "" if eligible else "  (not a style they judge)"
		var label := "%s  %s  ·  %s  ·  %.1f  ·  %s%s" % [
			mark, brand, str(beer.get("style", "")), float(beer.get("quality", 0.0)),
			", ".join(areas), tag]
		_btn(label, func():
			_toggle(beer, cap), not eligible)
	_btn(("Enter these beers and go" if not _picked.is_empty() else "Go without a beer") if _going or kind == "CUP" else "Send these beers", func():
		var chosen: Array = []
		for b in _picked:
			chosen.append(_picked[b])
		var fm2 = _fm()
		if fm2:
			fm2.confirm_go(chosen, _going), _picked.is_empty() and not _going)
	_btn("‹ Back", func():
		_going = true
		_picked = {}
		open_mode("prompt"))

func _toggle(beer: Dictionary, cap: int) -> void:
	var brand := str(beer.get("brand", ""))
	if _picked.has(brand):
		_picked.erase(brand)
	elif _picked.size() < cap:
		_picked[brand] = beer
	refresh()

func _text(t: String, col: Color = Color(0.92, 0.9, 0.84), size: int = 16) -> void:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(580, 0)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	_body.add_child(l)

func _btn(label: String, cb: Callable, off := false) -> void:
	var b := Button.new()
	b.disabled = off
	b.text = label
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pressed.connect(cb)
	_body.add_child(b)

func _recenter() -> void:
	var vp := get_viewport().get_visible_rect().size
	var ms := _panel.get_combined_minimum_size()
	_panel.size = ms
	_panel.position = ((vp - ms) * 0.5).max(Vector2(0, 8))

func _focus_first() -> void:
	for c in _body.get_children():
		if c is Button and (c as Button).text.begins_with("◉") and not c.is_queued_for_deletion():      # the spot you just picked
			(c as Button).grab_focus()
			return
	for c in _body.get_children():
		if c is Button and not (c as Button).disabled:
			(c as Button).grab_focus()
			return
