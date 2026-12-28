extends CanvasLayer
## Taproom comment log, as a news ticker along the top of the screen (12-24: "more of a
## ticker on a tv channel but up top so its out of the way"). Delivered-beer reactions
## slide past right to left; ones you haven't seen go first, then the latest come round
## again. The strip holds still under the mouse; click a comment to cross it off and it
## won't come back. Drag it by its title to move it (HudGrip, like the other service HUDs).

const LogState := preload("res://scripts/taproom/comment_log_state.gd")

const STRIP_H := 24.0
const PANEL_ALPHA := 0.5
const SPEED := 60.0            # px a second
const GAP := 48.0              # between comments
const REPEAT_LAST := 10        # how many of the latest comments keep coming round

var state = LogState.new()
var _panel: PanelContainer
var _empty: Label
var _track: Control            # the window the comments slide through
var _items: Array = []         # [{id, btn}] on the strip now, left to right
var _shown: Dictionary = {}    # comment id → when it last came on (0 / missing = never)
var _turn := 0

func _ready() -> void:
	layer = 51
	add_to_group("taproom_comment_log")
	_build()

func append_comment(who: String, text: String) -> int:
	return state.append_comment(who, text)

func cross_off(entry_id: int) -> bool:
	var ok: bool = state.cross_off(entry_id)
	_restyle(entry_id)
	return ok

func _build() -> void:
	_panel = PanelContainer.new()
	_panel.anchor_right = 1.0
	_panel.custom_minimum_size = Vector2(0, STRIP_H)
	var box := StyleBoxFlat.new()
	var themed := _panel.get_theme_stylebox("panel") as StyleBoxFlat
	box.bg_color = Color(themed.bg_color if themed else Color(0.1, 0.2, 0.3), PANEL_ALPHA)
	box.content_margin_left = 10
	box.content_margin_right = 10
	_panel.add_theme_stylebox_override("panel", box)
	add_child(_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_panel.add_child(row)

	var title := Label.new()
	title.text = "COMMENT LOG"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	_outline(title)
	row.add_child(title)

	_empty = Label.new()
	_empty.text = "No comments yet."
	_empty.add_theme_font_size_override("font_size", 12)
	_empty.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
	_outline(_empty)
	row.add_child(_empty)

	_track = Control.new()
	_track.clip_contents = true
	_track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_track.visible = false
	row.add_child(_track)

	# movable + resizable; the comments themselves keep their clicks
	var grip := HudGrip.attach(self, _panel, "comment_log", Vector2(0.0, 0.0))
	grip.click_area = _track

## Dark edge so the text reads over the room behind the see-through strip.
func _outline(c: Control) -> void:
	c.add_theme_constant_override("outline_size", 3)
	c.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.08, 0.9))

func _process(delta: float) -> void:
	_empty.visible = state.entries.is_empty()
	_track.visible = not _empty.visible
	if _track.size.x < 1.0:
		return
	if not _held():
		for it in _items:
			(it["btn"] as Button).position.x -= SPEED * delta
	while not _items.is_empty() and _right_end(_items[0]) < 0.0:
		(_items.pop_front()["btn"] as Button).queue_free()
	if _items.is_empty() or _right_end(_items[-1]) + GAP < _track.size.x:
		var e := _next()
		if not e.is_empty():
			_send(e)

func _right_end(it: Dictionary) -> float:
	var b: Button = it["btn"]
	return b.position.x + b.size.x

## Under the mouse the strip holds still, so a comment can be read or clicked.
func _held() -> bool:
	for it in _items:
		if (it["btn"] as Button).is_hovered():
			return true
	return false

## The comment to send on next: unseen ones first (oldest first), then whichever of the
## latest went by longest ago. {} = nothing to show that isn't on the strip already.
func _next() -> Dictionary:
	var open: Array = state.entries.filter(func(e): return not bool(e["crossed"]))
	for e in open:
		if not _shown.has(int(e["id"])):
			return e
	var best := {}
	for e in open.slice(-REPEAT_LAST):
		var id := int(e["id"])
		if _items.any(func(it): return it["id"] == id):
			continue
		if best.is_empty() or int(_shown[id]) < int(_shown[int(best["id"])]):
			best = e
	return best

func _send(e: Dictionary) -> void:
	var id := int(e["id"])
	_turn += 1
	_shown[id] = _turn
	var btn := Button.new()
	btn.text = "%s — %s" % [str(e.get("who", "Guest")), str(e.get("text", ""))]
	btn.tooltip_text = "Click to cross it off"
	btn.focus_mode = Control.FOCUS_NONE       # never steals the pad's focus while serving
	btn.add_theme_font_size_override("font_size", 12)
	_outline(btn)
	for st in ["normal", "pressed", "hover"]:
		var b := StyleBoxFlat.new()
		b.bg_color = Color(1, 1, 1, 0.18 if st == "hover" else 0.0)
		b.content_margin_left = 6
		b.content_margin_right = 6
		btn.add_theme_stylebox_override(st, b)
	btn.pressed.connect(func():
		state.toggle_cross(id)
		_restyle(id))
	_track.add_child(btn)
	btn.size = Vector2(btn.get_combined_minimum_size().x, _track.size.y)
	btn.position.x = _track.size.x
	_items.append({"id": id, "btn": btn})
	_restyle(id)

## A crossed-off comment goes grey with a line through it, and slides off for good.
func _restyle(id: int) -> void:
	var crossed := false
	for e in state.entries:
		if int(e["id"]) == id:
			crossed = bool(e["crossed"])
	for it in _items:
		if it["id"] != id:
			continue
		var btn: Button = it["btn"]
		btn.modulate = Color(1, 1, 1, 0.55) if crossed else Color.WHITE
		var strike := btn.get_node_or_null("Strike") as ColorRect
		if strike == null:
			strike = ColorRect.new()
			strike.name = "Strike"
			strike.color = Color(0.9, 0.9, 0.9)
			strike.mouse_filter = Control.MOUSE_FILTER_IGNORE
			strike.set_anchors_and_offsets_preset(Control.PRESET_HCENTER_WIDE)
			strike.offset_top = -1
			strike.offset_bottom = 1
			btn.add_child(strike)
		strike.visible = crossed
