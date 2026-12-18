# taproom_transition.gd
#
# A ~3-second animated transition played when the player opens the taproom.
# Builds itself entirely in code — no scene file needed.
#
# ANIMATION TIMELINE:
#   0.00s  Dark overlay fades in                        (0.25s)
#   0.25s  Wooden sign drops in from top                (0.30s)
#   0.55s  Sign swings left  (like a hanging pub sign)  (0.35s)
#   0.90s  Sign swings right                            (0.35s)
#   1.25s  Sign settles to center                       (0.25s)
#   1.50s  Sign squashes flat (card-flip phase 1)       (0.18s)
#   1.68s  → text + color swap to "Open" mid-flip
#   1.68s  Sign expands back (card-flip phase 2)        (0.18s)
#   1.86s  Pause — player reads the Open sign           (0.70s)
#   2.56s  Overlay fades to black                       (0.44s)
#   3.00s  Callback fires → GameManager.enter_taproom()
#
# USAGE (from taproom_sign.gd):
#
#   var t := TaproomTransition.new()
#   get_tree().root.add_child(t)
#   t.play(func(): get_node("/root/GameManager").enter_taproom())

extends CanvasLayer
class_name TaproomTransition

# ── Palette ───────────────────────────────────────────────────────────────────
const COL_OVERLAY    := Color(0.06, 0.04, 0.03, 0.0)   # warm black, starts transparent
const COL_OVERLAY_ON := Color(0.06, 0.04, 0.03, 0.92)
const COL_WOOD       := Color(0.55, 0.35, 0.15, 1.0)
const COL_WOOD_DARK  := Color(0.40, 0.24, 0.08, 1.0)
const COL_CHAIN      := Color(0.65, 0.55, 0.25, 1.0)
const COL_TEXT_CLOSED:= Color(0.80, 0.20, 0.15, 1.0)   # red
const COL_TEXT_OPEN  := Color(0.20, 0.75, 0.25, 1.0)   # green
const COL_SUBTITLE   := Color(0.90, 0.82, 0.60, 1.0)   # warm cream

# ── Nodes built in _ready ─────────────────────────────────────────────────────
var _overlay:        ColorRect
var _chain_left:     ColorRect
var _chain_right:    ColorRect
var _sign_root:      Control     # pivot node — rotation applied here
var _sign_board:     PanelContainer
var _sign_line1:     Label       # "TAPROOM"
var _sign_line2:     Label       # "Closed" / "Open!"
var _sign_line3:     Label       # "We Are Brewing" / ""

var _completion_cb:  Callable

# ─────────────────────────────────────────────────────────────────────────────
func _ready() -> void:
	layer = 120                          # above everything
	process_mode = Node.PROCESS_MODE_ALWAYS

	var vp := get_viewport().get_visible_rect().size

	# ── Full-screen dark overlay ──────────────────────────────────────────────
	_overlay = ColorRect.new()
	_overlay.color = COL_OVERLAY
	_overlay.anchor_right  = 1.0
	_overlay.anchor_bottom = 1.0
	_overlay.mouse_filter  = Control.MOUSE_FILTER_STOP
	add_child(_overlay)

	# ── Sign pivot (centered horizontally, starts above screen) ──────────────
	# We rotate the whole thing around its top-center, like a hanging sign.
	_sign_root = Control.new()
	_sign_root.position = Vector2(vp.x / 2.0, -160.0)  # starts above screen
	_sign_root.pivot_offset = Vector2(0.0, 0.0)          # pivot at top-center
	add_child(_sign_root)

	# Chain left
	_chain_left = ColorRect.new()
	_chain_left.color = COL_CHAIN
	_chain_left.size  = Vector2(4, 60)
	_chain_left.position = Vector2(-70, 0)
	_sign_root.add_child(_chain_left)

	# Chain right
	_chain_right = ColorRect.new()
	_chain_right.color = COL_CHAIN
	_chain_right.size  = Vector2(4, 60)
	_chain_right.position = Vector2(66, 0)
	_sign_root.add_child(_chain_right)

	# ── Sign board ────────────────────────────────────────────────────────────
	var style := StyleBoxFlat.new()
	style.bg_color = COL_WOOD
	style.border_color = COL_WOOD_DARK
	style.set_border_width_all(5)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(16)

	_sign_board = PanelContainer.new()
	_sign_board.custom_minimum_size = Vector2(280, 120)
	# Center the board horizontally below the chain anchor
	_sign_board.position = Vector2(-140, 58)
	_sign_board.add_theme_stylebox_override("panel", style)
	_sign_root.add_child(_sign_board)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 4)
	_sign_board.add_child(vbox)

	_sign_line1 = _make_label("TAPROOM", 18, COL_SUBTITLE)
	_sign_line1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_sign_line1)

	_sign_line2 = _make_label("Closed", 28, COL_TEXT_CLOSED)
	_sign_line2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_sign_line2)

	_sign_line3 = _make_label("We Are Brewing", 12, COL_SUBTITLE)
	_sign_line3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_sign_line3)

## Start the animation. `on_complete` is called when the transition finishes.
func play(on_complete: Callable) -> void:
	_completion_cb = on_complete
	_run_animation()

func _run_animation() -> void:
	var vp    := get_viewport().get_visible_rect().size
	var drop_y := vp.y * 0.28   # resting y position on screen

	# ── Phase 1: overlay fades in ─────────────────────────────────────────────
	var tw1 := create_tween()
	tw1.tween_property(_overlay, "color", COL_OVERLAY_ON, 0.25) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)

	# ── Phase 2: sign drops in (after 0.10s) ─────────────────────────────────
	var tw2 := create_tween()
	tw2.tween_interval(0.10)
	tw2.tween_property(_sign_root, "position:y", drop_y, 0.30) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

	# ── Phase 3: pendulum swings ──────────────────────────────────────────────
	# Swing left, right, then settle — each uses rotation_degrees on _sign_root.
	var tw3 := create_tween()
	tw3.tween_interval(0.55)                    # wait for drop to finish
	tw3.tween_property(_sign_root, "rotation_degrees", -14.0, 0.35) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
	tw3.tween_property(_sign_root, "rotation_degrees",  10.0, 0.35) \
		.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	tw3.tween_property(_sign_root, "rotation_degrees",   0.0, 0.25) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)

	# ── Phase 4: card flip (scale x: 1 → 0 → 1) ─────────────────────────────
	# We scale the sign_board (not the root) so the chain stays put.
	var tw4 := create_tween()
	tw4.tween_interval(1.50)
	# Squash to flat
	tw4.tween_property(_sign_board, "scale:x", 0.0, 0.18) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	# Swap text at the midpoint
	tw4.tween_callback(_flip_to_open)
	# Expand back out
	tw4.tween_property(_sign_board, "scale:x", 1.0, 0.18) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

	# ── Phase 5: fade to black then fire callback ─────────────────────────────
	var tw5 := create_tween()
	tw5.tween_interval(2.56)
	tw5.tween_property(_overlay, "color", Color(0.0, 0.0, 0.0, 1.0), 0.44) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw5.tween_callback(_on_complete)

# Called mid-flip: swap sign text + colors to the Open state.
func _flip_to_open() -> void:
	_sign_line2.text = "Open!"
	_sign_line2.add_theme_color_override("font_color", COL_TEXT_OPEN)
	_sign_line3.text = ""

	# Also change the board background to a slightly warmer wood tone
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.42, 0.28, 0.10, 1.0)
	style.border_color = COL_WOOD_DARK
	style.set_border_width_all(5)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(16)
	_sign_board.add_theme_stylebox_override("panel", style)

func _on_complete() -> void:
	if _completion_cb.is_valid():
		_completion_cb.call()
	queue_free()

# ── Helper ────────────────────────────────────────────────────────────────────
func _make_label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
