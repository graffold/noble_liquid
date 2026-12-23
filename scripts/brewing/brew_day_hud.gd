# brew_day_hud.gd
# Persistent CanvasLayer shown at the top of the screen during the entire brew day.
# Displays a horizontal progress bar with 8 labeled phase segments:
#   1) Transfer Malt  2) Mash In  3) Mash Rest  4) Lauter
#   5) Heat to Boil   6) Boil     7) Whirlpool  8) Knock Out
#
# Each segment fills like a loading bar to show how far along the current step is.
# Completed steps are solid green. Future steps are dark.
# Timed steps (mash rest) smoothly fill. Player-action steps pulse gently.
extends CanvasLayer
class_name BrewDayHud

# ─── Constants ───────────────────────────────────────────────────────────
## Slimmed 72 → 52 (user 12-08: the bar hid the top of the room).
const HUD_HEIGHT: int = 52
const STEP_COUNT: int = 8
const BAR_TOP_MARGIN: int = 0
const BAR_HEIGHT: int = 30
## Opacity of the whole bar when the player walks up under it.
const UNDER_ALPHA: float = 0.35
## How far below the bar (screen px) the player counts as "under" it.
const UNDER_REACH: float = 70.0
const LABEL_FONT_SIZE: int = 11
const TITLE_FONT_SIZE: int = 13
const TIMER_FONT_SIZE: int = 14
const PREREQ_FONT_SIZE: int = 10

# Colors
const COLOR_BG         := Color(0.08, 0.07, 0.06, 0.72)
const COLOR_DONE       := Color(0.28, 0.65, 0.28, 1.0)
const COLOR_ACTIVE     := Color(0.95, 0.75, 0.20, 1.0)
const COLOR_ACTIVE_DIM := Color(0.55, 0.42, 0.10, 1.0)   # unfilled portion of active step
const COLOR_PENDING    := Color(0.25, 0.23, 0.20, 1.0)
const COLOR_BLOCKED    := Color(0.75, 0.25, 0.20, 1.0)
const COLOR_TEXT       := Color(0.92, 0.90, 0.85)
const COLOR_TEXT_DIM   := Color(0.55, 0.52, 0.48)
const COLOR_SEPARATOR  := Color(0.40, 0.38, 0.34, 0.6)

# ─── State ───────────────────────────────────────────────────────────────
var _bm: BrewhouseManager = null
var _step_bg_rects: Array = []     # background of each segment (always full width)
var _step_fill_rects: Array = []   # fill bar of each segment (width = progress)
var _step_labels: Array = []
var _prereq_labels: Array = []
var _recipe_label: Label = null
var _timer_label: Label = null
var _status_label: Label = null
var _lauter_btn: Button = null       # small button on the Lauter segment
var _mash_rest_timer_active: bool = false
var _mash_rest_remaining: float = 0.0
var _pulse_time: float = 0.0       # for pulsing active player-action steps
var _seg_widths: Array = []        # cached segment widths after layout
var _whirlpool_rest_flashing: bool = false  # flash when whirlpool rest is done

var _bg: ColorRect = null
var _player: Node2D = null
var _cam_refresh: float = 0.0

func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()

## Screen px covered at the top by brew-day bars (they stack per brewhouse).
static func top_cover_px(tree: SceneTree, exclude: Node = null) -> float:
	var cover: float = 0.0
	for h in tree.get_nodes_in_group("brew_day_hud"):
		if h == exclude or not (h is CanvasLayer) or not (h as CanvasLayer).visible:
			continue
		cover = maxf(cover, (h as CanvasLayer).offset.y + float(HUD_HEIGHT))
	return cover

func _exit_tree() -> void:
	# Bar gone → give the camera its normal top limit back.
	var scene = get_tree().current_scene if get_tree() else null
	if scene and scene.has_method("refresh_camera_top"):
		scene.refresh_camera_top(self)

## Fade the bar when the player walks up under it, so what's up there shows.
func _update_fade(delta: float) -> void:
	if _bg == null:
		return
	if _player == null or not is_instance_valid(_player):
		var scene = get_tree().current_scene
		_player = scene.find_child("Player", true, false) as Node2D if scene else null
	var want: float = 1.0
	if _player != null and _player.is_inside_tree():
		var py: float = _player.get_global_transform_with_canvas().origin.y
		if py < offset.y + float(HUD_HEIGHT) + UNDER_REACH:
			want = UNDER_ALPHA
	# The mouse on the bar brings it back (Lauter button etc. stay usable).
	var mp: Vector2 = _bg.get_global_mouse_position()
	if Rect2(Vector2.ZERO, _bg.size).has_point(mp - _bg.global_position):
		want = 1.0
	_bg.modulate.a = move_toward(_bg.modulate.a, want, delta * 4.0)

func _process(delta: float) -> void:
	_pulse_time += delta
	_update_fade(delta)
	# Keep the camera's headroom in step with the bar (zoom / stacking change it).
	_cam_refresh -= delta
	if _cam_refresh <= 0.0:
		_cam_refresh = 0.25
		var scene = get_tree().current_scene
		if scene and scene.has_method("refresh_camera_top"):
			scene.refresh_camera_top()
	if _mash_rest_timer_active and _mash_rest_remaining > 0.0:
		_mash_rest_remaining -= delta
		if _mash_rest_remaining < 0.0:
			_mash_rest_remaining = 0.0
		_timer_label.text = "Mash Rest: %.1f s" % _mash_rest_remaining
	_refresh_steps()

# ─── Build UI ────────────────────────────────────────────────────────────
func _build_ui() -> void:
	# Background bar across top of screen
	var bg := ColorRect.new()
	bg.name = "HudBG"
	bg.color = COLOR_BG
	bg.anchor_right = 1.0
	bg.offset_bottom = HUD_HEIGHT
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE   # clicks reach the world under it
	add_child(bg)
	_bg = bg

	# Recipe name (top-left)
	_recipe_label = Label.new()
	_recipe_label.text = "BREW DAY"
	_recipe_label.add_theme_font_size_override("font_size", TITLE_FONT_SIZE)
	_recipe_label.add_theme_color_override("font_color", COLOR_TEXT)
	_recipe_label.position = Vector2(10, 1)
	bg.add_child(_recipe_label)

	# Timer label (top-right)
	_timer_label = Label.new()
	_timer_label.text = ""
	_timer_label.add_theme_font_size_override("font_size", TIMER_FONT_SIZE)
	_timer_label.add_theme_color_override("font_color", COLOR_ACTIVE)
	_timer_label.anchor_left = 1.0
	_timer_label.anchor_right = 1.0
	_timer_label.offset_left = -180
	_timer_label.offset_right = -10
	_timer_label.offset_top = 2
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bg.add_child(_timer_label)

	# Status label (centered)
	_status_label = Label.new()
	_status_label.text = ""
	_status_label.add_theme_font_size_override("font_size", PREREQ_FONT_SIZE)
	_status_label.add_theme_color_override("font_color", COLOR_BLOCKED)
	_status_label.anchor_left = 0.5
	_status_label.anchor_right = 0.5
	_status_label.offset_left = -300
	_status_label.offset_right = 300
	_status_label.offset_top = 2
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bg.add_child(_status_label)

	# Step bar container
	var bar_container := Control.new()
	bar_container.name = "BarContainer"
	bar_container.anchor_left = 0.0
	bar_container.anchor_right = 1.0
	bar_container.offset_left = 10
	bar_container.offset_right = -10
	bar_container.offset_top = BAR_TOP_MARGIN + 19
	bar_container.offset_bottom = HUD_HEIGHT - 3
	bar_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(bar_container)

	# Create step segments — each has a bg rect, a fill rect, and labels
	for i in range(STEP_COUNT):
		# Background rect (shows the "unfilled" portion color)
		var seg_bg := ColorRect.new()
		seg_bg.name = "StepBG_%d" % i
		seg_bg.color = COLOR_PENDING
		seg_bg.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
		seg_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_container.add_child(seg_bg)
		_step_bg_rects.append(seg_bg)

		# Fill rect (sits inside bg, width scales with progress)
		var seg_fill := ColorRect.new()
		seg_fill.name = "Fill"
		seg_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		seg_fill.color = COLOR_ACTIVE
		seg_fill.position = Vector2.ZERO
		seg_fill.size = Vector2.ZERO  # starts empty, set in _refresh
		seg_bg.add_child(seg_fill)
		_step_fill_rects.append(seg_fill)

		# Step label (on top of fill, centered)
		var lbl := Label.new()
		lbl.text = BrewhouseManager.STEP_LABELS[i] if i < BrewhouseManager.STEP_LABELS.size() else "?"
		lbl.add_theme_font_size_override("font_size", LABEL_FONT_SIZE)
		lbl.add_theme_color_override("font_color", COLOR_TEXT)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		seg_bg.add_child(lbl)
		_step_labels.append(lbl)

		# Prereq label (bottom of segment)
		var prereq := Label.new()
		prereq.text = ""
		prereq.add_theme_font_size_override("font_size", PREREQ_FONT_SIZE)
		prereq.add_theme_color_override("font_color", COLOR_BLOCKED)
		prereq.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prereq.visible = false
		seg_bg.add_child(prereq)
		_prereq_labels.append(prereq)

		_seg_widths.append(0.0)

	# Separators
	for i in range(STEP_COUNT - 1):
		var sep := ColorRect.new()
		sep.name = "Sep_%d" % i
		sep.color = COLOR_SEPARATOR
		sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_container.add_child(sep)

	# Lauter button — sits inside the Lauter step segment (index 3)
	# Only visible when the current step is LAUTER
	var lauter_step_idx: int = BrewhouseManager.BrewStep.LAUTER
	if lauter_step_idx < _step_bg_rects.size():
		_lauter_btn = Button.new()
		_lauter_btn.name = "LauterBtn"
		_lauter_btn.text = "Start Lautering"
		_lauter_btn.add_theme_font_size_override("font_size", 10)
		_lauter_btn.visible = false
		_lauter_btn.pressed.connect(_on_lauter_btn_pressed)
		_step_bg_rects[lauter_step_idx].add_child(_lauter_btn)

	# Wait one frame then layout
	await get_tree().process_frame
	_layout_steps()
	_refresh_steps()

func _layout_steps() -> void:
	var container = get_node_or_null("HudBG/BarContainer")
	if container == null:
		return
	var total_w: float = container.size.x
	var bar_h: float = container.size.y
	if total_w <= 0:
		total_w = 1260.0
	if bar_h <= 0:
		bar_h = BAR_HEIGHT

	var gap: float = 2.0
	var seg_w: float = (total_w - gap * (STEP_COUNT - 1)) / float(STEP_COUNT)

	for i in range(STEP_COUNT):
		var bg_rect: ColorRect = _step_bg_rects[i]
		bg_rect.position = Vector2(i * (seg_w + gap), 0)
		bg_rect.size = Vector2(seg_w, bar_h)

		_seg_widths[i] = seg_w

		# Fill starts at zero width, full height
		var fill: ColorRect = _step_fill_rects[i]
		fill.position = Vector2.ZERO
		fill.size = Vector2(0, bar_h)

		var lbl: Label = _step_labels[i]
		lbl.position = Vector2(0, 2)
		lbl.size = Vector2(seg_w, bar_h * 0.6)

		var prereq: Label = _prereq_labels[i]
		prereq.position = Vector2(0, bar_h * 0.55)
		prereq.size = Vector2(seg_w, bar_h * 0.4)

	# Position the lauter button to fill its step segment
	if _lauter_btn != null:
		var li: int = BrewhouseManager.BrewStep.LAUTER
		var lw: float = _seg_widths[li] if li < _seg_widths.size() else 100.0
		_lauter_btn.position = Vector2(2, 2)
		_lauter_btn.size = Vector2(lw - 4, bar_h - 4)

	# Separators
	var sep_nodes = []
	for child in container.get_children():
		if child.name.begins_with("Sep_"):
			sep_nodes.append(child)
	for i in range(sep_nodes.size()):
		var sep: ColorRect = sep_nodes[i]
		sep.position = Vector2((i + 1) * (seg_w + gap) - gap, 0)
		sep.size = Vector2(gap, bar_h)

# ─── Refresh Steps ───────────────────────────────────────────────────────
func _refresh_steps() -> void:
	if _bm == null:
		return

	var curr: int = _bm.current_step
	var prereqs: Array = _bm.get_all_prereqs()
	var active_prereq: String = ""

	for i in range(STEP_COUNT):
		var bg_rect: ColorRect = _step_bg_rects[i]
		var fill: ColorRect = _step_fill_rects[i]
		var lbl: Label = _step_labels[i]
		var prereq_lbl: Label = _prereq_labels[i]
		var seg_w: float = _seg_widths[i] if i < _seg_widths.size() else 100.0
		var bar_h: float = bg_rect.size.y

		if i < curr:
			# ── Completed step: solid green, full fill ──
			bg_rect.color = COLOR_DONE
			fill.color = COLOR_DONE
			fill.size = Vector2(seg_w, bar_h)
			lbl.add_theme_color_override("font_color", COLOR_TEXT)
			prereq_lbl.visible = false

			# Flash the Whirlpool segment when rest is done
			if i == BrewhouseManager.BrewStep.WHIRLPOOL and _whirlpool_rest_flashing:
				var flash = 0.5 + 0.5 * sin(_pulse_time * 4.0)
				var flash_color = COLOR_DONE.lerp(COLOR_ACTIVE, flash)
				bg_rect.color = flash_color
				fill.color = flash_color
				lbl.add_theme_color_override("font_color", Color(0.1, 0.08, 0.05))
			# Show rest progress on Whirlpool segment while resting
			elif i == BrewhouseManager.BrewStep.WHIRLPOOL and _bm.whirlpool_rest_active and not _bm.whirlpool_rest_done:
				var rest_progress = _bm.get_whirlpool_rest_progress()
				fill.color = COLOR_ACTIVE
				fill.size = Vector2(seg_w * rest_progress, bar_h)
				bg_rect.color = COLOR_ACTIVE_DIM

		elif i == curr:
			# ── Current step: fill bar shows progress ──
			var progress: float = _bm.get_step_progress(i)

			# Background = darker version of active color (unfilled portion)
			bg_rect.color = COLOR_ACTIVE_DIM

			if progress > 0.0:
				# Timed step — smooth fill from left to right
				fill.color = COLOR_ACTIVE
				fill.size = Vector2(seg_w * progress, bar_h)
			else:
				# Player-action step — gentle pulse to show it's waiting
				var pulse = 0.5 - 0.5 * cos(_pulse_time * TAU / 4.5)   # one slow breath every 4.5 s (calm, cozy)
				var pulse_color = COLOR_ACTIVE_DIM.lerp(COLOR_ACTIVE, pulse * 0.4)
				bg_rect.color = pulse_color
				fill.size = Vector2(0, bar_h)  # no fill bar, just the pulse

			lbl.add_theme_color_override("font_color", Color(0.1, 0.08, 0.05))

			var prereq_msg: String = prereqs[i] if i < prereqs.size() else ""
			if prereq_msg != "":
				prereq_lbl.text = prereq_msg
				prereq_lbl.visible = not _bm.is_souring()   # the button says it
				active_prereq = prereq_msg
			else:
				prereq_lbl.visible = false

		else:
			# ── Future step: dark, no fill ──
			fill.size = Vector2(0, bar_h)
			var prereq_msg: String = prereqs[i] if i < prereqs.size() else ""
			if prereq_msg != "":
				bg_rect.color = COLOR_BLOCKED.lerp(COLOR_PENDING, 0.5)
				prereq_lbl.text = prereq_msg
				prereq_lbl.visible = true
			else:
				bg_rect.color = COLOR_PENDING
				prereq_lbl.visible = false
			lbl.add_theme_color_override("font_color", COLOR_TEXT_DIM)

	if active_prereq != "":
		_status_label.text = active_prereq
		_status_label.add_theme_color_override("font_color", COLOR_ACTIVE if _bm.is_souring() else COLOR_BLOCKED)
	else:
		_status_label.text = ""

	# Update lauter button visibility and text
	_refresh_lauter_button()

# ─── Lauter Button ──────────────────────────────────────────────────────
func _refresh_lauter_button() -> void:
	if _lauter_btn == null or _bm == null:
		return
	if not _bm.is_brewing or _bm.current_step != BrewhouseManager.BrewStep.LAUTER:
		_lauter_btn.visible = false
		return

	_lauter_btn.visible = true
	if _bm.get_active_lauter() != null:
		var pct = int(_bm.get_active_lauter().wort_collected)
		_lauter_btn.text = "Adjust Flow (%d%%)" % pct
		_lauter_btn.disabled = false
	elif _bm.is_souring():
		var sour: bool = _bm.sour_ph() <= SourBeer.SOUR_HIGH
		_lauter_btn.text = ("Uncover (pH %.1f)" if sour else "Souring: pH %.1f") % _bm.sour_ph()
		_lauter_btn.disabled = not sour
	else:
		var prereq = _bm.check_prereq(BrewhouseManager.BrewStep.LAUTER)
		_lauter_btn.text = "Start Lautering"
		_lauter_btn.disabled = prereq != ""
		if prereq != "":
			_lauter_btn.tooltip_text = prereq

func _on_lauter_btn_pressed() -> void:
	if _bm == null or not _bm.is_brewing:
		return
	if _bm.get_active_lauter() != null:
		_open_lauter_flow_panel()
	elif _bm.is_souring():
		_bm.uncover_mash()
	else:
		_bm.start_lauter()

func _open_lauter_flow_panel() -> void:
	if _bm == null or _bm.get_active_lauter() == null:
		return
	if get_tree().current_scene.find_child("LauterFlowPanel", true, false) != null:
		return
	var panel_script = load("res://scripts/brewing/lauter_flow_panel.gd")
	var panel = CanvasLayer.new()
	panel.set_script(panel_script)
	get_tree().current_scene.add_child(panel)
	panel.bind_to_lauter(_bm.get_active_lauter())

# ─── Binding ─────────────────────────────────────────────────────────────
func bind_to_manager(bm: BrewhouseManager) -> void:
	_bm = bm
	_recipe_label.text = "BREW DAY — %s" % bm.active_recipe.get("name", "Unknown")

	bm.step_changed.connect(_on_step_changed)
	bm.mash_rest_started.connect(_on_mash_rest_started)
	bm.mash_rest_complete.connect(_on_mash_rest_complete)
	bm.lauter_blocked.connect(_on_lauter_blocked)
	bm.lauter_started.connect(_on_lauter_started)
	bm.lauter_finished.connect(_on_lauter_finished)
	bm.brew_complete.connect(_on_brew_complete)
	bm.prereq_status_changed.connect(_on_prereq_changed)
	bm.whirlpool_rest_complete.connect(_on_whirlpool_rest_done)

	_refresh_steps()

func _on_step_changed(_step: int) -> void:
	# Stop whirlpool flashing once we move past KNOCKOUT (brew is done)
	if _step > BrewhouseManager.BrewStep.KNOCKOUT:
		_whirlpool_rest_flashing = false
	_refresh_steps()

func _on_mash_rest_started(duration: float) -> void:
	_mash_rest_timer_active = true
	_mash_rest_remaining = duration
	_timer_label.text = "Mash Rest: %.1f s" % duration

func _on_mash_rest_complete() -> void:
	_mash_rest_timer_active = false
	_timer_label.text = "Mash Rest: Done!"
	if is_inside_tree():
		await get_tree().create_timer(1.5).timeout
		if is_instance_valid(_timer_label):
			_timer_label.text = ""

func _on_lauter_blocked(reason: String) -> void:
	_status_label.text = reason
	_status_label.add_theme_color_override("font_color", COLOR_BLOCKED)

func _on_lauter_started() -> void:
	_status_label.text = "Lautering..."
	_status_label.add_theme_color_override("font_color", COLOR_ACTIVE)

func _on_lauter_finished(_result: Dictionary) -> void:
	_status_label.text = ""

func _on_brew_complete(batch: Dictionary) -> void:
	# The player's own batch settles the brew-day advice they read. A stuck
	# mash, DMS from over-resting — the outcome verifies or discredits what
	# they studied. (Fermentation-stage claims get tested from later hooks.)
	var rs = get_node_or_null("/root/ResearchState")
	if rs and rs.has_method("verify_from_batch"):
		rs.verify_from_batch(batch)

	_recipe_label.text = "BREW DAY — COMPLETE!"
	_timer_label.text = ""
	_status_label.text = "Beer transferred to fermentor"
	_status_label.add_theme_color_override("font_color", COLOR_DONE)
	# Fill all segments to green
	for i in range(STEP_COUNT):
		_step_bg_rects[i].color = COLOR_DONE
		_step_fill_rects[i].color = COLOR_DONE
		_step_fill_rects[i].size.x = _seg_widths[i] if i < _seg_widths.size() else 100.0
	if is_inside_tree():
		await get_tree().create_timer(3.0).timeout
		if is_instance_valid(self):
			queue_free()

func _on_prereq_changed() -> void:
	_refresh_steps()

func _on_whirlpool_rest_done() -> void:
	_whirlpool_rest_flashing = true

## Call this to stop the whirlpool flash (e.g. when KO starts).
func stop_whirlpool_flash() -> void:
	_whirlpool_rest_flashing = false
