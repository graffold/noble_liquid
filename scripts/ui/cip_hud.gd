# cip_hud.gd — Autoload "CipHud".
# ─────────────────────────────────────────────────────────────────────────────
# Persistent corner widget for every CIP running in the background, from ANY
# scene (brewery, cave, forest, farm). Reads the global registry on CipSupplies
# so it works even while the tanks' scene is unloaded.
#
# Each running CIP gets a card:
#     🫧 FV 1 — CIP
#     ① Caustic  ›  ② Rinse  ›  ③ Sani        (current stage lit, done = green)
#     Caustic wash · 34m left
#     [██████░░░░░░]                          (progress through THIS stage)
#
# Time is the shared CIP clock (CipSupplies.now_gm) = world clock + the
# game-minutes of any brew-day steps done meanwhile — so mashing in (30 game-min)
# moves every running CIP 30 min forward.
#
# Placement / overlap rules:
#  • TOP-LEFT, always BELOW the brew-day HUD bar(s) — those are full-width 72px
#    strips at the top that stack one per active rig, so we measure them live.
#  • YeastHud owns top-right; sleep button + clock are bottom-center; the outside
#    scene's landscaper controls are bottom-left.
#  • Hides whenever a menu, popup or minigame is up (MenuStack open OR the tree is
#    paused — every minigame pauses) and on the title screen, so it never covers
#    a button or the minigame view.
extends CanvasLayer

const TOP_MIN: float = 74.0          # below any generic top bar when no brew is on
const CARD_W: float = 236.0

const C_HEAD    := Color(0.55, 0.80, 0.95)
const C_TEXT    := Color(0.86, 0.90, 0.92)
const C_DIM     := Color(0.45, 0.48, 0.50)
const C_DONE    := Color(0.40, 0.78, 0.45)
const C_ACTIVE  := Color(0.45, 0.80, 1.00)
const C_WAIT    := Color(1.00, 0.82, 0.40)

## Stage table: the three stages a CIP walks through, keyed by registry phase.
const STAGES: Array = ["Caustic", "Rinse", "Sani"]
const PHASE_STAGE := { "caustic_running": 0, "caustic_done": 1, "sani_running": 2 }

var _panel: PanelContainer
var _vbox: VBoxContainer
var _accum: float = 0.0

func _ready() -> void:
	layer = 90      # below popups (CipPopup 105, minigames 110) and the clock (100)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()

func _build() -> void:
	_panel = PanelContainer.new()
	_panel.offset_left = 12.0
	_panel.offset_top = TOP_MIN
	_panel.grow_horizontal = Control.GROW_DIRECTION_END
	_panel.grow_vertical = Control.GROW_DIRECTION_END
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE   # never eats clicks
	_panel.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.08, 0.10, 0.82)
	sb.border_color = Color(0.30, 0.50, 0.62, 0.9)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 6
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	_vbox = VBoxContainer.new()
	_vbox.add_theme_constant_override("separation", 3)
	_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vbox.custom_minimum_size = Vector2(CARD_W, 0)
	_panel.add_child(_vbox)

func _process(delta: float) -> void:
	var cs = get_node_or_null("/root/CipSupplies")
	if cs == null or not (cs.active_cips is Dictionary) or cs.active_cips.is_empty() or _hidden_here():
		if _panel:
			_panel.visible = false
		return
	_panel.offset_top = _top_offset()
	_panel.visible = true
	# Throttle — a few CIPs, 4×/sec is plenty.
	_accum += delta
	if _accum < 0.25 and _vbox.get_child_count() > 0:
		return
	_accum = 0.0
	_rebuild(cs.active_cips, _now_gm())

## Sit just under however many brew-day HUD strips are currently showing.
func _top_offset() -> float:
	var top: float = TOP_MIN
	var tree := get_tree()
	if tree == null:
		return top
	for h in tree.get_nodes_in_group("brew_day_hud"):
		if h is CanvasLayer and h.visible:
			var bottom: float = h.offset.y + float(BrewDayHud.HUD_HEIGHT) + 6.0
			top = maxf(top, bottom)
	return top

func _rebuild(cips: Dictionary, now_gm: float) -> void:
	for c in _vbox.get_children():
		_vbox.remove_child(c)
		c.queue_free()
	var ids: Array = cips.keys()
	ids.sort()
	var first := true
	for id in ids:
		var c = cips[id]
		if not (c is Dictionary):
			continue
		if not first:
			var sep := HSeparator.new()
			sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_vbox.add_child(sep)
		first = false
		_add_card(c, now_gm)

func _add_card(c: Dictionary, now_gm: float) -> void:
	var phase: String = String(c.get("phase", ""))
	var stage: int = int(PHASE_STAGE.get(phase, 0))

	# Title
	_vbox.add_child(_label("🫧  %s — CIP" % String(c.get("name", "FV")), 12, C_HEAD))

	# Stage strip: ① Caustic › ② Rinse › ③ Sani
	var strip := HBoxContainer.new()
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_theme_constant_override("separation", 4)
	var nums := ["①", "②", "③"]
	for i in range(STAGES.size()):
		var col: Color = C_DIM
		if i < stage:
			col = C_DONE
		elif i == stage:
			col = C_WAIT if phase == "caustic_done" else C_ACTIVE
		var txt: String = "%s %s" % [nums[i], STAGES[i]]
		if i < stage:
			txt = "✓ %s" % STAGES[i]
		strip.add_child(_label(txt, 11, col))
		if i < STAGES.size() - 1:
			strip.add_child(_label("›", 11, C_DIM))
	_vbox.add_child(strip)

	# Status + time left in THIS stage
	if phase == "caustic_done":
		_vbox.add_child(_label("Caustic done — rinse & start sani at the tank", 12, C_WAIT))
		return
	var start_gm: float = float(c.get("start_gm", now_gm))
	var end_gm: float = float(c.get("end_gm", now_gm))
	var left: float = maxf(end_gm - now_gm, 0.0)
	var what: String = "Caustic wash" if phase == "caustic_running" else "Sanitizer"
	var status: String = "%s · %s left" % [what, _fmt_min(left)] if left > 0.0 else "%s · finishing…" % what
	var warm_left: float = start_gm + float(c.get("warm", 0.0)) - now_gm
	if warm_left > 0.0:
		status = "Warming up · %s, then the wash" % _fmt_min(warm_left)
	_vbox.add_child(_label(status, 13, C_TEXT))

	var bar := ProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(CARD_W, 6)
	bar.min_value = 0.0
	bar.max_value = 1.0
	var span: float = maxf(end_gm - start_gm, 0.01)
	bar.value = clampf((now_gm - start_gm) / span, 0.0, 1.0)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.15, 0.18, 0.20)
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = C_ACTIVE
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	_vbox.add_child(bar)

func _label(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l

## 34 → "34m", 65 → "1h 05m".
static func _fmt_min(mins: float) -> String:
	var m: int = int(ceil(mins))
	if m >= 60:
		return "%dh %02dm" % [int(floor(m / 60.0)), m % 60]
	return "%dm" % m

func _now_gm() -> float:
	var cs = get_node_or_null("/root/CipSupplies")
	if cs != null and cs.has_method("now_gm"):
		return float(cs.now_gm())
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0.0
	return float(tm.total_day_count()) * 1440.0 + tm.minute_of_day

## Hide over menus/popups/minigames and on the title screen. Minigames pause the
## tree (some without MenuStack), so a paused tree also hides it.
func _hidden_here() -> bool:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return true
	if tree.paused:
		return true
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	return String(tree.current_scene.scene_file_path).ends_with("title_screen.tscn")
