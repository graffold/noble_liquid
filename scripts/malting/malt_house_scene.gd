# malt_house_scene.gd — root of malt_house.tscn.
#
# Drives the VISUAL malting run. A batch processes automatically over the day
# (logic lives in MaltHouseState), and this controller shows it moving through
# the line so the player sees progress whenever they check in:
#   Steeping   → grain sits in the steep tank
#   Germinating→ grain spread on the germination bed
#   Drying     → grain on the drying floor
#   Kilning    → grain in the kiln + flickering flames
#   Ready      → roasted grain waiting in the kiln (collect at the steep tank)
extends Node2D

var _mh
var _last_stage: int = -99
var _flicker_t: float = 0.0

var _steep_grain: ColorRect
var _germ_grain: ColorRect
var _dry_grain: ColorRect
var _kiln_grain: ColorRect
var _fire_node: ColorRect
var _flames: Array = []
var _ready_glow: ColorRect   # warm halo around the kiln when the malt is ready

# Always-on-screen stage banner so the player can never miss what stage the
# batch is in (grain in the tanks alone can be easy to overlook).
var _banner: CanvasLayer
var _banner_title: Label
var _step_labels: Array = []

# Floating world button over the kiln when the batch is done — the prominent
# "collect it now" cue (mirrors the brewery's Push-Out-Filter button).
var _kiln_node: Node2D
var _ready_btn: Button
# Same idea for the SW flaking station.
var _flake_node: Node2D
var _flake_btn: Button

const STEP_NAMES: Array = ["1 · Steeping", "2 · Germinating", "3 · Drying", "4 · Kilning"]
const KILN_GRAIN_ROASTING := Color(0.5, 0.34, 0.2)
const KILN_GRAIN_DONE := Color(0.3, 0.19, 0.11)

func _ready() -> void:
	_mh = get_node_or_null("/root/MaltHouseState")
	_flake_node = get_node_or_null("World/FlakeArea")
	RoomFloor.lay(get_node_or_null("World"), "malt_quarry")   # red-brown quarry tile
	_build_visuals()
	_build_banner()
	_apply_stage(_current_stage())
	if _mh and _mh.has_signal("batch_changed"):
		_mh.batch_changed.connect(func(): _apply_stage(_current_stage()))

func _current_stage() -> int:
	return _mh.stage() if _mh else -1

func _build_visuals() -> void:
	var steep = get_node_or_null("World/SteepTank")
	if steep:
		_steep_grain = _make_rect(steep, Vector2(-50, 8), Vector2(100, 52), Color(0.55, 0.46, 0.26))
	var germ = get_node_or_null("World/GerminationBed")
	if germ:
		_germ_grain = _make_rect(germ, Vector2(-130, -6), Vector2(260, 38), Color(0.62, 0.62, 0.36))
	var dry = get_node_or_null("World/DryingFloor")
	if dry:
		_dry_grain = _make_rect(dry, Vector2(-78, -40), Vector2(156, 80), Color(0.78, 0.66, 0.4))
	var kiln = get_node_or_null("World/Kiln")
	_kiln_node = kiln
	if kiln:
		# Warm halo behind the kiln — pulses when the batch is ready to package.
		_ready_glow = _make_rect(kiln, Vector2(-108, -118), Vector2(216, 236), Color(1.0, 0.55, 0.15, 0.0))
		_ready_glow.z_index = -1
		_kiln_grain = _make_rect(kiln, Vector2(-45, -28), Vector2(90, 46), KILN_GRAIN_ROASTING)
		# The scene's static Fire rect — we control it (off unless kilning).
		_fire_node = kiln.get_node_or_null("Fire")
		if _fire_node:
			_fire_node.visible = false
		# Extra flicker flames over the firebox (kiln Fire sits at y 30..75).
		for i in 3:
			var fx := _make_rect(kiln, Vector2(-48.0 + i * 34.0, 40.0), Vector2(26, 34),
				Color(0.95, 0.5, 0.15))
			_flames.append(fx)

func _uses_3d_art() -> bool:
	return find_child("Art", true, false) is MaltMachineArt

func _make_rect(parent: Node, pos: Vector2, sz: Vector2, col: Color) -> ColorRect:
	var r := ColorRect.new()
	r.position = pos
	r.size = sz
	r.color = col
	r.z_index = 2   # draw above the station body so the grain is always visible
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.visible = false
	parent.add_child(r)
	return r

# ─── On-screen stage banner ───────────────────────────────────────────────────
func _build_banner() -> void:
	_banner = CanvasLayer.new()
	_banner.layer = 50
	add_child(_banner)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.offset_top = 14.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	panel.add_child(vb)

	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 15)
	vb.add_child(_banner_title)

	var steps := HBoxContainer.new()
	steps.alignment = BoxContainer.ALIGNMENT_CENTER
	steps.add_theme_constant_override("separation", 6)
	vb.add_child(steps)

	for i in STEP_NAMES.size():
		if i > 0:
			var arrow := Label.new()
			arrow.text = "→"
			arrow.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5))
			steps.add_child(arrow)
		var l := Label.new()
		l.text = STEP_NAMES[i]
		l.add_theme_font_size_override("font_size", 14)
		steps.add_child(l)
		_step_labels.append(l)

	_banner.visible = false

func _update_banner(st: int) -> void:
	if _banner == null:
		return
	if st < 0:
		_banner.visible = false
		return
	_banner.visible = true

	var malt := ""
	if _mh and not _mh.batch.is_empty():
		malt = String(_mh.batch.get("malt_display", ""))

	if st == MaltHouseState.STAGE_READY:
		_banner_title.text = "✓ %s — Ready to collect / package" % malt
		_banner_title.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
		for l in _step_labels:
			l.add_theme_color_override("font_color", Color(0.5, 0.9, 0.5))
	else:
		_banner_title.text = "Malting: %s — ready tomorrow morning" % malt
		_banner_title.add_theme_color_override("font_color", Color(0.95, 0.88, 0.6))
		for i in _step_labels.size():
			var active := (i == st)
			_step_labels[i].add_theme_color_override("font_color",
				Color(1.0, 0.95, 0.4) if active else Color(0.55, 0.52, 0.45))

func _apply_stage(st: int) -> void:
	_last_stage = st
	if _uses_3d_art():
		# the 3D machines (MaltMachineArt) show grain, fire and motion themselves
		for r in [_steep_grain, _germ_grain, _dry_grain, _kiln_grain, _fire_node]:
			if r: r.visible = false
		for fx in _flames:
			fx.visible = false
		if _ready_glow:
			_ready_glow.visible = (st == MaltHouseState.STAGE_READY)
		_update_banner(st)
		_update_ready_button(st)
		return
	if _steep_grain: _steep_grain.visible = (st == MaltHouseState.STAGE_STEEP)
	if _germ_grain:  _germ_grain.visible  = (st == MaltHouseState.STAGE_GERM)
	if _dry_grain:   _dry_grain.visible   = (st == MaltHouseState.STAGE_DRY)
	if _kiln_grain:
		_kiln_grain.visible = (st == MaltHouseState.STAGE_KILN or st == MaltHouseState.STAGE_READY)
		_kiln_grain.color = KILN_GRAIN_DONE if st == MaltHouseState.STAGE_READY else KILN_GRAIN_ROASTING
	var kiln_on := (st == MaltHouseState.STAGE_KILN)
	if _fire_node:
		_fire_node.visible = kiln_on
	for fx in _flames:
		fx.visible = kiln_on
	if _ready_glow:
		_ready_glow.visible = (st == MaltHouseState.STAGE_READY)
	_update_banner(st)
	_update_ready_button(st)

# ─── Floating "Ready to Package" button over the kiln ─────────────────────────
func _update_ready_button(st: int) -> void:
	if st == MaltHouseState.STAGE_READY:
		_show_ready_button()
	else:
		_hide_ready_button()

func _show_ready_button() -> void:
	if _kiln_node == null:
		return
	if _ready_btn != null and is_instance_valid(_ready_btn):
		_ready_btn.global_position = _kiln_node.global_position + Vector2(-95, -162)
		return
	_ready_btn = Button.new()
	_ready_btn.text = "✓ Ready to Package"
	_ready_btn.custom_minimum_size = Vector2(190, 44)
	_ready_btn.add_theme_font_size_override("font_size", 14)
	_ready_btn.add_theme_color_override("font_color", Color(0.95, 0.95, 0.85))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.15, 0.28, 0.12, 0.92)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.45, 0.85, 0.35, 0.9)
	_ready_btn.add_theme_stylebox_override("normal", sb)
	var sbh := sb.duplicate() as StyleBoxFlat
	sbh.bg_color = Color(0.2, 0.38, 0.16, 0.97)
	sbh.border_color = Color(0.55, 0.95, 0.4, 1.0)
	_ready_btn.add_theme_stylebox_override("hover", sbh)
	_ready_btn.z_index = 20
	_ready_btn.pressed.connect(_on_ready_pressed)
	get_tree().current_scene.add_child(_ready_btn)
	_ready_btn.global_position = _kiln_node.global_position + Vector2(-95, -162)

func _hide_ready_button() -> void:
	if _ready_btn != null and is_instance_valid(_ready_btn):
		_ready_btn.queue_free()
	_ready_btn = null

func _on_ready_pressed() -> void:
	# Open the kiln's collect/package panel (same as pressing E there).
	var line = get_tree().current_scene.find_child("MaltingLineKiln", true, false)
	if line and line.has_method("interact_from_manager"):
		line.interact_from_manager()

# ─── Floating "Ready to Package" button over the flaking station ──────────────
func _update_flake_button() -> void:
	var fs = get_node_or_null("/root/FlakingState")
	if fs and fs.is_ready() and _flake_node != null:
		if _flake_btn != null and is_instance_valid(_flake_btn):
			_flake_btn.global_position = _flake_node.global_position + Vector2(-95, -140)
			return
		_flake_btn = _make_green_btn("✓ Flakes Ready", _on_flake_pressed)
		get_tree().current_scene.add_child(_flake_btn)
		_flake_btn.global_position = _flake_node.global_position + Vector2(-95, -140)
	else:
		if _flake_btn != null and is_instance_valid(_flake_btn):
			_flake_btn.queue_free()
		_flake_btn = null

func _on_flake_pressed() -> void:
	var line = get_tree().current_scene.find_child("FlakingLine", true, false)
	if line and line.has_method("interact_from_manager"):
		line.interact_from_manager()

func _make_green_btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(190, 44)
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", Color(0.95, 0.95, 0.85))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.15, 0.28, 0.12, 0.92)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.45, 0.85, 0.35, 0.9)
	b.add_theme_stylebox_override("normal", sb)
	var sbh := sb.duplicate() as StyleBoxFlat
	sbh.bg_color = Color(0.2, 0.38, 0.16, 0.97)
	sbh.border_color = Color(0.55, 0.95, 0.4, 1.0)
	b.add_theme_stylebox_override("hover", sbh)
	b.z_index = 20
	b.pressed.connect(cb)
	return b

func _process(delta: float) -> void:
	_update_flake_button()
	var st := _current_stage()
	if st != _last_stage:
		_apply_stage(st)
	if st == MaltHouseState.STAGE_KILN:
		_flicker_t += delta
		for i in _flames.size():
			var fx: ColorRect = _flames[i]
			var h := 26.0 + 14.0 * (0.5 + 0.5 * sin(_flicker_t * 8.0 + float(i) * 1.7))
			fx.size.y = h
			fx.position.y = 78.0 - h   # flames rise from the firebox bottom
	elif st == MaltHouseState.STAGE_READY and _ready_glow:
		# Gently pulse the warm "ready to package" halo.
		_flicker_t += delta
		var a := 0.22 + 0.18 * (0.5 + 0.5 * sin(_flicker_t * 3.0))
		_ready_glow.color = Color(1.0, 0.55, 0.15, a)
