# end_day_hud.gd — Autoload singleton. Add to Project > Autoload as "EndDayHud"
# Shows a persistent "Save / Go to Bed" button at the bottom-center of the screen.
# When pressed:
#   1. Fades screen to black
#   2. Saves the game via SaveSystem
#   3. Advances TimeManager to 6 AM next day
#   4. Fades back in
#   5. Shows a "Good morning!" toast
extends CanvasLayer

var _btn: Button = null
var _fade_rect: ColorRect = null
var _clock_label: Label = null
var _sleeping: bool = false
var _pause_layer: CanvasLayer = null
var _busy_frame: int = -100   # last frame a menu/minigame had the tree paused

## The save / go-to-bed button only appears while actively brewing in this scene.
const BREWERY_SCENE := "res://scenes/main.tscn"


func _ready() -> void:
	layer = 100   # Always on top of gameplay but below menus
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()

	# Button visibility is governed per-frame by _update_button_visibility():
	# only show while actively brewing in the brewery with no menu/minigame open.
	_update_button_visibility()

	# Update the clock every hour
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		tm.hour_changed.connect(_update_clock)


func _build_ui() -> void:
	# ── Bottom-center button ──
	var anchor := Control.new()
	anchor.anchor_left = 0.5
	anchor.anchor_right = 0.5
	anchor.anchor_top = 1.0
	anchor.anchor_bottom = 1.0
	anchor.grow_horizontal = Control.GROW_DIRECTION_BOTH
	anchor.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(anchor)

	var hbox := HBoxContainer.new()
	hbox.position = Vector2(-180, -60)
	hbox.add_theme_constant_override("separation", 12)
	anchor.add_child(hbox)

	# Clock label (shows current time)
	_clock_label = Label.new()
	_clock_label.add_theme_font_size_override("font_size", 14)
	_clock_label.add_theme_color_override("font_color", Color(0.85, 0.80, 0.60))
	_clock_label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.06))
	_clock_label.add_theme_constant_override("outline_size", 5)
	_clock_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(_clock_label)

	# The main button
	_btn = Button.new()
	_btn.text = "Save / Go to Bed"
	_btn.custom_minimum_size = Vector2(200, 42)
	_btn.add_theme_font_size_override("font_size", 15)
	_btn.pressed.connect(_on_bed_pressed)
	_btn.tooltip_text = "Save your game and sleep until morning"
	hbox.add_child(_btn)

	# ── Full-screen fade overlay (starts transparent) ──
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0, 0, 0, 0)
	_fade_rect.anchor_right = 1.0
	_fade_rect.anchor_bottom = 1.0
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade_rect)

	# Initial clock update
	_update_clock(0)


func _update_clock(_hour: int) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null or _clock_label == null:
		return

	# 12-hour format
	var h = tm.hour
	var ampm = "AM" if h < 12 else "PM"
	var display_h = h % 12
	if display_h == 0:
		display_h = 12
	var minute = int(fmod(tm.minute_of_day, 60.0))

	# Day/Night label from DayNightCycle if available
	var dnc = get_node_or_null("/root/DayNightCycle")
	var tod = ""
	if dnc and dnc.has_method("time_of_day_label"):
		tod = dnc.time_of_day_label() + " — "

	_clock_label.text = "%s%d:%02d %s  |  %s" % [tod, display_h, minute, ampm, tm.formatted_date()]


func _process(_delta: float) -> void:
	# Runs even while paused (PROCESS_MODE_ALWAYS), so it can hide the button when
	# a menu/minigame opens (those pause the tree).
	_update_button_visibility()
	if get_tree().paused or _sleeping:
		_busy_frame = Engine.get_process_frames()

	# The clock label hides whenever a menu or minigame is open (they pause the
	# tree) and during the sleep sequence — otherwise it floats over those screens.
	var show_clock: bool = not _sleeping and not get_tree().paused
	if _clock_label:
		_clock_label.visible = show_clock

	# Keep the clock updating smoothly every frame
	if show_clock:
		var tm = get_node_or_null("/root/TimeManager")
		if tm and _clock_label:
			var h = tm.hour
			var ampm = "AM" if h < 12 else "PM"
			var display_h = h % 12
			if display_h == 0:
				display_h = 12
			var minute = int(fmod(tm.minute_of_day, 60.0))
			var dnc = get_node_or_null("/root/DayNightCycle")
			var tod = ""
			if dnc and dnc.has_method("time_of_day_label"):
				tod = dnc.time_of_day_label() + " — "
			_clock_label.text = "%s%d:%02d %s  |  %s" % [tod, display_h, minute, ampm, tm.formatted_date()]


## Show the save / go-to-bed button only while actively brewing in the brewery,
## with no menu or minigame open.
func _update_button_visibility() -> void:
	if _btn == null:
		return
	_btn.visible = _should_show_button()

func _should_show_button() -> bool:
	# Hidden during the sleep sequence itself.
	if _sleeping:
		return false
	# Only during active brewing — excludes the main menu, the paused state, and
	# taproom-serving mode (those are separate GameManager states).
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return false
	# Only in the brewery scene — not outside/farm, sour warehouse, taproom, etc.
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path != BREWERY_SCENE:
		return false
	# Hidden whenever a menu or minigame is open — both pause the tree.
	if get_tree().paused:
		return false
	return true

# ── Pause menu (Start / Esc on foot) ─────────────────────────────────────────
# The controller's way to reach Save / Go to Bed (the button above is mouse-only)
# and to quit. On-foot 2D scenes only — the driving scenes have their own.

func _unhandled_input(event: InputEvent) -> void:
	if _pause_layer != null:
		if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
			_close_pause_menu()
			get_viewport().set_input_as_handled()
		return
	# on the road: the orbit camera around your car
	if event.is_action_pressed("photo_camera") and not get_tree().paused \
			and PhotoCamera3D.car_available(get_tree()):
		get_viewport().set_input_as_handled()
		PhotoCamera3D.open_car(get_tree())
		return
	if event.is_action_pressed("photo_camera") and _can_open_pause_menu():
		get_viewport().set_input_as_handled()
		_open_camera()
		return
	if not event.is_action_pressed("pause") or not _can_open_pause_menu():
		return
	get_viewport().set_input_as_handled()
	_open_pause_menu()

func _can_open_pause_menu() -> bool:
	# a menu that closed on this same press (Esc / B) mustn't reopen as pause
	if _sleeping or get_tree().paused or Engine.get_process_frames() - _busy_frame <= 1:
		return false
	if GameManager.current_state != GameManager.GameState.PLAYING \
			and GameManager.current_state != GameManager.GameState.TAPROOM:
		return false
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path.ends_with("title_screen.tscn"):
		return false
	return get_viewport().get_camera_3d() == null

func _open_pause_menu() -> void:
	var can_save: bool = _should_show_button()   # checked before we pause the tree
	_pause_layer = CanvasLayer.new()
	_pause_layer.layer = 115
	_pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause_layer)
	MenuStack.push()

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.04, 0.75)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_layer.add_child(bg)

	var columns := HBoxContainer.new()   # the buttons, then the controls for this place
	columns.add_theme_constant_override("separation", 40)
	columns.set_anchors_preset(Control.PRESET_CENTER)
	columns.grow_horizontal = Control.GROW_DIRECTION_BOTH
	columns.grow_vertical = Control.GROW_DIRECTION_BOTH
	_pause_layer.add_child(columns)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	columns.add_child(box)
	var controls := ControlsPanel.new()
	controls.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	columns.add_child(controls)

	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 28)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var resume := _pause_button("Resume", box)
	resume.pressed.connect(_close_pause_menu)
	var settings_btn := _pause_button("Settings", box)
	settings_btn.pressed.connect(_open_settings_from_pause)
	var cam_btn := _pause_button("📷  Camera  (K)", box)
	cam_btn.pressed.connect(func():
		_close_pause_menu()
		_open_camera())
	var save := _pause_button("Save / Go to Bed" if can_save else "Save / Go to Bed  (in the brewery)", box)
	save.disabled = not can_save
	save.pressed.connect(func():
		_close_pause_menu()
		_on_bed_pressed())
	var quit := _pause_button("Save & Quit to Title" if can_save else "Save & Quit  (in the brewery)", box)
	quit.disabled = not can_save
	quit.pressed.connect(func():
		_close_pause_menu()
		GameManager.quit_to_menu())

	var hint := Label.new()
	hint.text = "Start / Esc / B to resume"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	resume.call_deferred("grab_focus")

func _pause_button(text: String, parent: Control) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 46)
	b.add_theme_font_size_override("font_size", 16)
	parent.add_child(b)
	return b

func _open_settings_from_pause() -> void:
	var menu = load("res://scripts/ui/settings_menu.gd").new()
	menu.name = "SettingsMenu"
	add_child(menu)


func _close_pause_menu() -> void:
	if _pause_layer == null:
		return
	_pause_layer.queue_free()
	_pause_layer = null
	MenuStack.pop()

func _on_bed_pressed() -> void:
	if _sleeping:
		return
	# Run through warnings in priority order. Each warning can dismiss to sleep
	# or go back. If no warnings, sleep immediately.
	_check_warnings_and_sleep()

## Chain warnings in order: 1) Mash tun  2) Dry hop  3) Cool tank
## Shows one at a time. If dismissed, checks the next. If none left, sleeps.
func _check_warnings_and_sleep() -> void:
	# 1) Mash tun — grain out pending
	var bm = _get_brewhouse_manager()
	if bm and bm.grain_out_pending:
		_show_grain_out_warning()
		return

	# 2-3) Tank warnings — collect all, show first one
	var warnings: Array = _collect_tank_warnings()
	if not warnings.is_empty():
		_show_tank_warning(warnings[0], warnings.slice(1))
		return

	# No warnings — sleep
	_start_sleep()

## Collect tank warnings in order: dry hop first, then cool tank.
func _collect_tank_warnings() -> Array:
	var warnings: Array = []
	var all_fmts: Array = get_tree().get_nodes_in_group("fermentor_tanks")
	for tank in all_fmts:
		if not tank or not tank.has_method("get_display_name"):
			continue
		var bd: Dictionary = tank.batch_data if "batch_data" in tank else {}
		if bd.is_empty():
			continue
		var tank_name: String = tank.get_display_name()

		# Dry hop warning: yeast harvested, recipe calls for dry hops, none added
		if tank.yeast_already_harvested and tank.dry_hop_oz <= 0.0:
			var recipe_dry_hops: Array = bd.get("dry_hops", [])
			if not recipe_dry_hops.is_empty():
				warnings.append({
					"title": "Forgot to Dry Hop!",
					"message": "%s — recipe calls for %s but no dry hops have been added." % [tank_name, ", ".join(recipe_dry_hops)],
					"sub": "Dry hop before the beer gets too cold for good flavor extraction!",
					"title_color": Color(0.95, 0.7, 0.2),
					"sub_color": Color(0.95, 0.85, 0.3),
				})

		# Cool tank warning: yeast harvested but still in COLD_CRASH (not moved to cold mature)
		if tank.state == FermentorTank.FermentorState.COLD_CRASH and tank.yeast_already_harvested:
			warnings.append({
				"title": "Tank Not Cold Crashing!",
				"message": "%s — yeast harvested but tank is still in Yeast Cool. Start Cold Crash to begin maturation." % tank_name,
				"sub": "(Beer won't be ready until it finishes cold maturation.)",
				"title_color": Color(0.4, 0.75, 1.0),
				"sub_color": Color(0.6, 0.8, 1.0),
			})

		# Autolysis warning: day 3+ of cooling, yeast not harvested
		if tank.state == FermentorTank.FermentorState.COLD_CRASH and not tank.yeast_already_harvested and tank.cold_crash_days >= 3:
			warnings.append({
				"title": "Yeast Autolysis Risk!",
				"message": "%s — yeast has been sitting for %d days. Acetaldehyde is rising!" % [tank_name, tank.cold_crash_days],
				"sub": "(Harvest the yeast or start cold crash soon!)",
				"title_color": Color(0.95, 0.4, 0.3),
				"sub_color": Color(1.0, 0.7, 0.3),
			})

	return warnings

## Show a single tank warning in the same style as the grain out warning.
## remaining_warnings is passed so "Sleep Anyway" can chain to next warning.
func _show_tank_warning(warning: Dictionary, remaining: Array) -> void:
	var warning_layer := CanvasLayer.new()
	warning_layer.name = "TankBedWarning"
	warning_layer.layer = 110
	warning_layer.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	warning_layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 200)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -210
	panel.offset_top = -100
	panel.offset_right = 210
	panel.offset_bottom = 100
	warning_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = warning["title"]
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", warning.get("title_color", Color(1.0, 0.3, 0.2)))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var msg := Label.new()
	msg.text = warning["message"]
	msg.add_theme_font_size_override("font_size", 14)
	msg.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(msg)

	var sub_msg := Label.new()
	sub_msg.text = warning.get("sub", "")
	sub_msg.add_theme_font_size_override("font_size", 12)
	sub_msg.add_theme_color_override("font_color", warning.get("sub_color", Color(1.0, 0.7, 0.3)))
	sub_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub_msg)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	vbox.add_child(btn_row)

	var no_btn := Button.new()
	no_btn.text = "Go Back"
	no_btn.custom_minimum_size = Vector2(160, 44)
	no_btn.pressed.connect(func():
		warning_layer.queue_free()
	)
	btn_row.add_child(no_btn)

	var yes_btn := Button.new()
	yes_btn.text = "Sleep Anyway"
	yes_btn.custom_minimum_size = Vector2(160, 44)
	var remaining_ref = remaining
	yes_btn.pressed.connect(func():
		warning_layer.queue_free()
		if not remaining_ref.is_empty():
			_show_tank_warning(remaining_ref[0], remaining_ref.slice(1))
		else:
			_start_sleep()
	)
	btn_row.add_child(yes_btn)

	add_child(warning_layer)

## Show a warning dialog if the player tries to sleep with grain still in the mash tun.
func _show_grain_out_warning() -> void:
	var warning_layer := CanvasLayer.new()
	warning_layer.name = "GrainOutBedWarning"
	warning_layer.layer = 110
	warning_layer.process_mode = Node.PROCESS_MODE_ALWAYS

	# Dim background
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	warning_layer.add_child(bg)

	# Panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 200)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -210
	panel.offset_top = -100
	panel.offset_right = 210
	panel.offset_bottom = 100
	warning_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	# Warning title
	var title := Label.new()
	title.text = "Mash Tun Still Full!"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(1.0, 0.3, 0.2))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Warning message
	var msg := Label.new()
	msg.text = "You still need to grain out. Are you sure you want to go to bed?"
	msg.add_theme_font_size_override("font_size", 14)
	msg.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(msg)

	# Sub-warning about consequences
	var sub_msg := Label.new()
	sub_msg.text = "(Grain left overnight will be harder to remove tomorrow!)"
	sub_msg.add_theme_font_size_override("font_size", 12)
	sub_msg.add_theme_color_override("font_color", Color(1.0, 0.7, 0.3))
	sub_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub_msg)

	# Buttons
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	vbox.add_child(btn_row)

	var no_btn := Button.new()
	no_btn.text = "No, I'll Grain Out"
	no_btn.custom_minimum_size = Vector2(160, 44)
	no_btn.pressed.connect(func():
		warning_layer.queue_free()
	)
	btn_row.add_child(no_btn)

	var yes_btn := Button.new()
	yes_btn.text = "Yes, Go to Bed"
	yes_btn.custom_minimum_size = Vector2(160, 44)
	yes_btn.pressed.connect(func():
		warning_layer.queue_free()
		# Chain to next warning check (dry hop, cool tank) before sleeping
		var next_warnings: Array = _collect_tank_warnings()
		if not next_warnings.is_empty():
			_show_tank_warning(next_warnings[0], next_warnings.slice(1))
		else:
			_start_sleep()
	)
	btn_row.add_child(yes_btn)

	add_child(warning_layer)


## Build and show the end-of-day report, awaiting the player's "Sleep" click.
## Runs BEFORE the day advances so EconomyManager still holds today's totals.
func _show_day_report() -> void:
	var em = get_node_or_null("/root/EconomyManager")
	var tm = get_node_or_null("/root/TimeManager")
	var report := {
		"day":        (tm.day if tm else 0),
		"pints_sold": (em.daily_pints_sold if em else 0),
		"revenue":    (em.get_daily_revenue() if em and em.has_method("get_daily_revenue") else 0.0),
		"expenses":   (em.get_daily_expenses() if em and em.has_method("get_daily_expenses") else 0.0),
		"rent":       (em.daily_rent if em else 0.0),
		"money_now":  (em.money if em else 0.0),
		"feedback":   [],
	}
	# Beer wasted at the taps today (read BEFORE EconomyManager.tick_day resets it).
	if em and em.has_method("daily_waste_oz") and float(em.daily_waste_oz()) > 0.0:
		report["pour_waste"] = {
			"spill_beer_oz": float(em.daily_spill_beer_oz),
			"spill_foam_oz": float(em.daily_spill_foam_oz),
			"dumped_oz":     float(em.daily_dumped_oz),
		}
	var rep = get_node_or_null("/root/TaproomReputation")
	var brep = get_node_or_null("/root/BreweryReputation")
	if rep:
		# SocialFeed reads tonight's serves before the review rollup clears them.
		var sfeed0 = get_node_or_null("/root/SocialFeed")
		if sfeed0 and sfeed0.has_method("capture_taproom"):
			sfeed0.capture_taproom(rep)
		# avg_satisfaction() is -1 when no pints were served today (e.g. a pure
		# brewing day with the taproom closed). Reputation only moves on days the
		# taproom actually served customers — otherwise rep would bleed away on
		# every brew-only day. Read all numbers BEFORE generate_day_feedback() resets.
		var avg_sat: float = rep.avg_satisfaction() if rep.has_method("avg_satisfaction") else -1.0
		if avg_sat >= 0.0:
			var taproom_rating: float = rep.compute_daily_rating()
			var family_scores: Dictionary = rep.compute_family_scores()
			report["taproom_rating"] = taproom_rating
			report["serves"] = rep.daily_serve_summary()

			var rep_report: Dictionary = {}
			if brep and brep.has_method("apply_day"):
				rep_report = brep.apply_day(avg_sat, taproom_rating, family_scores)
				report["reputation"] = rep_report

			var feedback: Array = rep.generate_day_feedback()
			if rep.has_method("social_posts"):
				feedback.append_array(rep.social_posts(rep_report, family_scores))
			report["feedback"] = feedback
		else:
			# No serves — still surface any feedback (e.g. walkouts), no rep change.
			report["feedback"] = rep.generate_day_feedback() if rep.has_method("generate_day_feedback") else []

	# CUPs: resolve any award show landing today (medals + Grand Winner). Runs
	# before flagships so CUP reputation/prestige feeds flagship slots & assignment.
	var ct = get_node_or_null("/root/CupTracker")
	if ct and ct.has_method("process_day"):
		var cres: Dictionary = ct.process_day()
		if not cres.is_empty():
			report["cups"] = cres

	# Shop deliveries were paid at each drop-off (DeliveryRoutes → EconomyManager.add_wholesale);
	# take today's total BEFORE the flagship wholesale is added so the report can show both.
	if em and em.has_method("get_daily_wholesale"):
		var paid := float(em.get_daily_wholesale())
		if paid > 0.0:
			report["deliveries_paid"] = paid
			var dr_today = get_node_or_null("/root/DeliveryRoutes")
			if dr_today:
				var d_cases := 0
				var d_kegs := 0
				for s in dr_today.todays_stops():
					if s["status"] == "delivered":
						d_cases += int(s.get("delivered_cases", 0))
						var ks: Dictionary = dr_today.keg_split(float(s.get("delivered_bbl", 0.0)))
						d_kegs += int(ks["half"]) + int(ks["sixtel"])
				report["deliveries_count"] = [d_cases, d_kegs]
	# Flagships: runs EVERY night (wholesale income is independent of the taproom).
	# Reputation is applied above first, so slot counts see today's updated standing.
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and ft.has_method("process_day"):
		var fres: Dictionary = ft.process_day()
		report["flagships"] = fres
		var w := float(fres.get("wholesale", 0.0))
		if em and em.has_method("add_wholesale") and w > 0.0:
			em.add_wholesale(w)
			report["wholesale"] = w
		var fi := float(fres.get("fest_income", 0.0))
		if em and em.has_method("add_event_income") and fi > 0.0:
			em.add_event_income(fi)
			report["fest_income"] = fi
		if em:
			report["money_now"] = em.money   # refresh to include income just paid

	# Social media: bleed hype toward zero and resolve any promises now due (did
	# the beer you hyped actually get made?). Kept/broken lines join the
	# "Word on the street" feedback section.
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm and sm.has_method("process_day"):
		var sres: Dictionary = sm.process_day()
		report["social"] = sres
		var sfb: Array = sres.get("feedback", [])
		if not sfb.is_empty():
			var existing: Array = report.get("feedback", [])
			existing.append_array(sfb)
			report["feedback"] = existing
		# SocialFeed: the living feed — rival posts, fans, nitpickers, named visits.
		var sfeed = get_node_or_null("/root/SocialFeed")
		if sfeed and sfeed.has_method("process_day"):
			var ffb: Array = sfeed.process_day(sres).get("feedback", [])
			if not ffb.is_empty():
				var ex2: Array = report.get("feedback", [])
				ex2.append_array(ffb)
				report["feedback"] = ex2

	# Delivery manifest (self-distribution): Monday / Wednesday nights post the next
	# day's run, Thursday rolls leftovers to Friday, Friday marks misses.
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr and dr.has_method("process_day"):
		var dres2: Dictionary = dr.process_day()
		if not dres2.get("notes", []).is_empty():
			report["deliveries"] = dres2["notes"]

	# Venue accounts: Sunday night the weekend sells off what each venue was
	# DELIVERED; strikes / taps are settled. (Venues were paid at each drop-off.)
	var va = get_node_or_null("/root/VenueAccounts")
	if va and va.has_method("process_day"):
		var vres: Dictionary = va.process_day()
		if vres.has("week"):
			report["accounts_week"] = vres["week"]

	# SKU lineup: slot 1 follows an earned flagship; Sunday scores the week (fill rate,
	# freshness, reputation) and can earn or lose a packaged-beer slot.
	var sku = get_node_or_null("/root/SkuLineup")
	if sku and sku.has_method("process_day"):
		var sres2: Dictionary = sku.process_day()
		if not sres2.get("notes", []).is_empty():
			report["sku"] = sres2["notes"]

	# New breweries open one by one (often founded by one of YOUR workers).
	var bop = get_node_or_null("/root/BreweryOpenings")
	if bop and bop.has_method("process_day"):
		var bres: Dictionary = bop.process_day()
		if not bres.get("notes", []).is_empty():
			report["openings"] = bres["notes"]

	# Sales: Sunday night closes the weekly sell cycle and builds the sales report
	# (what sold, where, and WHY — see LB_Sales_Demand_Spec.md §8).
	var sd = get_node_or_null("/root/SalesDemand")
	if sd and sd.has_method("process_day"):
		var dres: Dictionary = sd.process_day()
		if dres.has("week"):
			report["sales_week"] = dres["week"]

	var screen := DayReportScreen.new()
	get_tree().root.add_child(screen)
	screen.show_report(report)
	var cup_res: Dictionary = report.get("cups", {})
	if AwardWinScreen.celebrate(screen, str(cup_res.get("cup", "")) if bool(cup_res.get("grand", false)) else "") == null:
		_show_lost_prize(screen, cup_res)
	await screen.closed

## You entered but didn't win: see the prize anyway (unless you watched the awards today).
func _show_lost_prize(screen: Node, cup_res: Dictionary) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	var fd = get_node_or_null("/root/FestDay")
	var fest = CupsFestsDatabase.fest_on(int(tm.month), int(tm.day)) if tm else null
	if fest != null and fd != null:
		if not fd.result_for(fest.event_name, int(tm.year)).is_empty() and fd.shown_key != "%s|%d" % [fest.event_name, int(tm.year)]:
			AwardWinScreen.show_fest(screen, fest.event_name)
	else:
		AwardWinScreen.show_cup(screen, cup_res)

func _start_sleep() -> void:
	_sleeping = true
	_btn.disabled = true

	# 0. End-of-day report (BEFORE the day advances, so the day's numbers are
	#    still in EconomyManager). Player reviews it and clicks Sleep to continue.
	await _show_day_report()

	# 1. Fade to black
	var fade_in := create_tween()
	fade_in.tween_property(_fade_rect, "color", Color(0, 0, 0, 1), 0.8)
	await fade_in.finished

	# 2. Tick brewhouse day (increments grain_out_days_waiting if pending)
	#    NOTE: the save deliberately happens LATER, after the day fully advances,
	#    so the new morning's state (fermentation, crops, weather) is persisted.
	var bm = _get_brewhouse_manager()
	if bm:
		# Refresh tank lists so dynamically created/loaded tanks get sleep ticks
		bm.refresh_tank_lists()
		bm.tick_day()

	# 3. Advance to next day at 6 AM
	#    IMPORTANT: Fast-forward fermentation for all skipped hours.
	#    Without this, sleeping would skip ~10+ hours of fermentation each night,
	#    causing ABV to climb far too slowly.
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		# Calculate how many hours we're skipping (current hour → midnight + midnight → 6 AM)
		# Always a full night: the calendar below always advances one day, so
		# bed at 6 AM skips 24 h and bed at 2 AM skips 28 h. (Wrapping this past
		# 24 used to give 0 h at 6 AM, so tanks fell a day behind the calendar.)
		var hours_to_skip: int = (24 - tm.hour) + 6  # hours remaining today + 6 AM tomorrow

		# Fast-forward all active fermentors and bright tanks for each skipped hour.
		# Scan the scene tree DIRECTLY — don't rely on cached lists which can be stale.
		var all_fmts: Array = get_tree().get_nodes_in_group("fermentor_tanks")
		var all_bbts: Array = get_tree().get_nodes_in_group("bright_tanks")
		print("[EndDayHud] Sleep fast-forward: %d hours, %d FMTs, %d BBTs" % [
			hours_to_skip, all_fmts.size(), all_bbts.size()])
		for h in range(hours_to_skip):
			for tank in all_fmts:
				if tank and tank.has_method("_on_hour_changed"):
					if tank.state in [1, 2, 3, 4]:  # FERMENTING, D_REST, COLD_CRASH, CONDITIONING
						tank._on_hour_changed(-1)  # -1 = bulk catch-up tick
			for bt in all_bbts:
				if bt and bt.has_method("_on_hour_changed"):
					bt._on_hour_changed(-1)

		# Stop the timer, advance the day, reset to 6 AM
		tm._running = false
		tm._advance_day()
		tm.hour = 6
		tm._day_timer = (6.0 / 24.0) * tm.REAL_SECONDS_PER_DAY
		tm._prev_hour = 6
		tm._running = true
		tm.hour_changed.emit(6)

		# Advance daily systems that live in OTHER scenes (so they progress even
		# though their scene isn't loaded). These autoloads listen for
		# TimeManager.day_changed, which the sleep path doesn't emit — drive them
		# directly. Weather rolls first so crop growth sees today's rain.
		_advance_offscene_day_systems(tm)

	# Save AFTER the day has fully advanced, so the new morning's state
	# (fermentation progress, grown crops, new weather) is what gets written.
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("save_game"):
		ss.save_game()

	# Brief pause while "asleep"
	await get_tree().create_timer(1.0).timeout

	# 4. Fade back in
	var fade_out := create_tween()
	fade_out.tween_property(_fade_rect, "color", Color(0, 0, 0, 0), 1.0)
	await fade_out.finished

	# 5. Show a toast
	_show_morning_toast()

	_sleeping = false
	_btn.disabled = false


## Drive the daily tick for systems whose scenes aren't loaded while you sleep in
## the brewery. They're autoloads, so calling their day handlers advances them
## regardless of the current scene. Weather first, then crops (growth reads the
## day's rain). Add more off-scene daily systems here as they're built.
func _advance_offscene_day_systems(tm) -> void:
	var weather = get_node_or_null("/root/WeatherManager")
	if weather and weather.has_method("_on_day_changed"):
		weather._on_day_changed(tm.day, tm.month, tm.year)
	var farm = get_node_or_null("/root/FarmState")
	if farm and farm.has_method("_on_day_changed"):
		farm._on_day_changed(tm.day, tm.month, tm.year)
	# Floor messes: age them (harder to clean, closer to infecting a nearby FV) and
	# run the daily blow-off + infection pass. The day_changed signal is dead on the
	# sleep path, so drive it here directly — messes stay AND get counted on sleep.
	var messmgr = get_node_or_null("/root/MessManager")
	if messmgr and messmgr.has_method("_on_day_changed"):
		messmgr._on_day_changed(tm.day, tm.month, tm.year)
	# Hop nursery: seedlings mature on the calendar; announce any that came due.
	var nursery = get_node_or_null("/root/NurseryState")
	if nursery and nursery.has_method("_on_day_changed"):
		nursery._on_day_changed(tm.day, tm.month, tm.year)
	# Watershed: run rain/flow/evaporation for the day (after weather so it sees rain).
	var watershed = get_node_or_null("/root/WatershedManager")
	if watershed and watershed.has_method("_on_day_changed"):
		watershed._on_day_changed(tm.day, tm.month, tm.year)
	# Malt house: finish any overnight malting batch (calendar-based).
	var malt = get_node_or_null("/root/MaltHouseState")
	if malt and malt.has_method("_on_day_changed"):
		malt._on_day_changed(tm.day, tm.month, tm.year)
	# Malting automation: auto-collect a finished batch and start the next
	# one off the priority list (see MaltingAutomation._try_auto_malt()).
	var malting_auto = get_node_or_null("/root/MaltingAutomation")
	if malting_auto and malting_auto.has_method("_on_day_changed"):
		malting_auto._on_day_changed(tm.day, tm.month, tm.year)
	# Flaking line: same calendar roll for the gelatinization/flaking batch.
	var flaking = get_node_or_null("/root/FlakingState")
	if flaking and flaking.has_method("_on_day_changed"):
		flaking._on_day_changed(tm.day, tm.month, tm.year)
	# Flaking automation: auto-collect a finished batch and start the next
	# one off the priority list (see FlakingAutomation._try_auto_flake()).
	var flaking_auto = get_node_or_null("/root/FlakingAutomation")
	if flaking_auto and flaking_auto.has_method("_on_day_changed"):
		flaking_auto._on_day_changed(tm.day, tm.month, tm.year)
	# Pelletizer: same calendar-based day roll for hop processing.
	var pelletizer = get_node_or_null("/root/PelletizerState")
	if pelletizer and pelletizer.has_method("_on_day_changed"):
		pelletizer._on_day_changed(tm.day, tm.month, tm.year)
	# Pelletizing automation: auto-collect a finished batch and kiln the next
	# one off the priority list (see PelletizingAutomation._try_auto_pelletize()).
	var pelletizing_auto = get_node_or_null("/root/PelletizingAutomation")
	if pelletizing_auto and pelletizing_auto.has_method("_on_day_changed"):
		pelletizing_auto._on_day_changed(tm.day, tm.month, tm.year)
	# Pellet press: whole cones → pellets.
	var press = get_node_or_null("/root/PelletPressState")
	if press and press.has_method("_on_day_changed"):
		press._on_day_changed(tm.day, tm.month, tm.year)
	# Hop extract automation: top off the CO2 tank and run one extraction off
	# the priority list (see HopExtractAutomation._try_auto_extract()).
	var extract_auto = get_node_or_null("/root/HopExtractAutomation")
	if extract_auto and extract_auto.has_method("_on_day_changed"):
		extract_auto._on_day_changed(tm.day, tm.month, tm.year)
	# Yeast propagation: climb the active culture one rung + age banked slants.
	var yeast_prop = get_node_or_null("/root/YeastPropagation")
	if yeast_prop and yeast_prop.has_method("_on_day_changed"):
		yeast_prop._on_day_changed(tm.day, tm.month, tm.year)
	# Moonshine: a quiet night with the still cold lets suspicion settle.
	var moon = get_node_or_null("/root/MoonshineState")
	if moon and moon.has_method("_on_day_changed"):
		moon._on_day_changed(tm.day, tm.month, tm.year)
	# The legal distillery: the permit comes through, the builders finish.
	var dist = get_node_or_null("/root/DistilleryState")
	if dist and dist.has_method("_on_day_changed"):
		dist._on_day_changed(tm.day, tm.month, tm.year)
	# Cave cellar: a chimney cap near a trail gets noticed (CaveCellarState).
	var cellar = get_node_or_null("/root/CaveCellarState")
	if cellar and cellar.has_method("_on_day_changed"):
		cellar._on_day_changed(tm.day, tm.month, tm.year)
	# Carried fruit spoils fast; the pantry keeps a month (CarryState, PantryState).
	for fresh_path in ["/root/CarryState", "/root/PantryState"]:
		var fresh = get_node_or_null(fresh_path)
		if fresh and fresh.has_method("_on_day_changed"):
			fresh._on_day_changed(tm.day, tm.month, tm.year)
	# Trails: hikers visit the off-grid fridges, the ranger walks his beat (TrailState).
	var trails = get_node_or_null("/root/TrailState")
	if trails and trails.has_method("_on_day_changed"):
		trails._on_day_changed(tm.day, tm.month, tm.year)
	# Tap lines: bartenders who can clean lines do it overnight (TapLineState).
	var taplines = get_node_or_null("/root/TapLineState")
	if taplines and taplines.has_method("_on_day_changed"):
		taplines._on_day_changed(tm.day, tm.month, tm.year)
	# Forest: canopy regrowth (stumps track their own regrow day internally).
	var forest = get_node_or_null("/root/ForestState")
	if forest and forest.has_method("_on_day_changed"):
		forest._on_day_changed(tm.day, tm.month, tm.year)
	# Living forest step 3: storms, the beaver (ForestLife).
	var flife = get_node_or_null("/root/ForestLife")
	if flife and flife.has_method("_on_day_changed"):
		flife._on_day_changed(tm.day, tm.month, tm.year)
	# Staff brew day: checked on the NEW day so a planned BREW day is brewed
	# that morning (see BrewhouseManager._try_auto_brew()).
	var bm_auto = _get_brewhouse_manager()
	if bm_auto and bm_auto.has_method("_try_auto_brew"):
		bm_auto._try_auto_brew()
	# Cave: off-screen mining day (see CaveState._try_auto_mine()).
	var cave = get_node_or_null("/root/CaveState")
	if cave and cave.has_method("_on_day_changed"):
		cave._on_day_changed(tm.day, tm.month, tm.year)
	# Workshop: auto-collect any finished batch, and start a new one on a
	# CRAFT-focus day (see CraftingAutomation._try_auto_craft()).
	var crafting_auto = get_node_or_null("/root/CraftingAutomation")
	if crafting_auto and crafting_auto.has_method("_on_day_changed"):
		crafting_auto._on_day_changed(tm.day, tm.month, tm.year)
	# Charring pit: same calendar-based day roll as the malt house / pelletizer.
	var charpit = get_node_or_null("/root/CharringPitState")
	if charpit and charpit.has_method("_on_day_changed"):
		charpit._on_day_changed(tm.day, tm.month, tm.year)
	# Charring automation: auto-collect a finished load and burn the next one
	# if stock is under the target (see CharringAutomation._try_auto_char()).
	var charring_auto = get_node_or_null("/root/CharringAutomation")
	if charring_auto and charring_auto.has_method("_on_day_changed"):
		charring_auto._on_day_changed(tm.day, tm.month, tm.year)
	# Cave airline: decrement blower battery, auto-shut-off when it runs dry.
	var airline = get_node_or_null("/root/CaveAirline")
	if airline and airline.has_method("_on_day_changed"):
		airline._on_day_changed(tm.day, tm.month, tm.year)
	# Hop spoilage — wet cones (7 days) and dried hops past shelf life are discarded.
	var ingr = get_node_or_null("/root/IngredientInventory")
	if ingr and ingr.has_method("spoil_hops"):
		var spoiled: Array = ingr.spoil_hops()
		if not spoiled.is_empty():
			var names: Array = []
			for sp in spoiled:
				names.append("%s (%d oz)" % [sp["name"], int(round(float(sp["oz"])))])
			var gm2 = get_node_or_null("/root/GameManager")
			if gm2 and gm2.has_method("show_toast"):
				gm2.show_toast("Hops spoiled: %s" % ", ".join(names), 4.0)
	# Morning "ready to collect / package" pop-up — anything that finished overnight.
	_notify_ready_batches(malt, pelletizer, press, flaking)
	# Messes: age existing messes, spawn fermentor blow-off, run infection pass.
	# Fermentor states were already advanced by bm.tick_day() above, so this sees
	# today's post-tick FERMENTING/D_REST states.
	var mess_mgr = get_node_or_null("/root/MessManager")
	if mess_mgr and mess_mgr.has_method("_on_day_changed"):
		mess_mgr._on_day_changed(tm.day, tm.month, tm.year)
	# Packaged beer ages a day: kegs (days_in_keg → serve freshness, plus the
	# warm-night penalty when left out of the cooler) and pallets of finished
	# cases (days_since_packaged → freshness score). Both connect to the dead
	# day_changed signal, so drive them here like everything else.
	for keg in get_tree().get_nodes_in_group("beer_kegs"):
		if is_instance_valid(keg) and keg.has_method("_on_day_changed"):
			keg._on_day_changed(tm.day, tm.month, tm.year)
	for pallet in get_tree().get_nodes_in_group("pallets"):
		if is_instance_valid(pallet) and pallet.has_method("_on_day_changed"):
			pallet._on_day_changed(tm.day, tm.month, tm.year)
	# Vessel moves: clear yesterday's "moved today" locks so moved tanks / lines
	# can be filled and run again.
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm and vmm.has_method("_on_new_day"):
		vmm._on_new_day(tm.day, tm.month, tm.year)
	# Taproom events: settle yesterday's presell, drop past bookings, maybe offer one.
	var tev = get_node_or_null("/root/TaproomEventsState")
	if tev and tev.has_method("_on_day_changed"):
		tev._on_day_changed()
	# Equipment auctions: new listings on the first night of each month.
	var auctions = get_node_or_null("/root/AuctionsState")
	if auctions and auctions.has_method("_on_day_changed"):
		auctions._on_day_changed(tm.day, tm.month, tm.year)
	# Brew Town USA: Summer slate reveal / Winter competition day.
	var btusa = get_node_or_null("/root/BrewTownUSA")
	if btusa and btusa.has_method("_on_day_tick"):
		btusa._on_day_tick(tm.day, tm.month, tm.year)
	# GameManager's daily pass: rent + reset the day's economy totals (the day
	# report already read them), staff wages/growth, hiring pools, brewer favors,
	# the weekly overhead bill. (BrewhouseManager was ticked above, not there.)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("_on_new_day"):
		gm._on_new_day(tm.day, tm.month, tm.year)

## Toast the player when a malt / hop batch finished overnight and is waiting to be
## collected — otherwise the only cue is an in-scene banner they can't see from the
## brewery. Lists each finished batch and where to grab it.
func _notify_ready_batches(malt, pelletizer, press, flaking = null) -> void:
	var ready: Array = []
	if malt and malt.is_ready():
		ready.append("%s malt — Malt House" % String(malt.batch.get("malt_display", "malt")))
	if flaking and flaking.is_ready():
		ready.append("%s — Malt House (flaking)" % String(flaking.batch.get("flake_display", "flakes")))
	if pelletizer and pelletizer.is_ready():
		var f: String = String(pelletizer.batch.get("form", "whole_cone"))
		# Pellet batches dry at the Kiln but are collected at the Press.
		var pf: String = "pellets" if f == "pellet" else "whole cones"
		var loc: String = "Pellet Press" if f == "pellet" else "Kiln"
		ready.append("%s %s — %s" % [String(pelletizer.batch.get("hop_display", "hops")), pf, loc])
	if press and press.is_ready():
		ready.append("%s pellets — Pellet Press" % String(press.batch.get("hop_display", "hops")))
	var wood = get_node_or_null("/root/WoodworkingState")
	if wood and wood.is_ready():
		ready.append("%s — Woodworking Bench" % String(wood.batch.get("display", "parts")))
	var metal = get_node_or_null("/root/MetalShopState")
	if metal and metal.is_ready():
		ready.append("%s — Metal Shop" % String(metal.batch.get("display", "parts")))
	var glass_prep = get_node_or_null("/root/GlassStationState")
	if glass_prep and glass_prep.is_ready():
		ready.append("%s — Glass Blowing Station" % String(glass_prep.batch.get("display", "glass")))
	var glass_auto = get_node_or_null("/root/GlassAutoShapeState")
	if glass_auto and glass_auto.is_ready():
		ready.append("%s — Glass Blowing Station (auto)" % String(glass_auto.batch.get("display", "glass")))
	var yprop = get_node_or_null("/root/YeastPropagation")
	if yprop and yprop.is_busy() and yprop.at_target():
		ready.append("%s culture — QA Lab (withdraw)" % String(yprop.culture.get("strain", "yeast")))
	if ready.is_empty():
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("✓ Ready to collect: %s" % ", ".join(ready), 6.0)

func _show_morning_toast() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	var date_str = tm.formatted_date() if tm else "a new day"

	var toast := Label.new()
	toast.text = "Good morning! — %s" % date_str
	toast.add_theme_font_size_override("font_size", 22)
	toast.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7))
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.anchor_left = 0.5
	toast.anchor_right = 0.5
	toast.anchor_top = 0.3
	toast.offset_left = -200
	toast.offset_right = 200
	add_child(toast)

	await get_tree().create_timer(3.0).timeout
	if is_instance_valid(toast):
		toast.queue_free()

	# First morning of a new week → open the planner so the player can draft
	# it with this week's forecast and obligations in front of them. The sleep
	# path doesn't emit day_changed, so drive the check by hand.
	var wp = get_node_or_null("/root/WeeklyPlan")
	if wp and wp.has_method("prompt_pending") and wp.prompt_pending():
		_open_weekly_planner()

	# Fest / Cup morning: wake-up on the event day offers Go to Fest.
	var fest_am = get_node_or_null("/root/FestMorning")
	if fest_am and fest_am.has_method("prompt_if_needed"):
		fest_am.prompt_if_needed()

	# Today's orders are in the inbox: deliver, hire a driver or wait? (after any menu above)
	while MenuStack.is_open():
		await get_tree().process_frame
	DeliveryMail.morning(get_tree().root)


func _open_weekly_planner() -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return
	var planner = load("res://scenes/planner_screen.tscn").instantiate()
	scene.add_child(planner)


func _get_brewhouse_manager() -> Node:
	var nodes = get_tree().get_nodes_in_group("brewhouse_manager")
	if nodes.is_empty():
		return null
	return nodes[0]


## The player's camera — photos of the brewery / farm / malt house for posts.
func _open_camera() -> void:
	_busy_frame = Engine.get_process_frames()
	var cam := PhotoCamera.open(get_tree())
	cam.closed.connect(func(): _busy_frame = Engine.get_process_frames())
