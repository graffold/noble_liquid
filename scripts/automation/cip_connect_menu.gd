# cip_connect_menu.gd — join a cleaning pathway to vessels: move its hoses, or lay hard pipe.
# Small, and off to the side, so the vessels it's about can be seen (WorldPickHighlight).
#   CipConnectMenu.open(gear_entry)
class_name CipConnectMenu
extends CanvasLayer

const MODES := {"hose": "Move hoses", "skid": "Pipe from skid", "near": "Pipe from nearest"}
const TELL := {
	"hose": "Hoses go on one vessel at a time. Moving them takes %d minutes." % int(CipLines.HOSE_MINUTES),
	"skid": "Hard pipe costs a lot, but it's always joined. Pipe can be taken up for its full price.",
	"near": "Pipes on from the nearest vessel this pathway reaches. Vessels piped together are a loop: hoses on one reach them all.",
}

var _n := 0
var _mode := "hose"
var _modes: Dictionary = {}          # mode → its button
var _rows: Dictionary = {}           # vessel's end → its button
var _tell: Label
var _msg: Label

static func open(entry: Array) -> void:
	var scene := (Engine.get_main_loop() as SceneTree).current_scene
	if scene == null or scene.get_node_or_null("CipConnectMenu") != null:
		return
	var m := CipConnectMenu.new()
	m.name = "CipConnectMenu"
	m._n = entry[4]["pathway"]
	scene.add_child(m)

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_node("/root/MenuStack").push()
	CipLines.tidy()
	var back := ColorRect.new()
	back.color = WorldPickHighlight.BACKDROP
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 440
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	panel.add_child(v)
	_label(v, "Pathway %d: Hoses and Pipes" % _n, 22, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	var h := HBoxContainer.new()
	v.add_child(h)
	for k: String in MODES:
		_modes[k] = _button(h, MODES[k], func() -> void: _mode = k)
	_tell = _label(v, "", 14, NLStyle.CHALK_SOFT)
	_tell.custom_minimum_size.y = 60
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var all := CipLines.vessels()
	for t in all:
		_rows[CipLines.end_of(t)] = _button(list, "", _pick.bind(CipLines.end_of(t)))
	scroll.custom_minimum_size.y = minf(38.0 * all.size(), 300.0)
	_msg = _label(v, "", 14, NLStyle.PEACH)
	_button(v, "Close", _close)
	if not _state().get("hoses", false):
		_mode = "skid"
	_refresh()
	WorldPickHighlight.attach(self, panel, all, _rows.values(), all.map(func(t: Node2D) -> String: return t.get_display_name()))
	if not all.is_empty():
		_rows.values()[0].grab_focus.call_deferred()

func _state() -> Dictionary:
	return get_node("/root/TankAutomation").pathway(_n)

func _label(to: Control, text: String, size: int, col: Color) -> Label:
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
	b.custom_minimum_size.y = 34
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(func() -> void:
		action.call()
		_refresh())
	to.add_child(b)
	return b

## Where pipe to `end` would start ("" = nowhere).
func _from(end: String) -> String:
	return "p%d" % _n if _mode == "skid" else CipLines.nearest(_n, end)

func _pick(end: String) -> void:
	_msg.text = ""
	if _mode == "hose":
		_msg.text = CipLines.hoses_stuck(_n)
		CipLines.move_hoses(_n, end)
		return
	var used := CipLines.in_use(end)
	if used != "":
		_msg.text = "That pipe is cleaning %s. Wait until it's done." % used
	elif _piped(end):
		CipLines.take_up(end)
	elif not CipLines.lay(_from(end), end):
		_msg.text = "You can't afford that yet."

func _piped(end: String) -> bool:
	return CipLines.pipes().any(func(p: Array) -> bool: return p[0] == end or p[1] == end)

func _refresh() -> void:
	for k: String in _modes:
		_modes[k].modulate.a = 1.0 if k == _mode else 0.6
	_tell.text = TELL[_mode]
	var reached := CipLines.reach(_n)
	for end: String in _rows:
		var b: Button = _rows[end]
		var what := ""
		b.disabled = false
		if _mode == "hose":
			what = "hoses are here" if CipLines.hose_on(_n) == end else ("reached by pipe" if reached.has(end) else "move the hoses here")
			b.disabled = CipLines.hose_on(_n) == end or not _state().get("hoses", false)
		elif _piped(end):
			what = "piped%s, take the pipe up" % ("" if reached.has(end) else " to another run")
		else:
			var from := _from(end)
			b.disabled = from == "" 
			what = "nothing to pipe on from" if from == "" else "pipe from %s  $%d" % [CipLines.name_of(from), int(CipLines.price(from, end))]
		b.text = "%s:  %s" % [CipLines.name_of(end), what]
	if _mode == "hose" and not _state().get("hoses", false):
		_tell.text = "This pathway has no hoses yet. Buy them, or make them at the metal shop, in the pathway's menu."

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	get_node("/root/MenuStack").pop()
	queue_free()
