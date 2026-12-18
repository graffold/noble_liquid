# day_night_cycle.gd — Autoload singleton. Add to Project > Autoload as "DayNightCycle"
# Applies a CanvasModulate tint to the entire scene based on TimeManager's hour.
# The tint smoothly transitions between dawn, day, dusk, and night colors.
extends Node

# TEMPORARY testing toggle — set back to false to restore the day/night
# tint. Forces full daylight (no tint) regardless of `enabled` or whatever
# any scene's _ready() sets it to (main_scene.gd/taproom_scene.gd both force
# `enabled = true` on load, so flipping just `enabled` off wouldn't stick —
# this is checked first and wins outright).
const DEBUG_FORCE_NO_TINT := false

# ── Colour palette for each phase of day ──
# These tint the ENTIRE screen via CanvasModulate. White = no tint (full daylight).
# Night colours are kept bright enough to walk around in (moonlight), with the
# player's lantern (below) lighting up what's close.
const COLOR_MIDNIGHT := Color(0.30, 0.32, 0.48, 1.0)   # deep blue moonlight
const COLOR_PREDAWN  := Color(0.38, 0.36, 0.50, 1.0)   # purple-ish early morning
const COLOR_DAWN     := Color(0.85, 0.65, 0.50, 1.0)   # warm sunrise orange
const COLOR_MORNING  := Color(0.95, 0.92, 0.85, 1.0)   # soft warm morning
const COLOR_MIDDAY   := Color(1.0,  1.0,  1.0,  1.0)   # full bright (no tint)
const COLOR_AFTERNOON:= Color(0.98, 0.95, 0.88, 1.0)   # slightly warm afternoon
const COLOR_GOLDEN   := Color(0.95, 0.80, 0.55, 1.0)   # golden hour
const COLOR_DUSK     := Color(0.70, 0.45, 0.40, 1.0)   # sunset reds
const COLOR_EVENING  := Color(0.42, 0.37, 0.54, 1.0)   # purple twilight
const COLOR_NIGHT    := Color(0.32, 0.34, 0.50, 1.0)   # night (moonlit)

# Player lantern: a soft warm light that follows the player at night.
const LANTERN_ENERGY := 0.85
const LANTERN_SCALE := 5.0          # × the 256 px gradient → ~1280 px across
const LANTERN_COLOR := Color(1.0, 0.88, 0.70)

# Hour-to-colour keyframes. The system lerps between adjacent entries.
# Each entry: [hour, Color]
var _keyframes: Array = [
	[0,  COLOR_MIDNIGHT],
	[4,  COLOR_MIDNIGHT],
	[5,  COLOR_PREDAWN],
	[6,  COLOR_DAWN],
	[7,  COLOR_MORNING],
	[9,  COLOR_MIDDAY],
	[14, COLOR_MIDDAY],
	[16, COLOR_AFTERNOON],
	[18, COLOR_GOLDEN],
	[19, COLOR_DUSK],
	[20, COLOR_EVENING],
	[21, COLOR_NIGHT],
	[24, COLOR_MIDNIGHT],  # wraps back to midnight
]

var _canvas_modulate: CanvasModulate = null
var _lantern: PointLight2D = null
var _lantern_tex: GradientTexture2D = null

# The current tint colour (exposed so other systems can read it)
var current_tint: Color = COLOR_MIDDAY

# Whether the cycle is enabled (can be toggled for indoor scenes, menus, etc.)
var enabled: bool = true


func _ready() -> void:
	# We create the CanvasModulate dynamically so it lives in the scene tree
	# and affects every CanvasItem. We'll add it to the current scene when
	# the scene is ready.
	call_deferred("_setup_modulate")

	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		tm.hour_changed.connect(_on_hour_changed)


func _setup_modulate() -> void:
	# Create a CanvasModulate as a child of the current scene root
	_ensure_modulate()


func _ensure_modulate() -> void:
	if is_instance_valid(_canvas_modulate):
		return
	var scene_root = get_tree().current_scene
	if scene_root == null:
		return
	# Check if one already exists
	var existing = scene_root.find_child("DayNightModulate", true, false)
	if existing and existing is CanvasModulate:
		_canvas_modulate = existing
		return
	_canvas_modulate = CanvasModulate.new()
	_canvas_modulate.name = "DayNightModulate"
	scene_root.add_child(_canvas_modulate)


func _process(_delta: float) -> void:
	if DEBUG_FORCE_NO_TINT or not enabled:
		_ensure_modulate()
		if is_instance_valid(_canvas_modulate):
			_canvas_modulate.color = Color.WHITE
		_update_lantern(0.0)
		return

	_ensure_modulate()

	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return

	# Use fractional hour for smooth transitions (hour + minute fraction)
	var fractional_hour: float = tm.hour + (fmod(tm.minute_of_day, 60.0) / 60.0)
	current_tint = _sample_color(fractional_hour)

	if is_instance_valid(_canvas_modulate):
		_canvas_modulate.color = current_tint
	_update_lantern(night_amount())


## 0 in daylight → 1 at full night (from the current tint). Other systems
## (e.g. the brewery exterior's window glow) fade with this.
func night_amount() -> float:
	if DEBUG_FORCE_NO_TINT or not enabled:
		return 0.0
	var night_lum := COLOR_NIGHT.get_luminance()
	return clampf((0.9 - current_tint.get_luminance()) / (0.9 - night_lum), 0.0, 1.0)


## A soft warm light that rides on the player at night so you can always see
## what's around you. Lives on whatever node is called "Player" in the scene.
func _update_lantern(amount: float) -> void:
	if not is_instance_valid(_lantern):
		if amount <= 0.01:
			return
		var scene_root = get_tree().current_scene
		if scene_root == null:
			return
		var player = scene_root.find_child("Player", true, false)
		if not (player is Node2D):
			return
		_lantern = player.get_node_or_null("NightLantern") as PointLight2D
		if _lantern == null:
			_lantern = PointLight2D.new()
			_lantern.name = "NightLantern"
			_lantern.texture = _lantern_texture()
			_lantern.texture_scale = LANTERN_SCALE
			_lantern.color = LANTERN_COLOR
			_lantern.shadow_enabled = false
			player.add_child(_lantern)
	_lantern.energy = LANTERN_ENERGY * amount
	_lantern.enabled = amount > 0.01


func _lantern_texture() -> GradientTexture2D:
	if _lantern_tex:
		return _lantern_tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.75))
	g.add_point(0.7, Color(1, 1, 1, 0.22))
	_lantern_tex = GradientTexture2D.new()
	_lantern_tex.gradient = g
	_lantern_tex.fill = GradientTexture2D.FILL_RADIAL
	_lantern_tex.fill_from = Vector2(0.5, 0.5)
	_lantern_tex.fill_to = Vector2(1.0, 0.5)
	_lantern_tex.width = 256
	_lantern_tex.height = 256
	return _lantern_tex


func _on_hour_changed(_hour: int) -> void:
	# This is mostly handled by _process for smooth lerping,
	# but we can use this signal for other gameplay triggers.
	pass


## Sample the colour gradient at a given fractional hour (0.0 – 24.0)
func _sample_color(h: float) -> Color:
	# Find the two keyframes we're between
	for i in range(_keyframes.size() - 1):
		var kf_a = _keyframes[i]
		var kf_b = _keyframes[i + 1]
		if h >= kf_a[0] and h <= kf_b[0]:
			var range_size = kf_b[0] - kf_a[0]
			if range_size <= 0:
				return kf_a[1]
			var t = (h - kf_a[0]) / range_size
			return kf_a[1].lerp(kf_b[1], t)
	# Fallback
	return COLOR_MIDDAY


## Returns a human-readable time-of-day label (for HUD display)
func time_of_day_label() -> String:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return ""
	var h = tm.hour
	if h < 5:   return "Night"
	if h < 7:   return "Dawn"
	if h < 12:  return "Morning"
	if h < 14:  return "Midday"
	if h < 17:  return "Afternoon"
	if h < 19:  return "Evening"
	if h < 21:  return "Dusk"
	return "Night"


## Returns how "dark" it currently is (0.0 = full daylight, 1.0 = pitch dark)
## Useful for gameplay systems that care about light level.
func darkness_level() -> float:
	var brightness = (current_tint.r + current_tint.g + current_tint.b) / 3.0
	return clamp(1.0 - brightness, 0.0, 1.0)
