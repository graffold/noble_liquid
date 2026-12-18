# water_check_popup.gd — when you pick a recipe to brew (before the yeast is
# chosen, so nothing is used up yet): if the hot liquor tank holds the WRONG
# water for the style, stop and ask (user 11-21):
#   • switch to the right water (drain + refill from that inlet, if it's piped
#     and its pump is running),
#   • use town water (drain + refill from the tap),
#   • brew anyway (−MISMATCH_PENALTY),
#   • or cancel — back out of this brew; nothing was used.
# Usage: WaterCheckPopup.check_then(scene_node, style, bbl, func(): start the brew)
# — calls `go` straight away when the water's fine.
class_name WaterCheckPopup
extends CanvasLayer

var style: String = ""
var bbl: float = 5.0
var go: Callable
var _msg: Label

static func check_then(host: Node, style_name: String, batch_bbl: float, then: Callable) -> void:
	var ws = host.get_node_or_null("/root/WaterState")
	if ws == null or style_name == "" or not bool(ws.brew_water_check(style_name, batch_bbl).wrong):
		then.call()
		return
	var p := WaterCheckPopup.new()
	p.style = style_name
	p.bbl = batch_bbl
	p.go = then
	host.get_tree().current_scene.add_child(p)

func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var ws = get_node("/root/WaterState")
	var chk: Dictionary = ws.brew_water_check(style, bbl)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -270; panel.offset_right = 270; panel.offset_top = -190; panel.offset_bottom = 190
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl("Wrong water for %s" % style, 20, Color(1.0, 0.65, 0.45)))
	v.add_child(_lbl("The hot liquor tank holds %s — wrong for %s (−%d).\n%s" % [
			Waters.water_name(str(chk.water)), style, int(Waters.MISMATCH_PENALTY), Waters.hint_for(style)],
			13, Color(0.88, 0.85, 0.78)))
	var best: String = str(chk.best)
	if best != "city":
		var b := _btn("Switch to %s (drain + refill · %d min)" % [Waters.water_name(best), int(Waters.FILL_MINUTES)],
				func(): _switch(best), not bool(chk.best_ready))
		v.add_child(b)
		if not bool(chk.best_ready):
			v.add_child(_lbl(str(chk.best_why), 11, Color(0.9, 0.55, 0.45)))
	v.add_child(_btn("Use town water (drain + refill · %d min · no bonus, no penalty)" % int(Waters.FILL_MINUTES), func(): _switch("city")))
	v.add_child(_btn("Brew anyway (−%d)" % int(Waters.MISMATCH_PENALTY), _continue))
	v.add_child(_btn("Cancel — don't brew this now", _cancel))
	_msg = _lbl("", 12, Color(1.0, 0.7, 0.45))
	v.add_child(_msg)
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(v)

func _switch(w: String) -> void:
	var ws = get_node("/root/WaterState")
	var err: String = ws.switch_hlt_to(w)
	if err != "":
		_msg.text = err
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("Hot liquor tank refilled with %s." % Waters.water_name(w), 2.5)
	_continue()

## Back out of the brew: nothing has been chosen or used yet.
func _cancel() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _continue() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	var then := go
	queue_free()
	if then.is_valid():
		then.call()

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
	b.custom_minimum_size = Vector2(0, 34)
	b.disabled = disabled
	b.pressed.connect(cb)
	return b
