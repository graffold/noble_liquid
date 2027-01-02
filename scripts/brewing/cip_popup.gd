# cip_popup.gd — the guided Clean-In-Place flow for a fermentor.
#
# Walks the player through a real CIP and scores it with the Sinner's-circle
# model (see cip_session.gd):
#   1. FILL   — run water (cold/warm/hot) to at least the anti-vortex minimum
#   2. CAUSTIC — dose caustic (pour minigame → concentration) + pick cycle length,
#                then run the cycle (mechanical action = sprayball sets the floor)
#   3. RINSE  — rinse the caustic (skip it and the sani gets neutralised)
#   4. SANI   — dose cold sanitizer + run the contact cycle
#   5. RESULT — cleanliness + infection outcome → applied to the tank
#
# The player can Finish Early at any run stage — skipping caustic or sani is the
# 50%-infection failure, cutting a cycle short is the sloppy-25% path.
#
# NOTE (Phase 1): the caustic/sani cycles run as a watched real-time countdown.
# A true walk-away background timer that persists across scenes is the next slice.
extends CanvasLayer
class_name CipPopup

signal cip_complete()

# Visible-fill time compression (bigger tanks still take visibly longer).
const FILL_TIME_SCALE: float = 6.0
const CLEAR_RINSE: float = 0.6       # share of a rinse it takes, if something sees it run clear
const ONE_WAY_WATER: float = 3.0     # times the water a wash takes when nothing brings it back round
const COLD_F: float = 70.0
const HOT_F: float = 150.0
const VESSEL_SIZE_PCT: float = 3.0   # caustic measuring vessel holds a 3% dose of the charge

enum Stage { FILL, CAUSTIC, RINSE, SANI, RESULT }

var _tank = null
var _stage: int = Stage.FILL

# ── Session inputs collected across stages ──
var _water_gal: float = 0.0
var _min_water: float = 5.0        # prime floor (below = vortex)
var _fill_target: float = 12.0     # sweet spot (to the cone)
var _manway_max: float = 28.0      # ceiling (above = over the manway)
var _cone_full: float = 50.0       # the cone's own volume (above = climbing the body, wasted)
var _spray_gpm: float = 24.0       # spray-ball flow the cone has to keep fed
var _flow_gpm: float = 20.0
var _feed_tank: Dictionary = {}     # the hot or cold water tank feeding this fill ({} = the water line)
var _feed_ran_out: bool = false     # it emptied during this fill
var _pulling_air: bool = false     # ...with no empty sensor to stop the pump
var _path: int = 0                  # the cleaning pathway in use (0 = the pump cart)
var _cart_ok: bool = true
var _one_way: bool = false         # nothing brings the wash back: it runs through and down the drain
var _drain_it: bool = false        # the player said that's fine
var _anyway: bool = false          # the player starts with other tanks' valves open
var _times: float = 1.0            # so it takes this many times the usual water
var _share: float = 1.0            # how much of the flow the spray ball wants the pump gives
var _went_back: float = 0.0         # gallons of caustic back in their tank
var _flow_stopped: bool = false     # the flow meter has stopped this fill at the right amount
var _from_caustic: bool = false     # filling with ready-mixed caustic from the caustic tank
var _premix_oz: float = 0.0         # the caustic that has come with that water
var _acid_washed: bool = false
var _rinse_left: float = -1.0      # gallons the rinse still needs (-1 = not started)
var _source_label: Label = null
var _water_on: bool = false
var _overflowing: bool = false     # water hit the manway and is pouring out
var _temp_f: float = 70.0
var _caustic_pct: float = CipSession.CAUSTIC_PCT_AMBIENT   # concentration the player dials
var _pump_on: bool = true                                  # mechanical action on/off
var _caustic_dosed: bool = false                           # chemical charged (measured)
var _caustic_oz_poured: float = 0.0                        # oz measured out in the pour
var _required_minutes: int = 120                           # CALCULATED caustic time
var _caustic_run_minutes: int = 0                          # how long it actually ran
var _sprayball: String = "static"
var _pipe_asked := false
var _wash_pipe := true                                     # the tank's welded pipe along with it (HardPipe)
var _did_caustic: bool = false
var _did_rinse: bool = false
var _sani_dosed: bool = false
var _did_sani: bool = false

# ── UI refs ──
var _content: VBoxContainer = null      # right-hand stage controls (rebuilt per stage)
var _tank_view: Control = null
var _status_label: Label = null
var _time_label: Label = null           # live "caustic will run X min" readout
var _upgrade_note: String = ""          # transient spray-ball upgrade feedback
var _result: Dictionary = {}

func _ready() -> void:
	layer = 105   # above the always-on clock HUD (layer 100)
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED

func open_for_tank(tank) -> void:
	_tank = tank
	_flow_gpm = CipSession.water_flow_gpm()
	_sprayball = String(tank.get("cip_sprayball")) if tank.get("cip_sprayball") != null else "static"
	_apply_water_targets()   # cone geometry + spray-ball flow set the charge

	var ms = _get_menu_stack()
	if ms:
		ms.push()

	# ── Gate: need a pump big enough ──
	var supplies = _supplies()
	if supplies:
		var gate: Dictionary = supplies.can_cip(tank)
		_cart_ok = gate.get("ok", true)
		if not _pick_pathway():
			_build_frame()
			_show_blocked(String(gate.get("reason", "Can't run a CIP here.")))
			return

	_build_frame()

	# ── Resume / running / result, based on the tank's background CIP phase ──
	var phase: String = String(tank.get("cip_phase")) if tank.get("cip_phase") != null else "idle"
	match phase:
		"caustic_running", "sani_running":
			_show_running(phase)
		"caustic_done":
			_load_inputs_from_tank()   # bring back the water/temp/etc. from the caustic run
			_did_caustic = true
			_stage = Stage.RINSE
			_show_stage()
		_:
			# Idle — but if a background CIP just finished, show its result once.
			var lr = tank.get("last_cip_result")
			if lr is Dictionary and not (lr as Dictionary).is_empty():
				_result = lr
				tank.set("last_cip_result", {})
				_show_result_dict(_result)
			else:
				_show_stage()

# ─── Frame (dim bg + panel + tank view + right column) ───────────────────────

func _build_frame() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 0.97)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(680, 600)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -340; panel.offset_right = 340
	panel.offset_top = -300; panel.offset_bottom = 300
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	panel.add_child(root)

	var title := Label.new()
	var tname: String = _tank.get_display_name() if _tank and _tank.has_method("get_display_name") else "Fermentor"
	title.text = "Clean-In-Place — %s" % tname
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.55, 0.78, 0.95))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color(0.65, 0.68, 0.62))
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_status_label)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)

	# Left: tank fill diagram
	_tank_view = CipTankView.new()
	_tank_view.cip = self
	_tank_view.custom_minimum_size = Vector2(220, 360)
	cols.add_child(_tank_view)

	# Right: per-stage controls
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 7)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(_content)

	# Footer close
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 32)
	close_btn.pressed.connect(_close)
	root.add_child(close_btn)

func _clear_content() -> void:
	for c in _content.get_children():
		c.queue_free()

func _add_label(text: String, size: int = 14, col: Color = Color(0.85, 0.85, 0.78)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(l)
	return l

func _add_button(text: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 40)
	b.disabled = disabled
	b.pressed.connect(cb)
	_content.add_child(b)
	return b

func _show_blocked(reason: String) -> void:
	_clear_content()
	_add_label(reason, 16, Color(1.0, 0.6, 0.4))
	_add_label("Move the pump cart here, or build a cleaning pathway in Build Mode.", 12, Color(0.7, 0.7, 0.6))

# ─── Stage router ────────────────────────────────────────────────────────────

func _show_stage() -> void:
	_clear_content()
	match _stage:
		Stage.FILL:        _show_fill()
		Stage.CAUSTIC:     _show_caustic_setup()
		Stage.RINSE:       _show_rinse()
		Stage.SANI:        _show_sani_setup()
		Stage.RESULT:      _show_result()
	_tank_view.queue_redraw()

## Settles which pathway this clean uses: the one it's on already, else a free one, else the
## pump cart. False = nothing is free.
func _pick_pathway() -> bool:
	var inputs = _tank.get("cip_inputs")
	if inputs is Dictionary and not (inputs as Dictionary).is_empty():
		_path = int(inputs.get("path", 0))
		return _path > 0 or _cart_ok
	var works := get_node_or_null("/root/TankAutomation")
	var free: Array = works.free_pathways() if works else []
	var end := CipLines.end_of(_tank)
	_path = 0
	var usable := func(n: int) -> bool: return CipLines.reaches(n, end) and CipLines.in_use(end, n) == ""
	var joined := free.filter(usable)
	if not joined.is_empty():
		_path = joined[0]
	elif not _cart_ok and end != "" and not free.is_empty():
		_path = free[0]                # not joined up yet: _show_join() offers to
		for n: int in free:            # one with a supply is halfway there
			if CipLines.missing(n, end) == ["back"]:
				_path = n
				break
	return _path > 0 or _cart_ok

## Pathway `_path` doesn't reach this vessel: say what would, and offer to move its hoses. A clean
## needs a supply to the spray ball. Without a return from the cone it can still run one way.
## True when it had to.
func _show_join() -> bool:
	var end := CipLines.end_of(_tank)
	_one_way = false
	_times = 1.0
	if _path == 0:
		return false
	var used := CipLines.in_use(end, _path)
	if used != "":
		_add_label("The pipe to this tank is in use, cleaning %s." % used, 14, Color(1.0, 0.8, 0.5))
		return true
	if CipLines.reaches(_path, end):
		return _show_valves(end)
	var need := CipLines.missing(_path, end)
	if need == ["back"] and _drain_it:
		_one_way = true
		_times = ONE_WAY_WATER
		return _show_valves(end)
	for line in need:
		var on := CipLines.hose_on(_path, line)
		_add_label("No %s from pathway %d. Its %s hose is %s." % [CipLines.LINES[line], _path, CipLines.LINES[line], "lying by the skid" if on == "" else "on %s" % CipLines.name_of(on)], 14, Color(1.0, 0.8, 0.5))
	var which: String = "both hoses" if need.size() == 2 else "the %s hose" % CipLines.LINES[need[0]]
	_add_button("Move %s here  (%d min)" % [which, int(CipLines.HOSE_MINUTES) * need.size()], func():
		for line in need:
			CipLines.move_hose(_path, line, end)
		_show_stage()
	)
	if need == ["back"]:
		_add_button("Clean without a return ⚠", func():
			_drain_it = true
			_show_stage()
		)
		_add_label("The wash goes through once and down the floor drain. That takes about %.0f times the water and chemical, none of it comes back, and nothing on the skid can see how it's going." % ONE_WAY_WATER, 12, Color(0.65, 0.7, 0.6))
	return true

## Hand valves that would keep the clean out of this tank, or let it into another one.
func _show_valves(end: String) -> bool:
	var wrong := CipLines.valves_wrong(_path, end)
	if wrong.is_empty():
		return false
	var others := {}
	for w: Array in wrong:
		if not w[2]:
			others[w[0]] = CipLines.has_beer(w[0])
	var shut := wrong.any(func(w: Array) -> bool: return w[2])
	if _anyway and not shut:
		_times *= 1.0 + others.size()      # they all take their share of the wash
		return false
	for w: Array in wrong:
		var valve := "supply valve" if w[1] == "out" else "cone valve"
		if w[2]:
			_add_label("This tank's %s is shut." % valve, 14, Color(1.0, 0.8, 0.5))
		else:
			_add_label("%s's %s is open%s." % [CipLines.name_of(w[0]), valve, ", and it's full of beer. Caustic would get into it" if CipLines.has_beer(w[0]) else ""], 14, Color(1.0, 0.6, 0.4))
	_add_button("Set the valves by hand  (%d min)" % int(CipLines.VALVE_MINUTES * wrong.size()), func():
		CipLines.set_by_hand(wrong)
		_show_stage()
	)
	if not shut:
		_add_button("Start anyway and lose the beer ⚠" if others.values().has(true) else "Start anyway ⚠", func():
			_anyway = true
			_show_stage()
		)
		_add_label("The wash spreads out over %d tanks, so it takes %d times as much." % [others.size() + 1, others.size() + 1], 12, Color(0.65, 0.7, 0.6))
	_add_label("Automatic valves do this by themselves. Fit them in the pathway's Pipes and valves menu.", 12, Color(0.65, 0.7, 0.6))
	return true

## What the wash gets into through valves the player left open.
func _spill() -> void:
	if _wash_pipe and not _tank.cip_inputs.get("pipes", []).is_empty():
		var line := HardPipe.with_tank(_tank)
		var got := HardPipe.spill(HardPipe.washed_by(line, _tank), _tank)
		if got != "":
			_toast(got.strip_edges())
	if _path > 0:
		var lost := CipLines.spill(CipLines.valves_wrong(_path, CipLines.end_of(_tank)), CipSession.INFECT_SKIPPED_STEP)
		if not lost.is_empty():
			_toast("The wash got into %s. That beer is lost." % " and ".join(lost))

## Dirty welded pipe on this tank can have the same wash.
func _add_pipe_row() -> void:
	var line := HardPipe.with_tank(_tank)
	if line.is_empty():
		return
	var reached := HardPipe.washed_by(line, _tank)
	var beer := HardPipe.beer_in_the_way(reached, _tank)
	if not _pipe_asked:
		_pipe_asked = true
		_wash_pipe = beer.is_empty()           # with beer in the way it's off until they say so
	var b := CheckButton.new()
	b.text = "Wash its welded pipe too"
	b.button_pressed = _wash_pipe
	b.toggled.connect(func(on: bool) -> void: _wash_pipe = on)
	_content.add_child(b)
	var legs := HardPipe.dead_legs(line, _tank).filter(HardPipe.is_dirty).size()
	if not beer.is_empty():
		_add_label("The valve to %s is open. The wash would ruin that beer." % HardPipe.names(beer), 12, Color(1.0, 0.6, 0.4))
	elif legs > 0:
		_add_label("%d piece%s in a dead leg and will stay dirty." % [legs, " is" if legs == 1 else "s are"], 12, Color(1.0, 0.8, 0.5))

## The choice of pathway, once the player has built one.
func _add_path_row() -> void:
	var works := get_node_or_null("/root/TankAutomation")
	var row := HFlowContainer.new()
	var built: Array[int] = [0]
	if works:
		built.append_array(works.numbers())
	for n in built:
		if n > 0 and (CipLines.end_of(_tank) == "" or works.pathway(n).is_empty()):
			continue
		var b := Button.new()
		var clean: String = works.clean_on(n) if n > 0 else ""
		b.text = "Pump cart" if n == 0 else ("Pathway %d" % n if clean == "" else "Pathway %d (%s)" % [n, clean])
		b.toggle_mode = true
		b.button_pressed = n == _path
		b.disabled = clean != "" or (n == 0 and not _cart_ok) or _water_gal > 0.0
		b.custom_minimum_size = Vector2(0, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			_path = n
			_from_caustic = false
			_drain_it = false
			_anyway = false
			_show_stage()
		)
		row.add_child(b)
	if row.get_child_count() > 1:
		_content.add_child(row)
	else:
		row.free()

# ── Stage 1: Fill ──
func _show_fill() -> void:
	_pick_water_source()
	_status_label.text = "Step 1 of 4 — Charge just enough water to keep the pump fed"
	_add_path_row()
	if _show_join():
		return
	_apply_water_targets()
	_add_pipe_row()
	_add_label("Water temperature", 13, Color(0.7, 0.8, 0.9))
	var temp_row := HBoxContainer.new()
	temp_row.add_theme_constant_override("separation", 8)
	_content.add_child(temp_row)
	for opt in [["Cold ~70°F", COLD_F], ["Warm ~120°F", 120.0], ["Hot ~150°F", HOT_F]]:
		var b := Button.new()
		b.text = String(opt[0])
		b.toggle_mode = true
		b.button_pressed = not _from_caustic and is_equal_approx(_temp_f, float(opt[1]))
		b.custom_minimum_size = Vector2(0, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var t: float = float(opt[1])
		b.pressed.connect(func():
			_temp_f = t
			_from_caustic = false
			_water_on = _water_on and not _pulling_air
			_feed_ran_out = false
			_show_stage()
		)
		temp_row.add_child(b)
	var ready := _chem_tank("caustic")
	if not ready.is_empty() or _from_caustic:
		var mixed := Button.new()
		mixed.text = "Mixed caustic from the tank"
		mixed.toggle_mode = true
		mixed.button_pressed = _from_caustic
		mixed.custom_minimum_size = Vector2(0, 34)
		mixed.pressed.connect(func():
			_from_caustic = true
			_water_on = _water_on and not _pulling_air
			_feed_ran_out = false
			_show_stage()
		)
		_content.add_child(mixed)

	var sump_name: String = "the cone"
	match String(CipSession.tank_geometry(_tank)["kind"]):
		"dish": sump_name = "the dished bottom"
		"horizontal": sump_name = "the bottom of the tank"
	if _times > 1.0:
		_add_label("%s, so it takes %.0f times the usual water.  At least %.0f gal · aim ~%.0f gal." % ["Nothing comes back" if _one_way else "Other tanks take some of it", _times, _min_water, _fill_target], 12, Color(1.0, 0.75, 0.4))
	else:
		_add_label("Spray ball throws %.0f gal/min — keep enough in %s that the pump never runs dry.  Prime %.1f gal · aim ~%.1f gal · %s holds %.0f gal." % [_spray_gpm, sump_name, _min_water, _fill_target, sump_name, _cone_full], 12, Color(0.65, 0.7, 0.6))
	_source_label = _add_label(_source_text(), 12, Color(0.95, 0.68, 0.52) if not _feed_tank.is_empty() else Color(0.65, 0.7, 0.6))

	if _pathway_has("flow", "out"):
		_add_label("Flow meter: %.0f gal/min.  %s" % [_flow_gpm if _water_on and not _pulling_air else 0.0, "It stopped the fill at the right amount." if _flow_stopped else "It will stop the fill at %.1f gal." % _fill_target], 12, Color(0.6, 0.85, 0.95))
	var fill_btn := Button.new()
	fill_btn.text = "Turn Water OFF" if _water_on else "Turn Water ON"
	fill_btn.custom_minimum_size = Vector2(0, 44)
	fill_btn.pressed.connect(func():
		_water_on = not _water_on
		_show_stage()
	)
	_content.add_child(fill_btn)

	var msg: String
	var col: Color
	if _water_gal >= _manway_max - 0.5:
		msg = "At the manway — it's pouring out! Turn the water off."
		col = Color(1.0, 0.55, 0.35)
	elif _water_gal < _min_water:
		msg = "Below the prime line — pump will suck air."
		col = Color(1.0, 0.6, 0.4)
	elif _water_gal > _cone_full:
		msg = "Past the cone — that's water (and chemical) you don't need."
		col = Color(1.0, 0.75, 0.4)
	elif _water_gal > _fill_target * 1.6:
		msg = "More than you need — every extra gallon costs 2.56 oz of caustic at 2%."
		col = Color(0.95, 0.85, 0.5)
	elif _water_gal >= _fill_target * 0.9:
		msg = "Good charge — enough sitting in the bottom to keep the pump fed."
		col = Color(0.6, 0.9, 0.6)
	else:
		msg = "Primed — the pump won't suck air. A touch more gives you margin."
		col = Color(0.9, 0.85, 0.5)
	_add_label(msg, 12, col)
	_add_button("Next: Caustic →", func():
		_water_on = false
		# Start the dial at the standard for the water you charged:
		# cold/ambient caustic 2%, hot caustic ~1.5% (of the WATER, not the tank).
		if _premix_oz > 0.0:
			_caustic_pct = CipSession.caustic_pct_from_oz(_premix_oz, _water_gal)
			_caustic_oz_poured = 0.0        # paid for when it went into the tank
			_caustic_dosed = true
		elif not _caustic_dosed:
			_caustic_pct = CipSession.standard_pct_for_temp(_wash_f())
		_stage = Stage.CAUSTIC
		_show_stage()
	, _water_gal <= 0.0)

# ── Stage 2: Caustic setup — the Sinner's circle sets the TIME ──
func _show_caustic_setup() -> void:
	_status_label.text = "Step 2 of 4 — Set the Sinner's circle · the caustic TIME is calculated"
	_recalc_time()

	var circle := SinnersCircle.new()
	circle.cip = self
	circle.custom_minimum_size = Vector2(0, 120)
	_content.add_child(circle)

	# Mechanical — spray ball (set by the tank) + pump on/off (no flow control)
	var water_word: String = "more water" if CipSession.sprayball_water_mult(_sprayball) > 1.01 else ("less water" if CipSession.sprayball_water_mult(_sprayball) < 0.99 else "std water")
	_add_label("Mechanical — %s spray ball  (×%.1f speed · %s)" % [CipSession.sprayball_display(_sprayball), CipSession.mech_rate(_sprayball, true) * _share, water_word if _share >= 1.0 else "pump gives %.0f of the %.0f gal/min it wants" % [_spray_gpm * _share, _spray_gpm]], 13, Color(0.72, 0.66, 0.95))
	var pump_btn := Button.new()
	pump_btn.text = "Pump: ON" if _pump_on else "Pump: OFF"
	pump_btn.custom_minimum_size = Vector2(0, 30)
	pump_btn.pressed.connect(func():
		_pump_on = not _pump_on
		_show_stage()
	)
	var gear := HBoxContainer.new()          # the pump and the next spray ball, side by side
	gear.add_theme_constant_override("separation", 8)
	_content.add_child(gear)
	pump_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gear.add_child(pump_btn)
	# Upgrade path: install a faster spray ball on this tank (persists).
	var nxt: String = CipSession.next_sprayball(_sprayball)
	if nxt != "":
		var cost: float = float(CipSession.SPRAYBALL_UPGRADE_COST.get(nxt, 0.0))
		var up := _add_button("Upgrade → %s  ($%d · ×%.1f speed · %.0f%% water)" % [
			CipSession.sprayball_display(nxt), int(cost), CipSession.mech_rate(nxt, true),
			CipSession.sprayball_water_mult(nxt) * 100.0], func():
			_try_upgrade_sprayball(nxt, cost)
		)
		up.add_theme_font_size_override("font_size", 13)
		up.reparent(gear)
	if _upgrade_note != "":
		_add_label(_upgrade_note, 12, Color(1.0, 0.6, 0.4))

	# Temperature — from the water you charged
	var washes := ", washes at about %.0f°F" % _wash_f() if _pathway_has("temperature", "back") else ""
	_add_label("Temperature — %.0f°F water%s  (×%.2f speed)" % [_temp_f, washes, CipSession.temp_rate(_wash_f())], 13, Color(0.95, 0.68, 0.52))
	if _path > 0:
		_add_label(_heat_text(), 12, Color(0.95, 0.78, 0.62))

	# Concentration — the chemical dial (more = faster but costs more)
	var std: float = CipSession.standard_pct_for_temp(_wash_f())
	var oz: float = CipSession.target_caustic_oz(_water_gal, _caustic_pct)
	if _premix_oz > 0.0:
		_add_label("Chemical — %.2f%% caustic, ready mixed from the caustic tank  (std %.1f%%)" % [_caustic_pct, std], 13, Color(0.95, 0.9, 0.55))
	else:
		_add_dose_dial(std, oz, circle)

	_time_label = _add_label("", 16, Color(0.6, 0.9, 0.95))
	_update_time_label()

	var supplies = _supplies()
	var stock: float = float(supplies.caustic_oz) if supplies else 0.0

	# Charged confirmation (after you've measured it out).
	if _caustic_dosed and _premix_oz <= 0.0:
		_add_label("✓ Caustic charged: %.0f oz → %.2f%%  (cycle %d min)" % [_caustic_oz_poured, _caustic_pct, _required_minutes], 13, Color(0.55, 0.95, 0.6))

	# Step A: measure the caustic out with the pour mini-game.
	var measure_txt: String = ("Re-measure Caustic" if _caustic_dosed else "Measure Caustic  (aim %.2f%%)" % _caustic_pct)
	if _premix_oz <= 0.0:
		_add_button(measure_txt, func():
			_launch_caustic_pour()
		, not (_pump_on and stock > 0.5))

	# Step B: start the background cycle (only once charged).
	var warm: int = _heat_plan().get("warm", 0)
	_add_button("Start Caustic Cycle  (%s%d min)" % ["%d min to warm up, then " % warm if warm > 0 else "", _required_minutes], func():
		if not _caustic_dosed:
			_show_stage()   # aim changed after measuring — prompt a re-measure
			return
		if supplies:
			# CellarCIP Efficiency: a practiced crew gets the same clean out
			# of less chemical -- the pour minigame still measures the real
			# amount, but less of it actually gets billed against stock.
			var _cip_eff_pct: float = SkillTreeDatabase.max_effect("CellarCIP", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
			supplies.consume_caustic(_caustic_oz_poured * (1.0 - _cip_eff_pct / 100.0))
		var inputs := _collect_inputs()
		inputs["heat"] = _heat_plan()
		inputs["temp_f"] = _wash_f()
		_tank.start_cip_caustic(_required_minutes + warm, inputs)
		_spill()
		_toast("%s: caustic CIP started at %.2f%% — ~%d min. Runs on the clock; come back to rinse & sanitize." % [_tank.get_display_name(), _caustic_pct, _required_minutes + warm])
		cip_complete.emit()
		_close()
	, not (_pump_on and _caustic_dosed))

	if not _pump_on:
		_add_label("Pump is off — turn it on to run the CIP.", 12, Color(1.0, 0.6, 0.4))
	elif stock <= 0.5 and _premix_oz <= 0.0:
		_add_label("No caustic in stock.", 12, Color(1.0, 0.6, 0.4))
	# Skip caustic → still lets you sani a dirty tank (bad idea → 50% risk).
	_add_button("Skip Caustic ⚠", func():
		_did_caustic = false
		_did_rinse = false
		_stage = Stage.SANI
		_show_stage()
	)

## The chemical dial, for caustic measured out by hand.
func _add_dose_dial(std: float, oz: float, circle: Control) -> void:
	var conc_lbl := _add_label("Chemical — %.2f%% caustic  (%.0f oz in %.1f gal water · std %.1f%%)" % [_caustic_pct, oz, _water_gal, std], 13, Color(0.95, 0.9, 0.55))
	var slider := HSlider.new()
	slider.min_value = CipSession.CAUSTIC_PCT_MIN
	slider.max_value = CipSession.CAUSTIC_PCT_MAX
	slider.step = 0.1
	slider.value = _caustic_pct
	slider.custom_minimum_size = Vector2(0, 22)
	slider.value_changed.connect(func(v: float):
		_caustic_pct = v
		_caustic_dosed = false   # changing the target aim means you must re-measure
		_recalc_time()
		conc_lbl.text = "Chemical — %.2f%% caustic  (%.0f oz in %.1f gal water · std %.1f%%)" % [_caustic_pct, CipSession.target_caustic_oz(_water_gal, _caustic_pct), _water_gal, std]
		circle.queue_redraw()
		_update_time_label()
	)
	_content.add_child(slider)

# ── Stage 3: Rinse ──
func _show_rinse() -> void:
	_status_label.text = "Step 3 of 4 — Rinse the caustic out"
	_add_label("Rinse the caustic before sanitizing. Skip it and leftover caustic neutralises the acid sanitizer.", 13)
	var cold := _tank_with(true)
	var need: float = _fill_target if _rinse_left < 0.0 else _rinse_left
	if _rinse_left < 0.0 and _pathway_has("turbidity", "back"):
		need *= CLEAR_RINSE
		_add_label("The turbidity meter on the return sees the water run clear, so the rinse stops sooner.", 12, Color(0.6, 0.85, 0.95))
	if _rinse_left > 0.0:
		_add_label("The cold water tank emptied part way and the pump pulled air. An empty sensor would have changed over in time.", 12, Color(1.0, 0.6, 0.4))
	if cold.is_empty():
		_add_label("%.0f gal of cold water, from the water line." % need, 12, Color(0.65, 0.7, 0.6))
	else:
		_add_label("%.0f gal of cold water, from your cold water tank (%.0f gal in it)." % [need, float(cold["gal"])], 12, Color(0.6, 0.85, 0.95))
	if _rinse_left < 0.0 and not _home_tank().is_empty():
		_add_label("The caustic goes back to its tank. The meter on the return sees where it ends and the rinse water starts." if _metered()
				else "The caustic goes back to its tank, but with no conductivity meter on the return you're guessing where it ends: some is lost and some rinse water gets in.", 12, Color(0.8, 0.72, 0.95))
	_add_button("Rinse Out Caustic" if _rinse_left < 0.0 else "Finish the Rinse", func():
		_rinse(cold, need)
		_show_stage()
	)
	_add_button("Skip Rinse ⚠", func():
		_did_rinse = false
		_stage = Stage.SANI
		_show_stage()
	)

## The caustic tank this clean's caustic can go back to ({} = there's none on the pathway).
func _home_tank() -> Dictionary:
	var works := get_node_or_null("/root/TankAutomation")
	if _path > 0 and not _one_way and _did_caustic and works:
		for s: Dictionary in works.tanks_on(_path):
			if s.get("chem", "") == "caustic":
				return s
	return {}

func _metered() -> bool:
	return _pathway_has("conductivity", "back")

## The pathway this clean is on ({} = the pump cart).
func _pathway() -> Dictionary:
	var works := get_node_or_null("/root/TankAutomation")
	return works.pathway(_path) if _path > 0 and works else {}

## Does this clean's pathway have a `type` meter that sees "out" (going to it) or "back"?
func _pathway_has(type: String, what: String) -> bool:
	var works := get_node_or_null("/root/TankAutomation")
	if what == "back" and _one_way:
		return false
	return _path > 0 and works != null and CipPathway.has_meter(works.pathway(_path), type, what)

## This clean pumps `gal` gallons "out" or "back" along its pathway.
func _flowed(what: String, gal: float) -> void:
	var works := get_node_or_null("/root/TankAutomation")
	if _path > 0 and works and not (what == "back" and _one_way):
		CipPathway.flowed(works.pathway(_path), what, gal)

func _send_back() -> void:
	_flowed("back", _water_gal)
	var home := _home_tank()
	if not home.is_empty():
		_went_back = ChemTank.give_back(home, _water_gal, CipSession.target_caustic_oz(_water_gal, _caustic_pct), _temp_f, _metered())

## Rinses with `need` gallons out of `cold` ({} = the water line). A tank with an empty
## sensor changes over to the line when it runs out; without one the rinse stops short.
func _rinse(cold: Dictionary, need: float) -> void:
	if _rinse_left < 0.0:
		_send_back()
	var got: float = need if cold.is_empty() else LevelControl.take(cold, need)
	_flowed("out", got)
	_flowed("back", got)
	if got < need and not LevelControl.is_guarded(cold):
		_rinse_left = need - got
		return
	_did_rinse = true
	_stage = Stage.SANI

# ── Stage 4: Sani setup ──
func _show_sani_setup() -> void:
	_status_label.text = "Step 4 of 4 — Sanitize (cold, no rinse)"
	for w: Array in CipLines.valves_wrong(_path, CipLines.end_of(_tank)) if _path > 0 else []:
		if not w[2] and CipLines.has_beer(w[0]):
			_add_label("%s's valve is open and it's full of beer. Sanitizer would ruin it." % CipLines.name_of(w[0]), 12, Color(1.0, 0.6, 0.4))
	if _went_back > 0.0:
		_add_label("%.0f gal went back to the caustic tank." % _went_back, 12, Color(0.8, 0.72, 0.95))
	_add_acid_wash()
	var target_oz: float = CipSession.target_sani_oz(_water_gal)
	_add_label("Sanitizer: 1 oz per 5 gal in %.1f gal → %.0f oz. Runs cold." % [_water_gal, target_oz], 14, Color(0.6, 0.9, 0.85))
	var supplies = _supplies()
	var stock: float = float(supplies.sani_oz) if supplies else 0.0
	if not _sani_dosed:
		_add_button("Add Sanitizer (%.0f oz in stock)" % stock, func():
			if supplies:
				var _cip_eff_pct: float = SkillTreeDatabase.max_effect("CellarCIP", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
				supplies.consume_sani(target_oz * (1.0 - _cip_eff_pct / 100.0))
			_sani_dosed = true
			_show_stage()
		, stock < target_oz - 0.5)
		if stock < target_oz - 0.5:
			_add_label("Not enough sanitizer in stock.", 12, Color(1.0, 0.6, 0.4))
	else:
		_add_label("Sanitizer charged.", 12, Color(0.6, 0.9, 0.6))
		var _sani_speed_pct: float = SkillTreeDatabase.max_effect("CellarCIP", "SPEED", "percent", SkillTreeProgress.unlocked)
		var _sani_label_min: int = maxi(15, int(roundf(15.0 * (1.0 - _sani_speed_pct / 100.0))))
		_add_button("Start Sanitizer Cycle  (%d min)" % _sani_label_min, func():
			var d = _tank.get("cip_inputs")
			if (d is Dictionary) and (d as Dictionary).is_empty():
				_tank.set("cip_inputs", _collect_inputs())   # skipped-caustic path had no run
			# CellarCIP Speed skill tree: same 5-20% cut as the caustic cycle.
			var _cip_speed_pct: float = SkillTreeDatabase.max_effect("CellarCIP", "SPEED", "percent", SkillTreeProgress.unlocked)
			var _sani_min: int = maxi(15, int(roundf(15.0 * (1.0 - _cip_speed_pct / 100.0))))
			_spill()
			_tank.start_cip_sani(_sani_min, _did_rinse)
			_toast("%s: sanitizer running — ~%d min. It'll finish on its own." % [_tank.get_display_name(), _sani_min])
			cip_complete.emit()
			_close()
		)
	_add_button("Skip Sani ⚠", func():
		_did_sani = false
		_finish_now()
	)

## The acid wash dissolves beer stone, which caustic leaves behind. Not every clean needs one.
func _add_acid_wash() -> void:
	var stone: float = float(_tank.get("beer_stone")) if _tank.get("beer_stone") != null else 0.0
	if _acid_washed:
		_add_label("Acid wash done.  Beer stone left: %.0f%%" % (stone * 100.0), 12, Color(0.6, 0.9, 0.6))
		return
	if stone < 0.01 or _sani_dosed:
		return
	_add_label("Beer stone: %.0f%%. Caustic can't shift it, and it makes every clean weaker. Acid takes it off." % (stone * 100.0), 12, Color(0.95, 0.85, 0.5))
	if not _did_rinse:
		_add_label("Un-rinsed caustic would cancel the acid out.", 12, Color(1.0, 0.6, 0.4))
		return
	var ready := _chem_tank("acid")
	var need: float = _fill_target
	if not ready.is_empty():
		_add_button("Acid Wash from the acid tank  (%.0f gal, %.0f in it)" % [need, float(ready["gal"])], func():
			_acid_wash(ChemTank.draw(ready, need)["oz"], need)
			_show_stage()
		)
		return
	var oz: float = need * CipSession.CAUSTIC_OZ_PER_GAL_PER_PCT * CipSession.ACID_PCT
	var supplies = _supplies()
	_add_button("Acid Wash by hand  (%.0f oz of acid)" % oz, func():
		supplies.consume_acid(oz)
		_acid_wash(oz, need)
		_show_stage()
	, supplies == null or float(supplies.acid_oz) < oz)

## Full strength takes all the stone off; weaker acid takes its share.
func _acid_wash(oz: float, gal: float) -> void:
	var power: float = clampf(CipSession.caustic_pct_from_oz(oz, gal) / CipSession.ACID_PCT, 0.0, 1.0)
	_tank.set("beer_stone", float(_tank.get("beer_stone")) * (1.0 - power))
	var inputs = _tank.get("cip_inputs")
	if inputs is Dictionary and not (inputs as Dictionary).is_empty():
		inputs["beer_stone"] = _tank.get("beer_stone")
	_flowed("out", gal)
	_flowed("back", gal)
	_acid_washed = true

# ── Running view — the cycle ticks on GAME TIME in the background ──
func _show_running(phase: String) -> void:
	var what: String = "Caustic" if phase == "caustic_running" else "Sanitizer"
	_status_label.text = "%s cycle running in the background" % what
	var warm_left := _warm_left() if phase == "caustic_running" else 0.0
	_add_label("Warming up" if warm_left > 0.0 else "%s cycle running" % what, 18, Color(0.6, 0.85, 0.95))
	if warm_left > 0.0:
		_add_label("The wash clock starts when the meter reads %.0f°F, in about %d min." % [float(_tank.cip_inputs["heat"]["to"]), ceili(warm_left)], 14, Color(0.95, 0.78, 0.62))
	var pb := ProgressBar.new()
	pb.min_value = 0.0; pb.max_value = 1.0
	pb.value = _tank.cip_progress()
	pb.custom_minimum_size = Vector2(0, 26)
	_content.add_child(pb)
	_add_label("About %d min left." % _tank.cip_minutes_left(), 14, Color(0.85, 0.85, 0.7))
	var back := _coming_back(phase)
	if back != "":
		_add_label(back, 13, Color(0.6, 0.85, 0.95))
	_add_label("Leave it running — it keeps going on the clock even if you head to the cave or forest. Come back when it's done.", 12, Color(0.7, 0.75, 0.6))
	if phase == "caustic_running":
		_add_button("Stop Cycle Early ⚠", func():
			_tank.stop_cip_caustic_early()
			_load_inputs_from_tank()
			_did_caustic = true
			_stage = Stage.RINSE
			_show_stage()
		)

## What the meters on the return see while a cycle runs ("" = there are none).
func _coming_back(phase: String) -> String:
	var d = _tank.get("cip_inputs")
	if not (d is Dictionary):
		return ""
	_path = int(d.get("path", 0))
	_one_way = d.get("one_way", false)
	var caustic := phase == "caustic_running"
	var seen: Array[String] = []
	if caustic and _pathway_has("conductivity", "back"):
		seen.append("%.2f%% caustic" % float(d.get("caustic_pct_target", 0.0)))
	if _pathway_has("temperature", "back"):
		seen.append("%.0f°F" % (_back_f(d) if caustic else COLD_F))
	if _pathway_has("flow", "back"):
		seen.append("%.0f gal/min" % (CipSession.spray_flow_gpm(_tank, String(d.get("sprayball", "static"))) * float(d.get("flow_share", 1.0))))
	if _pathway_has("turbidity", "back"):
		seen.append("cloudy" if caustic else "clear")
	return "" if seen.is_empty() else "Coming back on pathway %d: %s." % [_path, ", ".join(seen)]

## What the return reads right now, from the clean's saved inputs.
func _back_f(d: Dictionary) -> float:
	if not d.has("heat"):                 # started before washes had a heat plan
		return float(d.get("temp_f", COLD_F))
	return CipHeat.back_at(d["heat"], _ran_for())

func _ran_for() -> float:
	return maxf(float(_supplies().now_gm()) - float(_tank.cip_start_gm), 0.0)

func _warm_left() -> float:
	return _tank.cip_warm_minutes() - _ran_for()

## How this wash's heat will go on its pathway ({} = the pump cart).
func _heat_plan() -> Dictionary:
	var works := get_node_or_null("/root/TankAutomation")
	if _path <= 0 or _one_way or works == null:
		return {}
	return CipHeat.plan(works.pathway(_path), _water_gal, _temp_f, float(_tank.capacity_bbl))

## How hot the wash is on the whole.
func _wash_f() -> float:
	var h := _heat_plan()
	return _temp_f if h.is_empty() else CipHeat.wash_temp(h)

func _heat_text() -> String:
	if _one_way:
		return "It goes through once, with no time to warm the tank or to heat up on the way."
	var h := _heat_plan()
	var p: Dictionary = get_node("/root/TankAutomation").pathway(_path)
	if float(h["to"]) > 0.0:
		if CipHeat.watches(p) == "out":
			return "The wash clock starts when the meter on the outlet reads %.0f°F. The tank itself may still be cold." % float(h["to"])
		return "It goes round until the return reads %.0f°F, then the wash clock starts." % float(h["to"])
	if CipHeat.watches(p) != "back":
		return "The cold tank takes heat out of it. A temperature meter on the return would show how much."
	var text := "The cold tank takes heat out of it."
	if CipHeat.is_watched(p):
		return text + " It can't reach the %.0f°F you set, so the clock starts straight away." % float(p["wash_to"])
	if CipHeat.back_at(h, CipHeat.TYPICAL_WASH) > CipSession.CAUSTIC_TEMP_HOT_CAP_F:
		return text + " The heater is left on, and it ends up hot enough to bake dirt on."
	return text

# ── Stage 5: Result ──
func _show_result() -> void:
	# Skip paths land here — compute + apply now, then show the outcome.
	_finish_now()

func _finish_now() -> void:
	var d = _tank.get("cip_inputs")
	if _tank and (d is Dictionary) and (d as Dictionary).is_empty():
		_tank.set("cip_inputs", _collect_inputs())
	var result: Dictionary = _build_session().compute()
	# CellarCIP Quality skill tree: chance of a spotless clean regardless of
	# how the run actually went -- but only if caustic + sani both actually
	# happened (skipping a whole step is not something luck can fix).
	var _cip_quality_pct: float = SkillTreeDatabase.max_effect("CellarCIP", "QUALITY", "percent", SkillTreeProgress.unlocked)
	if String(result.get("band", "")) != "skipped" and _cip_quality_pct > 0.0 and randf() < _cip_quality_pct / 100.0:
		result["cleanliness"] = 1.0
		result["band"] = "proper"
		result["infection_chance"] = 0.0
		var _notes: Array = result.get("notes", [])
		_notes.append("Spotless clean!")
		result["notes"] = _notes
	if _tank and _tank.has_method("apply_cip"):
		_tank.apply_cip(result)
	if _tank:
		_tank.set("cip_phase", "idle")
		HardPipe.washed(_tank.cip_inputs.get("pipes", []), result)
		_tank.set("cip_inputs", {})
		if _tank.has_method("_sync_cip_registry"):
			_tank._sync_cip_registry()    # a clean cut short lets go of its pump or pathway
	# CellarCIP Quantity skill tree: chance the same fill also cleans a
	# second dirty fermentor for free -- same wash water/chemical, just
	# enough left over to do one more tank while you're at it.
	if String(result.get("band", "")) != "skipped":
		var _cip_qty_pct: float = SkillTreeDatabase.max_effect("CellarCIP", "QUANTITY", "percent", SkillTreeProgress.unlocked)
		if _cip_qty_pct > 0.0 and randf() < _cip_qty_pct / 100.0:
			_try_bonus_cip_another_tank(result)
	_show_result_dict(result)

## CellarCIP Quantity proc: finds another dirty, empty fermentor (not this
## one) and applies this same CIP result to it too, for free -- no extra
## chemical, no extra time. Does nothing if there is no other dirty tank.
func _try_bonus_cip_another_tank(result: Dictionary) -> void:
	for node in get_tree().get_nodes_in_group("fermentor_tanks"):
		if node == _tank:
			continue
		if not node.has_method("apply_cip"):
			continue
		var is_dirty: bool = not bool(node.get("is_clean"))
		var is_empty_state: bool = int(node.get("state")) == FermentorTank.FermentorState.EMPTY
		if is_dirty and is_empty_state:
			node.apply_cip(result)
			_toast("Bonus! CellarCIP Quantity also cleaned %s for free." % node.get_display_name())
			print("[CipPopup] CellarCIP Quantity proc: bonus-cleaned %s" % node.get_display_name())
			return

func _show_result_dict(result: Dictionary) -> void:
	_result = result
	var band: String = String(_result.get("band", "poor"))
	var cleanliness: float = float(_result.get("cleanliness", 0.0))
	var infection: float = float(_result.get("infection_chance", 0.5))
	_status_label.text = "CIP complete"

	var band_col: Color = Color(0.6, 0.9, 0.6)
	var band_text: String = "CLEAN"
	match band:
		"proper":   band_col = Color(0.5, 0.95, 0.5); band_text = "CLEAN"
		"marginal": band_col = Color(1.0, 0.85, 0.4); band_text = "MARGINAL"
		"poor":     band_col = Color(1.0, 0.5, 0.35); band_text = "POOR"
		"skipped":  band_col = Color(1.0, 0.4, 0.35); band_text = "STEP SKIPPED"
	_add_label(band_text, 22, band_col)
	_add_label("Cleanliness: %.0f%%    Next-batch infection risk: %.0f%%" % [cleanliness * 100.0, infection * 100.0], 13)
	for note in _result.get("notes", []):
		_add_label("• " + String(note), 12, Color(0.72, 0.74, 0.66))
	# The result is already applied to the tank (by the background finish or by
	# _finish_now) — Finish just acknowledges and closes.
	_add_button("Finish", func():
		cip_complete.emit()
		_close()
	)

# ─── Sinner's-circle time calc ───────────────────────────────────────────────

## Snapshot the popup's current config into the dict the tank stores + computes.
func _collect_inputs() -> Dictionary:
	return {
		"pipes": HardPipe.ids(HardPipe.washed_by(HardPipe.with_tank(_tank), _tank)) if _wash_pipe else [],
		"path": _path, "one_way": _one_way, "times": _times, "flow_share": _share,
		"water_gallons": _water_gal, "min_water_gallons": _min_water, "manway_max_gallons": _manway_max,
		"cone_full_gallons": _cone_full,
		"temp_f": _temp_f, "caustic_pct_target": _caustic_pct, "sprayball": _sprayball, "pump_on": _pump_on,
		"required_minutes": _required_minutes, "caustic_run_minutes": _caustic_run_minutes,
		"did_caustic": _did_caustic, "did_rinse": _did_rinse, "did_sani": _did_sani,
		"beer_stone": (float(_tank.get("beer_stone")) if _tank and _tank.get("beer_stone") != null else 0.0),
	}

## Restore popup state from the tank's saved inputs (resuming a CIP mid-way).
func _load_inputs_from_tank() -> void:
	var d = _tank.get("cip_inputs")
	if not (d is Dictionary):
		return
	_path = int(d.get("path", 0))
	_one_way = d.get("one_way", false)
	_times = d.get("times", 1.0)
	_sprayball = String(d.get("sprayball", _sprayball))
	_apply_water_targets()
	_water_gal = float(d.get("water_gallons", _water_gal))
	_min_water = float(d.get("min_water_gallons", _min_water))
	_manway_max = float(d.get("manway_max_gallons", _manway_max))
	_cone_full = float(d.get("cone_full_gallons", _cone_full))
	_temp_f = float(d.get("temp_f", _temp_f))
	_caustic_pct = float(d.get("caustic_pct_target", _caustic_pct))
	_pump_on = bool(d.get("pump_on", true))
	_required_minutes = int(d.get("required_minutes", _required_minutes))
	_caustic_run_minutes = int(d.get("caustic_run_minutes", 0))
	_did_caustic = bool(d.get("did_caustic", true))

func _toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 3.0)

## Measure the caustic with the pour mini-game. What you ACTUALLY pour sets the
## real concentration (over-pour = faster but more chemical; under-pour = slower),
## which re-derives the cycle time. Returns to the setup showing it CHARGED — the
## separate "Start Caustic Cycle" button then launches the background run.
func _launch_caustic_pour() -> void:
	var tree := get_tree()
	# Never stack pours — a second instance would appear fresh at 0 oz (this was the
	# "it resets to 0" bug). If one's already open, do nothing.
	if tree.root.has_node("CipCausticPour"):
		return
	# Drop focus off the button that launched us so a held key can't re-fire it.
	if get_viewport():
		get_viewport().gui_release_focus()
	# The pour processes WHEN_PAUSED — make sure the tree is actually paused (the
	# proven enzyme dosing path forces this too).
	tree.paused = true
	var target_oz: float = CipSession.target_caustic_oz(_water_gal, _caustic_pct)
	var supplies = _supplies()
	var stock: float = float(supplies.caustic_oz) if supplies else target_oz * 3.0
	var bbl: float = maxf(_water_gal / CipSession.BBL_TO_GAL, 0.1)
	# The measuring vessel is sized ONCE per water charge (off a strong 3% dose),
	# not off your aim — so the line MOVES as you dial more or less instead of the
	# vessel rescaling. Small charges get a graduated cylinder; bigger tanks a pitcher.
	var std_pct: float = CipSession.standard_pct_for_temp(_wash_f())
	var std_oz: float = CipSession.target_caustic_oz(_water_gal, std_pct)
	var vessel: Dictionary = EnzymePourMinigame.pick_vessel(maxf(target_oz, CipSession.target_caustic_oz(_water_gal, VESSEL_SIZE_PCT)))
	var cap: float = float(vessel["capacity_oz"])
	var water: float = _water_gal
	var ball: String = _sprayball
	var pump: bool = _pump_on
	var share: float = _share
	var temp: float = _wash_f()
	# Live readout: what % you've actually made + the cycle time it buys.
	var readout := func(oz: float) -> String:
		var pct: float = clampf(CipSession.caustic_pct_from_oz(oz, water), CipSession.CAUSTIC_PCT_MIN, CipSession.CAUSTIC_PCT_MAX)
		var mins: int = CipSession.required_minutes_for(CipSession.mech_rate(ball, pump) * share, CipSession.temp_rate(temp), CipSession.conc_rate(pct, std_pct))
		return "≈ %.2f%% caustic · %d min cycle" % [CipSession.caustic_pct_from_oz(oz, water), mins]
	var mg = EnzymePourMinigame.new()
	mg.name = "CipCausticPour"
	# Configure BEFORE add_child — _ready() builds the UI synchronously on add.
	mg.start({
		"target_oz": target_oz,
		"available_oz": stock,
		"batch_bbl": bbl,
		"rate_per_bbl": target_oz / bbl,
		"title": "Measure the Caustic",
		"subtitle": "Pour to the line for %.2f%%, then Confirm Dose. Over-pour = faster + more chemical; under-pour = slower." % _caustic_pct,
		"target_text": "Target: %.0f oz = %.2f%% of %.1f gal water" % [target_oz, _caustic_pct, _water_gal],
		"accent": Color(0.95, 0.75, 0.35),
		"vessel": String(vessel["kind"]),
		"capacity_oz": cap,
		"ref_oz": std_oz,
		"ref_label": "std %.1f%%" % std_pct,
		"tolerance_scale": maxf(1.0, target_oz / 20.0),
		# Pour rate scales with the vessel so a pitcher fills in a few seconds too.
		"pour_speed_base": maxf(cap / 6.0, 3.0),
		"pour_speed_max": maxf(cap / 2.5, 10.0),
		"readout": readout,
	})
	# Add to the SCENE ROOT (not nested under this CanvasLayer) so it renders +
	# takes input correctly — mirrors the enzyme/knockout dosing pattern.
	tree.root.add_child(mg)
	mg.pour_complete.connect(func(_acc: float, oz: float):
		# Actual % from what was poured (1.28 oz per gal of water = 1%).
		_caustic_oz_poured = oz
		_caustic_pct = clampf(CipSession.caustic_pct_from_oz(oz, _water_gal), CipSession.CAUSTIC_PCT_MIN, CipSession.CAUSTIC_PCT_MAX)
		_caustic_dosed = true
		_recalc_time()
		if is_instance_valid(self):
			_show_stage()   # back to the caustic setup, now showing CHARGED
	)

## Water-charge targets from the tank's real cone + the spray ball's flow: just
## enough sitting in the cone tip that the pump never runs dry (a static ball
## throws more water → needs more; a gamma jet less).
func _apply_water_targets() -> void:
	_spray_gpm = CipSession.spray_flow_gpm(_tank, _sprayball)
	var pump := CipPump.of(_pathway())
	_share = CipPump.share(_pathway(), _spray_gpm)
	var held := CipSession.hose_holdup_gal(_tank)
	var sump: float = _share * float(pump["sump"])      # a slower pump, or one that doesn't mind air, wants less depth
	_min_water = (held + (CipSession.min_water_for_tank(_tank, _sprayball) - held) * sump) * _times
	_fill_target = (held + (CipSession.fill_target_for_tank(_tank, _sprayball) - held) * sump) * _times
	_cone_full = CipSession.cone_full_for_tank(_tank) * _times
	_manway_max = CipSession.manway_max_for_tank(_tank) * _times

## Buy + install a better spray ball on this tank (capital upgrade).
func _try_upgrade_sprayball(tier: String, cost: float) -> void:
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("spend_money") and em.spend_money(cost):
		_sprayball = tier
		if _tank:
			_tank.set("cip_sprayball", tier)
		_apply_water_targets()
		_recalc_time()
		_upgrade_note = ""
	else:
		_upgrade_note = "Not enough cash for that spray ball."
	_show_stage()

## Recompute the required caustic minutes from the three set factors.
func _recalc_time() -> void:
	var std: float = CipSession.standard_pct_for_temp(_wash_f())
	var mech: float = CipSession.mech_rate(_sprayball, _pump_on) * _share
	var tr: float = CipSession.temp_rate(_wash_f())
	var cr: float = CipSession.conc_rate(_caustic_pct, std)
	_required_minutes = CipSession.required_minutes_for(mech, tr, cr)

func _update_time_label() -> void:
	if _time_label == null:
		return
	if _pump_on:
		_time_label.text = "⏱ This caustic CIP will run %d min" % _required_minutes
	else:
		_time_label.text = "⏱ Pump off — cannot run"

# Normalised factor fills for the Sinner's-circle widget (0–1).
func mech_norm() -> float:
	return clampf(CipSession.mech_rate(_sprayball, _pump_on) * _share / 2.0, 0.0, 1.0)
func temp_norm() -> float:
	return clampf(CipSession.temp_rate(_wash_f()) / 3.0, 0.0, 1.0)
func conc_norm() -> float:
	return clampf(CipSession.conc_rate(_caustic_pct, CipSession.standard_pct_for_temp(_wash_f())) / 2.0, 0.0, 1.0)
func time_norm() -> float:
	var span: float = float(CipSession.MAX_CIP_MINUTES - CipSession.MIN_CIP_MINUTES)
	return clampf(float(CipSession.MAX_CIP_MINUTES - _required_minutes) / maxf(span, 1.0), 0.0, 1.0)

func _process(_delta: float) -> void:
	# Advance the visible fill while the water's on. (Cycles run on the tank's
	# game-time background timer, not here.)
	if _water_on and _stage == Stage.FILL:
		var want: float = _flow_gpm / 60.0 * _delta * FILL_TIME_SCALE
		var got: float = want
		if _from_caustic and not _feed_tank.is_empty():
			var drawn := ChemTank.draw(_feed_tank, want)
			got = drawn["gal"]
			_premix_oz += float(drawn["oz"])
		elif not _feed_tank.is_empty():
			got = LevelControl.take(_feed_tank, want)
		_water_gal += got
		_flowed("out", got)
		if got < want and not _pulling_air:      # the tank ran out part way
			_feed_ran_out = true
			_pulling_air = not LevelControl.is_guarded(_feed_tank) and not _pathway_has("flow", "out")
			if _from_caustic and not _pulling_air:
				_water_on = false      # plain water would thin it, so that's the player's call
			_show_stage()          # an empty sensor changes over to the next source by itself
		if _pathway_has("flow", "out") and not _flow_stopped and _water_gal >= _fill_target:
			_flow_stopped = true       # once: after that it's the player's call
			_water_on = false
			_show_stage()
		# Water can't rise past the manway — it pours out the door instead.
		if _water_gal >= _manway_max:
			_water_gal = _manway_max
			_overflowing = true
		else:
			_overflowing = false
		_update_fill_status()
		_tank_view.queue_redraw()
	elif _overflowing and not _water_on:
		_overflowing = false
		_tank_view.queue_redraw()

## Hot and cold water come from the fullest tank of their kind; warm water, or water no
## tank has, comes off the water line. A pump that's pulling air stays on its empty tank
## until the player turns the water off.
func _pick_water_source() -> void:
	if _pulling_air and _water_on:
		return
	_pulling_air = false
	if _from_caustic:
		_feed_tank = _chem_tank("caustic")
		if not _feed_tank.is_empty():
			_temp_f = _feed_tank["temp"]
			_flow_gpm = minf(CipSession.TANK_FLOW_GPM, CipPump.of(_pathway())["gpm"])
			return
		_from_caustic = false      # used up: the rest is plain water off the line
	_feed_tank = _tank_with(_temp_f <= COLD_F) if _temp_f <= COLD_F or _temp_f >= HOT_F else {}
	_flow_gpm = CipSession.water_flow_gpm() if _feed_tank.is_empty() else minf(CipSession.TANK_FLOW_GPM, CipPump.of(_pathway())["gpm"])

func _tank_with(cold: bool) -> Dictionary:
	var works := get_node_or_null("/root/TankAutomation")
	return works.water_tank(cold, _path) if works else {}

func _chem_tank(kind: String) -> Dictionary:
	var works := get_node_or_null("/root/TankAutomation")
	return works.chem_tank(kind, _path) if works else {}

func _source_text() -> String:
	if _from_caustic:
		var read := ChemTank.reading(_feed_tank)
		var strength := "the meter reads %.2f%%" % read if read >= 0.0 else "nothing reads its strength"
		if _pulling_air:
			return "Your caustic tank is empty and the pump is pulling air. Turn the water off. An empty sensor would have caught this."
		return "From your caustic tank: %.0f gal in it. %s, and %s." % [float(_feed_tank["gal"]), ChemTank.heat_text(_feed_tank), strength]
	var kind := "cold" if _temp_f <= COLD_F else "hot"
	if _pulling_air:
		return "Your %s water tank is empty and the pump is pulling air. Turn the water off. An empty sensor would have caught this." % kind
	if not _feed_tank.is_empty():
		return "From your %s water tank: %.0f gal in it, %.0f gal/min." % [kind, float(_feed_tank["gal"]), _flow_gpm]
	if _feed_ran_out and _premix_oz > 0.0:
		return "The caustic tank is empty. Topping up from the water line makes the mix weaker."
	if _feed_ran_out:
		return "Your %s water tank is empty. Now on the water line, %.0f gal/min." % [kind, _flow_gpm]
	if _temp_f <= COLD_F or _temp_f >= HOT_F:
		return "From the water line, %.0f gal/min. A %s water tank with water in it fills twice as fast." % [_flow_gpm, kind]
	return "From the water line, %.0f gal/min." % _flow_gpm

func _update_fill_status() -> void:
	if _status_label:
		if _overflowing:
			_status_label.text = "⚠ Overflowing the manway — turn the water off!"
		else:
			_status_label.text = "Filling… %.1f gal  (prime %.1f · aim ~%.1f · cone %.0f)   %.0f°F water" % [_water_gal, _min_water, _fill_target, _cone_full, _temp_f]
			if not _feed_tank.is_empty() and is_instance_valid(_source_label):
				_source_label.text = _source_text()

# ─── Build the scored session ────────────────────────────────────────────────

func _build_session() -> CipSession:
	var s := CipSession.new()
	s.water_gallons = _water_gal
	s.min_water_gallons = _min_water
	s.manway_max_gallons = _manway_max
	s.cone_full_gallons = _cone_full
	s.temp_f = _temp_f
	s.caustic_pct_target = _caustic_pct
	s.caustic_pct_target = _caustic_pct
	s.sprayball = _sprayball
	s.pump_on = _pump_on
	s.caustic_minutes = _required_minutes        # calculated required time
	s.caustic_run_minutes = _caustic_run_minutes # how long it actually ran
	s.did_caustic = _did_caustic
	s.did_rinse = _did_rinse
	s.did_sani = _did_sani
	s.beer_stone = float(_tank.get("beer_stone")) if _tank and _tank.get("beer_stone") != null else 0.0
	return s

# ─── Plumbing ────────────────────────────────────────────────────────────────

func _supplies():
	return get_node_or_null("/root/CipSupplies")

func _get_menu_stack():
	return get_node_or_null("/root/MenuStack")

func _close() -> void:
	var ms = _get_menu_stack()
	if ms:
		ms.pop()
	queue_free()

# ─── Inner: tank fill view ───────────────────────────────────────────────────

class CipTankView extends Control:
	var cip = null

	## Draws the tank at its REAL proportions (cone height vs diameter from the
	## tank's own dims) and the water at its TRUE level for the gallons charged:
	## in a cone the level climbs fast at the narrow tip (V ∝ h³), a dished BBT
	## bottom V ∝ h², a lying horizontal tank is a circle seen end-on. Lines:
	## prime (pump floor), aim, cone full, manway.
	func _draw() -> void:
		if cip == null or cip._tank == null:
			return
		var g: Dictionary = CipSession.tank_geometry(cip._tank)
		if String(g["kind"]) == "horizontal":
			_draw_horizontal(g)
			return
		var w: float = size.x
		var h: float = size.y
		var cx: float = w / 2.0
		var tank_w: float = 130.0
		var r_ft: float = float(g["dia_ft"]) * 0.5
		var bh_ft: float = float(g["bottom_ft"])
		var px_ft: float = tank_w / float(g["dia_ft"])
		var cone_tip: float = h - 30.0
		var body_bottom: float = cone_tip - bh_ft * px_ft
		var body_top: float = 30.0
		var is_cone: bool = String(g["kind"]) == "cone"
		var shell := Color(0.20, 0.22, 0.26, 1.0)
		var edge := Color(0.35, 0.37, 0.42)

		# Shell: body + bottom (cone or dish), drawn as one profile polygon.
		var prof: PackedVector2Array = _profile(cx, cone_tip, px_ft, r_ft, bh_ft, is_cone, cone_tip - body_top)
		draw_colored_polygon(prof, shell)

		# Water — the true level for the gallons charged.
		var lvl_ft: float = CipSession.level_for_gal(g, cip._water_gal / cip._times)
		if cip._water_gal > 0.05:
			var water_col: Color = Color(0.24, 0.52, 0.85, 0.9)
			if cip._temp_f >= 130.0:
				water_col = Color(0.34, 0.62, 0.90, 0.9)
			elif cip._temp_f >= 100.0:
				water_col = Color(0.29, 0.57, 0.88, 0.9)
			var wpoly: PackedVector2Array = _profile(cx, cone_tip, px_ft, r_ft, bh_ft, is_cone, minf(lvl_ft * px_ft, cone_tip - body_top))
			draw_colored_polygon(wpoly, water_col)
			var sy: float = maxf(cone_tip - lvl_ft * px_ft, body_top)
			var shw: float = _half_w(lvl_ft, r_ft, bh_ft, is_cone) * px_ft
			draw_line(Vector2(cx - shw, sy), Vector2(cx + shw, sy), Color(0.65, 0.85, 1.0, 0.95), 2.0)

		# Level lines (true heights). Prime label on the LEFT, the rest on the right
		# so the close-together prime/aim pair never overlaps.
		var font: Font = ThemeDB.fallback_font
		var hw: float = tank_w / 2.0
		var lines: Array = [
			[cip._min_water, "prime %.0f" % cip._min_water, Color(0.62, 0.68, 0.55), -1],
			[cip._fill_target, "aim %.0f gal" % cip._fill_target, Color(0.5, 0.9, 0.5), 1],
			[cip._cone_full, "cone full %.0f" % cip._cone_full, Color(0.95, 0.8, 0.45), 1],
		]
		for L in lines:
			var ly: float = cone_tip - CipSession.level_for_gal(g, float(L[0]) / cip._times) * px_ft
			if ly < body_top:
				continue
			var lhw: float = _half_w((cone_tip - ly) / px_ft, r_ft, bh_ft, is_cone) * px_ft
			draw_line(Vector2(cx - lhw - 4, ly), Vector2(cx + lhw + 4, ly), L[2], 1.5)
			if int(L[3]) < 0:
				var tw: float = font.get_string_size(String(L[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
				draw_string(font, Vector2(cx - hw - 8 - tw, ly + 4), String(L[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, L[2])
			else:
				draw_string(font, Vector2(cx + hw + 8, ly + 4), String(L[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, L[2])

		# Manway — a side door just above the cone, or (5 BBL) a hatch on top.
		var mw_y: float = cone_tip - CipSession.level_for_gal(g, cip._manway_max / cip._times) * px_ft
		if not bool(g["top_manway"]) and mw_y >= body_top + 12.0:
			draw_line(Vector2(cx - hw - 4, mw_y), Vector2(cx + hw + 4, mw_y), Color(1.0, 0.55, 0.35), 1.5)
			draw_string(font, Vector2(cx + hw + 8, mw_y + 4), "manway", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 0.6, 0.4))
			var door_rx: float = 20.0
			var door_ry: float = 13.0
			var dc := Vector2(cx, mw_y - door_ry)
			_ellipse(dc, door_rx, door_ry, Color(0.15, 0.16, 0.19))
			_ellipse_outline(dc, door_rx, door_ry, Color(0.58, 0.61, 0.66), 2.5)
			_ellipse_outline(dc, door_rx - 4.0, door_ry - 3.0, Color(0.40, 0.42, 0.47), 1.0)
			for bi in range(6):
				var ba: float = TAU * float(bi) / 6.0
				draw_circle(dc + Vector2(cos(ba) * (door_rx + 3.0), sin(ba) * (door_ry + 3.0)), 1.6, Color(0.65, 0.67, 0.7))
		else:
			draw_string(font, Vector2(cx - hw + 6, body_top + 40), "manway on top", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 0.6, 0.4))

		# Outline + spray ball + CIP arm stub + bottom valve.
		draw_polyline(_closed(prof), edge, 2.0)
		draw_line(Vector2(cx - 20, body_top), Vector2(cx - 20, body_top - 14), Color(0.5, 0.7, 0.85), 3.0)
		draw_circle(Vector2(cx, body_top + 16), 5.0, Color(0.5, 0.7, 0.85, 0.9))
		draw_line(Vector2(cx, cone_tip), Vector2(cx, cone_tip + 12), edge, 3.0)
		draw_circle(Vector2(cx, cone_tip + 12), 3.5, Color(0.45, 0.62, 0.85))
		# Scale note — how tall the cone really is.
		draw_string(font, Vector2(cx - hw, h - 4), "ø%.1f ft · %s %.1f ft" % [float(g["dia_ft"]), "cone" if is_cone else "dish", bh_ft],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.6, 0.62, 0.66))

		if cip._overflowing and mw_y >= body_top:
			_draw_overflow(cx, tank_w, mw_y - 13.0, 20.0, 13.0, cone_tip + 24.0)

	## Half-width (ft) of the tank at level `lvl` ft above the bottom.
	func _half_w(lvl: float, r: float, bh: float, is_cone: bool) -> float:
		if lvl >= bh:
			return r
		var f: float = clampf(lvl / maxf(bh, 0.01), 0.0, 1.0)
		return r * (f if is_cone else sqrt(f))

	## Outline polygon from the tip up to `up_px` above it, following the real
	## cone (straight) or dish (curved) profile, then straight body walls.
	func _profile(cx: float, tip_y: float, px_ft: float, r: float, bh: float, is_cone: bool, up_px: float) -> PackedVector2Array:
		var left: Array = []
		var steps: int = 14
		var top_ft: float = up_px / px_ft
		for i in range(steps + 1):
			var lvl: float = minf(top_ft, bh) * float(i) / float(steps)
			left.append(Vector2(cx - _half_w(lvl, r, bh, is_cone) * px_ft, tip_y - lvl * px_ft))
		if top_ft > bh:
			left.append(Vector2(cx - r * px_ft, tip_y - up_px))
		var pts := PackedVector2Array()
		for p in left:
			pts.append(p)
		for i in range(left.size() - 1, -1, -1):
			var p: Vector2 = left[i]
			pts.append(Vector2(2.0 * cx - p.x, p.y))
		return pts

	func _closed(p: PackedVector2Array) -> PackedVector2Array:
		var q := p.duplicate()
		if q.size() > 0:
			q.append(q[0])
		return q

	## A lying horizontal tank seen end-on: a circle, water = a circular segment.
	func _draw_horizontal(g: Dictionary) -> void:
		var font: Font = ThemeDB.fallback_font
		var c := Vector2(size.x / 2.0, size.y / 2.0 + 10.0)
		var R: float = minf(size.x * 0.38, 90.0)
		var px_ft: float = (2.0 * R) / float(g["dia_ft"])
		var bottom_y: float = c.y + R
		_ellipse(c, R, R, Color(0.20, 0.22, 0.26, 1.0))
		var lvl: float = CipSession.level_for_gal(g, cip._water_gal / cip._times)
		if cip._water_gal > 0.05:
			var sy: float = bottom_y - lvl * px_ft
			var pts := PackedVector2Array()
			for i in range(33):
				var a: float = TAU * float(i) / 32.0
				var p: Vector2 = c + Vector2(cos(a), sin(a)) * R
				pts.append(Vector2(p.x, maxf(p.y, sy)))
			draw_colored_polygon(pts, Color(0.24, 0.52, 0.85, 0.9))
		for L in [[cip._min_water, "prime", Color(0.62, 0.68, 0.55)], [cip._fill_target, "aim", Color(0.5, 0.9, 0.5)], [cip._manway_max, "manway", Color(1.0, 0.55, 0.35)]]:
			var ly: float = bottom_y - CipSession.level_for_gal(g, float(L[0]) / cip._times) * px_ft
			var dy: float = ly - c.y
			var hw: float = sqrt(maxf(R * R - dy * dy, 0.0))
			draw_line(Vector2(c.x - hw - 4, ly), Vector2(c.x + hw + 4, ly), L[2], 1.5)
			var lab: String = "%s %.0f" % [L[1], float(L[0])]
			if String(L[1]) == "prime":
				var tw: float = font.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
				draw_string(font, Vector2(c.x - R - 8 - tw, ly + 4), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, L[2])
			else:
				draw_string(font, Vector2(c.x + R + 8, ly + 4), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, L[2])
		_ellipse_outline(c, R, R, Color(0.35, 0.37, 0.42), 2.0)
		draw_string(font, Vector2(c.x - R, size.y - 4), "end view · ø%.1f × %.0f ft long" % [float(g["dia_ft"]), float(g["length_ft"])], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.6, 0.62, 0.66))

	func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
		var pts: PackedVector2Array = PackedVector2Array()
		for i in range(22):
			var a: float = TAU * float(i) / 22.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_colored_polygon(pts, col)

	func _ellipse_outline(c: Vector2, rx: float, ry: float, col: Color, w: float) -> void:
		var pts: PackedVector2Array = PackedVector2Array()
		for i in range(25):
			var a: float = TAU * float(i) / 24.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_polyline(pts, col, w)

	## Animated water gushing OUT of the manway on both sides, cascading down the
	## tank walls to a spreading puddle on the floor. Drawn on top so it's clear.
	func _draw_overflow(cx: float, tank_w: float, mw_y: float, door_rx: float, door_ry: float, floor_y: float) -> void:
		var t: float = float(Time.get_ticks_msec()) / 1000.0
		var sheet: Color = Color(0.45, 0.68, 0.98, 0.85)
		var bright: Color = Color(0.75, 0.9, 1.0, 0.95)
		var wall_x: float = tank_w / 2.0
		# Gush out each side of the door, arc to the tank wall, then run down it.
		for side in [-1.0, 1.0]:
			var door_edge: Vector2 = Vector2(cx + side * door_rx * 0.7, mw_y + door_ry * 0.4)
			var wall_top: Vector2 = Vector2(cx + side * wall_x, mw_y + 6.0)
			# Arc of the gush from the door out to the wall.
			var prev: Vector2 = door_edge
			for s in range(1, 7):
				var f: float = float(s) / 6.0
				var pt: Vector2 = door_edge.lerp(wall_top, f) + Vector2(0.0, sin(f * PI) * -4.0)
				draw_line(prev, pt, sheet, 3.0)
				prev = pt
			# Sheet running down the wall to the floor.
			draw_line(wall_top, Vector2(wall_top.x, floor_y), sheet, 4.0)
			# Falling droplets down the wall.
			for i in range(3):
				var phase: float = fmod(t * 1.8 + float(i) * 0.33 + (side + 1.0) * 0.25, 1.0)
				draw_circle(Vector2(wall_top.x, lerpf(wall_top.y, floor_y, phase)), 2.8, bright)
		# Spreading puddle across the floor.
		var pr: float = 30.0 + sin(t * 4.0) * 4.0
		_ellipse(Vector2(cx, floor_y), pr, 5.5, Color(0.4, 0.62, 0.92, 0.6))
		_ellipse_outline(Vector2(cx, floor_y), pr, 5.5, Color(0.6, 0.8, 1.0, 0.6), 1.5)

# ─── Inner: the Sinner's circle — 3 set factors fill in, TIME is the output ───

class SinnersCircle extends Control:
	var cip = null

	func _draw() -> void:
		var c: Vector2 = Vector2(size.x * 0.5, size.y * 0.5)
		var R: float = minf(size.x, size.y) * 0.46
		# [label, fill 0-1, color]
		var wedges: Array = [
			["MECH",  cip.mech_norm(), Color(0.62, 0.55, 0.95)],
			["TEMP",  cip.temp_norm(), Color(0.95, 0.58, 0.42)],
			["CHEM",  cip.conc_norm(), Color(0.95, 0.85, 0.42)],
			["TIME",  cip.time_norm(), Color(0.45, 0.85, 0.95)],
		]
		for i in range(4):
			var a0: float = deg_to_rad(-90.0 + i * 90.0)
			var a1: float = deg_to_rad(-90.0 + (i + 1) * 90.0)
			var col: Color = wedges[i][2]
			var val: float = clampf(float(wedges[i][1]), 0.0, 1.0)
			_wedge(c, R, a0, a1, Color(col.r, col.g, col.b, 0.14))          # faint full wedge
			_wedge(c, R * lerpf(0.34, 1.0, val), a0, a1, Color(col.r, col.g, col.b, 0.72))  # fill
			var mid: float = (a0 + a1) * 0.5
			var lp: Vector2 = c + Vector2(cos(mid), sin(mid)) * (R * 0.72)
			draw_string(ThemeDB.fallback_font, lp - Vector2(20.0, -4.0), String(wedges[i][0]),
				HORIZONTAL_ALIGNMENT_CENTER, 40.0, 10, Color(0.9, 0.9, 0.85))
		# Spokes
		for i in range(4):
			var a: float = deg_to_rad(-90.0 + i * 90.0)
			draw_line(c, c + Vector2(cos(a), sin(a)) * R, Color(0.2, 0.22, 0.26), 1.0)
		# Hub with the calculated time
		draw_circle(c, R * 0.33, Color(0.10, 0.12, 0.15, 0.96))
		draw_arc(c, R * 0.33, 0.0, TAU, 24, Color(0.4, 0.5, 0.6), 1.5)
		draw_string(ThemeDB.fallback_font, c - Vector2(28.0, 6.0), "%d" % cip._required_minutes,
			HORIZONTAL_ALIGNMENT_CENTER, 56.0, 18, Color(0.7, 0.92, 0.98))
		draw_string(ThemeDB.fallback_font, c - Vector2(28.0, -12.0), "min",
			HORIZONTAL_ALIGNMENT_CENTER, 56.0, 10, Color(0.55, 0.7, 0.75))

	func _wedge(c: Vector2, r: float, a0: float, a1: float, col: Color) -> void:
		if r <= 0.5:
			return
		var pts: PackedVector2Array = PackedVector2Array()
		pts.append(c)
		var steps: int = 14
		for s in range(steps + 1):
			var a: float = lerpf(a0, a1, float(s) / float(steps))
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		draw_colored_polygon(pts, col)
