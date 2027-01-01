# line_guide.gd — a card at the side of the screen for someone's first bottling / canning line: what
# still has to be done before it runs (LineLesson.to_start). It goes away in menus, and for good once
# the first cases are packed. The player can turn it off, here or in LineLessonMenu.
class_name LineGuide
extends CanvasLayer

const WIDE := 300.0

var line: PackagingLine
var _card: PanelContainer
var _list: Label
var _how: Label
var _t := 0.0

func _ready() -> void:
	layer = 70
	_card = PanelContainer.new()
	_card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card.offset_right = -12
	_card.offset_top = 64
	_card.visible = false
	add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_card.add_child(v)
	_words(v, 17, NLStyle.GOLD).text = "Your first %s line" % ("bottling" if line.line_type_export == PackagingLineSpec.BOTTLE else "canning")
	_list = _words(v, 14, NLStyle.CHALK)
	_how = _words(v, 13, NLStyle.CHALK_SOFT)
	var off := Button.new()
	off.text = "Hide tips"
	off.focus_mode = Control.FOCUS_NONE
	off.add_theme_font_size_override("font_size", 12)
	off.pressed.connect(func() -> void: LineLesson.set_tips(get_tree(), false))
	v.add_child(off)

func _words(to: Control, size: int, col: Color) -> Label:
	var l := Label.new()
	l.custom_minimum_size.x = WIDE
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.25
	refresh()

func refresh() -> void:
	_card.visible = line.is_own() and not line.drafting and line.is_visible_in_tree() and not MenuStack.is_open() \
		and LineLesson.tips_on(get_tree()) and not LineLesson.is_done(line.own, "run")
	if not _card.visible:
		return
	var steps := LineLesson.to_start(line)
	var rows := PackedStringArray()
	var next := ""
	for s: Array in steps:
		rows.append(("✓  " if s[1] else "○  ") + str(s[0]))
		if next == "" and not s[1]:
			next = s[2]
	_list.text = "\n".join(rows)
	_how.text = next                            # PadUI swaps the keys for someone on a pad
	_card.reset_size()
