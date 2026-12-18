# yeast_hud.gd — Autoload "YeastHud".
# ─────────────────────────────────────────────────────────────────────────────
# A small persistent corner widget that tracks the active yeast culture from ANY
# scene, the counterpart to the brew-day HUD. It answers the two things the
# player needs while off doing something else: WHAT STEP the culture is in, and
# WHEN (and how big a pitch) it's ready for.
#
# Reads everything off the YeastPropagation autoload. Hidden when there's no
# culture, in the QA lab (which shows its own detailed banner + bench), and on
# the title screen.
extends CanvasLayer

var _panel: PanelContainer
var _strain_lbl: Label
var _status_lbl: Label

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()

func _build() -> void:
	_panel = PanelContainer.new()
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.offset_left = -272.0
	_panel.offset_right = -12.0
	_panel.offset_top = 68.0
	_panel.visible = false
	add_child(_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	_panel.add_child(vb)

	var head := Label.new()
	head.text = "🧫  YEAST LAB"
	head.add_theme_font_size_override("font_size", 11)
	head.add_theme_color_override("font_color", Color(0.55, 0.82, 0.85))
	vb.add_child(head)

	_strain_lbl = Label.new()
	_strain_lbl.add_theme_font_size_override("font_size", 15)
	_strain_lbl.add_theme_color_override("font_color", Color(0.9, 0.82, 0.5))
	vb.add_child(_strain_lbl)

	_status_lbl = Label.new()
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.8, 0.85, 0.85))
	vb.add_child(_status_lbl)

func _process(_delta: float) -> void:
	var yp = get_node_or_null("/root/YeastPropagation")
	if yp == null or not yp.is_busy() or _hidden_here():
		if _panel:
			_panel.visible = false
		return
	_panel.visible = true
	var c: Dictionary = yp.culture
	_strain_lbl.text = String(c.get("strain", "?"))
	if yp.at_target():
		var bbl: int = int(yp.culture_pitchable_bbl(1.050, false))
		_status_lbl.text = "%s  ✓ READY\n~%d BBL pitch · withdraw at the QA lab" % [yp.culture_stage_name(), bbl]
		_status_lbl.add_theme_color_override("font_color", Color(0.5, 1.0, 0.55))
	elif bool(c.get("wort_blocked", false)):
		_status_lbl.text = "%s\n⚠ needs wort — reserve some at knockout" % yp.culture_stage_name()
		_status_lbl.add_theme_color_override("font_color", Color(0.95, 0.75, 0.4))
	else:
		_status_lbl.text = "%s\nnext step ready tomorrow morning" % yp.culture_stage_name()
		_status_lbl.add_theme_color_override("font_color", Color(0.8, 0.85, 0.85))

## Suppress the widget where it isn't wanted: while any minigame or menu is up
## (they all pause via MenuStack), in the cave, in the QA lab (its own readouts),
## and on the title screen.
func _hidden_here() -> bool:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return true
	# Every minigame + full-screen menu opens MenuStack — don't float over them.
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var p := String(tree.current_scene.scene_file_path)
	return p.ends_with("title_screen.tscn") \
		or p.ends_with("qa_lab.tscn") \
		or p.ends_with("cave.tscn")
