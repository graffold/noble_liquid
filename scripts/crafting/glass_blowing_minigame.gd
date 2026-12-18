# glass_blowing_minigame.gd
# Full-screen "shape the glass" minigame for the Glass Blowing Station.
#
# THE BLOW (per attempt):
#   - HOLD [E] to blow. A breath gauge ramps 0->1 over BREATH_RAMP_TIME while
#     held. Breath depth AT RELEASE picks which zone this blow shapes:
#     short taps hit the rim (zone 0), holding longer reaches deeper zones,
#     a full hold reaches the base (last zone) — "short blows = top, deep
#     breaths = bottom", per design.
#   - While still holding [E], hold [W]/[S] (either — "up and down, gravity")
#     to ELONGATE the zone the breath is currently pointing at; hold [A]/[D]
#     (either — "spinning") to WIDEN it. Both accumulate live and can be
#     combined in one blow.
#   - RELEASE [E] to commit the blow. Overdoing either accumulator in a
#     single blow (held too long) CRACKS the glass instantly — wasted, no
#     result. Short of that, the blow always lands.
#   - [F] — the wood-plank tool: straightens the last-blown zone's width
#     toward its neighbors' average. Free, unlimited, doesn't cost a blow.
#   - Blows are LIMITED (tier-scaled: 5 for a 3-zone glass, 8 for a 5-zone
#     one). Running out auto-finishes; [Space] finishes early once at least
#     one blow has landed.
#
# SCORING: average per-zone width+height deviation from the recipe's target
# silhouette, forgiven by GlassblowingSkill.success_tolerance() (widens with
# practice). Every non-cracked finish yields a real glass + a 0..1 score —
# there's no separate "too bad to count" floor.
#
# Emits `glass_blowing_complete({completed, cracked, glass_var, score, tier})`.
# `completed:false` means the player left before any blow resolved (bailed,
# nothing consumed by the caller). Any resolved attempt (cracked or not) is
# `completed:true`.
extends CanvasLayer
class_name GlassBlowingMinigame

signal glass_blowing_complete(result: Dictionary)

const BREATH_RAMP_TIME: float = 1.8    # seconds to ramp breath 0->1 while held
const ELONGATE_RATE: float = 0.28      # height delta per second of W/S held
const WIDEN_RATE: float = 0.28         # width delta per second of A/D held
const CRACK_DELTA: float = 0.55        # single-blow accumulated delta that cracks it
const PLANK_BLEND: float = 0.6         # how strongly [F] pulls a zone toward its neighbors
const WOOD_SHRINK_STEP: float = 0.03   # [G] wooden paddle: width removed per press (fine-tune down)
const FOOT_HIDE_OZ: float = 2.0        # oz of shortfall a heavy foot masks (see ServeScore)
# No blow limit — the player blows as many times as they like and decides when
# the glass is done via the "Finish & Anneal" button (or [Space]). The only
# failure is over-blowing a single zone (crack). A "peek" tap with no direction
# held shapes nothing.
# Starting "gather" width per zone — a narrow tube all the way down, so EVERY
# zone starts well under most target widths and the player has to blow each
# one out. Widening only ADDS width, so starting narrow keeps all zones in play.
const NEUTRAL_WIDTH: float = 0.22
# Starting "gather" height, as a FRACTION of an even zone split (1/zone_count).
# A real gather is a small blob, not already the full height of the finished
# piece — the base zone used to need almost no elongating since the even
# split already landed close to most targets. Scaling every zone's start down
# means the player has to genuinely blow the whole thing longer AND wider,
# not just widen it. Elongating only ADDS height, same reasoning as width.
const NEUTRAL_HEIGHT_FRACTION: float = 0.55
const SCORE_DEV_SCALE: float = 0.25    # deviation that maps to a score of 0 (tightened so shaping matters)
const WIDTH_WEIGHT: float = 0.7        # width profile dominates the score…
const HEIGHT_WEIGHT: float = 0.3       # …height/elongation is a lighter factor

# ─── Colorant dip — real glassmaking colors, chosen before shaping starts ────
# Crushed metal-oxide colorant, dipped + rolled into the gather. Grounded in
# real glass chemistry: cobalt is a powerful blue even at trace amounts,
# copper gives turquoise/green, iron gives green, nickel gives a
# brown/violet/grey, gold gives the prized cranberry "gold ruby" red.
const COLORANT_ORDER := ["copper", "cobalt_ore", "iron_ore", "nickel_ore", "gold_dust"]
const COLORANT_COLORS := {
	"copper":     Color(0.15, 0.55, 0.45),
	"cobalt_ore": Color(0.10, 0.20, 0.65),
	"iron_ore":   Color(0.30, 0.42, 0.16),
	"nickel_ore": Color(0.40, 0.25, 0.35),
	"gold_dust":  Color(0.62, 0.14, 0.26),
}
const COLORANT_LABELS := {
	"copper":     "Copper (Turquoise)",
	"cobalt_ore": "Cobalt (Blue)",
	"iron_ore":   "Iron (Green)",
	"nickel_ore": "Nickel (Plum)",
	"gold_dust":  "Gold Dust (Cranberry)",
}
# The "type of roll" IS the pattern picker — real dip-and-roll produces
# streaks, speckles, or feathered gradients, never a flat uniform tint.
const PATTERN_STYLES := ["speckle", "streak", "feather"]
const PATTERN_LABELS := {"speckle": "Speckle Roll", "streak": "Streak Roll", "feather": "Feather Roll"}

var _target_widths: Array = []
var _target_heights: Array = []
var _cur_widths: Array = []
var _cur_heights: Array = []
var _zone_count: int = 3
var _blows_done: int = 0               # how many shaping blows the player has made (no cap)
var _last_zone: int = -1
var _sel_zone: int = -1                # zone the [F]/[G] tools act on (rim=0 … base=N-1)
var _tool_hold: String = ""            # "" | "plank" | "paddle": a wooden tool is being aimed

var _breath: float = 0.0
var _armed: bool = false               # ignores the opening [E] press, like the pour minigame
var _elongate_time: float = 0.0
var _widen_time: float = 0.0

var _glass_var: String = ""
var _glass_name: String = ""
var _tier: int = 1
var _closed: bool = false
var _finished: bool = false
var _shaping_done: bool = false        # true once Done is hit — enters the etch step, blows locked
var _dip_done: bool = false            # true once the colorant/pattern picker is confirmed — shaping unlocked
var _colorant_metal: String = ""       # "" / "none" = clear glass; otherwise a COLORANT_COLORS key
var _pattern_style: String = ""        # "speckle" | "streak" | "feather"; meaningless when metal is empty
var _pattern_seed: int = 0             # rolled once per dip, keeps the pattern stable across redraws
var _colorant_metal_keys: Array = ["none"]   # OptionButton index -> colorant key
var _has_foot: bool = false            # a heavy foot/stem — hides a short pour from customers
var _etch_mode: String = "none"        # "none" | "embossed" (logo raised in the clear glass, GlassRelief)
var _outline_width: float = 3.0        # embedded outline thickness (px)
var _logo_raw: Texture2D = null        # brewery logo in its designed colors
var _logo_white: Texture2D = null      # brewery logo as a white silhouette (source for the outline)
var _logo_outline: Texture2D = null    # white outline-only of all vinyls/words at _outline_width
var _logo_design_dict: Dictionary = {} # the brewery-logo design, kept to re-render the outline
var _relief_cache: Dictionary = {}     # etch mode -> GlassRelief texture of the current logo
const _OUTLINE_RENDER_SCALE: float = 2.5   # px multiplier from the 1–6 slider to the 512px render

var _title_label: Label
var _instr_label: Label
var _result_label: Label
var _blows_label: Label
var _breath_bar: ProgressBar
var _zone_ticks: HBoxContainer
var _shape_draw: Control
var _dip_box: VBoxContainer      # holds the colorant/pattern picker (shown before shaping starts)
var _colorant_opt: OptionButton  # colorant metal, filtered to in-stock items + always-available "None"
var _pattern_opt: OptionButton   # Speckle / Streak / Feather — disabled when colorant is "None"
var _dip_button: Button          # "Dip & Roll to Begin"
var _foot_check: CheckButton     # "Add Foot" — heavy base that hides a short pour
var _finish_button: Button       # "Done — Shape Complete" (blowing phase)
var _etch_box: VBoxContainer     # holds the etch-phase controls (hidden while blowing)
var _style_opt: OptionButton     # None / Colored / Etched Outline
var _outline_row: HBoxContainer  # outline-size control (shown only for Etched Outline)
var _outline_spin: SpinBox
var _logo_size_row: HBoxContainer # logo-size control (shown whenever a logo is on)
var _logo_size_spin: SpinBox
var _anneal_button: Button       # "Place in Annealing Oven" (etch phase, finalizes)

# ─── Custom drawing: target (dashed) + current (solid) silhouette ───────────
class GlassShapeDraw extends Control:
	var target_widths: Array = []
	var target_heights: Array = []
	var cur_widths: Array = []
	var cur_heights: Array = []
	var highlight_zone: int = -1
	## Brewery logo drawn onto the glass while `show_logo` is on (the etch step).
	## `logo_tex` is either the colored logo or its white outline (chosen by the
	## etch UI). `logo_offset` is the player's click-drag position on the glass.
	var logo_tex: Texture2D = null
	var show_logo: bool = false
	var logo_offset: Vector2 = Vector2.ZERO
	var logo_scale: float = 1.0        # player-set logo size multiplier (etch step)
	var _dragging_logo: bool = false
	## A heavy foot/stem drawn under the glass — feels substantial, hides a short pour.
	var has_foot: bool = false
	## Colorant dip — alpha 0 (transparent) means no colorant, clear glass.
	var colorant_color: Color = Color(0, 0, 0, 0)
	var pattern_style: String = ""   # "speckle" | "streak" | "feather" | ""
	var pattern_seed: int = 0        # stable across redraws within one dip
	const MAX_HALF_WIDTH: float = 110.0
	const TOTAL_HEIGHT_PX: float = 300.0
	const GLASS_COLOR: Color = Color(0.95, 0.55, 0.15, 0.55)
	const TARGET_COLOR: Color = Color(0.6, 0.85, 1.0, 0.55)

	func _draw() -> void:
		if cur_widths.is_empty():
			return
		var origin := Vector2(size.x * 0.5, size.y * 0.5 - TOTAL_HEIGHT_PX * 0.5)
		if has_foot:
			_draw_foot(origin)
		_draw_target(origin)
		_draw_current(origin)
		if show_logo and logo_tex != null:
			_draw_logo()
		if highlight_zone >= 0 and highlight_zone < cur_widths.size():
			_draw_zone_highlight(origin, highlight_zone)

	## Draw a heavy stem + foot disk below the glass base.
	func _draw_foot(origin: Vector2) -> void:
		var ys := _zone_bounds(cur_heights)
		var base_y := origin.y + float(ys[ys.size() - 1])
		var base_hw: float = float(cur_widths[cur_widths.size() - 1]) * MAX_HALF_WIDTH
		var stem_h := 22.0
		var stem_w := maxf(10.0, base_hw * 0.28)
		var col := Color(0.9, 0.55, 0.2, 0.6)
		# stem
		draw_rect(Rect2(origin.x - stem_w, base_y, stem_w * 2.0, stem_h), col, true)
		# foot disk (a fat, heavy base)
		var foot_hw := maxf(base_hw * 0.95, 34.0)
		draw_rect(Rect2(origin.x - foot_hw, base_y + stem_h, foot_hw * 2.0, 12.0), col, true)
		draw_line(Vector2(origin.x - foot_hw, base_y + stem_h), Vector2(origin.x + foot_hw, base_y + stem_h),
			Color(1.0, 0.85, 0.6, 0.9), 3.0, true)

	## Where/how big the logo is drawn on the glass — shared by _draw_logo and the
	## drag hit-test so they always agree. Centre = glass body middle + drag offset.
	func _logo_geometry() -> Dictionary:
		var origin := Vector2(size.x * 0.5, size.y * 0.5 - TOTAL_HEIGHT_PX * 0.5)
		var center := origin + Vector2(0.0, TOTAL_HEIGHT_PX * 0.45) + logo_offset
		# Fit within ~70% of the narrowest body width so it starts inside the glass.
		var min_hw := MAX_HALF_WIDTH
		for w in cur_widths:
			min_hw = minf(min_hw, float(w) * MAX_HALF_WIDTH)
		# 70% of the narrowest body width is the DEFAULT fit; the player can then
		# scale it 40%–160% with the size control in the etch step.
		var target_w := maxf(40.0, min_hw * 2.0 * 0.7) * clampf(logo_scale, 0.4, 1.6)
		var tw: float = float(logo_tex.get_width()) if logo_tex else 1.0
		var th: float = float(logo_tex.get_height()) if logo_tex else 1.0
		var scale: float = target_w / maxf(1.0, tw)
		return {"center": center, "size": Vector2(tw * scale, th * scale)}

	func _draw_logo() -> void:
		var g := _logo_geometry()
		var c: Vector2 = g["center"]
		var sz: Vector2 = g["size"]
		draw_texture_rect(logo_tex, Rect2(c - sz * 0.5, sz), false, Color(1, 1, 1, 0.9))

	## Click-drag the logo to reposition it on the glass (etch step only).
	func _gui_input(event: InputEvent) -> void:
		if not show_logo or logo_tex == null:
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var g := _logo_geometry()
				var rect := Rect2(g["center"] - g["size"] * 0.5, g["size"])
				if rect.has_point(event.position):
					_dragging_logo = true
					accept_event()
			else:
				_dragging_logo = false
		elif event is InputEventMouseMotion and _dragging_logo:
			logo_offset += event.relative
			_clamp_logo_offset()
			queue_redraw()
			accept_event()

	## Glass half-width (px) at a vertical position `y_local` (0 = rim, TOTAL = base),
	## following the smooth anchor taper.
	func _glass_halfwidth_at(y_local: float) -> float:
		if cur_widths.is_empty():
			return MAX_HALF_WIDTH
		var ys := _zone_bounds(cur_heights)
		var total := maxf(float(ys[ys.size() - 1]), 0.001)
		return GlassBlowingMinigame.sample_width_at(cur_widths, cur_heights, clampf(y_local / total, 0.0, 1.0)) * MAX_HALF_WIDTH

	## Keep the whole logo box inside the glass silhouette (never off the rim/base
	## or out the tapered sides).
	func _clamp_logo_offset() -> void:
		if logo_tex == null or cur_widths.is_empty():
			return
		var sz: Vector2 = _logo_geometry()["size"]
		var total := TOTAL_HEIGHT_PX
		var margin := 5.0
		# Vertical: the logo's centre (0.45·total + offset.y) keeps the box on glass.
		var cy := 0.45 * total + logo_offset.y
		var cy_lo := sz.y * 0.5 + margin
		var cy_hi := total - sz.y * 0.5 - margin
		cy = (total * 0.5) if cy_lo > cy_hi else clampf(cy, cy_lo, cy_hi)
		logo_offset.y = cy - 0.45 * total
		# Horizontal: stay within the narrowest glass width across the logo's height.
		var y_top := clampf(cy - sz.y * 0.5, 0.0, total)
		var y_bot := clampf(cy + sz.y * 0.5, 0.0, total)
		var hw := minf(_glass_halfwidth_at(cy), minf(_glass_halfwidth_at(y_top), _glass_halfwidth_at(y_bot)))
		var xlim := maxf(0.0, hw - sz.x * 0.5 - margin)
		logo_offset.x = clampf(logo_offset.x, -xlim, xlim)

	func _zone_bounds(heights: Array) -> Array:
		var ys: Array = [0.0]
		var y := 0.0
		for h in heights:
			y += float(h) * TOTAL_HEIGHT_PX
			ys.append(y)
		return ys

	## Anchor y-position (px) for each zone's control point: rim at the very top,
	## base at the very bottom, interior zones at their vertical center.
	func _anchor_ys(heights: Array) -> Array:
		var ys := _zone_bounds(heights)
		var total := float(ys[ys.size() - 1])
		var n := heights.size()
		var out: Array = []
		for i in n:
			if i == 0:
				out.append(0.0)
			elif i == n - 1:
				out.append(total)
			else:
				out.append((float(ys[i]) + float(ys[i + 1])) * 0.5)
		return out

	## Smooth glass silhouette: each zone's width is one independent anchor point;
	## the wall slants linearly between anchors (rim→…→base). Widening one zone
	## moves only its anchor, so the middle stays put while still tapering to a
	## wider base.
	func _draw_target(origin: Vector2) -> void:
		var ay := _anchor_ys(target_heights)
		var pl: Array = []
		var pr: Array = []
		for i in target_widths.size():
			var hw: float = float(target_widths[i]) * MAX_HALF_WIDTH
			pl.append(origin + Vector2(-hw, float(ay[i])))
			pr.append(origin + Vector2(hw, float(ay[i])))
		for i in range(pl.size() - 1):
			_dashed(pl[i], pl[i + 1], TARGET_COLOR)
			_dashed(pr[i], pr[i + 1], TARGET_COLOR)
		_dashed(pl[0], pr[0], TARGET_COLOR)                            # rim
		_dashed(pl[pl.size() - 1], pr[pr.size() - 1], TARGET_COLOR)    # base

	func _draw_current(origin: Vector2) -> void:
		var ay := _anchor_ys(cur_heights)
		var pts_left: PackedVector2Array = PackedVector2Array()
		var pts_right: PackedVector2Array = PackedVector2Array()
		for i in cur_widths.size():
			var hw: float = float(cur_widths[i]) * MAX_HALF_WIDTH
			pts_left.append(origin + Vector2(-hw, float(ay[i])))
			pts_right.append(origin + Vector2(hw, float(ay[i])))
		var poly := PackedVector2Array()
		for p in pts_left: poly.append(p)
		for i in range(pts_right.size() - 1, -1, -1): poly.append(pts_right[i])
		draw_colored_polygon(poly, GLASS_COLOR)
		if pattern_style != "" and colorant_color.a > 0.0:
			match pattern_style:
				"speckle": _draw_speckle_pattern(poly)
				"streak":  _draw_streak_pattern(pts_left, pts_right)
				"feather": _draw_feather_pattern(poly)
		draw_polyline(pts_left, Color(1.0, 0.85, 0.6, 0.9), 3.0, true)
		draw_polyline(pts_right, Color(1.0, 0.85, 0.6, 0.9), 3.0, true)
		draw_line(pts_left[0], pts_right[0], Color(1.0, 0.9, 0.7, 0.9), 3.0, true)                                  # rim
		draw_line(pts_left[pts_left.size() - 1], pts_right[pts_right.size() - 1], Color(1.0, 0.9, 0.7, 0.9), 3.0, true)  # base

	## Real dip-and-roll: crushed colorant scattered across the gather, not a
	## flat tint. Speckles are RNG-seeded points kept only where they actually
	## land inside the current silhouette.
	func _draw_speckle_pattern(poly: PackedVector2Array) -> void:
		if poly.is_empty():
			return
		var rng := RandomNumberGenerator.new()
		rng.seed = pattern_seed
		var bounds := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			bounds = bounds.expand(p)
		var speck_col := Color(colorant_color.r, colorant_color.g, colorant_color.b, 0.85)
		var target := 20
		var placed := 0
		var attempts := 0
		while placed < target and attempts < target * 10:
			attempts += 1
			var pos := Vector2(
				rng.randf_range(bounds.position.x, bounds.position.x + bounds.size.x),
				rng.randf_range(bounds.position.y, bounds.position.y + bounds.size.y),
			)
			if Geometry2D.is_point_in_polygon(pos, poly):
				draw_circle(pos, rng.randf_range(2.5, 5.5), speck_col)
				placed += 1

	## Thin ribbons following the real vessel contour (not a generic straight
	## line) with a small per-streak horizontal jitter, like colorant streaked
	## in while rolling the gather.
	func _draw_streak_pattern(pts_left: PackedVector2Array, pts_right: PackedVector2Array) -> void:
		var n := pts_left.size()
		if n == 0:
			return
		var rng := RandomNumberGenerator.new()
		rng.seed = pattern_seed + 1000
		var streak_col := Color(colorant_color.r, colorant_color.g, colorant_color.b, 0.75)
		var streak_count := 4 + rng.randi_range(0, 2)
		for s in streak_count:
			var t: float = (float(s) + 0.5) / float(streak_count)
			var jitter: float = rng.randf_range(-0.08, 0.08)
			var frac: float = clampf(t + jitter, 0.03, 0.97)
			var strip_left: PackedVector2Array = PackedVector2Array()
			var strip_right: PackedVector2Array = PackedVector2Array()
			for i in n:
				var l: Vector2 = pts_left[i]
				var r: Vector2 = pts_right[i]
				var base: Vector2 = l.lerp(r, frac)
				var half_w: float = (r.x - l.x) * 0.035
				strip_left.append(base + Vector2(-half_w, 0.0))
				strip_right.append(base + Vector2(half_w, 0.0))
			var strip_poly := PackedVector2Array()
			for p in strip_left: strip_poly.append(p)
			for i in range(strip_right.size() - 1, -1, -1): strip_poly.append(strip_right[i])
			draw_colored_polygon(strip_poly, streak_col)

	## Feathered gradient: colorant pooled at the BASE fading to clear at the rim
	## (same as the pour glass + the Blender glass) — per-vertex colours by height,
	## blended by draw_polygon, no texture/UV needed.
	func _draw_feather_pattern(poly: PackedVector2Array) -> void:
		var n := poly.size()
		if n == 0:
			return
		var top: float = poly[0].y
		var bot: float = poly[0].y
		for p in poly:
			top = minf(top, p.y)
			bot = maxf(bot, p.y)
		var colors := PackedColorArray()
		for i in n:
			var t: float = pow(clampf((poly[i].y - top) / maxf(bot - top, 1.0), 0.0, 1.0), 1.6)
			colors.append(GLASS_COLOR.lerp(colorant_color, t))
		draw_polygon(poly, colors)

	func _draw_zone_highlight(origin: Vector2, zone: int) -> void:
		var ys := _zone_bounds(cur_heights)
		var hw: float = float(cur_widths[zone]) * MAX_HALF_WIDTH + 6.0
		draw_rect(Rect2(origin + Vector2(-hw, ys[zone]), Vector2(hw * 2.0, ys[zone + 1] - ys[zone])),
			Color(1.0, 1.0, 0.4, 0.15), true)

	func _dashed(a: Vector2, b: Vector2, col: Color) -> void:
		draw_dashed_line(a, b, col, 2.0, 6.0, true)

# ─── Lifecycle ───────────────────────────────────────────────────────────────
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 90
	set_meta("pad_prompts", {"[F]": "[X]", "[G]": "[Y]"})   # PadUI: plank X, paddle Y on a pad
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	_build_ui()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.03, 0.02, 0.97)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(bg)   # 12-08 chalkboard look instead of a black screen

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left = -300; panel.offset_right = 300
	panel.offset_top = -320;  panel.offset_bottom = 320
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title_label)

	_build_dip_picker_ui(vbox)

	_shape_draw = GlassShapeDraw.new()
	_shape_draw.custom_minimum_size = Vector2(0, 340)
	vbox.add_child(_shape_draw)

	_breath_bar = ProgressBar.new()
	_breath_bar.min_value = 0.0
	_breath_bar.max_value = 1.0
	_breath_bar.show_percentage = false
	_breath_bar.custom_minimum_size = Vector2(0, 22)
	vbox.add_child(_breath_bar)

	_zone_ticks = HBoxContainer.new()
	vbox.add_child(_zone_ticks)

	_blows_label = Label.new()
	_blows_label.add_theme_font_size_override("font_size", 14)
	_blows_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_blows_label)

	# Add a heavy foot/stem — it makes the glass feel substantial, so customers
	# are far less likely to notice a short pour (hides ~2 oz).
	_foot_check = CheckButton.new()
	_foot_check.text = "⚖  Add heavy foot (feels heavier — hides a short pour)"
	_foot_check.focus_mode = Control.FOCUS_NONE
	_foot_check.toggled.connect(_on_foot_toggled)
	vbox.add_child(_foot_check)

	_instr_label = Label.new()
	_instr_label.add_theme_font_size_override("font_size", 13)
	_instr_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	_instr_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_instr_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_instr_label.text = "HOLD [E] to blow (short=rim, long=base) • [W]/[S] elongate, [A]/[D] widen • HOLD [F] straighten / [G] paddle-smaller — aim by depth just like blowing, release to apply • blow as many times as you like, then click DONE"
	vbox.add_child(_instr_label)

	_result_label = Label.new()
	_result_label.add_theme_font_size_override("font_size", 16)
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_label.visible = false
	vbox.add_child(_result_label)

	# Etch controls — hidden until the player hits Done (the etch step). A style
	# picker (no logo / colored / etched outline), an outline-size control, and a
	# "drag to move" hint. The logo is dragged directly on the glass above.
	_etch_box = VBoxContainer.new()
	_etch_box.add_theme_constant_override("separation", 4)
	_etch_box.visible = false
	vbox.add_child(_etch_box)

	var style_row := HBoxContainer.new()
	style_row.alignment = BoxContainer.ALIGNMENT_CENTER
	style_row.add_theme_constant_override("separation", 8)
	_etch_box.add_child(style_row)
	var style_lbl := Label.new()
	style_lbl.text = "Logo:"
	style_lbl.add_theme_font_size_override("font_size", 13)
	style_row.add_child(style_lbl)
	_style_opt = OptionButton.new()
	_style_opt.add_item("No Logo", 0)
	_style_opt.add_item("Embossed Logo", 1)
	_style_opt.item_selected.connect(_on_style_selected)
	style_row.add_child(_style_opt)

	# Logo size — shown whenever a logo (colored or etched) is on.
	_logo_size_row = HBoxContainer.new()
	_logo_size_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_logo_size_row.add_theme_constant_override("separation", 8)
	_logo_size_row.visible = false
	_etch_box.add_child(_logo_size_row)
	var ls_lbl := Label.new()
	ls_lbl.text = "Logo size (%):"
	ls_lbl.add_theme_font_size_override("font_size", 12)
	ls_lbl.add_theme_color_override("font_color", Color(0.8, 0.78, 0.7))
	_logo_size_row.add_child(ls_lbl)
	_logo_size_spin = SpinBox.new()
	_logo_size_spin.min_value = 40
	_logo_size_spin.max_value = 160
	_logo_size_spin.step = 5
	_logo_size_spin.value = 100
	_logo_size_spin.suffix = "%"
	_logo_size_spin.value_changed.connect(_on_logo_size_changed)
	_logo_size_row.add_child(_logo_size_spin)

	_outline_row = HBoxContainer.new()
	_outline_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_outline_row.add_theme_constant_override("separation", 8)
	_etch_box.add_child(_outline_row)
	var ow_lbl := Label.new()
	ow_lbl.text = "Outline size (px):"
	ow_lbl.add_theme_font_size_override("font_size", 12)
	ow_lbl.add_theme_color_override("font_color", Color(0.8, 0.78, 0.7))
	_outline_row.add_child(ow_lbl)
	_outline_spin = SpinBox.new()
	_outline_spin.min_value = 1
	_outline_spin.max_value = 6
	_outline_spin.step = 1
	_outline_spin.value = 3
	_outline_spin.value_changed.connect(_on_outline_changed)
	_outline_row.add_child(_outline_spin)

	var drag_hint := Label.new()
	drag_hint.text = "Drag the logo to reposition it • use Logo size to scale it."
	drag_hint.add_theme_font_size_override("font_size", 11)
	drag_hint.add_theme_color_override("font_color", Color(0.7, 0.66, 0.55))
	drag_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_etch_box.add_child(drag_hint)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	# Blowing-phase button: locks the shape and moves to the etch step.
	_finish_button = Button.new()
	_finish_button.text = "✓  Done Shaping"
	_finish_button.custom_minimum_size = Vector2(220, 40)
	_finish_button.focus_mode = Control.FOCUS_NONE
	_finish_button.disabled = true   # enabled after the first shaping blow lands
	_finish_button.tooltip_text = "Lock the shape and choose whether to etch the logo"
	_finish_button.pressed.connect(_on_finish_pressed)
	btn_row.add_child(_finish_button)

	# Etch-phase button: finalizes and places the glass in the annealing oven.
	_anneal_button = Button.new()
	_anneal_button.text = "✓  Place in Annealing Oven"
	_anneal_button.custom_minimum_size = Vector2(280, 40)
	_anneal_button.focus_mode = Control.FOCUS_NONE
	_anneal_button.visible = false
	_anneal_button.pressed.connect(_on_anneal_pressed)
	btn_row.add_child(_anneal_button)

	var leave_btn := Button.new()
	leave_btn.text = "Discard  [Esc]"
	leave_btn.custom_minimum_size = Vector2(150, 40)
	leave_btn.focus_mode = Control.FOCUS_NONE
	leave_btn.pressed.connect(_leave)
	btn_row.add_child(leave_btn)

# ─── Colorant dip picker — builds once, shown before shaping starts ─────────
func _build_dip_picker_ui(vbox: VBoxContainer) -> void:
	_dip_box = VBoxContainer.new()
	_dip_box.add_theme_constant_override("separation", 8)
	vbox.add_child(_dip_box)

	var dip_hint := Label.new()
	dip_hint.text = "Dip the gather in crushed colorant, then roll to set the pattern."
	dip_hint.add_theme_font_size_override("font_size", 13)
	dip_hint.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	dip_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dip_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dip_box.add_child(dip_hint)

	var metal_row := HBoxContainer.new()
	metal_row.alignment = BoxContainer.ALIGNMENT_CENTER
	metal_row.add_theme_constant_override("separation", 8)
	_dip_box.add_child(metal_row)
	var metal_lbl := Label.new()
	metal_lbl.text = "Colorant:"
	metal_lbl.add_theme_font_size_override("font_size", 13)
	metal_row.add_child(metal_lbl)
	_colorant_opt = OptionButton.new()
	_colorant_opt.item_selected.connect(_on_colorant_selected)
	metal_row.add_child(_colorant_opt)

	var pattern_row := HBoxContainer.new()
	pattern_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pattern_row.add_theme_constant_override("separation", 8)
	_dip_box.add_child(pattern_row)
	var pattern_lbl := Label.new()
	pattern_lbl.text = "Roll style:"
	pattern_lbl.add_theme_font_size_override("font_size", 13)
	pattern_row.add_child(pattern_lbl)
	_pattern_opt = OptionButton.new()
	for i in PATTERN_STYLES.size():
		_pattern_opt.add_item(PATTERN_LABELS[PATTERN_STYLES[i]], i)
	pattern_row.add_child(_pattern_opt)

	_dip_button = Button.new()
	_dip_button.text = "Dip & Roll to Begin"
	_dip_button.custom_minimum_size = Vector2(220, 40)
	_dip_button.focus_mode = Control.FOCUS_NONE
	_dip_button.pressed.connect(_on_dip_confirm_pressed)
	_dip_box.add_child(_dip_button)

func _selected_colorant_key(idx: int) -> String:
	if idx >= 0 and idx < _colorant_metal_keys.size():
		return _colorant_metal_keys[idx]
	return "none"

## Rebuild the colorant OptionButton from current CraftingInventory stock —
## "None (Clear)" is always free/available; every other entry only appears
## when at least 1 is in stock. Pre-selects this glass type's last dip.
func _populate_colorant_options() -> void:
	if _colorant_opt == null:
		return
	_colorant_opt.clear()
	_colorant_metal_keys = ["none"]
	_colorant_opt.add_item("None (Clear)", 0)
	var inv = get_node_or_null("/root/CraftingInventory")
	for key in COLORANT_ORDER:
		var count: int = inv.get_count(key) if inv else 0
		if count > 0:
			_colorant_opt.add_item("%s  (%d in stock)" % [COLORANT_LABELS[key], count], _colorant_metal_keys.size())
			_colorant_metal_keys.append(key)
	var skill = get_node_or_null("/root/GlassblowingSkill")
	var prev: Dictionary = skill.get_colorant(_glass_var) if skill else {"metal": "", "pattern": ""}
	var prev_metal: String = str(prev.get("metal", ""))
	var sel_idx := 0
	if prev_metal != "":
		var idx: int = _colorant_metal_keys.find(prev_metal)
		if idx >= 0:
			sel_idx = idx
	_colorant_opt.select(sel_idx)
	_on_colorant_selected(sel_idx)

func _populate_pattern_options() -> void:
	if _pattern_opt == null:
		return
	var skill = get_node_or_null("/root/GlassblowingSkill")
	var prev: Dictionary = skill.get_colorant(_glass_var) if skill else {"metal": "", "pattern": ""}
	var prev_pattern: String = str(prev.get("pattern", ""))
	var idx: int = PATTERN_STYLES.find(prev_pattern)
	_pattern_opt.select(idx if idx >= 0 else 0)

func _on_colorant_selected(idx: int) -> void:
	var metal := _selected_colorant_key(idx)
	if _pattern_opt:
		_pattern_opt.disabled = (metal == "none")
	_update_dip_button_state()

func _update_dip_button_state() -> void:
	if _dip_button == null or _colorant_opt == null:
		return
	var metal := _selected_colorant_key(_colorant_opt.selected)
	if metal == "none":
		_dip_button.disabled = false
		return
	var inv = get_node_or_null("/root/CraftingInventory")
	_dip_button.disabled = not (inv and inv.get_count(metal) > 0)

func _show_dip_picker() -> void:
	if _shape_draw: _shape_draw.visible = false
	if _breath_bar: _breath_bar.visible = false
	if _zone_ticks: _zone_ticks.visible = false
	if _blows_label: _blows_label.visible = false
	if _foot_check: _foot_check.visible = false
	if _instr_label: _instr_label.visible = false
	if _finish_button: _finish_button.visible = false
	if _etch_box: _etch_box.visible = false
	if _anneal_button: _anneal_button.visible = false
	_populate_colorant_options()
	_populate_pattern_options()
	if _dip_box: _dip_box.visible = true

## Player confirmed the dip — spend the colorant (if any), roll a stable
## pattern seed for this session, and kick off the actual shaping.
func _on_dip_confirm_pressed() -> void:
	var idx: int = _colorant_opt.selected if _colorant_opt else 0
	var metal := _selected_colorant_key(idx)
	if metal != "none":
		var inv = get_node_or_null("/root/CraftingInventory")
		if inv == null or not inv.remove(metal, 1):
			_update_dip_button_state()
			return
	var pidx: int = _pattern_opt.selected if _pattern_opt else 0
	var pattern: String = PATTERN_STYLES[pidx] if pidx >= 0 and pidx < PATTERN_STYLES.size() else PATTERN_STYLES[0]
	_colorant_metal = metal
	_pattern_style = pattern if metal != "none" else ""
	_pattern_seed = randi()
	_dip_done = true
	if _dip_box:
		_dip_box.visible = false
	_begin_shaping()

# ─── Public API ──────────────────────────────────────────────────────────────
func start(glass_var: String, glass_name: String, tier: int, target_widths: Array, target_heights: Array) -> void:
	_glass_var = glass_var
	_glass_name = glass_name
	_tier = tier
	_target_widths = target_widths.duplicate()
	_target_heights = target_heights.duplicate()
	_zone_count = _target_widths.size()
	_closed = false
	_finished = false
	_shaping_done = false
	_dip_done = false
	_colorant_metal = ""
	_pattern_style = ""
	_pattern_seed = 0

	get_tree().paused = true
	_title_label.text = "Blowing: %s" % glass_name
	_result_label.visible = false
	_show_dip_picker()

## Actually begin shaping — runs once the dip/pattern picker is confirmed.
## This is the exact logic `start()` used to run immediately.
func _begin_shaping() -> void:
	_cur_widths = []
	_cur_heights = []
	for i in _zone_count:
		_cur_widths.append(NEUTRAL_WIDTH)
		_cur_heights.append((1.0 / float(_zone_count)) * NEUTRAL_HEIGHT_FRACTION)
	_blows_done = 0
	_last_zone = -1
	_sel_zone = -1
	_tool_hold = ""
	_breath = 0.0
	_armed = false
	_elongate_time = 0.0
	_widen_time = 0.0
	_has_foot = false
	_etch_mode = "none"
	_logo_raw = null
	_logo_white = null
	_logo_outline = null

	if _finish_button:
		_finish_button.visible = true
		_finish_button.disabled = true   # need at least one shaping blow first
	if _foot_check:
		_foot_check.visible = true
		_foot_check.disabled = false
		_foot_check.button_pressed = false
	if _etch_box:
		_etch_box.visible = false
	if _anneal_button:
		_anneal_button.visible = false
	if _shape_draw:
		_shape_draw.visible = true
		_shape_draw.show_logo = false
		_shape_draw.logo_tex = null
		_shape_draw.logo_offset = Vector2.ZERO
		_shape_draw.has_foot = false
		var raw: Color = COLORANT_COLORS.get(_colorant_metal, Color(0, 0, 0, 0))
		_shape_draw.colorant_color = Color(raw.r, raw.g, raw.b, 0.85) if _colorant_metal != "" and _colorant_metal != "none" else Color(0, 0, 0, 0)
		_shape_draw.pattern_style = _pattern_style
		_shape_draw.pattern_seed = _pattern_seed
	if _breath_bar: _breath_bar.visible = true
	if _zone_ticks: _zone_ticks.visible = true
	if _blows_label: _blows_label.visible = true
	if _instr_label: _instr_label.visible = true
	_build_zone_ticks()
	_refresh_labels()
	_sync_draw()

func _build_zone_ticks() -> void:
	for c in _zone_ticks.get_children():
		c.queue_free()
	var names: Array = ["Rim", "Body", "Base"] if _zone_count == 3 else ["Rim", "Upper", "Mid", "Lower", "Base"]
	for i in _zone_count:
		var l := Label.new()
		l.text = names[i] if i < names.size() else str(i)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 11)
		l.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
		_zone_ticks.add_child(l)

func _refresh_labels() -> void:
	if _blows_done == 0:
		_blows_label.text = "Shape it, then click DONE when you're happy"
	else:
		_blows_label.text = "Blows: %d  ·  keep going, or click DONE" % _blows_done

# ─── Frame loop ──────────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	if _closed or _finished or _shaping_done or not _dip_done:
		return
	# Aiming a wooden tool: the SAME breath-depth gauge picks the zone (short hold
	# = rim, deep hold = base), exactly like blowing. Release applies it.
	if _tool_hold != "":
		_breath = minf(_breath + delta / BREATH_RAMP_TIME, 1.0)
		_sync_draw()
		return
	var holding: bool = Input.is_action_pressed("interact")
	if not _armed:
		if not holding:
			_armed = true
		return
	if holding:
		_breath = minf(_breath + delta / BREATH_RAMP_TIME, 1.0)
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_S):
			_elongate_time += delta
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_D):
			_widen_time += delta
	_sync_draw()

func _current_zone() -> int:
	return clampi(int(floor(_breath * float(_zone_count))), 0, _zone_count - 1)

func _input(event: InputEvent) -> void:
	if _closed or _finished:
		return
	if event.is_action_pressed("ui_cancel"):
		_leave()
		get_viewport().set_input_as_handled()
		return
	# In the etch step the shape is locked — no more blowing/plank; the etch
	# toggle + Anneal button (mouse) are the only controls. Before the dip is
	# confirmed there's nothing to blow yet either.
	if _shaping_done or not _dip_done:
		return
	if _armed and _tool_hold == "" and event.is_action_released("interact"):
		_commit_blow()
		get_viewport().set_input_as_handled()
		return
	# The wooden tools ([F]/X straighten, [G]/Y paddle-smaller) are HELD like the blow
	# button: hold to aim by depth (short = rim, deep = base), release to apply to
	# the zone the gauge is on. Free, unlimited, doesn't cost a blow.
	if (event is InputEventKey and event.keycode == KEY_F) \
			or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_X):
		_handle_tool_key("plank", event)
		return
	if (event is InputEventKey and event.keycode == KEY_G) \
			or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_Y):
		_handle_tool_key("paddle", event)
		return
	# NOTE: no keyboard finish. In this project [E] is bound to BOTH "interact"
	# AND "ui_accept", so a ui_accept finish path would fire the moment the
	# player pressed [E] to start their next blow — ending the glass after one
	# breath. Finishing is the Done button ONLY (mouse click).

# ─── Blow resolution ─────────────────────────────────────────────────────────
func _commit_blow() -> void:
	var zone := _current_zone()
	var elongate_delta: float = _elongate_time * ELONGATE_RATE
	var widen_delta: float = _widen_time * WIDEN_RATE
	_breath = 0.0
	_elongate_time = 0.0
	_widen_time = 0.0
	# A "peek" tap — [E] pressed/released with no W/S/A/D held — shapes nothing.
	# Don't spend a blow on it (the player was just checking where the zone lands).
	if elongate_delta <= 0.001 and widen_delta <= 0.001:
		_sync_draw()
		return
	if elongate_delta > CRACK_DELTA or widen_delta > CRACK_DELTA:
		_crack()
		return
	_cur_heights[zone] = clampf(float(_cur_heights[zone]) + elongate_delta, 0.05, 1.0)
	_cur_widths[zone] = clampf(float(_cur_widths[zone]) + widen_delta, 0.05, 1.0)
	_last_zone = zone
	_sel_zone = zone   # the tools default to the zone you just blew
	_blows_done += 1
	if _finish_button:
		_finish_button.disabled = false   # a real shape exists now — Finish is allowed
	_refresh_labels()
	_sync_draw()
	# No auto-finish — the player decides when the glass is done (Finish & Anneal).

## The zone the wooden tools act on when applied — set from the aim gauge on
## release, else the last-blown zone.
func _active_zone() -> int:
	if _sel_zone >= 0 and _sel_zone < _zone_count:
		return _sel_zone
	return _last_zone

## Hold a wooden-tool key ([F] plank / [G] paddle) to aim by breath-depth (short
## = rim, deep = base — same feel as blowing); release to apply it to the aimed
## zone. `mode` is "plank" or "paddle".
func _handle_tool_key(mode: String, event: InputEvent) -> void:
	if event.pressed and not event.is_echo():
		if _blows_done <= 0:
			_instr_label.text = "Blow at least once before using a wooden tool."
			get_viewport().set_input_as_handled()
			return
		_tool_hold = mode
		_breath = 0.0            # start the depth gauge fresh, like a new blow
		_sync_draw()
		get_viewport().set_input_as_handled()
	elif not event.pressed and _tool_hold == mode:
		_sel_zone = _current_zone()   # the zone the gauge landed on at release
		if mode == "plank":
			_use_plank()
		else:
			_use_wood_shrink()
		_tool_hold = ""
		_breath = 0.0
		_sync_draw()
		get_viewport().set_input_as_handled()

func _use_plank() -> void:
	var z: int = _active_zone()
	if z < 0:
		_instr_label.text = "Blow at least once before straightening an edge."
		return
	var lo: int = maxi(0, z - 1)
	var hi: int = mini(_zone_count - 1, z + 1)
	var neighbor_avg: float
	if lo == hi:
		neighbor_avg = float(_cur_widths[z])
	elif lo == z:
		neighbor_avg = float(_cur_widths[hi])
	elif hi == z:
		neighbor_avg = float(_cur_widths[lo])
	else:
		neighbor_avg = (float(_cur_widths[lo]) + float(_cur_widths[hi])) * 0.5
	_cur_widths[z] = lerpf(float(_cur_widths[z]), neighbor_avg, PLANK_BLEND)
	_sync_draw()

## [G] wooden paddle — compress the last-blown zone's width down a notch. Blowing
## only ever WIDENS, so this is the fine-tune fix for overshooting the target
## line. Floors at NEUTRAL_WIDTH so you can't crush it to nothing (blow to re-open).
func _use_wood_shrink() -> void:
	var z: int = _active_zone()
	if z < 0:
		_instr_label.text = "Blow at least once before paddling a zone smaller."
		return
	_cur_widths[z] = maxf(NEUTRAL_WIDTH, float(_cur_widths[z]) - WOOD_SHRINK_STEP)
	_sync_draw()

func _crack() -> void:
	_result_label.text = "CRACK! You blew too hard — the %s shattered." % _glass_name
	_result_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.35))
	_result_label.visible = true
	_finish_result(true, 0.0)

## Player pressed "Done Shaping" — lock the shape and move to the etch step.
func _on_finish_pressed() -> void:
	if _last_zone < 0:
		_instr_label.text = "Shape the glass with at least one blow before finishing."
		return
	_enter_etch_phase()

## Freeze the shape and offer to etch the brewery logo before annealing. If there
## is no brewery logo designed yet, there's nothing to etch — finalize plain.
func _enter_etch_phase() -> void:
	_shaping_done = true
	if _finish_button:
		_finish_button.visible = false
	# The blowing-only controls are dead weight during the etch step — hide them
	# so the logo controls + Anneal button fit without overflowing the panel.
	if _breath_bar: _breath_bar.visible = false
	if _zone_ticks: _zone_ticks.visible = false
	if _foot_check: _foot_check.visible = false
	# Tighten the glass area (glass draws at TOTAL_HEIGHT_PX=300) to free room for
	# the etch controls + Anneal button.
	if _shape_draw: _shape_draw.custom_minimum_size = Vector2(0, 300)
	_breath = 0.0
	_sync_draw()

	# Show the finished glass's volume vs the target so the player knows how big/
	# small it came out (drives how much beer it holds when poured).
	if _blows_label:
		_blows_label.text = _volume_text()
		var vdiff: float = absf(_blown_volume_oz() - _nominal_cap(_glass_var))
		_blows_label.add_theme_color_override("font_color",
			Color(0.5, 0.95, 0.55) if vdiff < 0.3 else Color(0.95, 0.8, 0.4))

	var gm = get_node_or_null("/root/GameManager")
	var logo_dict: Dictionary = gm.brewery_logo if gm else {}
	if logo_dict == null or logo_dict.is_empty():
		# Nothing to etch — go straight to annealing.
		_instr_label.text = "No brewery logo designed yet — finishing plain."
		_finalize()
		return

	# Load the remembered per-type etch settings (style / outline size / offset).
	var skill = get_node_or_null("/root/GlassblowingSkill")
	var s: Dictionary = skill.get_etch(_glass_var) if skill else {"mode": "embedded", "outline": 3.0, "ox": 0.0, "oy": 0.0}
	_etch_mode = GlassRelief.normalize_mode(str(s.get("mode", "embossed")))
	_outline_width = float(s.get("outline", 3.0))
	_instr_label.text = "Add the brewery logo? Pick a style, drag it on the glass, then place it in the annealing oven."
	if _etch_box:
		_etch_box.visible = true
	if _style_opt:
		_style_opt.select(_idx_from_mode(_etch_mode))
	if _outline_spin:
		_outline_spin.value = clampf(_outline_width, 1.0, 6.0)
	if _anneal_button:
		_anneal_button.visible = true
	if _shape_draw:
		_shape_draw.logo_offset = Vector2(float(s.get("ox", 0.0)), float(s.get("oy", 0.0)))

	# Rasterize the brewery logo (colored) + a white line-art outline that keeps the
	# edges of every vinyl — including shapes nested inside other shapes.
	_logo_design_dict = logo_dict
	var tex = await LiveryLogoLibrary.rasterize(logo_dict)
	if not is_instance_valid(self) or _finished:
		return
	_logo_raw = tex
	_relief_cache.clear()
	_logo_white = _make_white(tex)
	var otex = await LiveryLogoLibrary.rasterize_outline(logo_dict, _outline_width * _OUTLINE_RENDER_SCALE)
	if not is_instance_valid(self) or _finished:
		return
	_logo_outline = _make_white(otex)
	_apply_logo_mode()

## Show the logo: none, or the player's vinyl brewery logo EMBOSSED in the clear
## glass (raised relief, no colour).
func _apply_logo_mode() -> void:
	if _shape_draw == null:
		return
	match _etch_mode:
		"embossed":
			if not _relief_cache.has(_etch_mode):
				_relief_cache[_etch_mode] = GlassRelief.make(_logo_raw)
			_shape_draw.logo_tex = _relief_cache[_etch_mode]
		_:
			_shape_draw.logo_tex = null
	_shape_draw.show_logo = _etch_mode != "none" and _shape_draw.logo_tex != null
	_shape_draw._clamp_logo_offset()
	_shape_draw.queue_redraw()
	if _outline_row:
		_outline_row.visible = false   # relief styles have no outline width
	if _logo_size_row:
		_logo_size_row.visible = _shape_draw.show_logo

## Resize the etched logo (etch step). Re-clamps so a bigger logo stays inside
## the glass silhouette.
func _on_logo_size_changed(v: float) -> void:
	if _shape_draw == null:
		return
	_shape_draw.logo_scale = clampf(v / 100.0, 0.4, 1.6)
	_shape_draw._clamp_logo_offset()
	_shape_draw.queue_redraw()

func _on_style_selected(idx: int) -> void:
	_etch_mode = _mode_from_idx(idx)
	_apply_logo_mode()

func _on_foot_toggled(pressed: bool) -> void:
	_has_foot = pressed
	if _shape_draw:
		_shape_draw.has_foot = pressed
		_shape_draw.queue_redraw()
	# Refresh the volume readout if it's already showing (shape locked).
	if _shaping_done and _blows_label:
		_blows_label.text = _volume_text()

func _on_outline_changed(value: float) -> void:
	_outline_width = value
	if _logo_design_dict.is_empty():
		return
	var otex = await LiveryLogoLibrary.rasterize_outline(_logo_design_dict, _outline_width * _OUTLINE_RENDER_SCALE)
	if not is_instance_valid(self) or _finished:
		return
	_logo_outline = _make_white(otex)
	_relief_cache.clear()
	_apply_logo_mode()

func _on_anneal_pressed() -> void:
	_finalize()

static func _mode_from_idx(idx: int) -> String:
	match idx:
		1: return "embossed"
	return "none"

static func _idx_from_mode(mode: String) -> int:
	match GlassRelief.normalize_mode(mode):
		"embossed": return 1
	return 0

# Nominal "perfect" capacity per glass type (oz) — the volume the TARGET shape
# represents. Blown volume is scaled from this by the shape ratio. Matches the
# pour minigame's per-glass caps for the shaped ones; everything else = a pint.
const NOMINAL_CAP_OZ := {
	"pilsner_glass": 13.0,
	"taster":         4.0,
	"growler":       64.0,
	"crowler":       32.0,
}
const DEFAULT_CAP_OZ := 16.0

func _nominal_cap(glass_var: String) -> float:
	return nominal_cap_oz(glass_var)

## The nominal ("perfect") capacity in oz for a glass type — static so other UIs
## (e.g. the auto-production picker) can label glasses with their volume.
static func nominal_cap_oz(glass_var: String) -> float:
	return float(NOMINAL_CAP_OZ.get(glass_var, DEFAULT_CAP_OZ))

## Wall width fraction at a vertical position `ft` (0 = rim/top, 1 = base/bottom)
## for a smooth glass silhouette. Each zone's width is anchored at ONE point —
## the rim zone at the very top, the base zone at the very bottom, interior zones
## at their vertical center — and the wall tapers linearly between anchors. So the
## glass "slants to the next area" (a real-glass look) BUT each zone's anchor is
## independent: widening the base moves only the base, the middle's anchor holds.
static func sample_width_at(widths: Array, heights: Array, ft: float) -> float:
	var n := widths.size()
	if n == 0:
		return 0.5
	if n == 1:
		return float(widths[0])
	var hsum := 0.0
	for h in heights:
		hsum += float(h)
	if hsum <= 0.0:
		return float(widths[0])
	var anchor_ft: Array = []
	var acc := 0.0
	for i in n:
		var zh: float = float(heights[i]) if i < heights.size() else 0.0
		if i == 0:
			anchor_ft.append(0.0)                 # rim → very top
		elif i == n - 1:
			anchor_ft.append(1.0)                 # base → very bottom
		else:
			anchor_ft.append((acc + zh * 0.5) / hsum)   # interior → zone centre
		acc += zh
	ft = clampf(ft, 0.0, 1.0)
	if ft <= float(anchor_ft[0]):
		return float(widths[0])
	if ft >= float(anchor_ft[n - 1]):
		return float(widths[n - 1])
	for i in range(n - 1):
		var a0 := float(anchor_ft[i])
		var a1 := float(anchor_ft[i + 1])
		if ft >= a0 and ft <= a1:
			return lerpf(float(widths[i]), float(widths[i + 1]), (ft - a0) / maxf(a1 - a0, 0.0001))
	return float(widths[n - 1])

## RELATIVE volume of a glass silhouette. Each zone contributes a cylinder of its
## own anchor width (independent), so volume = Σ height · width². (π dropped — it
## cancels in the blown/target ratio.)
static func _shape_volume(widths: Array, heights: Array) -> float:
	var v := 0.0
	var n := mini(widths.size(), heights.size())
	for i in n:
		var r := float(widths[i])
		v += float(heights[i]) * r * r
	return v

## The blown glass's actual capacity in oz — nominal cap scaled by how much
## bigger/smaller the blown shape is vs the recipe's target shape.
func _blown_volume_oz() -> float:
	var target_v := _shape_volume(_target_widths, _target_heights)
	if target_v <= 0.0:
		return _nominal_cap(_glass_var)
	var ratio := _shape_volume(_cur_widths, _cur_heights) / target_v
	return _nominal_cap(_glass_var) * ratio

## Player-facing volume readout: this glass's oz vs the target ("perfect") oz.
func _volume_text() -> String:
	var vol := _blown_volume_oz()
	var nominal := _nominal_cap(_glass_var)
	var diff := vol - nominal
	var foot_note := "   ⚖ heavy foot hides ~%.0f oz short" % FOOT_HIDE_OZ if _has_foot else ""
	if absf(diff) < 0.3:
		return "Volume: %.1f oz — spot on!  (target %.1f oz)%s" % [vol, nominal, foot_note]
	elif diff > 0.0:
		return "Volume: %.1f oz — %.1f oz OVER  (target %.1f oz)%s" % [vol, diff, nominal, foot_note]
	return "Volume: %.1f oz — %.1f oz under  (target %.1f oz)%s" % [vol, -diff, nominal, foot_note]

## Record the etch choice (style + outline + drag offset, per glass type) and
## finish the glass.
func _finalize() -> void:
	var off: Vector2 = _shape_draw.logo_offset if _shape_draw else Vector2.ZERO
	var skill = get_node_or_null("/root/GlassblowingSkill")
	if skill:
		skill.set_etch(_glass_var, _etch_mode, _outline_width, off.x, off.y)
		skill.set_colorant(_glass_var, _colorant_metal, _pattern_style)
	var score := _compute_score()
	var design := {
		"widths":         _cur_widths.duplicate(),
		"heights":        _cur_heights.duplicate(),
		"volume_oz":      _blown_volume_oz(),
		"has_foot":       _has_foot,
		"colorant_metal": _colorant_metal,
		"pattern_style":  _pattern_style,
	}
	_finish_result(false, score, _etch_mode != "none", design)

## Recolor a rasterized logo to a white silhouette (RGB→white, alpha kept) so it
## reads as an etched mark against the white glass outline. Static so the pour
## minigame can reuse it for the etched logo on blown glasses.
static func _make_white(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	var img: Image = tex.get_image()
	if img == null:
		return null
	img.convert(Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var a := img.get_pixel(x, y).a
			if a > 0.0:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)

## Turn a white silhouette into a white OUTLINE-only mark: keep opaque pixels
## that sit within `width` px of a transparent pixel (or the image edge), drop
## the solid interior. Outlines every vinyl shape and letter — the "embedded"
## etched look, thickness = width.
static func _make_outline(white_tex: Texture2D, width: float) -> Texture2D:
	if white_tex == null:
		return null
	var img: Image = white_tex.get_image()
	if img == null:
		return null
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)   # starts transparent
	var r := int(clampf(width, 1.0, 6.0))
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a <= 0.0:
				continue
			var edge := false
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var nx := x + dx
					var ny := y + dy
					if nx < 0 or ny < 0 or nx >= w or ny >= h or img.get_pixel(nx, ny).a <= 0.0:
						edge = true
						break
				if edge:
					break
			if edge:
				out.set_pixel(x, y, Color(1.0, 1.0, 1.0, 1.0))
	return ImageTexture.create_from_image(out)

func _compute_score() -> float:
	var width_dev := 0.0
	var height_dev := 0.0
	for i in _zone_count:
		width_dev += absf(float(_cur_widths[i]) - float(_target_widths[i]))
		height_dev += absf(float(_cur_heights[i]) - float(_target_heights[i]))
	width_dev /= float(_zone_count)
	height_dev /= float(_zone_count)
	# The WIDTH profile is what the player is actively sculpting each blow, so it
	# dominates the score; height/elongation is a lighter contributor. This keeps
	# a matched-by-default height from masking an unshaped (still-narrow) glass.
	var avg_dev: float = WIDTH_WEIGHT * width_dev + HEIGHT_WEIGHT * height_dev
	var skill = get_node_or_null("/root/GlassblowingSkill")
	var tol: float = skill.success_tolerance() if skill else 0.12
	var eff_dev: float = maxf(0.0, avg_dev - tol)
	return clampf(1.0 - eff_dev / SCORE_DEV_SCALE, 0.0, 1.0)

func _finish_result(cracked: bool, score: float, etched: bool = false, design: Dictionary = {}) -> void:
	_finished = true
	glass_blowing_complete.emit({
		"completed": true,
		"cracked":   cracked,
		"glass_var": _glass_var,
		"score":     score,
		"tier":      _tier,
		"etched":    etched,
		"design":    design,
	})
	if _finish_button:
		_finish_button.disabled = true
		_finish_button.visible = false
	if _etch_box:
		_etch_box.visible = false
	if _anneal_button:
		_anneal_button.disabled = true
	if not cracked:
		var skill = get_node_or_null("/root/GlassblowingSkill")
		var stars: String = skill.stars(score) if skill else ""
		var etch_txt: String = "  ·  logo etched" if etched else ""
		var vol: float = float(design.get("volume_oz", _nominal_cap(_glass_var)))
		var nominal: float = _nominal_cap(_glass_var)
		var vdiff: float = vol - nominal
		var vol_line: String
		if absf(vdiff) < 0.3:
			vol_line = "\n%.1f oz — spot-on volume (target %.1f oz)" % [vol, nominal]
		elif vdiff > 0.0:
			vol_line = "\n%.1f oz — %.1f oz OVER (target %.1f oz)" % [vol, vdiff, nominal]
		else:
			vol_line = "\n%.1f oz — %.1f oz under (target %.1f oz)" % [vol, -vdiff, nominal]
		_result_label.text = "Into the annealing oven — %s done!  %s%s%s" % [_glass_name, stars, etch_txt, vol_line]
		_result_label.add_theme_color_override("font_color", Color(0.5, 0.95, 0.55))
		_result_label.visible = true
	# Give a little longer to read the volume readout.
	get_tree().create_timer(2.6).timeout.connect(_close)

func _leave() -> void:
	if _closed:
		return
	_closed = true
	glass_blowing_complete.emit({"completed": false})
	_close()

func _close() -> void:
	if not is_instance_valid(self):
		return
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	queue_free()

func _sync_draw() -> void:
	if _shape_draw == null:
		return
	_shape_draw.target_widths = _target_widths
	_shape_draw.target_heights = _target_heights
	_shape_draw.cur_widths = _cur_widths
	_shape_draw.cur_heights = _cur_heights
	_shape_draw.has_foot = _has_foot
	# While blowing OR aiming a wooden tool, highlight the zone the depth gauge is
	# on; otherwise show the last zone the tools acted on.
	if _tool_hold != "" or (_armed and Input.is_action_pressed("interact")):
		_shape_draw.highlight_zone = _current_zone()
	else:
		_shape_draw.highlight_zone = _active_zone()
	_shape_draw.queue_redraw()
	_breath_bar.value = _breath
	# Tint the depth gauge wood-brown while aiming a tool, so it's clearly "aim to
	# shape" rather than "blow".
	if _breath_bar:
		_breath_bar.modulate = Color(0.78, 0.55, 0.32) if _tool_hold != "" else Color(1, 1, 1)
