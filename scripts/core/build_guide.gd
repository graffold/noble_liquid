# build_guide.gd — Autoload "BuildGuide".
#
# A one-time walkthrough for the player's FIRST brewery expansion. It arms the
# moment they open a build mode (signalling intent), then shows a single banner
# naming the next action, following the real state across BOTH scenes:
#
#   outside: level a pad → prep → pour foundation → head inside
#   inside:  open Build Mode → lay epoxy → add drain → done
#
# It reads everything off SiteGrid (the persisted authority) plus which scene is
# loaded, so it resumes correctly after a save/scene change and never has to store
# a step counter. It latches off for good once the first bay is finished (or the
# player dismisses it). Pure UI — it changes no game state except the latch flags.
extends Node

const DONE_LINGER := 5.0   # seconds the "complete!" banner stays up

var _grid
var _layer: CanvasLayer
var _panel: PanelContainer
var _label: Label
var _done_timer: float = 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_grid = get_node_or_null("/root/SiteGrid")
	_build_banner()

# ─── Public: the build modes arm the guide when first opened ─────────────────
func arm() -> void:
	if _grid and not _grid.guide_done:
		_grid.guide_active = true

# ─── Banner ──────────────────────────────────────────────────────────────────
func _build_banner() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 60
	add_child(_layer)
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.0
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.offset_top = 14.0
	_panel.offset_left = -330.0
	_panel.offset_right = 330.0
	_panel.visible = false
	_layer.add_child(_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_panel.add_child(row)

	var tag := Label.new()
	tag.text = "GUIDE"
	tag.add_theme_color_override("font_color", Color(0.55, 0.8, 0.95))
	tag.add_theme_font_size_override("font_size", 12)
	row.add_child(tag)

	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 14)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(540, 0)
	row.add_child(_label)

	var skip := Button.new()
	skip.text = "✕"
	skip.tooltip_text = "Skip the guide"
	skip.pressed.connect(_dismiss)
	row.add_child(skip)

func _dismiss() -> void:
	if _grid:
		_grid.guide_done = true
	_hide()

func _show(msg: String) -> void:
	_label.text = msg
	_panel.visible = true

func _hide() -> void:
	_panel.visible = false

# ─── Step logic ──────────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	# Linger on the completion banner, then stop.
	if _done_timer > 0.0:
		_done_timer -= delta
		if _done_timer <= 0.0:
			_hide()
		return
	if _grid == null or not _grid.guide_active or _grid.guide_done:
		_hide()
		return
	# First room square built (or a bay finished) → celebrate once, then latch off.
	if _any_room_built():
		_grid.guide_done = true
		_show("Nice — first room added! Keep clicking squares to grow it; epoxy floor for tanks.")
		_done_timer = DONE_LINGER
		return
	_show(_next_step_text())

func _any_room_built() -> bool:
	for b in ExpansionDefs.buildings():
		if not _grid.claimed_squares(b).is_empty():
			return true
	return false

func _in_brewery() -> bool:
	var cs = get_tree().current_scene
	return cs != null and String(cs.scene_file_path).ends_with("main.tscn")

func _next_step_text() -> String:
	if _in_brewery():
		return "To grow the building, head OUTSIDE and open Landscaping."
	return "On plots next to the brewery, use Prepare for Expansion. Other buildings: arm Build Room, pick Wall + Floor, then click an adjacent square."
