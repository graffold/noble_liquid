# line_repair_menu.gd — getting a broken bottling / canning line to work (LineRepair).
#   LineRepairMenu.open(line)
# The line is shown close up. Switch it on to see where it stops, pick a machine to look inside,
# then pick a part from OG's crate. A part that doesn't belong there is never lost.
class_name LineRepairMenu
extends CanvasLayer

const DIR := "res://assets/brewery/line_repair/"
const VIEW := Vector2(1130, 300)
const ZOOM := 1.9
const RUN_S := 2.6                 # how long it runs before something goes wrong, or doesn't

var line: PackagingLine
var at := ""                       # the machine they're looking at (art name)
var _art: PackagingLineArt
var _marks := {}                   # machine → [button under it, frame round it]
var _say: Label
var _look: Label
var _parts: HBoxContainer
var _on: Button
var _running := 0.0

static func open(pl: PackagingLine) -> LineRepairMenu:
	var scene := pl.get_tree().current_scene
	if not pl.is_broken() or scene == null or scene.get_node_or_null("LineRepairMenu") != null:
		return null
	var m := LineRepairMenu.new()
	m.name = "LineRepairMenu"
	m.line = pl
	scene.add_child(m)
	if LineRepair.beer_due(pl.get_tree()):
		pl.get_node("/root/LessonRunner").flags["lines_told"] = true      # LineGuide needn't say it again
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
	panel.offset_left = -590; panel.offset_right = 590
	panel.offset_top = -340; panel.offset_bottom = 340
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	_label(v, "The %s line is broken" % _kind(), 22, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_label(v, "A note from OG on the crate: “%s”" % LineRepair.NOTE, 14, NLStyle.CHALK_SOFT)
	_build_view(v)
	_say = _label(v, "Switch it on and see how far it gets.", 16, NLStyle.PEACH)
	_look = _label(v, "", 15)
	_look.custom_minimum_size.y = 44
	_label(v, "OG's new parts, for both lines", 15, NLStyle.GOLD)
	_parts = HBoxContainer.new()
	_parts.add_theme_constant_override("separation", 8)
	_parts.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_parts)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	_on = _button(h, "Switch it on", switch_on)
	_button(h, "Close", _close)
	_show_parts()
	_mark()
	_on.grab_focus.call_deferred()

func _kind() -> String:
	return "bottling" if line.line_type_export == PackagingLineSpec.BOTTLE else "canning"

func _build_view(v: Control) -> void:
	var c := Control.new()
	c.custom_minimum_size = VIEW
	c.clip_contents = true
	v.add_child(c)
	var back := ColorRect.new()
	back.color = Color("3b2a18")
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(back)
	_art = PackagingLineArt.new()
	_art.setup(line.line_type_export, 0)
	c.add_child(_art)
	var size: Vector2 = PackagingLineSpec.size_px(line.line_type_export, 0)
	_art.scale = Vector2.ONE * ZOOM
	_art.position = Vector2(VIEW.x * 0.5, 242.0 - (size.y * 0.5 - 24.0) * ZOOM)      # its feet are a little behind its front edge
	var free_from := 0.0
	for st: Dictionary in _art._stations:
		var x0 := _art.position.x + float(st["x0"]) * ZOOM
		var wide := (float(st["x1"]) - float(st["x0"])) * ZOOM
		var frame := Panel.new()
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var box := StyleBoxFlat.new()
		box.bg_color = Color(1, 1, 1, 0.06)
		box.border_color = NLStyle.GOLD
		box.set_border_width_all(2)
		box.set_corner_radius_all(6)
		frame.add_theme_stylebox_override("panel", box)
		frame.position = Vector2(x0 + 2, 6)
		frame.size = Vector2(wide - 4, 244)
		c.add_child(frame)
		# the picture of a machine can be clicked as well as its name
		var hit := Control.new()
		hit.position = Vector2(x0, 0)
		hit.size = Vector2(wide, 250)
		hit.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				look_at_machine(st["art"]))
		c.add_child(hit)
		var b := _button(c, NAMES.get(st["art"], str(st["name"])), look_at_machine.bind(st["art"]))
		b.add_theme_font_size_override("font_size", 13)
		var from := maxf(x0 + 3.0, free_from)              # a narrow machine's name can need more room than it has
		b.position = Vector2(from, 256)
		b.size = Vector2(maxf(x0 + wide - 3.0 - from, b.get_combined_minimum_size().x), 36)
		free_from = from + b.size.x + 4.0
		_marks[st["art"]] = [b, frame]

const NAMES := {"infeed": "Infeed", "rinser": "Rinser", "filler": "Filler", "seamer": "Seamer", "labeler": "Labeler", "pack": "Packing"}

func _label(to: Control, text: String, size: int, col := NLStyle.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _button(to: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 36
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	to.add_child(b)
	return b

func switch_on() -> void:
	if _running > 0.0:
		return
	_running = RUN_S
	_on.disabled = true
	_say.text = "It starts up..."
	# with a snapped belt nothing moves at all
	_art.running = str(LineRepair.stops_at(line.line_type_export, line.broken).get("id", "")) != "belt"

func _process(dt: float) -> void:
	if _running > 0.0:
		_running -= dt
		if _running <= 0.0:
			_stopped()

func _stopped() -> void:
	_art.running = false
	_on.disabled = false
	var f := LineRepair.stops_at(line.line_type_export, line.broken)
	if f.is_empty():
		var pl := line
		_close()
		pl.set_broken({})
		pl._show_alert("The %s line runs again!" % _kind(), true)
		return
	_say.text = f["stops"]
	look_at_machine(f["at"], false)
	_on.grab_focus()

## Look inside one machine. Parts go into the one they're looking at.
func look_at_machine(machine: String, tell := true) -> void:
	at = machine
	if tell:
		_say.text = "You open up the %s." % str(NAMES[at]).to_lower()
	_mark()
	_tell_look()

func _tell_look() -> void:
	var wrong := LineRepair.wrong_at(line.line_type_export, line.broken, at)
	_look.text = "Nothing wrong here." if wrong.is_empty() else " ".join(wrong.map(func(f: Dictionary) -> String: return f["look"])) + " Which part goes here?"

func _mark() -> void:
	for m: String in _marks:
		(_marks[m][0] as Button).modulate.a = 1.0 if m == at else 0.75
		(_marks[m][1] as Panel).visible = m == at

func _show_parts() -> void:
	for c in _parts.get_children():
		_parts.remove_child(c)
		c.queue_free()
	var have := LineRepair.crate(get_tree())
	for id: String in LineRepair.PARTS:
		if not have.has(id):
			continue
		var b := _button(_parts, str(LineRepair.PARTS[id]["name"]) + (" x%d" % have[id] if have[id] > 1 else ""), fit.bind(id))
		b.set_meta("part", id)
		b.icon = load(DIR + id + ".png")
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.custom_minimum_size = Vector2(120, 110)
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 13)
		b.tooltip_text = LineRepair.PARTS[id]["for"]
	if have.is_empty():
		_label(_parts, "Empty. Every part has found its place.", 15, NLStyle.MINT).size_flags_horizontal = Control.SIZE_EXPAND_FILL

func fit(id: String) -> void:
	if _running > 0.0:
		return
	var part: Dictionary = LineRepair.PARTS[id]
	if at == "":
		_say.text = "%s. %s Pick a machine first." % [part["name"], part["for"]]
		return
	if not LineRepair.wrong_at(line.line_type_export, line.broken, at).any(func(f: Dictionary) -> bool: return f["id"] == id):
		_say.text = "%s: that doesn't go here. %s" % [part["name"], part["for"]]
		return
	line.fixed(id)
	get_node("/root/TimeManager").spend_minutes(LineRepair.MINUTES)
	_show_parts()
	_tell_look()
	_say.text = "Fitted. That took %d minutes. %s" % [int(LineRepair.MINUTES), "Switch it on again." if not line.broken["left"].is_empty() else "That was the last one. Switch it on!"]
	_on.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	set_process(false)
	get_node("/root/MenuStack").pop()
	queue_free()
