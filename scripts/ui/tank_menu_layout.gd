# tank_menu_layout.gd
# Shared tank / fermentor modal chrome: pinned title + Close, scrolling
# body, panel clamped inside the viewport so cool-crash (and every other
# stage) never hides the Close button.
class_name TankMenuLayout

const MARGIN := 16.0
const MIN_PANEL_W := 280.0
const MAX_PANEL_W := 420.0

## Build a clamped, scrollable tank menu on `layer`.
## Returns { panel, body, close_btn } — caller fills `body` with actions.
static func build(layer: CanvasLayer, title_text: String, status_text: String, panel_w: float = 380.0) -> Dictionary:
	var vp: Vector2 = layer.get_viewport().get_visible_rect().size
	var width: float = clampf(panel_w, MIN_PANEL_W, minf(MAX_PANEL_W, vp.x - MARGIN * 2.0))
	var max_h: float = maxf(180.0, vp.y - MARGIN * 2.0)

	var panel := PanelContainer.new()
	panel.name = "TankMenuPanel"
	panel.clip_contents = true
	panel.custom_minimum_size = Vector2(width, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -width * 0.5
	panel.offset_right = width * 0.5
	panel.offset_top = -max_h * 0.5
	panel.offset_bottom = max_h * 0.5
	layer.add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(outer)

	var title := Label.new()
	title.text = title_text
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(title)

	var status := Label.new()
	status.text = status_text
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(status)

	var scroll := ScrollContainer.new()
	scroll.name = "TankMenuScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.custom_minimum_size = Vector2(0, 80)
	outer.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	scroll.add_child(body)

	var close_btn := Button.new()
	close_btn.name = "TankMenuClose"
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	outer.add_child(close_btn)

	return { "panel": panel, "body": body, "close_btn": close_btn, "status": status, "title": title }
