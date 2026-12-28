# tap_handle_taproom.gd
#
# Attach to a tap handle node in the taproom scene.
# This script manages: reading from the connected TapSlot, the pour minigame,
# freshness timers, and communicating results to the order system.
#
# NODE STRUCTURE (tap_handle.tscn):
#   Node2D "TapHandle"          ← this script
#   ├─ Sprite2D "HandleSprite"  ← tap handle art (tilts during pour)
#   ├─ Label "BeerNameLabel"    ← shows beer name above handle
#   ├─ Label "VolumeLabel"      ← shows pints remaining
#   ├─ Area2D "TapSlot"         ← child with tap_slot.gd attached
#   │   └─ CollisionShape2D
#   └─ Area2D "InteractZone"    ← player walks up here to pour
#       └─ CollisionShape2D
#
# POUR MINIGAME:
#   - Player stands at the InteractZone and holds [E] to pour.
#   - Pour rate: 1.6 oz/sec (fills a 16oz pint in 10 seconds).
#   - A tilt angle (controlled by left/right input while pouring) adjusts foam.
#   - Tilt 0° = fast fill, lots of foam. Tilt 45° = slower fill, correct head.
#   - Target: 13–14 oz liquid + 1–2 oz foam = 15–16 oz total in glass.
#   - Release [E] early = underpour. Hold too long = overpour (spill counted as waste).
#   - Result is passed to OrderManager to fulfil a waiting customer's order.

extends Node2D

# ── Child references ─────────────────────────────────────────────────────────

@onready var tap_slot:        Node     = get_node_or_null("TapSlot")
@onready var beer_name_label: Label    = get_node_or_null("BeerNameLabel")
@onready var volume_label:    Label    = get_node_or_null("VolumeLabel")
@onready var handle_sprite:   Node     = get_node_or_null("HandleSprite")
@onready var interact_zone:   Area2D   = get_node_or_null("InteractZone")
## Small colored square shown next to the beer name. ColorRect named "LabelSwatch".
@onready var label_swatch:    ColorRect = get_node_or_null("LabelSwatch")

# ── Pour config ───────────────────────────────────────────────────────────────

## oz poured per second when holding the pour button.
const POUR_RATE_OZ_PER_SEC: float = 1.6

## Target pint size.
const PINT_OZ: float = 16.0

## Tolerance band for a "perfect" pour (oz over or under 16oz).
const POUR_TOLERANCE_OZ: float = 0.5

## Maximum tilt angle in degrees (affects foam).
const MAX_TILT_DEG: float = 45.0

## How fast the tilt responds to input (degrees per second).
const TILT_SPEED: float = 60.0

# ── Pre-pour freshness ────────────────────────────────────────────────────────

## Seconds a staged pint stays fresh. After this → warm/flat.
const FRESHNESS_LIMIT_SEC: float = 300.0   # 5 minutes

## Seconds until the pint is considered waste.
const WASTE_LIMIT_SEC: float = 600.0       # 10 minutes

# ── State ─────────────────────────────────────────────────────────────────────

var _is_pouring:    bool   = false
var _poured_oz:     float  = 0.0
var _tilt_deg:      float  = 45.0   # start tilted for a good pour
var _player_nearby: bool   = false
var _player_node:   Node   = null

## Pre-poured pints staged on the bar: Array of { oz, foam_pct, time_poured, beer_name }
var _pre_poured: Array = []

## Current customer order being filled (set by OrderManager).
var _active_order = null

## Active full-screen pour mini-game (null when not pouring).
var _minigame: PourMinigame = null

## The glass staging area this tap pulls clean glasses from this session.
var _pour_area: Node = null

## Mounted on the BACK WALL behind the bartender (brewery taproom) instead of on
## the bar counter: the pour zone faces SOUTH into the staff lane and stops well
## short of the counter, so standing at the taps (pour) and leaning on the bar
## (serve the stools) are two different spots.
@export var back_bar: bool = false
# The back-bar body is solid down to y+44, and the player is 56 tall, so the
# player's centre can't get closer than ~y+72 — the old y+10 … y+62 zone only
# caught an 18px sliver of a player standing at the taps. 48 wide so
# neighbouring taps (50 apart) no longer overlap; _is_nearest_tap() breaks ties
# when the player straddles two zones.
# Zone y+22 … y+67 → player centre up to ≈ y+95 (global ≈165): the TAP half of the
# staff lane. The bar half below it (centre ≥167) is the serve reach for the stools
# (CustomerBase.BAR_REACH_UP), so controller A pours here and serves there.
const BACK_BAR_ZONE_OFFSET := Vector2(0.0, 44.5)
const BACK_BAR_ZONE_SIZE := Vector2(48.0, 45.0)

## Which way a back-bar tap FACES (user 11-09: taps can go on the side walls too).
## "south" = the original back-wall bay. "east" = on the WEST wall facing into the
## room, "west" = on the EAST wall. Side taps: origin = the floor point at the wall
## under the tap; bays are 50 px apart along the wall (same as the back wall).
@export var bb_facing: String = "south"
const SIDE_BAY_HALF := 25.0
static var _side_meta: Dictionary = {}

func bb_is_side() -> bool:
	return back_bar and (bb_facing == "east" or bb_facing == "west")

## +1 when the tap faces east (its front is to the right), -1 facing west.
func _bb_side_sign() -> float:
	return 1.0 if bb_facing == "east" else -1.0

static func side_meta(facing: String) -> Dictionary:
	if _side_meta.is_empty():
		var f := FileAccess.open(BB_ART_DIR + "backbar_meta.json", FileAccess.READ)
		if f:
			var m = JSON.parse_string(f.get_as_text())
			if m is Dictionary:
				_side_meta = m.get("side", {})
	return _side_meta.get(facing, {})

## A meta point (render px) relative to the tap origin (the anchor).
func _bb_side_pt(key: String) -> Vector2:
	var m: Dictionary = side_meta(bb_facing)
	var a: Array = m.get("anchor", [0, 0])
	var p: Array = m.get(key, a)
	return Vector2(float(p[0]) - float(a[0]), float(p[1]) - float(a[1]))

## How far the counter front stands out from the wall (game px, unsigned).
func _bb_side_depth() -> float:
	return absf(_bb_side_pt("counter_front").x)

func _ready() -> void:
	add_to_group("tap_handles")
	_ct_detect()
	if back_bar and interact_zone:
		var zone_pos := BACK_BAR_ZONE_OFFSET
		var zone_size := BACK_BAR_ZONE_SIZE
		if bb_container:   # no counter: stand right up at the container wall
			zone_pos = Vector2(0.0, CT_ZONE_Y)
		if bb_is_side():   # stand out in front of the side counter
			zone_pos = Vector2(_bb_side_sign() * (_bb_side_depth() + 22.0), 0.0)
			zone_size = Vector2(44.0, 44.0)
		interact_zone.position = zone_pos
		var col := interact_zone.get_node_or_null("Col") as CollisionShape2D
		if col:
			var rs := RectangleShape2D.new()   # own shape — the scene's is shared
			rs.size = zone_size
			col.shape = rs
	if back_bar:
		_bb_setup()
	if interact_zone:
		interact_zone.body_entered.connect(_on_player_near)
		interact_zone.body_exited.connect(_on_player_left)
	if tap_slot:
		tap_slot.keg_connected.connect(_on_keg_connected)
		tap_slot.keg_removed.connect(_on_keg_removed)
	# Tap lines: dirt meters show while the taproom is closed; pad Y opens cleaning.
	add_to_group("pad_y_target")
	var tls = get_node_or_null("/root/TapLineState")
	if tls:
		tls.changed.connect(queue_redraw)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_signal("taproom_mode_changed"):
		gm.taproom_mode_changed.connect(func(_open: bool): queue_redraw())
	# Closed view (TaproomView not turned) draws the small side taps instead.
	var tv = get_node_or_null("/root/TaproomView")
	if tv and tv.has_signal("view_swapped"):
		tv.view_swapped.connect(func(_t: bool): queue_redraw())
	_refresh_labels()

var _line_redraw_t: float = 0.0

func _tls():
	return get_node_or_null("/root/TapLineState")

func _process(delta: float) -> void:
	_tick_pre_pour_freshness(delta)
	if back_bar:
		var pulling := _bb_pulling()
		if pulling != _bb_was_pulling:
			_bb_was_pulling = pulling
			queue_redraw()
		# soak progress on the line meter (cheap: only while this line is cleaning)
		if _tls().is_offline(String(name)):
			_line_redraw_t += delta
			if _line_redraw_t >= 1.0:
				_line_redraw_t = 0.0
				queue_redraw()
				if _player_nearby:
					_update_prompt()

	if not _is_pouring:
		return

	# Tilt control while pouring
	if Input.is_action_pressed("ui_left"):
		_tilt_deg = clamp(_tilt_deg - TILT_SPEED * delta, 0.0, MAX_TILT_DEG)
	elif Input.is_action_pressed("ui_right"):
		_tilt_deg = clamp(_tilt_deg + TILT_SPEED * delta, 0.0, MAX_TILT_DEG)

	# Pour volume this frame
	var rate = POUR_RATE_OZ_PER_SEC * (1.0 + (MAX_TILT_DEG - _tilt_deg) / MAX_TILT_DEG * 0.4)
	_poured_oz += rate * delta

	# Tilt the handle sprite visually
	if handle_sprite:
		handle_sprite.rotation_degrees = -_tilt_deg * 0.5

	# Auto-stop if glass is overfull
	if _poured_oz >= PINT_OZ + 2.0:
		_finish_pour(true)   # overpour

func _input(event: InputEvent) -> void:
	if not _player_nearby or _player_node == null:
		return
	# Player straddling two tap zones → only the nearest tap reacts.
	if (event.is_action_pressed("interact") or event.is_action_pressed("alt_action")) \
			and not _is_nearest_tap():
		return

	# ── [C] — tap line cleaning menu (taproom closed only) ───────────────────
	if event.is_action_pressed("clean_line") and _is_nearest_tap() and back_bar:
		_open_line_menu()
		get_viewport().set_input_as_handled()
		return

	# ── [E] press ─────────────────────────────────────────────────────────────
	if event.is_action_pressed("interact"):
		var player_carrying := _player_node.has_meta("carried_keg") \
				or _player_node.get("carried_keg") != null
		if bb_container and _ct_bay_block(player_carrying):
			get_viewport().set_input_as_handled()
			return

		# 0. Carrying a keg + the tap holds an EMPTY (kicked) keg → SWAP in one
		#    press: pop the empty keg onto the floor beside the tap, then mount the
		#    fresh keg. (A keg WITH beer is left alone so you can't waste it.)
		if player_carrying and tap_slot != null and tap_slot.connected_keg != null \
				and not tap_slot.has_beer() and not _is_pouring:
			tap_slot.eject_keg_to_floor()
			if tap_slot.connect_keg_from_player(_player_node):
				get_viewport().set_input_as_handled()
				return

		# 1. Carrying a keg + empty slot → connect it to the tap.
		if player_carrying and tap_slot != null and tap_slot.connected_keg == null:
			if tap_slot.connect_keg_from_player(_player_node):
				get_viewport().set_input_as_handled()
				return

		# 2. Keg on the tap WITH BEER → POUR. This is the primary [E] action, so it
		#    takes priority over removing the keg (which was the bug — [E] yanked
		#    the keg off instead of pouring). Consume the event so the keg-pickup
		#    handlers (VesselInteractionManager) don't also fire.
		if tap_slot != null and tap_slot.connected_keg != null and tap_slot.has_beer() \
				and not player_carrying:
			if _tls().is_offline(String(name)):
				_update_prompt()   # readout says the line is being cleaned
				get_viewport().set_input_as_handled()
				return
			_open_pour_minigame()
			get_viewport().set_input_as_handled()
			return

		# 3. Keg is EMPTY (kicked) → take it off so you can swap a fresh one.
		if tap_slot != null and tap_slot.connected_keg != null and not tap_slot.has_beer() \
				and not _is_pouring and not player_carrying:
			if tap_slot.remove_keg_to_player(_player_node):
				get_viewport().set_input_as_handled()
				return
		return

	# ── [Q] / pad X press — pull the keg off the tap (even if it still has beer) ───────
	if event.is_action_pressed("alt_action"):
		if bb_container and _ct_bay_block(false, true):
			get_viewport().set_input_as_handled()
			return
		if tap_slot != null and tap_slot.connected_keg != null and not _is_pouring:
			if tap_slot.remove_keg_to_player(_player_node):
				get_viewport().set_input_as_handled()
		return

	# ── [E] release — stop pour ────────────────────────────────────────────────
	if event.is_action_released("interact") and _is_pouring:
		_finish_pour(false)

# ── Pour logic ────────────────────────────────────────────────────────────────

## Open the full-screen pour mini-game. Beer is deducted and the pint staged
## when the player finishes pouring (see _on_pour_done).
func _open_pour_minigame() -> void:
	if tap_slot == null or not tap_slot.has_beer():
		print("[TapHandle] No beer connected or keg empty.")
		return
	if is_instance_valid(_minigame):
		return   # one pour at a time
	_minigame = PourMinigame.new()
	_minigame.name = "PourMinigame"
	get_tree().current_scene.add_child(_minigame)
	_minigame.pour_complete.connect(_on_pour_done)
	_minigame.pour_dumped.connect(_on_pour_dumped)
	var keg_oz: float = tap_slot.get_remaining_oz() if tap_slot.has_method("get_remaining_oz") else 9999.0
	# Free space on the bar (the game is paused during the pour, so customers can't
	# clear pints — this is exactly how many we can stage this session).
	var slots: int = 5
	var om := get_node_or_null("/root/OrderManager")
	if om and om.has_method("bar_free_slots"):
		slots = int(om.bar_free_slots())
	_pour_area = _nearest_staging_area()
	var glass_options: Array = _glass_options_for(_pour_area, _current_beer_style())
	_minigame.start(tap_slot.get_beer_name(), _current_beer_color(), keg_oz, slots, glass_options,
		_current_carb_level())
	var look: Dictionary = _current_beer_look()
	_minigame.set_beer_look(float(look["srm"]), float(look["haze"]), look.get("color"))
	_minigame.set_beer_style(_current_beer_style())   # head stability + rocky look

## How the beer in the glass should LOOK: its real colour (SRM) and how clear it
## is (turbidity 0 = brilliant … 1 = murky). Filtered batches use their
## post-filter turbidity, unfiltered ones the pre-filter value, and anything
## without data falls back to its style's typical haze.
func _current_beer_look() -> Dictionary:
	var srm := 0.0
	var haze := -1.0
	var color = null      # a hard seltzer's own: SRM only covers malt
	if tap_slot and tap_slot.connected_keg != null:
		var keg = tap_slot.connected_keg
		if keg.get("actual_srm") != null:
			srm = float(keg.get("actual_srm"))
		var bd = keg.get("batch_data")
		if bd is Dictionary:
			if srm <= 0.0:
				srm = float(bd.get("actual_srm", bd.get("srm", 0.0)))
			if srm <= 0.0:
				srm = str(bd.get("est_srm", "0")).to_float()
			if Seltzer.is_seltzer(bd):
				color = Seltzer.color_of(bd)
			if float(bd.get("post_filter_turbidity", -1.0)) >= 0.0:
				haze = float(bd["post_filter_turbidity"])
			elif float(bd.get("incoming_turbidity", -1.0)) >= 0.0:
				haze = float(bd["incoming_turbidity"])
	if haze < 0.0:
		var st = BeerStyleDatabase.get_style(_current_beer_style())
		haze = (float(st.turbidity_min) + float(st.turbidity_max)) * 0.5 if st != null else 0.1
	return {"srm": srm, "haze": clampf(haze, 0.0, 1.0), "color": color}

## Actual carbonation (volumes of CO2) of the beer connected to this tap right
## now — drives how foamy the pour minigame runs. Falls back to a neutral
## baseline if the keg has no carbonation data (e.g. a very old save).
func _current_carb_level() -> float:
	if tap_slot == null or tap_slot.connected_keg == null:
		return PourMinigame.CARB_BASELINE_VOL
	var bd = tap_slot.connected_keg.get("batch_data")
	if bd is Dictionary and bd.has("carb_level"):
		return float(bd.get("carb_level", PourMinigame.CARB_BASELINE_VOL))
	return PourMinigame.CARB_BASELINE_VOL

## The glass staging area nearest this tap (one area serves two taps).
func _nearest_staging_area() -> Node:
	var best: Node = null
	var best_d: float = INF
	for a in get_tree().get_nodes_in_group("glass_staging"):
		if not is_instance_valid(a):
			continue
		var d: float = global_position.distance_to((a as Node2D).global_position)
		if d < best_d:
			best_d = d
			best = a
	return best

## Clean glasses available to this tap, as [{var, name, count}], best-for-style
## first. Sourced from the tap's staging area; falls back to the cabinet if no
## staging area is found.
func _glass_options_for(area: Node, style: String) -> Array:
	var opts: Array = []
	if area != null and area.has_method("glass_options"):
		opts = area.glass_options()
	else:
		var fi = get_node_or_null("/root/FloorInventory")
		if fi:
			for it in FloorItemsDatabase.items_in_category(FloorItemsDatabase.Category.GLASSWARE):
				var n: int = int(fi.in_storage(it.inventory_var))
				if n > 0:
					opts.append({"var": it.inventory_var, "name": it.display_name, "count": n})
				# Blown stock of the same type (custom outline/logo/volume).
				var bkey: String = "blown:" + it.inventory_var
				var bn: int = int(fi.in_storage(bkey))
				if bn > 0:
					opts.append({"var": bkey, "name": it.display_name + " (yours)", "count": bn})
	# Blown glasses carry the player's custom outline + etched logo + volume into
	# the pour. Attach that design (from GlassblowingSkill) to any "blown:" option.
	var skill = get_node_or_null("/root/GlassblowingSkill")
	for o in opts:
		if str(o.get("var", "")).begins_with("blown:"):
			var base_var: String = str(o["var"]).trim_prefix("blown:")
			o["blown"] = true
			if skill:
				o["design"] = skill.blown_design_for(base_var)
				o["etch"] = skill.get_etch(base_var)
				o["colorant"] = skill.get_colorant(base_var)   # dip colour + roll pattern
	# Best glass for the style first (ideal > acceptable > universal); on a tie,
	# put the player's own hand-blown glasses ahead so they actually get used.
	opts.sort_custom(func(a, b):
		var qa: float = GlassMatch.quality(str(a["var"]), style)
		var qb: float = GlassMatch.quality(str(b["var"]), style)
		if qa != qb:
			return qa > qb
		return bool(a.get("blown", false)) and not bool(b.get("blown", false)))
	return opts

## Style of the connected keg's beer (for glass matching), or "" if unknown.
func _current_beer_style() -> String:
	if tap_slot == null or tap_slot.connected_keg == null:
		return ""
	var keg = tap_slot.connected_keg
	if keg.get("beer_style") != null and str(keg.get("beer_style")) != "":
		return str(keg.get("beer_style"))
	var bd = keg.get("batch_data")
	if bd is Dictionary:
		return str(bd.get("target_style", ""))
	return ""

## A glass was thrown away mid-session: the beer left the keg but earns nothing.
func _on_pour_dumped(oz: float) -> void:
	if tap_slot:
		tap_slot.draw_beer(oz)
	_refresh_labels()
	print("[TapHandle] Dumped %.1f oz — wasted, no sale." % oz)

## Called for EACH served pint (completed=true), and once when the player leaves
## the pour station (completed=false → close the session).
## Look snapshot of the pint just poured (PourMinigame._look_snapshot) → staged pint.
var _last_look: Dictionary = {}

func _on_pour_done(result: Dictionary) -> void:
	if not bool(result.get("completed", false)):
		_minigame = null   # player left the pour station — session over
		_pour_area = null
		return
	var oz: float       = float(result.get("oz", 0.0))
	var foam_pct: float = float(result.get("foam_pct", 0.0))
	var tag: String     = str(result.get("pour_tag", "perfect"))
	var glass_id: String = str(result.get("glass_id", "shaker_pint"))
	var nominal_oz: float = float(result.get("nominal_oz", 16.0))
	var has_foot: bool = bool(result.get("has_foot", false))
	# Pull the beer out of the keg (the head counts toward the pint volume).
	if tap_slot:
		tap_slot.draw_beer(oz)
	# Take the chosen clean glass out of this tap's staging area (now in the
	# customer's hand). Fall back to the cabinet if there's no staging area.
	if _pour_area != null and is_instance_valid(_pour_area) and _pour_area.has_method("take_glass"):
		_pour_area.take_glass(glass_id)
	else:
		var fi = get_node_or_null("/root/FloorInventory")
		if fi and fi.has_method("take_clean_glass"):
			fi.take_clean_glass(glass_id)
	_refresh_labels()
	# Stage the pint on the bar with the mini-game's pour grade and real glass.
	_last_look = result.get("look", {})
	_stage_pre_pour(oz, foam_pct, tag, glass_id, nominal_oz, has_foot)
	print("[TapHandle] Served pint: %.1f oz, foam %.0f%%, tag '%s', glass '%s'." % [oz, foam_pct * 100.0, tag, glass_id])

## Beer colour for the pour mini-game — reads the connected keg's brand colour.
func _current_beer_color() -> Color:
	var c: Color = Color(0.83, 0.55, 0.12)
	if tap_slot and tap_slot.connected_keg != null:
		var keg = tap_slot.connected_keg
		if keg.get("label_color") != null:
			c = keg.get("label_color") if keg.get("label_color") is Color \
					else Color(str(keg.get("label_color")))
		var bd = keg.get("batch_data")
		if bd is Dictionary and bd.has("label_color"):
			var lc = bd.get("label_color")
			c = lc if lc is Color else Color(str(lc))
	return c

func _start_pour() -> void:
	if tap_slot == null or not tap_slot.has_beer():
		print("[TapHandle] No beer connected or keg empty.")
		return
	if _is_pouring:
		return
	_is_pouring = true
	_poured_oz  = 0.0
	tap_slot.is_pouring = true
	print("[TapHandle] Pour started — %s." % tap_slot.get_beer_name())

func _finish_pour(was_overpour: bool) -> void:
	if not _is_pouring:
		return
	_is_pouring = false
	if tap_slot:
		tap_slot.is_pouring = false

	# Reset handle sprite
	if handle_sprite:
		handle_sprite.rotation_degrees = 0.0

	var oz   := _poured_oz
	var foam := _calc_foam_pct()

	# Deduct from keg
	if tap_slot:
		tap_slot.draw_beer(oz)

	# Score the pour
	var quality := _score_pour(oz, foam, was_overpour)

	_refresh_labels()

	# A pour always stages a pint on the bar; the player then serves it to a
	# seated customer (press E near them) via OrderManager.
	_stage_pre_pour(oz, foam)

	print("[TapHandle] Pour finished: %.1f oz, foam %.0f%%, quality '%s'." % [oz, foam * 100.0, quality])

## Foam percentage based on tilt angle. Less tilt = more foam.
func _calc_foam_pct() -> float:
	return clamp(1.0 - (_tilt_deg / MAX_TILT_DEG), 0.05, 0.6)

## Returns a quality tag: "perfect", "underpour", "overpour", "flat"
func _score_pour(oz: float, foam: float, overpour: bool) -> String:
	if overpour:
		return "overpour"
	if oz < PINT_OZ - POUR_TOLERANCE_OZ:
		return "underpour"
	if foam > 0.45:
		return "flat"     # too much foam = poor head, beer feels smaller
	return "perfect"

## A hired bartender pours one: real beer, a real clean glass, no mini-game. Returns the
## pint in their hand ({} = keg or glasses ran out).
func staff_pour(tag: String) -> Dictionary:
	var glasses := _glass_options_for(null, _current_beer_style())
	var oz: float = PINT_OZ if tag == "perfect" else PINT_OZ - POUR_TOLERANCE_OZ - 0.5
	if glasses.is_empty() or tap_slot == null or not tap_slot.draw_beer(oz):
		return {}
	var glass_id := str(glasses[0]["var"])
	get_node("/root/FloorInventory").take_clean_glass(glass_id)
	_last_look = {}
	var pint := _describe_pint(oz, 0.15, tag, glass_id, PINT_OZ, false)
	pint["poured_at"] = Time.get_ticks_msec() / 1000.0
	_refresh_labels()
	return pint

func _stage_pre_pour(oz: float, foam: float, pour_tag: String = "", glass_id: String = "shaker_pint", nominal_oz: float = 16.0, has_foot: bool = false) -> void:
	var pint := _describe_pint(oz, foam, pour_tag, glass_id, nominal_oz, has_foot)
	_pre_poured.append({
		"oz":           oz,
		"foam_pct":     foam,
		"beer_name":    pint["beer_name"],
		"beer_style":   pint["style"],
		"abv":          pint["abv"],
		"ibu":          pint["ibu"],
		"quality_score": pint["beer_quality"],
		"true_to_brand": pint["true_to_brand"],
		"label_color":  Color(pint["label_color"]),
		"pour_quality": pint["pour_tag"],
		"age_sec":      0.0,
	})
	var om := get_node_or_null("/root/OrderManager")
	if om and om.has_method("stage_pint"):
		om.stage_pint(pint)

	print("[TapHandle] Pint staged (%d on bar)." % _pre_poured.size())

## Everything the serve score needs to know about a pint from this tap.
func _describe_pint(oz: float, foam: float, pour_tag: String, glass_id: String, nominal_oz: float, has_foot: bool) -> Dictionary:
	var beer_name: String  = tap_slot.get_beer_name() if tap_slot else ""
	var beer_style: String = ""
	var abv: float        = 0.0
	var quality_score: float = 0.0
	var true_to_brand: float = 0.0
	var ibu: float        = 0.0
	var label_color: Color = Color(0.83, 0.66, 0.20)
	var srm: float = 0.0
	var undercarb: bool = false   # true if this batch finished below its style's carb floor

	if tap_slot and tap_slot.connected_keg != null:
		var keg = tap_slot.connected_keg
		beer_style    = keg.get("beer_style")   if keg.get("beer_style")   != null else ""
		abv           = keg.get("beer_abv")     if keg.get("beer_abv")     != null else 0.0
		quality_score = keg.get("quality_score") if keg.get("quality_score") != null else 0.0
		true_to_brand = keg.get("true_to_brand") if keg.get("true_to_brand") != null else 0.0
		# brand colour: keg_item property OR BeerKeg batch_data (was keg_item-only,
		# so every real brewery pint showed the default gold under it on the bar)
		label_color = _current_beer_color()
		if keg.get("actual_srm") != null:
			srm = float(keg.get("actual_srm"))
		# Also pull from batch_data (BeerKeg path)
		var bd = keg.get("batch_data")
		if bd is Dictionary:
			if abv == 0.0:
				abv = bd.get("actual_abv", 0.0)
			if beer_style == "":
				beer_style = bd.get("target_style", "")
			ibu = bd.get("actual_ibu", 0.0)
			if srm <= 0.0:
				srm = float(bd.get("actual_srm", bd.get("srm", 0.0)))
			if srm <= 0.0:
				srm = str(bd.get("est_srm", "0")).to_float()
			# Flat beer — actual carbonation came in under the style's floor.
			if bd.has("carb_level") and bd.has("carb_range_min"):
				undercarb = float(bd.get("carb_level", 0.0)) < float(bd.get("carb_range_min", 0.0))

	var seltzer := beer_style == Seltzer.STYLE      # its fizz never lasts as far as the bar
	var pour_quality: String = pour_tag if pour_tag != "" else _score_pour(oz, foam, false)

	var keg_days: float = 0.0
	if tap_slot and tap_slot.connected_keg != null:
		var k = tap_slot.connected_keg
		keg_days = float(k.get("days_in_keg")) if k.get("days_in_keg") != null else 0.0
	# Tap line: dirty / old flavour / cleaner taste → serve-score points off.
	# (Quality only — the price of the pint never changes.)
	var line: Dictionary = {"penalty": 0.0, "notes": []}
	var tls = get_node_or_null("/root/TapLineState")
	if tls and tap_slot:
		line = tls.on_pour(String(name), beer_name, beer_style, oz, tap_slot.get_capacity_oz())
	return {
		"beer_name":    beer_name,
		"style":        beer_style,
		"beer_quality": quality_score,
		"pour_tag":     pour_quality,
		"glass_id":     glass_id,        # the real glass pulled from storage
		"keg_days_old": keg_days,
		"abv":          abv,
		"ibu":          ibu,
		"true_to_brand": true_to_brand,
		"srm":          srm,             # beer colour for the on-bar pint
		"liquid_color": _bb_liquid_color().to_html() if seltzer else "",      # SRM only covers malt
		"foam_pct":     0.0 if seltzer else foam,            # head size at pour → foam cap height
		"label_color":  label_color.to_html(),
		"delivered_oz": oz,              # actual beer served (volume economics)
		"nominal_oz":   nominal_oz,      # the glass type's expected volume
		"has_foot":     has_foot,        # heavy foot masks a short pour
		"undercarb":    undercarb,       # true if the batch itself was under-carbonated
		"look":         _last_look,      # how it looked when poured — the bar draws it the same
		"line_penalty": float(line.get("penalty", 0.0)),   # TapLineState: serve-score points off
		"line_notes":   line.get("notes", []),             # "dirty" / "carry" / "cleaner"
		"patio":        bb_container,    # waits on the patio bar's serving mat (BarPintRail)
	}

# ── Pre-pour freshness ────────────────────────────────────────────────────────

func _tick_pre_pour_freshness(delta: float) -> void:
	var i := _pre_poured.size() - 1
	while i >= 0:
		_pre_poured[i]["age_sec"] += delta
		var age: float = _pre_poured[i]["age_sec"]
		if age >= WASTE_LIMIT_SEC:
			print("[TapHandle] Pre-pour wasted (too old).")
			_pre_poured.remove_at(i)
		i -= 1

## Returns the oldest pre-poured pint's quality, or "" if none.
func claim_pre_pour() -> String:
	if _pre_poured.is_empty():
		return ""
	var pint = _pre_poured[0]
	_pre_poured.remove_at(0)
	var age: float = pint["age_sec"]
	if age >= FRESHNESS_LIMIT_SEC:
		return "flat"
	return "perfect"

# ── Keg events ────────────────────────────────────────────────────────────────

func _on_keg_connected(keg: Node) -> void:
	_apply_keg_color(keg)
	_bb_stow_keg(keg)
	_refresh_labels()

func _on_keg_removed() -> void:
	_clear_keg_color()
	_bb_release_keg()
	_refresh_labels()

## Called directly by tap_slot.gd as a guaranteed recolor path (the signal
## connection was not reliably updating the handle color).
func on_keg_connected_direct(keg: Node) -> void:
	_apply_keg_color(keg)
	_bb_stow_keg(keg)
	_refresh_labels()

## Called directly by tap_slot.gd when a keg leaves the loading zone.
func on_keg_removed_direct() -> void:
	_clear_keg_color()
	_bb_release_keg()
	_refresh_labels()

# ── Back-bar look (back_bar = true) ───────────────────────────────────────────
# A real back bar seen from the staff lane: a brushed-steel tap plate on the
# wall, a chrome faucet + spout, the brand's tap handle (badge with the beer's
# initials), a drip tray, and the keg cooler underneath with a sight-glass keg
# level. No floating text: the beer name / pints show in one readout at the
# bottom of the screen while you stand at the tap. Kegs go INTO the cooler
# (hidden) instead of sitting on the floor beside the tap.
const BB_W := 25.0                     # half-width of one tap bay (taps are 50 apart)
const BB_PLATE_TOP := -46.0
const BB_TRAY_Y := 6.0
const BB_CAB_Y := 14.0
const BB_CAB_H := 30.0                  # tall enough to see a keg standing inside
var _bb_handle_color: Color = Color(0.13, 0.13, 0.14)
var _bb_keg: Node = null               # keg hidden inside the cooler
var _bb_was_pulling: bool = false
const BB_KEG_LOGO := preload("res://scripts/brewing/keg_logo.gd")
static var _bb_logo_cache: Dictionary = {}   # design hash → sticker texture (shared by all taps)
static var _bb_logo_pending: Dictionary = {}  # design hash → taps waiting on that bake
var _bb_logo_tex: Texture2D = null
var _bb_logo_key: String = ""

## The beer's logo for the handle plaque — the same source + simplification the
## brewery kegs use (KegLogo): its recipe label, or a style badge for starter beers.
func _bb_load_logo(keg: Node) -> void:
	_bb_logo_tex = null
	_bb_logo_key = ""
	if not back_bar or keg == null:
		return
	var batch: Dictionary = {}
	var bd = keg.get("batch_data")
	if bd is Dictionary and not (bd as Dictionary).is_empty():
		batch = bd
	else:   # taproom keg_item: build the bits KegLogo reads
		var lc = keg.get("label_color")
		batch = {"recipe_name": str(keg.get("beer_name") if keg.get("beer_name") != null else ""),
				"label_color": (lc as Color).to_html(false) if lc is Color else str(lc if lc != null else ""),
				"target_style": str(keg.get("beer_style") if keg.get("beer_style") != null else "")}
	var design: Dictionary = BB_KEG_LOGO.design_for_batch(batch)
	if design.is_empty():
		return
	var key := str(JSON.stringify(design).hash())
	_bb_logo_key = key
	if _bb_logo_cache.has(key):
		_bb_logo_tex = _bb_logo_cache[key]
		queue_redraw()
		return
	if DisplayServer.get_name() == "headless":
		return   # nothing renders headless — the initials fallback shows
	if _bb_logo_pending.has(key):
		_bb_logo_pending[key].append(self)   # another tap is baking it — get it when done
		return
	_bb_logo_pending[key] = [self]
	var raw: ImageTexture = await LiveryLogoLibrary.rasterize(BB_KEG_LOGO.simplify(design))
	var tex: Texture2D = null
	if raw != null:
		var img: Image = raw.get_image()
		if img != null and not img.is_empty():
			tex = BB_KEG_LOGO.finish_image(img)
	_bb_logo_cache[key] = tex
	for t in _bb_logo_pending.get(key, []):
		if is_instance_valid(t) and t._bb_logo_key == key:   # still the same beer on that tap
			t._bb_logo_tex = tex
			t.queue_redraw()
	_bb_logo_pending.erase(key)

func _bb_setup() -> void:
	for n in [beer_name_label, volume_label, label_swatch, handle_sprite]:
		if n:
			n.visible = false
	var side := bb_is_side()
	var dep: float = _bb_side_depth() if side else 0.0
	var sgn: float = _bb_side_sign() if side else 0.0
	if tap_slot:
		tap_slot.position = Vector2(sgn * (dep + 8.0), 0.0) if side \
				else Vector2(0.0, BB_CAB_Y + BB_CAB_H * 0.5)   # keg port = the cooler door
		if bb_container:   # kegs go INTO the container: the port is where you stand
			tap_slot.position = Vector2(0.0, CT_ZONE_Y)
		var sv := tap_slot.get_node_or_null("SlotVisual")
		if sv:
			sv.visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if bb_container:   # the container itself is the solid wall (PatioArea)
		queue_redraw()
		return
	# The back bar is solid — you stand in front of it, not inside the tap wall.
	var body := StaticBody2D.new()
	body.name = "BackBarBody"
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(BB_W * 2.0, BB_CAB_Y + BB_CAB_H - BB_PLATE_TOP)
	cs.shape = rs
	cs.position = Vector2(0.0, (BB_PLATE_TOP + BB_CAB_Y + BB_CAB_H) * 0.5)
	if side:   # wall → counter front, one bay along the wall
		rs.size = Vector2(dep, SIDE_BAY_HALF * 2.0)
		cs.position = Vector2(sgn * dep * 0.5, 0.0)
	body.add_child(cs)
	add_child(body)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # 4x Blender layers drawn small
	queue_redraw()

func _bb_pulling() -> bool:
	return _is_pouring or (_minigame != null and is_instance_valid(_minigame))

func _bb_stow_keg(keg: Node) -> void:
	if not back_bar or keg == null or keg.has_meta("bay_feed"):
		return                     # container bay kegs stay in their bay, in sight
	_bb_keg = keg
	if keg is CanvasItem:
		(keg as CanvasItem).visible = false

func _bb_release_keg() -> void:
	if _bb_keg != null and is_instance_valid(_bb_keg) and _bb_keg is CanvasItem:
		(_bb_keg as CanvasItem).visible = true
	_bb_keg = null

func _bb_tap_number() -> int:
	var digits := ""
	for ch in String(name):
		if ch >= "0" and ch <= "9":
			digits += ch
	return int(digits) if digits != "" else 0

func _bb_initials() -> String:
	if tap_slot == null or tap_slot.connected_keg == null:
		return ""
	var out := ""
	for w in tap_slot.get_beer_name().split(" ", false):
		if out.length() >= 2:
			break
		out += w.substr(0, 1).to_upper()
	return out

## Beer colour from SRM (pale straw → amber → brown → black) for the keg level.
## Uses the batch's measured/estimated SRM; a keg with none (old saves, taproom
## test kegs) falls back to its style's typical SRM so a stout never shows gold.
func _bb_liquid_color() -> Color:
	var look := _current_beer_look()
	if look["color"] != null:
		return look["color"]
	var srm: float = float(look.get("srm", 0.0))
	if srm <= 0.0:
		var st = BeerStyleDatabase.get_style(_current_beer_style())
		if st != null and st.srm_max > 0:
			srm = (float(st.srm_min) + float(st.srm_max)) * 0.5
	if srm <= 0.0:
		srm = 6.0
	var stops := [[2.0, Color(0.98, 0.88, 0.45)], [6.0, Color(0.96, 0.70, 0.18)],
			[12.0, Color(0.82, 0.45, 0.10)], [20.0, Color(0.55, 0.24, 0.06)],
			[30.0, Color(0.30, 0.12, 0.04)], [40.0, Color(0.10, 0.05, 0.03)]]
	if srm <= stops[0][0]:
		return stops[0][1]
	for i in range(1, stops.size()):
		if srm <= stops[i][0]:
			var t: float = (srm - stops[i - 1][0]) / (stops[i][0] - stops[i - 1][0])
			return (stops[i - 1][1] as Color).lerp(stops[i][1], t)
	return stops[stops.size() - 1][1]

func _draw() -> void:
	if not back_bar:
		return
	if bb_container:
		if _bb_small():
			_ct_draw_small()
		else:
			_ct_draw()
		return
	if _bb_small():
		_bb_draw_small()
		return
	if _bb_art_ok():
		_bb_draw_3d()
		_draw_line_meter()
		return
	_draw_line_meter()
	var steel_d := Color(0.36, 0.38, 0.41)
	var steel := Color(0.58, 0.61, 0.65)
	var steel_l := Color(0.86, 0.88, 0.91)
	var has_keg: bool = tap_slot != null and tap_slot.connected_keg != null
	# ── the tap wall behind the handles (bays butt together into one wall) ──
	var plate := Rect2(-BB_W, BB_PLATE_TOP, BB_W * 2.0, BB_TRAY_Y - BB_PLATE_TOP)
	_bb_draw_tile_wall(plate, has_keg, steel_l)
	var x := 0.0
	# ── drip tray (dark grate, bright front lip) ──
	draw_rect(Rect2(-BB_W, BB_TRAY_Y, BB_W * 2.0, BB_CAB_Y - BB_TRAY_Y), Color(0.10, 0.10, 0.11))
	x = -BB_W + 2.0
	while x < BB_W:
		draw_line(Vector2(x, BB_TRAY_Y + 1.0), Vector2(x, BB_CAB_Y - 2.0), Color(0.30, 0.31, 0.33), 1.0)
		x += 4.0
	draw_line(Vector2(-BB_W, BB_CAB_Y - 0.5), Vector2(BB_W, BB_CAB_Y - 0.5), steel_l, 1.5)
	# ── glass-front keg cooler under the tap: you can see the keg inside ──
	var cab := Rect2(-BB_W, BB_CAB_Y, BB_W * 2.0, BB_CAB_H)
	draw_rect(cab, Color(0.24, 0.17, 0.12))                               # wood frame
	var inner := cab.grow(-2.0)
	draw_rect(inner, Color(0.09, 0.12, 0.15))                            # cold, dark inside
	draw_rect(Rect2(inner.position.x, inner.position.y, inner.size.x, 2.0), Color(0.55, 0.75, 0.95, 0.35))   # cooler light
	draw_line(Vector2(-BB_W + 0.5, BB_CAB_Y), Vector2(-BB_W + 0.5, BB_CAB_Y + BB_CAB_H), Color(0.12, 0.08, 0.06), 1.0)
	_bb_draw_keg(inner, has_keg, steel_d, steel, steel_l)
	# glass door: a couple of faint reflections + a pull on the right
	for gx in [-14.0, 6.0]:
		draw_line(Vector2(gx, inner.end.y), Vector2(gx + 9.0, inner.position.y), Color(1, 1, 1, 0.10), 2.0)
	draw_rect(Rect2(BB_W - 5.0, BB_CAB_Y + 8.0, 2.0, 8.0), steel_l)   # door pull
	# tap number, stamped on the cooler door
	var f := ThemeDB.fallback_font
	draw_string(f, Vector2(-BB_W + 3.0, BB_CAB_Y + BB_CAB_H - 4.0), str(_bb_tap_number()),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.85, 0.72, 0.50))
	# ── shank flange + chrome faucet + spout ──
	draw_circle(Vector2(0.0, -2.0), 4.0, steel_d.darkened(0.45))           # shank flange
	draw_circle(Vector2(0.0, -2.0), 2.6, steel)
	var body_pts := PackedVector2Array([Vector2(-3.0, -3.0), Vector2(3.0, -3.0),
			Vector2(2.5, 3.0), Vector2(-2.5, 3.0)])                         # faucet body
	draw_colored_polygon(body_pts, steel)
	draw_line(Vector2(-2.6, -2.5), Vector2(-2.2, 2.5), steel_l, 1.0)      # chrome glint
	draw_rect(Rect2(-1.2, 3.0, 2.4, BB_TRAY_Y - 1.0), steel_d)             # spout
	draw_rect(Rect2(-1.2, 3.0, 0.8, BB_TRAY_Y - 1.0), steel_l)
	if _bb_pulling() and has_keg:
		draw_line(Vector2(0.0, BB_TRAY_Y + 3.0), Vector2(0.0, BB_CAB_Y), _bb_liquid_color(), 2.0)
	# ── tap handle (pulls toward you while pouring: foreshortened) ──
	# A real brand handle: chrome ferrule, tapered shaft, and a wide plaque on top
	# carrying the beer's logo (its recipe label, simplified to read at this size).
	var squash: float = 0.62 if _bb_pulling() else 1.0
	draw_set_transform(Vector2(0.0, -3.0), 0.0, Vector2(1.0, squash))
	draw_rect(Rect2(-3.0, -5.0, 6.0, 5.0), steel)                          # ferrule
	draw_line(Vector2(-2.5, -4.5), Vector2(-2.5, -0.5), steel_l, 1.0)
	var hc := _bb_handle_color
	var shaft := PackedVector2Array([Vector2(-3.5, -5.0), Vector2(3.5, -5.0),
			Vector2(5.0, -24.0), Vector2(-5.0, -24.0)])
	draw_colored_polygon(shaft, hc)
	draw_line(Vector2(-3.5, -5.0), Vector2(-5.0, -24.0), hc.lightened(0.35), 1.0)   # lit edge
	draw_polyline(PackedVector2Array([Vector2(-3.5, -5.0), Vector2(-5.0, -24.0)]), hc.darkened(0.55), 1.0)
	draw_polyline(PackedVector2Array([Vector2(3.5, -5.0), Vector2(5.0, -24.0)]), hc.darkened(0.55), 1.0)
	var plaque := Rect2(-9.0, -43.0, 18.0, 20.0)
	draw_rect(plaque, hc)
	draw_rect(Rect2(plaque.position.x, plaque.position.y, plaque.size.x, 2.0), hc.lightened(0.25))
	draw_rect(plaque, hc.darkened(0.55), false, 1.0)
	if has_keg:
		var face := plaque.grow(-1.5)
		draw_rect(face, Color(0.97, 0.94, 0.86))
		if _bb_logo_tex != null:
			var ts: Vector2 = _bb_logo_tex.get_size()
			var s: float = minf(face.size.x / ts.x, face.size.y / ts.y)
			var sz: Vector2 = ts * s
			draw_texture_rect(_bb_logo_tex, Rect2(face.get_center() - sz * 0.5, sz), false)
		else:
			# logo still baking (or headless): the beer's initials
			var ini := _bb_initials()
			draw_string(f, Vector2(face.position.x, face.get_center().y + 3.0), ini,
					HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 8 if ini.length() > 1 else 10, hc.darkened(0.45))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# loading hint: carrying a keg and this cooler is free → outline the door
	if not has_keg and _player_nearby and _player_node != null \
			and (_player_node.has_meta("carried_keg") or _player_node.get("carried_keg") != null):
		draw_rect(cab.grow(1.0), Color(1.0, 0.85, 0.35, 0.95), false, 2.0)

# ── Tap line dirt meter ──────────────────────────────────────────────────────
# Only while the taproom is CLOSED (that's when lines get cleaned): a small bar
# above the handle. Green → yellow → red as the 14-day clean window runs out, a
# coloured stripe while old flavour is still in the line, blue while cleaning.
const LINE_METER_RECT := Rect2(-18.0, -58.0, 36.0, 6.0)

func _draw_line_meter() -> void:
	if bb_is_side() or _tls().taproom_open():
		return
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	TapLineMenu.draw_meter(self, LINE_METER_RECT, String(name))
	if _tls().is_overdue(String(name)) and _tls().stage(String(name)) == "":
		draw_string(ThemeDB.fallback_font, Vector2(LINE_METER_RECT.end.x + 2.0, LINE_METER_RECT.end.y + 1.0),
				"!", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1.0, 0.35, 0.25))

func _open_line_menu() -> void:
	if _tls().taproom_open():
		_bb_show_readout("Clean the lines after you close the taproom.")
		return
	TapLineMenu.open(self)

## Pad Y (PadUI): open the tap line menu at the nearest tap while closed.
func pad_y_range() -> float:
	if not back_bar or _tls().taproom_open() or not _player_nearby or not _is_nearest_tap():
		return 0.0
	return 90.0

func pad_y_use() -> void:
	_open_line_menu()


# ── 3D back bar (Blender layers: art work/taproom 3d/build_taps.py + render_layers.py) ──
# Every layer shares one frame (game rect BB_ART_FRAME, rendered at 4x). In between the
# layers the game draws the live parts: the beer's packaged can/bottle on the shelf
# (its real label, LiveryCanvas), the brewery's toon keg in the cooler (KegArtBaker)
# with a sight-glass level gauge, and the beer's logo on the handle plaque.
const BB_ART_DIR := "res://assets/taproom/backbar/"
const BB_ART_FRAME := Rect2(-25.0, -50.0, 50.0, 96.0)
const BB_FACE_UP := Rect2(-7.5, -43.29, 15.0, 16.53)     # plaque logo face (backbar_meta.json)
const BB_FACE_PULL := Rect2(-7.5, -30.51, 15.0, 11.83)
const BB_SHELF_BASE_Y := -17.6        # where a container stands on the shelf
const BB_COOLER_FLOOR_Y := 42.0
const BB_KEG_H := 25.0                 # drawn height of a keg in the cooler
const BB_GAUGE := Rect2(13.0, 19.0, 3.0, 22.0)
const BB_KEG_BAKER := preload("res://scripts/brewing/keg_art_baker.gd")
static var _bb_art: Dictionary = {}
static var _bb_art_loaded: bool = false
static var _bb_pack_cache: Dictionary = {}     # design hash → container texture
static var _bb_pack_pending: Dictionary = {}   # design hash → taps waiting
var _bb_shelf: Array = []                      # [{key, bottle}] containers on this tap's shelf
var _bb_keg_logo: Dictionary = {}

## Adds ONE MORE back-bar tap at runtime (a player-added tap) with the full 3D
## look: back_bar must be set BEFORE it enters the tree (_ready reads it). Bays
## are 50 px wide and the tile wall repeats every bay, so a tap placed 50 px from
## its neighbour joins the wall seamlessly. Use this for any future "add a tap".
const TAP_SCENE_PATH := "res://scenes/taproom/tap_handle.tscn"
const BACK_BAR_SPACING := 50.0
static func spawn_back_bar_tap(parent: Node, pos: Vector2, tap_name: String = "", facing: String = "south") -> Node2D:
	var tap := (load(TAP_SCENE_PATH) as PackedScene).instantiate() as Node2D
	tap.set("back_bar", true)
	tap.set("bb_facing", facing)
	if tap_name != "":
		tap.name = tap_name
	tap.position = pos
	parent.add_child(tap)
	return tap

static func _bb_load_art() -> void:
	if _bb_art_loaded:
		return
	_bb_art_loaded = true
	for n in ["bay_bg", "cooler_front", "faucet", "handle_ferrule", "handle_body", "handle_face",
			"handle_ferrule_pull", "handle_body_pull", "handle_face_pull"]:
		var p: String = BB_ART_DIR + n + ".png"
		if ResourceLoader.exists(p):
			_bb_art[n] = load(p)

func _bb_art_ok() -> bool:
	_bb_load_art()
	return _bb_art.has("bay_bg")

func _bb_tex(n: String) -> Texture2D:
	return _bb_art.get(n, null) as Texture2D

## Side-wall tap (render_side_taps.py layers): the counter runs along the wall, the
## faucet + handle face into the room. The cooler door is edge-on from this camera, so
## the keg's level shows on a sight-glass gauge on the counter front instead, and the
## handle plaque is turned toward the camera so the beer's logo still reads.
func _bb_draw_side() -> void:
	var has_keg: bool = tap_slot != null and tap_slot.connected_keg != null
	var pulling: bool = _bb_pulling()
	var m: Dictionary = side_meta(bb_facing)
	var an: Array = m.get("anchor", [0, 0])
	var fr := Rect2(-float(an[0]), -float(an[1]), float(m.get("w", 30)), float(m.get("h", 136)))
	var pre := "side_%s_" % bb_facing
	var tx := func(n: String) -> Texture2D:
		var p: String = BB_ART_DIR + pre + n + ".png"
		if not _bb_art.has(pre + n) and ResourceLoader.exists(p):
			_bb_art[pre + n] = load(p)
		return _bb_art.get(pre + n, null)
	var bg: Texture2D = tx.call("bay_bg")
	if bg == null:
		return
	draw_texture_rect(bg, fr, false)
	draw_texture_rect(tx.call("cooler_front"), fr, false)
	draw_texture_rect(tx.call("faucet"), fr, false)
	if pulling and has_keg:
		var sp := _bb_side_pt("spout")
		draw_line(sp, sp + Vector2(0.0, 7.0), _bb_liquid_color(), 1.6)
	var suf: String = "_pull" if pulling else ""
	draw_texture_rect(tx.call("handle_ferrule" + suf), fr, false)
	draw_texture_rect(tx.call("handle_body" + suf), fr, false, _bb_handle_color)
	if has_keg:
		draw_texture_rect(tx.call("handle_face" + suf), fr, false)
		var fa: Array = m.get("face_pull" if pulling else "face", [])
		if fa.size() == 4 and _bb_logo_tex != null:
			var face := Rect2(float(fa[0]) - float(an[0]), float(fa[1]) - float(an[1]), float(fa[2]), float(fa[3])).grow(-1.5)
			var ls: Vector2 = _bb_logo_tex.get_size()
			var s: float = minf(face.size.x / ls.x, face.size.y / ls.y)
			var sz: Vector2 = ls * s
			draw_texture_rect(_bb_logo_tex, Rect2(face.get_center() - sz * 0.5, sz), false)
	# sight-glass gauge + tap number on the counter front (the keg is out of sight)
	var cf := _bb_side_pt("counter_front")
	var ct := _bb_side_pt("counter_top")
	var g := Rect2(cf.x - _bb_side_sign() * 2.5 - 1.5, ct.y + 4.0, 3.0, 16.0)
	draw_rect(g.grow(0.8), Color(0.55, 0.57, 0.60))
	draw_rect(g, Color(0.06, 0.08, 0.10))
	if has_keg:
		var cap: float = tap_slot.get_capacity_oz()
		var pct: float = clampf(tap_slot.get_remaining_oz() / cap, 0.0, 1.0) if cap > 0.0 else 0.0
		var lh: float = g.size.y * pct
		if lh > 0.0:
			draw_rect(Rect2(g.position.x, g.end.y - lh, g.size.x, lh), _bb_liquid_color())
		if pct <= 0.12:
			draw_rect(g.grow(1.6), Color(0.95, 0.30, 0.25), false, 1.0)
	draw_string(ThemeDB.fallback_font, Vector2(g.position.x - 1.0, g.end.y + 8.0), str(_bb_tap_number()),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(0.85, 0.72, 0.50))
	if not has_keg and _player_nearby and _player_node != null \
			and (_player_node.has_meta("carried_keg") or _player_node.get("carried_keg") != null):
		var x0: float = minf(0.0, cf.x)
		draw_rect(Rect2(x0, -SIDE_BAY_HALF, absf(cf.x), SIDE_BAY_HALF * 2.0).grow(1.0), Color(1.0, 0.85, 0.35, 0.95), false, 2.0)

## The Photo Studio's copy of this bay (TaproomBackdrop, user 12-17): the shelf's real
## cans / bottles, ready to draw — [{tex, h, bottle}].
func bb_shelf_art() -> Array:
	var out: Array = []
	if tap_slot == null or tap_slot.connected_keg == null:
		return out
	for item: Dictionary in _bb_shelf:
		var tex: Texture2D = _bb_pack_cache.get(item["key"], null)
		if tex != null:
			out.append({"tex": tex, "h": float(item["h"]), "bottle": bool(item["bottle"])})
	return out

func _bb_draw_3d() -> void:
	if bb_is_side():
		_bb_draw_side()
		return
	var has_keg: bool = tap_slot != null and tap_slot.connected_keg != null
	var pulling: bool = _bb_pulling()
	draw_texture_rect(_bb_tex("bay_bg"), BB_ART_FRAME, false)
	# shelf: the beer's packaged can / bottle with its real label
	if has_keg:
		for item: Dictionary in _bb_shelf:
			var tex: Texture2D = _bb_pack_cache.get(item["key"], null)
			if tex == null:
				continue
			var ts: Vector2 = tex.get_size()
			var h: float = float(item["h"])
			var w: float = h * ts.x / ts.y
			var cx: float = -17.5 if bool(item["bottle"]) else 17.0
			draw_texture_rect(tex, Rect2(cx - w * 0.5, BB_SHELF_BASE_Y - h, w, h), false)
	# cooler: the toon keg + sight-glass level
	_bb_draw_cooler_keg(has_keg)
	draw_texture_rect(_bb_tex("cooler_front"), BB_ART_FRAME, false)
	var f := ThemeDB.fallback_font
	draw_string(f, Vector2(-BB_W + 3.5, BB_CAB_Y + BB_CAB_H - 4.0), str(_bb_tap_number()),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.85, 0.72, 0.50))
	draw_texture_rect(_bb_tex("faucet"), BB_ART_FRAME, false)
	if pulling and has_keg:
		draw_line(Vector2(0.0, BB_TRAY_Y + 2.5), Vector2(0.0, BB_CAB_Y - 1.0), _bb_liquid_color(), 1.6)
	# handle: chrome ferrule, brand-tinted body, cream plaque face + logo
	var suf: String = "_pull" if pulling else ""
	draw_texture_rect(_bb_tex("handle_ferrule" + suf), BB_ART_FRAME, false)
	draw_texture_rect(_bb_tex("handle_body" + suf), BB_ART_FRAME, false, _bb_handle_color)
	if has_keg:
		draw_texture_rect(_bb_tex("handle_face" + suf), BB_ART_FRAME, false)
		var face: Rect2 = (BB_FACE_PULL if pulling else BB_FACE_UP).grow(-1.0)
		if _bb_logo_tex != null:
			var ls: Vector2 = _bb_logo_tex.get_size()
			var s: float = minf(face.size.x / ls.x, face.size.y / ls.y)
			var sz: Vector2 = ls * s
			draw_texture_rect(_bb_logo_tex, Rect2(face.get_center() - sz * 0.5, sz), false)
		else:
			var ini := _bb_initials()
			draw_string(f, Vector2(face.position.x, face.get_center().y + 3.0), ini,
					HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 8 if ini.length() > 1 else 10, _bb_handle_color.darkened(0.45))
	if not has_keg and _player_nearby and _player_node != null \
			and (_player_node.has_meta("carried_keg") or _player_node.get("carried_keg") != null):
		draw_rect(Rect2(-BB_W, BB_CAB_Y, BB_W * 2.0, BB_CAB_H).grow(1.0), Color(1.0, 0.85, 0.35, 0.95), false, 2.0)

## The same toon keg the brewery floor uses, standing in the cooler, plus a
## sight-glass gauge showing what's left (red when low / kicked).
func _bb_draw_cooler_keg(has_keg: bool) -> void:
	if not has_keg:
		# a loose coupler hanging on its beer line, waiting for a keg
		draw_line(Vector2(0.0, BB_CAB_Y + 2.0), Vector2(1.5, BB_CAB_Y + 11.0), Color(0.85, 0.88, 0.92, 0.55), 1.0)
		draw_rect(Rect2(-1.5, BB_CAB_Y + 11.0, 6.0, 3.0), Color(0.05, 0.05, 0.05))
		return
	var cap: float = tap_slot.get_capacity_oz()
	var pct: float = clampf(tap_slot.get_remaining_oz() / cap, 0.0, 1.0) if cap > 0.0 else 0.0
	var half: bool = cap <= 0.0 or cap > 1000.0
	var tex: Texture2D = BB_KEG_BAKER.request(half, false, _bb_handle_color, Callable(self, "queue_redraw"), _bb_keg_logo)
	var size_in: Vector2 = BB_KEG_BAKER.side_size_in(half)
	var h: float = BB_KEG_H
	var w: float = h * size_in.x / size_in.y
	var kr := Rect2(-2.0 - w * 0.5, BB_COOLER_FLOOR_Y - h, w, h)
	draw_line(Vector2(-2.0, BB_CAB_Y + 1.0), Vector2(-2.0, kr.position.y + 3.0), Color(0.85, 0.88, 0.92, 0.5), 1.0)   # beer line
	if tex != null:
		draw_texture_rect(tex, kr, false)
	else:   # bake pending / headless: a plain steel keg
		draw_rect(kr.grow(-1.5), Color(0.72, 0.74, 0.77))
		draw_rect(Rect2(kr.position.x + 1.5, kr.position.y + kr.size.y * 0.4, kr.size.x - 3.0, 3.0), _bb_handle_color)
	# sight-glass level gauge
	var g := BB_GAUGE
	draw_rect(g.grow(0.8), Color(0.55, 0.57, 0.60))
	draw_rect(g, Color(0.06, 0.08, 0.10))
	var lh: float = g.size.y * pct
	if lh > 0.0:
		draw_rect(Rect2(g.position.x, g.end.y - lh, g.size.x, lh), _bb_liquid_color())
		draw_line(Vector2(g.position.x, g.end.y - lh), Vector2(g.end.x, g.end.y - lh), Color(0.98, 0.95, 0.85, 0.95), 1.0)
	draw_line(Vector2(g.position.x + 0.5, g.position.y), Vector2(g.position.x + 0.5, g.end.y), Color(1, 1, 1, 0.35), 1.0)
	if pct <= 0.12:
		draw_rect(g.grow(1.6), Color(0.95, 0.30, 0.25), false, 1.0)

## Which containers go on the shelf: the ones this beer is actually packaged in
## (can / bottle cases in stock). Nothing in stock → the container its label was
## designed for. A draft-only beer with no label shows nothing. Each one is the
## player's own label, rendered like the label editor shows it.
func _bb_refresh_shelf(keg: Node) -> void:
	_bb_shelf = []
	_bb_keg_logo = {}
	if keg == null:
		return
	var batch: Dictionary = {}
	var bd = keg.get("batch_data")
	if bd is Dictionary:
		batch = bd
	var beer: String = str(batch.get("recipe_name", tap_slot.get_beer_name() if tap_slot else ""))
	_bb_keg_logo = BB_KEG_LOGO.design_for_batch(batch) if not batch.is_empty() else {}
	var livery: Dictionary = _bb_recipe_livery(beer)
	var has_can := false
	var has_bottle := false
	var va := get_node_or_null("/root/VenueAccounts")
	if va != null and va.has_method("stock_detail") and beer != "":
		var st: Dictionary = va.stock_detail().get(beer, {})
		has_can = int(st.get("can_cases", 0)) > 0
		has_bottle = int(st.get("bottle_cases", 0)) > 0
	if not has_can and not has_bottle:
		if livery.is_empty():
			return
		has_bottle = LiveryContainerArt.is_bottle(int(livery.get("container", 0)))
		has_can = not has_bottle
	var brand: Color = _bb_handle_color
	for want_bottle: bool in [true, false]:
		if (want_bottle and not has_bottle) or (not want_bottle and not has_can):
			continue
		var d: Dictionary = livery.duplicate(true)
		if d.is_empty():   # packaged, but no label designed: brand colour + its keg badge
			d = {"container": 0, "base_color": brand.to_html(), "elements": []}
			if not _bb_keg_logo.is_empty():
				var lg: Dictionary = LiveryDesign.new_logo(beer, _bb_keg_logo)
				lg["size"] = 0.7
				d["elements"] = [lg]
		var c: int = int(d.get("container", 0))
		if want_bottle != LiveryContainerArt.is_bottle(c):
			d["container"] = LiveryDesign.ContainerType.BOTTLE if want_bottle else LiveryDesign.ContainerType.CAN_12
			c = int(d["container"])
		# shelf heights (game px) — real proportions, a touch larger to read
		var h: float = 14.0
		match c:
			LiveryDesign.ContainerType.CAN_12: h = 8.5
			LiveryDesign.ContainerType.CAN_16: h = 10.5
			LiveryDesign.ContainerType.BOTTLE_22: h = 17.0
		var key := str(JSON.stringify(d).hash())
		_bb_shelf.append({"key": key, "bottle": want_bottle, "h": h})
		_bb_bake_container(key, d)

func _bb_recipe_livery(beer: String) -> Dictionary:
	var rl := get_node_or_null("/root/RecipeLibrary")
	if rl == null or beer == "":
		return {}
	for r in rl.get_all_recipes():
		if r is Dictionary and str(r.get("name", "")) == beer:
			var liv = r.get("livery", {})
			return (liv as Dictionary) if liv is Dictionary else {}
	return {}

func _bb_bake_container(key: String, design: Dictionary) -> void:
	if _bb_pack_cache.has(key):
		queue_redraw()
		return
	if DisplayServer.get_name() == "headless":
		return
	if _bb_pack_pending.has(key):
		(_bb_pack_pending[key] as Array).append(self)
		return
	_bb_pack_pending[key] = [self]
	var tex: ImageTexture = await LiveryLogoLibrary.rasterize_container(design)
	_bb_pack_cache[key] = tex
	for t in _bb_pack_pending.get(key, []):
		if is_instance_valid(t):
			t.queue_redraw()
	_bb_pack_pending.erase(key)


func _bb_abv() -> float:
	if tap_slot == null or tap_slot.connected_keg == null:
		return 0.0
	var keg = tap_slot.connected_keg
	if keg.get("beer_abv") != null and float(keg.get("beer_abv")) > 0.0:
		return float(keg.get("beer_abv"))
	var bd = keg.get("batch_data")
	if bd is Dictionary:
		for k in ["actual_abv", "abv", "est_abv", "target_abv"]:
			if float(str(bd.get(k, 0.0)).to_float()) > 0.0:
				return str(bd.get(k)).to_float()
	return 0.0

## The tap wall: cream subway tile with a display shelf — each tap shows off its
## beer's bottle and can (brand colour + logo) in the gutters beside the handle.
func _bb_draw_tile_wall(plate: Rect2, has_keg: bool, steel_l: Color) -> void:
	var hc := _bb_handle_color
	# subway tile + a little shelf with this beer's bottle and can on show
	draw_rect(plate, Color(0.86, 0.85, 0.80))
	var ty := plate.position.y
	var row := 0
	while ty < plate.end.y:
		draw_line(Vector2(-BB_W, ty), Vector2(BB_W, ty), Color(0.70, 0.69, 0.64), 1.0)
		var off := 0.0 if row % 2 == 0 else 6.0
		var tx := -BB_W + off
		while tx < BB_W:
			draw_line(Vector2(tx, ty), Vector2(tx, minf(ty + 6.0, plate.end.y)), Color(0.70, 0.69, 0.64), 1.0)
			tx += 12.0
		ty += 6.0
		row += 1
	var shelf_y := -16.0
	draw_rect(Rect2(-BB_W, shelf_y, BB_W * 2.0, 2.0), Color(0.40, 0.27, 0.16))
	if has_keg:
		# bottle (left gutter)
		var bx := -BB_W + 7.0
		draw_rect(Rect2(bx - 2.5, shelf_y - 10.0, 5.0, 10.0), Color(0.35, 0.20, 0.08))
		draw_rect(Rect2(bx - 1.0, shelf_y - 14.0, 2.0, 4.0), Color(0.35, 0.20, 0.08))
		draw_rect(Rect2(bx - 2.5, shelf_y - 7.0, 5.0, 4.0), hc)
		# can (right gutter)
		var cx := BB_W - 8.0
		draw_rect(Rect2(cx - 3.0, shelf_y - 10.0, 6.0, 10.0), hc)
		draw_rect(Rect2(cx - 3.0, shelf_y - 10.0, 6.0, 1.0), Color(0.85, 0.87, 0.9))
		if _bb_logo_tex != null:
			draw_texture_rect(_bb_logo_tex, Rect2(cx - 2.5, shelf_y - 8.0, 5.0, 5.0), false)
	draw_line(Vector2(-BB_W, plate.position.y + 0.5), Vector2(BB_W, plate.position.y + 0.5), steel_l, 1.5)

## The keg standing in the cooler, with a cut-away level showing the beer left.
## Half barrels draw wide, sixtels slim (by capacity). No keg → just the coupler
## and its beer line hanging, waiting for one.
func _bb_draw_keg(inner: Rect2, has_keg: bool, steel_d: Color, steel: Color, steel_l: Color) -> void:
	var line_col := Color(0.85, 0.88, 0.92, 0.55)
	if not has_keg:
		draw_line(Vector2(0.0, BB_CAB_Y), Vector2(1.5, inner.position.y + 9.0), line_col, 1.0)
		draw_rect(Rect2(-1.5, inner.position.y + 9.0, 6.0, 3.0), Color(0.05, 0.05, 0.05))   # loose coupler
		draw_rect(Rect2(-0.5, inner.position.y + 9.5, 3.0, 1.0), steel)
		return
	var cap: float = tap_slot.get_capacity_oz()
	var pct: float = clampf(tap_slot.get_remaining_oz() / cap, 0.0, 1.0) if cap > 0.0 else 0.0
	var half_w: float = 7.0 if cap <= 0.0 or cap > 1000.0 else 4.5      # 1/2 bbl vs 1/6 bbl
	var top: float = inner.position.y + 5.0
	var bot: float = inner.end.y - 1.0
	var body := Rect2(-half_w, top, half_w * 2.0, bot - top)
	# beer line from the coupler up to the faucet shank
	draw_line(Vector2(0.0, top - 2.0), Vector2(0.0, BB_CAB_Y), line_col, 1.0)
	# keg shell (steel, lit from the left) — rounded shoulders, not a box
	var c := 2.0
	draw_colored_polygon(PackedVector2Array([
			Vector2(body.position.x + c, body.position.y), Vector2(body.end.x - c, body.position.y),
			Vector2(body.end.x, body.position.y + c), Vector2(body.end.x, body.end.y - c),
			Vector2(body.end.x - c, body.end.y), Vector2(body.position.x + c, body.end.y),
			Vector2(body.position.x, body.end.y - c), Vector2(body.position.x, body.position.y + c)]), steel)
	# silver keg; below the level line the beer shows through in its own colour
	var win := body.grow_individual(-1.5, -2.0, -1.5, -2.0)
	draw_rect(win, Color(0.76, 0.78, 0.81))
	var h: float = win.size.y * pct
	if h > 0.0:
		var low := pct <= 0.12
		var lc := _bb_liquid_color()
		draw_rect(Rect2(win.position.x, win.end.y - h, win.size.x, h), lc)
		draw_line(Vector2(win.position.x, win.end.y - h), Vector2(win.end.x, win.end.y - h),
				Color(0.98, 0.95, 0.85, 0.95), 1.0)                       # foam line
		if low:
			draw_rect(body.grow(1.0), Color(0.95, 0.30, 0.25), false, 1.0)   # running low
	else:
		draw_rect(body.grow(1.0), Color(0.95, 0.30, 0.25), false, 1.0)       # kicked
	# shell detail over the cut-away: chimes, rolling rings, left highlight
	draw_rect(Rect2(body.position.x + c, body.position.y, body.size.x - c * 2.0, 2.0), steel_l)   # top chime
	draw_rect(Rect2(body.position.x + c, body.end.y - 2.0, body.size.x - c * 2.0, 2.0), steel)   # bottom chime
	for frac in [0.36, 0.68]:
		var ry: float = body.position.y + body.size.y * frac
		draw_line(Vector2(body.position.x, ry), Vector2(body.end.x, ry), Color(steel_d.r, steel_d.g, steel_d.b, 0.75), 1.0)
	draw_line(Vector2(body.position.x + 0.5, top + c), Vector2(body.position.x + 0.5, bot - c), steel_l, 1.0)
	draw_line(Vector2(body.end.x - 0.5, top + c), Vector2(body.end.x - 0.5, bot - c), steel_d, 1.0)   # shaded side
	# coupler on the spear
	draw_rect(Rect2(-2.5, top - 3.0, 5.0, 3.0), Color(0.05, 0.05, 0.05))
	draw_rect(Rect2(-1.0, top - 3.5, 2.0, 1.0), steel)

## One shared on-screen readout for whichever back-bar tap you're standing at.
func _bb_readout() -> Label:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	var layer := scene.get_node_or_null("TapReadout") as CanvasLayer
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "TapReadout"
		layer.layer = 35
		scene.add_child(layer)
		var lbl := Label.new()
		lbl.name = "Lbl"
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.07, 0.06, 0.88)
		sb.border_color = Color(0.86, 0.70, 0.42)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(6)
		sb.content_margin_left = 14.0
		sb.content_margin_right = 14.0
		sb.content_margin_top = 6.0
		sb.content_margin_bottom = 6.0
		lbl.add_theme_stylebox_override("normal", sb)
		lbl.add_theme_font_size_override("font_size", 15)
		lbl.add_theme_color_override("font_color", Color(0.98, 0.92, 0.75))
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.anchor_left = 0.5
		lbl.anchor_right = 0.5
		lbl.anchor_top = 1.0
		lbl.anchor_bottom = 1.0
		lbl.offset_left = -280.0
		lbl.offset_right = 280.0
		lbl.offset_top = -124.0
		lbl.offset_bottom = -72.0
		lbl.grow_vertical = Control.GROW_DIRECTION_BEGIN
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(lbl)
	return layer.get_node("Lbl") as Label

func _bb_show_readout(action: String) -> void:
	var lbl := _bb_readout()
	if lbl == null:
		return
	var head := "Tap %d" % _bb_tap_number()
	if tap_slot and tap_slot.connected_keg != null:
		var rem_pints: int = int(round(tap_slot.get_remaining_oz() / 16.0))
		var cap_pints: int = int(round(tap_slot.get_capacity_oz() / 16.0))
		head += "  ·  %s" % tap_slot.get_beer_name()
		# style + ABV (what a tap-list chalkboard would say, but readable)
		var bits: Array = []
		var style := _current_beer_style().replace("_", " ")
		if style != "":
			bits.append(style.capitalize() if style == style.to_lower() else style)
		var abv := _bb_abv()
		if abv > 0.0:
			bits.append("%.1f%% ABV" % abv)
		if not bits.is_empty():
			head += "  (%s)" % ", ".join(PackedStringArray(bits))
		head += "  ·  %s" % (("%d / %d pints" % [rem_pints, cap_pints]) if cap_pints > 0 else ("%d pints" % rem_pints))
	else:
		head += "  ·  empty"
	lbl.text = head + ("\n" + action if action != "" else "")
	lbl.get_parent().set_meta("owner_tap", get_instance_id())
	lbl.get_parent().visible = true

func _bb_hide_readout() -> void:
	var lbl := _bb_readout()
	if lbl == null:
		return
	var layer := lbl.get_parent()
	if int(layer.get_meta("owner_tap", 0)) == get_instance_id():
		layer.visible = false

# ── Labels ────────────────────────────────────────────────────────────────────

func _apply_keg_color(keg: Node) -> void:
	var c: Color = Color(0.83, 0.66, 0.20)   # default amber if no label color
	var raw = keg.get("label_color")
	if raw != null:
		# keg_item path — label_color is a Color property
		c = raw if raw is Color else Color(str(raw))
	else:
		# BeerKeg path — brand color lives in batch_data["label_color"] (hex string)
		var bd = keg.get("batch_data")
		if bd is Dictionary and bd.has("label_color") and str(bd["label_color"]) != "":
			c = Color(str(bd["label_color"]))

	# Set the handle rectangle's fill COLOR directly — vivid and clear
	if handle_sprite is ColorRect:
		handle_sprite.color = c
	elif handle_sprite is CanvasItem:
		handle_sprite.modulate = c   # fallback for Sprite2D

	# Show the color swatch chip next to the beer name
	if label_swatch:
		label_swatch.color   = c
		label_swatch.visible = not back_bar
	_bb_handle_color = c
	_bb_load_logo(keg)
	if back_bar:
		_bb_refresh_shelf(keg)
	queue_redraw()

	print("[TapHandle] Handle colored: %s" % c)

func _clear_keg_color() -> void:
	# Reset to plain wood brown
	if handle_sprite is ColorRect:
		handle_sprite.color = Color(0.55, 0.38, 0.20)
	elif handle_sprite is CanvasItem:
		handle_sprite.modulate = Color.WHITE
	if label_swatch:
		label_swatch.visible = false
	_bb_handle_color = Color(0.13, 0.13, 0.14)   # blank black handle on an empty line
	_bb_logo_tex = null
	_bb_logo_key = ""
	_bb_shelf = []
	_bb_keg_logo = {}
	queue_redraw()

func _refresh_labels() -> void:
	if back_bar:
		queue_redraw()
		if _player_nearby:
			_update_prompt()
	var name_str := ""
	var vol_str  := ""
	if tap_slot and tap_slot.connected_keg != null:
		name_str = tap_slot.get_beer_name()
		# Use the slot's oz helpers — they read BeerKeg.pints_in_keg AND keg_item's
		# current_volume_oz, so a real BeerKeg no longer shows "0 pints". Show
		# remaining-of-capacity so the size (1/6 ≈ 41, 1/2 = 124 pints) is visible.
		var rem_pints: int = int(round(tap_slot.get_remaining_oz() / 16.0))
		var cap_pints: int = int(round(tap_slot.get_capacity_oz() / 16.0))
		vol_str = ("%d / %d pints" % [rem_pints, cap_pints]) if cap_pints > 0 else ("%d pints" % rem_pints)
	else:
		name_str = "— Empty —"
		vol_str  = ""
	if beer_name_label:
		beer_name_label.text = name_str
	if volume_label:
		volume_label.text = vol_str

# ── Proximity ─────────────────────────────────────────────────────────────────

## True if no other tap that also has the player in its zone is closer (by x —
## taps sit in a row) to the player than this one.
## Where the player stands to pour at this tap (the interact zone's centre).
func _pour_spot() -> Vector2:
	return interact_zone.global_position if interact_zone else global_position

func _is_nearest_tap() -> bool:
	if _player_node == null or not (_player_node is Node2D):
		return true
	# distance to each tap's POUR ZONE (works for back-wall rows and side-wall columns)
	var pp: Vector2 = (_player_node as Node2D).global_position
	var my_d: float = _pour_spot().distance_to(pp)
	for t in get_parent().get_children():
		if t == self or not (t is Node2D) or t.get("_player_nearby") != true or not t.has_method("_pour_spot"):
			continue
		var d: float = t._pour_spot().distance_to(pp)
		if d < my_d or (d == my_d and t.get_index() < get_index()):
			return false
	return true

func _on_player_near(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = true
		_player_node   = body
		_update_prompt()
		if back_bar and tap_slot != null and tap_slot.connected_keg != null:
			_bb_refresh_shelf(tap_slot.connected_keg)   # packaged stock may have changed

func _on_player_left(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = false
		_player_node   = null
		if _is_pouring:
			_finish_pour(false)
		_hide_prompt()

func _update_prompt() -> void:
	if back_bar:
		queue_redraw()   # keg-loading outline
		var player_carrying := _player_node != null and (
				_player_node.has_meta("carried_keg") or _player_node.get("carried_keg") != null)
		var act := ""
		if player_carrying:
			act = "[E] Load keg into the cooler" if tap_slot and tap_slot.connected_keg == null \
					else "This line already has a keg"
		elif tap_slot and tap_slot.connected_keg != null:
			act = "Pouring..." if _is_pouring else ("[E] Pour  ·  [Q] Pull keg" if tap_slot.has_beer() \
					else "Keg kicked  ·  [E] Take it out")
		else:
			act = "Bring a keg from cold storage"
		if _tls().is_offline(String(name)) and not player_carrying:
			act = "Line hooked to the cleaning keg — no pouring"
		if not _tls().taproom_open():
			# Closed: show the line's condition + the cleaning shortcut.
			act += "\nLine: %s  ·  [C] / (Y) Clean lines" % TapLineMenu.line_status_text(String(name))
		_bb_show_readout(act)
		return
	var prompt := get_node_or_null("InteractPrompt")
	if prompt == null:
		# Create it dynamically if it doesn't exist in the scene
		prompt = Label.new()
		prompt.name = "InteractPrompt"
		prompt.add_theme_font_size_override("font_size", 8)
		add_child(prompt)
	# Decide what message to show
	var player_carrying := _player_node != null and (
			_player_node.has_meta("carried_keg") or _player_node.get("carried_keg") != null)
	var msg := ""
	if player_carrying:
		if tap_slot and tap_slot.connected_keg == null:
			msg = "[E] Connect keg"
		elif tap_slot and tap_slot.connected_keg != null:
			msg = "Tap already full"
	elif tap_slot and tap_slot.connected_keg != null:
		if not _is_pouring:
			msg = "[E] Pour  |  Hold [E] to pour"
		else:
			msg = "Pouring..."
	else:
		msg = "Empty — bring a keg"
	prompt.text = msg
	prompt.position = Vector2(-40, -78)
	prompt.add_theme_color_override("font_color", Color(0.9, 1.0, 0.6, 1))
	prompt.visible = true

func _hide_prompt() -> void:
	if back_bar:
		_bb_hide_readout()
		queue_redraw()
		return
	var prompt := get_node_or_null("InteractPrompt")
	if prompt:
		prompt.visible = false

# ── Closed view: small side taps (user 12-03) ────────────────────────────────
# The taproom turns with the camera (TaproomView): open = the camera faces the east
# tap wall and the full back-bar bays above face it. Closed = the normal north-up
# view, where that wall is a SIDE wall — so the bays draw as a back counter along the
# wall with small side-on handles (nobody pours while the taproom is closed). Same
# solid body and keg slot as the open bay; only the drawing changes.
func _bb_small() -> bool:
	if bb_facing != "south":
		return false
	var tv = get_node_or_null("/root/TaproomView")
	if tv == null or bool(tv.get("turned")):
		return false
	var room: Node = tv.room()
	return room != null and room.is_ancestor_of(self) and absf(float(tv.room_screen_quarters())) > 0.0

## Drawn in SCREEN axes (x → right, y → down) with the origin on the wall line at the
## middle of this bay; the room lies to the left (x < 0).
func _bb_draw_small() -> void:
	var tv = get_node_or_null("/root/TaproomView")
	# Fixed to the wall (the closed view's screen axes), NOT the live angle: a redraw
	# mid-swing would otherwise bake a 45° tilt in.
	var r: Node2D = tv.room()
	draw_set_transform(Vector2(0.0, BB_PLATE_TOP), -r.global_rotation if r else 0.0, Vector2.ONE)
	if _bb_draw_small_art():
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var depth: float = BB_CAB_Y + BB_CAB_H - BB_PLATE_TOP      # = the solid back-bar body
	var has_keg: bool = tap_slot != null and tap_slot.connected_keg != null
	var wood := Color(0.33, 0.23, 0.15)
	var top := Rect2(-depth, -BB_W, depth, BB_W * 2.0)
	draw_rect(top, wood)                                                     # back-counter top
	draw_rect(Rect2(-depth, -BB_W, 4.0, BB_W * 2.0), wood.darkened(0.35))      # front lip
	draw_line(Vector2(-depth, BB_W - 0.5), Vector2(0.0, BB_W - 0.5), wood.darkened(0.5), 1.0)   # bay seam
	draw_rect(Rect2(-6.0, -BB_W, 6.0, BB_W * 2.0), Color(0.90, 0.87, 0.78))   # tile backsplash
	draw_line(Vector2(-6.0, -BB_W), Vector2(-6.0, BB_W), Color(0.62, 0.58, 0.50), 1.0)
	var steel := Color(0.70, 0.73, 0.77)
	draw_rect(Rect2(-27.0, -6.0, 11.0, 12.0), Color(0.10, 0.10, 0.11))      # drip tray
	draw_rect(Rect2(-14.0, -4.0, 8.0, 8.0), steel)                          # tap tower
	draw_rect(Rect2(-22.0, -1.5, 8.0, 3.0), steel.darkened(0.25))           # faucet spout
	if _bb_pulling() and has_keg:
		draw_line(Vector2(-20.0, 1.5), Vector2(-20.0, 5.0), _bb_liquid_color(), 2.0)
	# the handle, seen side-on: a short stick standing up from the tower + its plaque
	var hc := _bb_handle_color
	draw_rect(Rect2(-12.5, -18.0, 5.0, 15.0), hc)
	draw_rect(Rect2(-12.5, -18.0, 1.5, 15.0), hc.lightened(0.3))
	var plaque := Rect2(-15.0, -29.0, 10.0, 12.0)
	draw_rect(plaque, hc)
	draw_rect(plaque, hc.darkened(0.55), false, 1.0)
	if has_keg:
		var face := plaque.grow(-1.5)
		draw_rect(face, Color(0.97, 0.94, 0.86))
		if _bb_logo_tex != null:
			var ts: Vector2 = _bb_logo_tex.get_size()
			var s: float = minf(face.size.x / ts.x, face.size.y / ts.y)
			draw_texture_rect(_bb_logo_tex, Rect2(face.get_center() - ts * s * 0.5, ts * s), false)
	# keg level: a sight glass on the counter front
	var g := Rect2(-depth + 6.0, -16.0, 4.0, 32.0)
	draw_rect(g.grow(0.8), steel.darkened(0.2))
	draw_rect(g, Color(0.06, 0.08, 0.10))
	if has_keg:
		var cap: float = tap_slot.get_capacity_oz()
		var pct: float = clampf(tap_slot.get_remaining_oz() / cap, 0.0, 1.0) if cap > 0.0 else 0.0
		var lh: float = g.size.y * pct
		if lh > 0.0:
			draw_rect(Rect2(g.position.x, g.end.y - lh, g.size.x, lh), _bb_liquid_color())
		if pct <= 0.12:
			draw_rect(g.grow(1.6), Color(0.95, 0.30, 0.25), false, 1.0)
	draw_string(ThemeDB.fallback_font, Vector2(-depth + 13.0, BB_W - 4.0), str(_bb_tap_number()),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.92, 0.80, 0.58))
	# tap-line dirt meter (closed = cleaning time) on the counter top
	if not _tls().taproom_open():
		TapLineMenu.draw_meter(self, Rect2(-depth + 22.0, -BB_W + 4.0, 30.0, 5.0), String(name))
	# loading hint: carrying a keg and this cooler is free → outline the counter front
	if not has_keg and _player_nearby and _player_node != null \
			and (_player_node.has_meta("carried_keg") or _player_node.get("carried_keg") != null):
		draw_rect(Rect2(-depth, -BB_W, 10.0, BB_W * 2.0).grow(1.0), Color(1.0, 0.85, 0.35, 0.95), false, 2.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ── Small closed-view tap: Blender art (art work/taproom 3d/build_small_taps.py) ──
# Three layers sharing one frame, drawn by their anchor = the wall · floor point at
# the bay centre (this frame's origin): the counter/tray/faucet, the WHITE handle
# (tinted to the brand colour) and the cream plaque face (+ the beer's logo).
static var _small_meta: Dictionary = {}
static var _small_tex: Dictionary = {}

static func small_meta() -> Dictionary:
	if _small_meta.is_empty():
		var f := FileAccess.open(BB_ART_DIR + "backbar_meta.json", FileAccess.READ)
		if f:
			var m = JSON.parse_string(f.get_as_text())
			if m is Dictionary:
				_small_meta = m.get("small", {})
	return _small_meta

static func _small_layer(n: String) -> Texture2D:
	if not _small_tex.has(n):
		var p := BB_ART_DIR + n + ".png"
		_small_tex[n] = load(p) if ResourceLoader.exists(p) else null
	return _small_tex[n]

## Counter-top quad corners (front-north, wall-north, wall-south, front-south),
## relative to the anchor — where the overlays sit.
func _small_top() -> Rect2:
	var m := small_meta()
	var a: Array = m.get("anchor", [0, 0])
	var t: Array = m.get("top", [])
	if t.size() != 4:
		return Rect2(-90.0, -BB_W, 90.0, BB_W * 2.0)
	var p0 := Vector2(float(t[0][0]) - float(a[0]), float(t[0][1]) - float(a[1]))
	var p2 := Vector2(float(t[2][0]) - float(a[0]), float(t[2][1]) - float(a[1]))
	return Rect2(p0, p2 - p0)

## Returns false (→ the old code-drawn tap) if the art isn't there.
func _bb_draw_small_art() -> bool:
	var m := small_meta()
	var bay := _small_layer("small_bay")
	if m.is_empty() or bay == null:
		return false
	var a: Array = m.get("anchor", [0, 0])
	var frame := Rect2(-Vector2(float(a[0]), float(a[1])), Vector2(float(m.get("w", 0)), float(m.get("h", 0))))
	var has_keg: bool = tap_slot != null and tap_slot.connected_keg != null
	draw_texture_rect(bay, frame, false)
	var body := _small_layer("small_handle_body")
	if body:
		draw_texture_rect(body, frame, false, _bb_handle_color)
	var face_tex := _small_layer("small_handle_face")
	if face_tex:
		draw_texture_rect(face_tex, frame, false)
	var fr: Array = m.get("face", [])
	if has_keg and _bb_logo_tex != null and fr.size() == 4:
		var face := Rect2(float(fr[0]) + frame.position.x, float(fr[1]) + frame.position.y, float(fr[2]), float(fr[3])).grow(-0.6)
		var ts: Vector2 = _bb_logo_tex.get_size()
		var s: float = minf(face.size.x / ts.x, face.size.y / ts.y)
		draw_texture_rect(_bb_logo_tex, Rect2(face.get_center() - ts * s * 0.5, ts * s), false)
	# overlays on the counter top: keg sight glass near the front edge, tap number,
	# line-dirt meter (closed = cleaning time), keg-loading outline
	var top := _small_top()
	var steel := Color(0.70, 0.73, 0.77)
	var g := Rect2(top.position.x + 5.0, top.get_center().y - 16.0, 4.0, 32.0)
	draw_rect(g.grow(0.8), steel.darkened(0.2))
	draw_rect(g, Color(0.06, 0.08, 0.10))
	if has_keg:
		var cap: float = tap_slot.get_capacity_oz()
		var pct: float = clampf(tap_slot.get_remaining_oz() / cap, 0.0, 1.0) if cap > 0.0 else 0.0
		var lh: float = g.size.y * pct
		if lh > 0.0:
			draw_rect(Rect2(g.position.x, g.end.y - lh, g.size.x, lh), _bb_liquid_color())
		if pct <= 0.12:
			draw_rect(g.grow(1.6), Color(0.95, 0.30, 0.25), false, 1.0)
	draw_string(ThemeDB.fallback_font, Vector2(top.position.x + 13.0, top.end.y - 4.0), str(_bb_tap_number()),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.95, 0.86, 0.66))
	if not _tls().taproom_open():
		TapLineMenu.draw_meter(self, Rect2(top.position.x + 22.0, top.position.y + 4.0, 30.0, 5.0), String(name))
	if not has_keg and _player_nearby and _player_node != null \
			and (_player_node.has_meta("carried_keg") or _player_node.get("carried_keg") != null):
		draw_rect(Rect2(top.position.x, top.position.y, 10.0, top.size.y).grow(1.0), Color(1.0, 0.85, 0.35, 0.95), false, 2.0)
	return true


# ── Container taps (patio, user 12-07) ───────────────────────────────────────
# "Taps come out of the storage container, kegs inside it, you see the big tap
# handles and then a small catch trough." A tap on the patio container's front wall
# (PatioState.is_container_tap) draws no tile bay / shelf / glass cooler: just a
# stainless tap plate with a wall-hung drip trough (render_container_taps.py →
# ct_plate.png, same frame as the bay layers), the faucet and the full brand handle,
# lifted to tap height on the corrugated wall. The keg is out of sight inside the
# container, so a sight glass beside the plate shows how much is left.
var bb_container: bool = false
const CT_DY := -42.0                      # shank ~0.9 m up the wall (container art: 47.4 px/m)
const CT_SCALE := 1.35                    # big handles on the tall container wall (user 12-07)
const CT_ZONE_Y := 30.0                   # pour zone / keg port: right up at the wall
const CT_PLATE := Rect2(-8.2, -8.07, 16.41, 17.23)    # backbar_meta.json "ct" (frame coords)
const CT_TROUGH := Rect2(-9.3, 5.26, 18.6, 7.23)
static var _ct_plate_tex: Texture2D = null

func _ct_detect() -> void:
	if not back_bar or bb_facing != "south":
		return
	var p := get_parent()
	if p == null or String(p.name) != "Taproom":
		return
	var ps = get_node_or_null("/root/PatioState")
	if ps and ps.has_method("is_container_tap") and ps.is_container_tap(position):
		bb_container = true

func _ct_draw() -> void:
	_bb_load_art()
	if _ct_plate_tex == null and ResourceLoader.exists(BB_ART_DIR + "ct_plate.png"):
		_ct_plate_tex = load(BB_ART_DIR + "ct_plate.png")
	var has_keg: bool = tap_slot != null and tap_slot.connected_keg != null
	var pulling: bool = _bb_pulling()
	var f := ThemeDB.fallback_font
	draw_set_transform(Vector2(0.0, CT_DY), 0.0, Vector2(CT_SCALE, CT_SCALE))
	if _ct_plate_tex != null:
		draw_texture_rect(_ct_plate_tex, BB_ART_FRAME, false)
	else:
		draw_rect(CT_PLATE, Color(0.70, 0.72, 0.75))
		draw_rect(CT_TROUGH, Color(0.55, 0.57, 0.60))
	# sight glass beside the plate (the keg is inside the container)
	var g := Rect2(CT_PLATE.end.x + 2.5, CT_PLATE.position.y + 1.0, 3.0, CT_PLATE.size.y - 4.0)
	draw_rect(g.grow(0.8), Color(0.55, 0.57, 0.60))
	draw_rect(g, Color(0.06, 0.08, 0.10))
	if has_keg:
		var cap: float = tap_slot.get_capacity_oz()
		var pct: float = clampf(tap_slot.get_remaining_oz() / cap, 0.0, 1.0) if cap > 0.0 else 0.0
		var lh: float = g.size.y * pct
		if lh > 0.0:
			draw_rect(Rect2(g.position.x, g.end.y - lh, g.size.x, lh), _bb_liquid_color())
			draw_line(Vector2(g.position.x, g.end.y - lh), Vector2(g.end.x, g.end.y - lh), Color(0.98, 0.95, 0.85, 0.95), 1.0)
		if pct <= 0.12:
			draw_rect(g.grow(1.6), Color(0.95, 0.30, 0.25), false, 1.0)
	draw_string(f, Vector2(CT_PLATE.position.x + 0.8, CT_PLATE.position.y + 6.0), str(_bb_tap_number()),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(0.20, 0.20, 0.22))
	var fa := _bb_tex("faucet")
	if fa != null:
		draw_texture_rect(fa, BB_ART_FRAME, false)
	if pulling and has_keg:
		draw_line(Vector2(0.0, 7.5), Vector2(0.0, CT_TROUGH.position.y + 4.0), _bb_liquid_color(), 1.6)
	var suf: String = "_pull" if pulling else ""
	if _bb_tex("handle_body" + suf) != null:
		draw_texture_rect(_bb_tex("handle_ferrule" + suf), BB_ART_FRAME, false)
		draw_texture_rect(_bb_tex("handle_body" + suf), BB_ART_FRAME, false, _bb_handle_color)
		if has_keg:
			draw_texture_rect(_bb_tex("handle_face" + suf), BB_ART_FRAME, false)
			var face: Rect2 = (BB_FACE_PULL if pulling else BB_FACE_UP).grow(-1.0)
			if _bb_logo_tex != null:
				var ls: Vector2 = _bb_logo_tex.get_size()
				var s: float = minf(face.size.x / ls.x, face.size.y / ls.y)
				var sz: Vector2 = ls * s
				draw_texture_rect(_bb_logo_tex, Rect2(face.get_center() - sz * 0.5, sz), false)
			else:
				var ini := _bb_initials()
				draw_string(f, Vector2(face.position.x, face.get_center().y + 3.0), ini,
						HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 8 if ini.length() > 1 else 10, _bb_handle_color.darkened(0.45))
	# carrying a keg to an empty tap: outline the plate (it goes in through the wall)
	if not has_keg and _player_nearby and _player_node != null \
			and (_player_node.has_meta("carried_keg") or _player_node.get("carried_keg") != null):
		draw_rect(CT_PLATE.grow(2.0), Color(1.0, 0.85, 0.35, 0.95), false, 2.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Closed view: the wall runs down the screen, the patio lane is to the LEFT. A small
## side-on tap (trough, faucet, handle) that stays off the container's roof, plus the
## tap number and its line-cleaning meter.
func _ct_draw_small() -> void:
	var tv = get_node_or_null("/root/TaproomView")
	var r: Node2D = tv.room() if tv else null
	draw_set_transform(Vector2.ZERO, -r.global_rotation if r else 0.0, Vector2.ONE)
	var has_keg: bool = tap_slot != null and tap_slot.connected_keg != null
	var steel := Color(0.72, 0.75, 0.79)
	draw_rect(Rect2(-3.0, -9.0, 3.0, 18.0), steel.darkened(0.15))              # tap plate
	draw_rect(Rect2(-9.0, 3.0, 9.0, 7.0), steel.darkened(0.35))               # drip trough
	draw_rect(Rect2(-8.0, 4.0, 7.0, 2.0), Color(0.10, 0.10, 0.11))
	draw_rect(Rect2(-10.0, -2.5, 8.0, 3.0), steel)                             # faucet
	if _bb_pulling() and has_keg:
		draw_line(Vector2(-9.0, 0.5), Vector2(-9.0, 4.0), _bb_liquid_color(), 2.0)
	var hc := _bb_handle_color
	draw_rect(Rect2(-8.0, -17.0, 4.0, 15.0), hc)                               # handle
	draw_rect(Rect2(-8.0, -17.0, 1.3, 15.0), hc.lightened(0.3))
	var plaque := Rect2(-10.5, -28.0, 9.0, 12.0)
	draw_rect(plaque, hc)
	draw_rect(plaque, hc.darkened(0.55), false, 1.0)
	draw_string(ThemeDB.fallback_font, Vector2(-22.0, 4.0), str(_bb_tap_number()),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.85, 0.72, 0.50))
	if not _tls().taproom_open():
		var mr := Rect2(-46.0, -3.0, 22.0, 5.0)
		TapLineMenu.draw_meter(self, mr, String(name))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Walk-in container taps pour from their BAY inside (PatioKegBays): kegs go in the
## bay, not onto the tap. True (with a toast) when this press is one the bay owns:
## carrying a keg up to the tap, or pulling/swapping the keg the bay feeds.
func _ct_bay_block(carrying: bool, pulling := false) -> bool:
	var fed: bool = tap_slot != null and tap_slot.connected_keg != null \
			and is_instance_valid(tap_slot.connected_keg) and tap_slot.connected_keg.has_meta("bay_feed")
	var msg := ""
	if carrying:
		msg = "Set kegs down in bay T%d inside the container — it feeds this tap." % _bb_tap_number()
	elif fed and (pulling or not tap_slot.has_beer()):
		msg = "Tap %d pours from its bay inside the container — swap kegs there." % _bb_tap_number()
	if msg == "":
		return false
	var gm := get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 2.5)
	return true
