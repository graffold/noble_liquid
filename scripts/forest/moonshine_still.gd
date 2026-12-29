# moonshine_still.gd — the hidden still in the forest (Area2D, spawned by
# forest_scene_controller.gd at MoonshineState.STILL_POS).
#
# Walk up + E → the Still menu:
#   • suspicion meter (0–100) + what moved it lately
#   • the fermenter: empty → "Mash in…" (mash bill picker → mash minigame),
#     fermenting → days left, ready → "Run the still" (cuts minigame, 1 charred wood)
#   • a test run: a tenth of the bill in the little still, for the notebook (StillNotebook)
#   • jars on hand by star
extends Area2D

## Mash bill being built: { ingredient key: lbs } (keys from Moonshine.INGREDIENTS)
var _bill: Dictionary = {}
## Mash recipe: "all_grain" (off-books grain only) or "mixed".
var _recipe: String = "mixed"
## Gallons of water for the mash (-1 = the notebook's suggestion until you change it)
var _water: float = -1.0
## "Run as" choice for a ready wash: "natural" (what the bill makes), "vodka" or "gin".
var _mode: String = "natural"
var _menu: CanvasLayer = null
var _body: VBoxContainer = null
var _msg: Label = null

func _ms():
	return get_node_or_null("/root/MoonshineState")

func _group() -> String:
	return "moonshine_still"

func _title() -> String:
	return "The Still"

func _ready() -> void:
	add_to_group(_group())
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(110, 90)
	col.shape = sh
	add_child(col)
	body_entered.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var ms0 = _ms()
			if ms0 and ms0.has_method("find_still") and ms0.find_still():
				var gm = get_node_or_null("/root/GameManager")
				if gm:
					gm.show_toast("An old copper still, half buried in leaves. So the stories were true.", 4.0)
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, self, "Still"))
	body_exited.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self))
	var ms = _ms()
	if ms:
		ms.changed.connect(queue_redraw)
	z_index = 2

const ART := "res://assets/forest/stills/%s.png"
var _pics: Dictionary = {}               # kept, or a drawn picture goes white once it's let go

## The Blender pictures (tools/blender/build_stills.py), at half size, centred on the ground they stand on.
func _art(what: String, at: Vector2 = Vector2.ZERO) -> void:
	var tex: Texture2D = _pics.get_or_add(what, load(ART % what))
	draw_texture_rect(tex, Rect2(at - tex.get_size() * 0.25, tex.get_size() * 0.5), false)

func _draw() -> void:
	var ms = _ms()
	if ms == null:
		return
	if not ms.still_fixed:
		_art("broken")
		return
	if ms.cave_water_piped:   # the old cave pipe, hooked up to the pot
		var to_exit: Vector2 = Moonshine.CAVE_EXIT_POS - Moonshine.STILL_POS
		var a := Vector2(0, 4)
		var b := Vector2(to_exit.x, a.y)
		var e := to_exit + Vector2(0, 22)
		draw_polyline(PackedVector2Array([a, b, e]), Color(0.55, 0.36, 0.24), 5.0)
		draw_polyline(PackedVector2Array([a + Vector2(0, -2), b + Vector2(-2, -2), e + Vector2(-2, 0)]), Color(0.72, 0.52, 0.36), 1.5)
	_art(StillTypes.picture(ms.still_id, ms.has_thumper(), ms.last_run_day == ms.today()))
	if ms.has_wash():
		_art("fermenter", Vector2(-75, 14))
		draw_string(ThemeDB.fallback_font, Vector2(-94, -22), "READY" if ms.wash_ready() else "…",
				HORIZONTAL_ALIGNMENT_CENTER, 38, 10, Color(0.9, 0.9, 0.7))

# ── Menu ─────────────────────────────────────────────────────────────────────

func interact_from_manager() -> void:
	if _menu != null and is_instance_valid(_menu):
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_menu = CanvasLayer.new()
	_menu.layer = 90
	_menu.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	_menu.add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -280; panel.offset_right = 280; panel.offset_top = -300; panel.offset_bottom = 300
	_menu.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl(_title(), 20, Color(0.9, 0.75, 0.45)))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 7)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()   # a long mash bill scrolls instead of pushing Close off the screen
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)
	v.add_child(scroll)
	_msg = _lbl("", 12, Color(1.0, 0.7, 0.45))
	v.add_child(_msg)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(100, 34)
	close.pressed.connect(_close)
	var notes := Button.new()
	notes.text = "Recipe notes"
	notes.custom_minimum_size = Vector2(130, 34)
	notes.pressed.connect(_open_notes)
	var cr := HBoxContainer.new()
	cr.alignment = BoxContainer.ALIGNMENT_CENTER
	cr.add_theme_constant_override("separation", 12)
	cr.add_child(notes)
	if _ms() and _ms().still_fixed:
		var kinds := Button.new()
		kinds.text = "Stills"
		kinds.custom_minimum_size = Vector2(100, 34)
		kinds.pressed.connect(_open_stills)
		cr.add_child(kinds)
	cr.add_child(close)
	v.add_child(cr)
	get_tree().current_scene.add_child(_menu)
	process_mode = Node.PROCESS_MODE_ALWAYS   # so B / Esc closes it while the game is paused
	_refresh()
	for i in 2:                               # the wrapped text settles, then start from the top
		await get_tree().process_frame
	if is_instance_valid(scroll):
		scroll.scroll_vertical = 0

func _close() -> void:
	if _menu == null or not is_instance_valid(_menu):
		return
	_menu.queue_free()
	_menu = null
	process_mode = Node.PROCESS_MODE_INHERIT
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()

func _unhandled_input(event: InputEvent) -> void:
	if _menu != null and is_instance_valid(_menu) and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _btn(t: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 34)
	b.disabled = disabled
	b.set_meta("fk", "btn:" + t)
	b.pressed.connect(cb)
	return b

## Every +/−/recipe press rebuilds the whole body, which drops the pad's
## highlight. Remember which button had it (by a stable "fk" key) and put it
## back on the rebuilt twin, so a controller can keep pressing + (user 11-26).
func _refresh() -> void:
	var fk := ""
	var fo: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if fo != null and _body != null and _body.is_ancestor_of(fo):
		fk = str(fo.get_meta("fk", ""))
	_rebuild()
	_restore_focus.call_deferred(fk)

func _restore_focus(fk: String) -> void:
	if _body == null or not is_instance_valid(_body):
		return
	for row in _body.get_children():
		if row.is_queued_for_deletion():
			continue   # the old rows (their buttons aren't flagged themselves)
		var hits: Array = [row] if row is BaseButton else []
		hits.append_array(row.find_children("*", "BaseButton", true, false))
		for c in hits:
			if str(c.get_meta("fk", "")) == fk:
				(c as Control).grab_focus()
				return
	# just opened, or that button's gone: the top one, so the menu isn't left scrolled down
	for row in _body.get_children():
		if row.is_queued_for_deletion():
			continue
		for b in ([row] if row is BaseButton else row.find_children("*", "BaseButton", true, false)):
			if not b.disabled:
				b.grab_focus()
				return

func _rebuild() -> void:
	if _body == null:
		return
	for c in _body.get_children():
		c.queue_free()
	var ms = _ms()
	if ms == null:
		return
	if not ms.still_fixed:
		_build_broken(ms)
		return
	_build_top(ms)
	_body.add_child(_lbl("On the fire: %s%s" % [str(ms.still().name).to_lower(), " with a thumper" if ms.has_thumper() else ""], 12, Color(0.95, 0.75, 0.5)))
	_body.add_child(HSeparator.new())
	# Fermenter
	if not ms.has_wash():
		_build_bill(ms)
	elif not ms.wash_ready():
		_body.add_child(_lbl("Fermenting — ready in about %d h. %s" % [ceili(ms.ferment_hours_left(ms.wash)), _wash_line(ms)], 13, Color(0.85, 0.8, 0.7)))
	else:
		var ws: Dictionary = ms.wash_style()
		_body.add_child(_lbl("The wash is ready: %s (%s)." % [ws.get("name", "moonshine"), ws.get("why", "")], 14, Color(0.6, 0.9, 0.6)))
		_body.add_child(_lbl(_wash_line(ms), 12, Color(0.82, 0.86, 0.95)))
		# Run as: what the bill makes, or vodka / gin (needs a clean cut)
		var h := HBoxContainer.new()
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.add_theme_constant_override("separation", 8)
		var rl := Label.new()
		rl.text = "Run as"
		h.add_child(rl)
		var mode_ob := OptionButton.new()
		mode_ob.add_item("%s (what the mash makes)" % ws.get("name", "Moonshine"))
		mode_ob.add_item("Vodka — cut it clean (%d★+)" % Moonshine.VODKA_MIN_STAR)
		mode_ob.add_item("Gin — clean + %d wild herbs (%d on hand)" % [Moonshine.GIN_HERBS, ms.herbs_on_hand()])
		mode_ob.select(maxi(Moonshine.RUN_MODES.find(_mode), 0))
		mode_ob.item_selected.connect(func(i: int):
			_mode = str(Moonshine.RUN_MODES[i])
			_refresh())
		h.add_child(mode_ob)
		_body.add_child(h)
		var why: String = ms.can_run(_mode)
		_body.add_child(_btn("Run the still  (%s · %s)" % [StillTypes.hours_text(ms.run_minutes()), ms.fuel_text()], _run, why != ""))
		if why != "":
			_body.add_child(_lbl(why, 11, Color(0.85, 0.65, 0.45)))
		elif _mode != "natural":
			_body.add_child(_lbl("A cut under %d★ comes out as plain moonshine." % Moonshine.VODKA_MIN_STAR, 11, Color(0.65, 0.62, 0.55)))
		if not ms.is_legal() and not ms.is_night():
			_body.add_child(_lbl("Smoke shows more by day (+%d suspicion) than at night (+%d)." % [int(ms.smoke(false)), int(ms.smoke(true))],
					11, Color(0.65, 0.62, 0.55)))
	_build_test_row(ms)
	_body.add_child(HSeparator.new())
	_build_stock(ms)

## Above the still: suspicion, the agent, Hollis's request and the water.
func _build_top(ms) -> void:
	var sus := SusMeter.new()
	sus.value = ms.suspicion
	sus.custom_minimum_size = Vector2(0, 22)
	_body.add_child(_lbl("Suspicion: %d / 100" % int(ms.suspicion), 13,
			Color(1.0, 0.45, 0.35) if ms.suspicion >= 70.0 else Color(0.85, 0.8, 0.7)))
	_body.add_child(sus)
	if not ms.suspicion_log.is_empty():
		var last: Array = ms.suspicion_log.slice(maxi(ms.suspicion_log.size() - 3, 0))
		var parts: PackedStringArray = []
		for e in last:
			parts.append("%s%d %s" % ["+" if float(e.amount) >= 0 else "", int(e.amount), e.why])
		_body.add_child(_lbl("Lately: " + "  ·  ".join(parts), 11, Color(0.65, 0.62, 0.55)))
	_build_agent(ms)
	if not ms.request.is_empty():
		_body.add_child(_lbl("Hollis wants %s, in %d days. $%d. You have %d." % [ms.request_text(), ms.request_days_left(), int(ms.request.pay), ms.request_have()], 12, Color(0.95, 0.8, 0.5)))
	_build_water_row(ms)

## Under the still: what's been made and the glass to put it in.
func _build_stock(ms) -> void:
	var lots: PackedStringArray = []
	for e in ms.jar_entries():
		lots.append("%s %d★ × %d" % [e.name, int(e.star), int(e.n)])
	_body.add_child(_lbl("Spirit on hand (quarts): %s%s" % [(",  ".join(lots) if not lots.is_empty() else "none"),
			("  = %.1f gal" % (float(ms.jar_count()) * Moonshine.QUART_GAL)) if not lots.is_empty() else ""], 13, Color(0.85, 0.85, 0.8)))
	_body.add_child(_lbl("Empty glass: %d quart jars · %d gallon jugs  (room for %.1f gal)" % [ms.empty_jars(), ms.empty_jugs(),
			float(ms.empty_jars() + ms.empty_jugs() * Moonshine.JUG_QUARTS) * Moonshine.QUART_GAL], 12, Color(0.75, 0.8, 0.85)))
	var jt := _btn("Run into: gallon jugs first, then jars" if ms.fill_jugs else "Run into: quart jars only", func():
		ms.fill_jugs = not ms.fill_jugs
		_refresh())
	jt.set_meta("fk", "fill_jugs")
	_body.add_child(jt)
	if not lots.is_empty():
		_body.add_child(_lbl("To age it: fill a charred barrel on a rack in the cave or the OG's pantry — a 5-gal cask (20 qt), 15-gal (60 qt) or 53-gal (212 qt). Small ones age faster; the angels take more.", 11, Color(0.7, 0.72, 0.62)))
	_build_track_row()

## Worn ground round the still (TrailState walk-worn tracks): a clue that adds
## suspicion every night. Vary your route, cover your tracks (T), or come and go
## through the cave's back exit.
func _build_track_row() -> void:
	var ts = get_node_or_null("/root/TrailState")
	if ts == null:
		return
	var st: int = ts.track_signal(Moonshine.STILL_POS + Vector2(0, 60), 160.0)
	var sus: float = float(Trails.STILL_TRACK_SUSPICION.get(st, 0.0))
	if sus > 0.0:
		_body.add_child(_lbl("The ground round here is getting worn — a track leads people up here (+%d suspicion a night). Cover your tracks (T) or use the cave exit." % int(sus),
				11, Color(1.0, 0.6, 0.45)))

## The agent: what he'd find and how to clear it while he's on his way, or how his last visit went.
func _build_agent(ms) -> void:
	if ms.agent_day < 0:
		if ms.agent_note != "":
			_body.add_child(_lbl("Last visit: " + ms.agent_note, 11, Color(0.65, 0.62, 0.55)))
		return
	var days: int = maxi(ms.agent_day - ms.today(), 0)
	_body.add_child(_lbl("The agent is coming %s." % ("tomorrow" if days == 1 else "in %d days" % days if days > 1 else "tonight"), 14, Color(1.0, 0.45, 0.35)))
	var found: Array = ms.evidence()
	if found.is_empty():
		_body.add_child(_lbl("There's nothing here for him to find. Keep the fire out.", 12, Color(0.6, 0.9, 0.6)))
	else:
		_body.add_child(_lbl("He'd find %s: a $%d fine%s. Barrels in the cave are safe." % [", ".join(found), int(ms.next_fine()),
				", and he'd wreck the still" if ms.strikes > 0 else ""], 12, Color(1.0, 0.75, 0.55)))
	if ms.jar_count() > 0 and not ms.jars_hidden:
		_body.add_child(_btn("Hide the jars in the cave  (%s)" % StillTypes.hours_text(Moonshine.HIDE_MINUTES), func():
			ms.hide_jars()
			_refresh()))
	if ms.has_wash() or not ms.test_wash.is_empty():
		_body.add_child(_btn("Pour out what's fermenting", func():
			ms.dump_wash()
			_refresh()))

## Cave water (the cave's secret limestone spring). Nothing shows until the
## spring is found, so the menu never spoils it.
## Before it's fixed: what it is, and the fix.
func _build_broken(ms) -> void:
	_body.add_child(_lbl("An old copper pot still, green with age. The pot's dented, the seals have rotted and the worm's fallen off its stand.", 13, Color(0.85, 0.8, 0.7)))
	if ms.agent_note != "":
		_body.add_child(_lbl(ms.agent_note, 12, Color(1.0, 0.75, 0.55)))
	_body.add_child(_lbl("Fix it up: new copper patches, seals, a worm that doesn't leak.", 12, Color(0.7, 0.7, 0.65)))
	var why: String = ms.fix_block_reason()
	_body.add_child(_btn("Fix the still  ($%d · %d h)" % [int(Moonshine.STILL_FIX_PRICE), int(Moonshine.STILL_FIX_MINUTES / 60.0)], _fix, why != ""))
	if why != "":
		_body.add_child(_lbl(why, 11, Color(0.85, 0.65, 0.45)))

func _fix() -> void:
	var ms = _ms()
	var err: String = ms.fix_still()
	queue_redraw()
	if err == "":
		_close()   # Theo's how-to starts right after (MoonshineState.maybe_start_theo)
		var gm = get_node_or_null("/root/GameManager")
		if gm:
			gm.show_toast("The still's fixed. She'll run again.", 3.0)
		return
	if _msg:
		_msg.text = err
	_refresh()

func _build_water_row(ms) -> void:
	if ms.cave_water_piped:
		_body.add_child(_lbl("Water: Deepstone Dark from the cave — secret, no suspicion. Whiskeys +%d quality." % int(Moonshine.CAVE_WATER_BONUS),
				12, Color(0.55, 0.85, 0.85)))
		# the pumping happens down at the spring (spring_pump.gd) — up here you just see the tank
		var src: String = ("battery pump %d%%" % int(round(ms.cave_pump_charge))) if ms.cave_pump else ("the OG's hand pump" if ms.hand_pump_fixed else "nothing — the OG's hand pump is broken")
		_body.add_child(_lbl("Header tank: %d / %d tankfuls  ·  at the spring: %s" % [ms.still_water, Moonshine.TANK_FILLS, src],
				12, Color(0.75, 0.85, 0.75) if ms.cave_water_flowing() else Color(1.0, 0.6, 0.4)))
		if not ms.cave_water_flowing():
			_body.add_child(_lbl(ms.water_block_reason() + "  (Back exit → down the old pipe's crawlway to the spring.)", 11, Color(0.85, 0.65, 0.45)))
	elif ms.cave_spring_found():
		_body.add_child(_lbl("The old pipe from the cave's limestone spring ends right here. Hook it up: no one knows that water's there.", 12, Color(0.75, 0.85, 0.85)))
		var why: String = ms.cave_water_block_reason()
		var pipe_src: String = "Theo's pipe" if ms.theo_pipe_ready() else "%d ft of pipe" % Moonshine.CAVE_WATER_PIPE
		_body.add_child(_btn("Hook up the cave pipe  (%s · 1 h)" % pipe_src, _pipe_cave_water, why != ""))
		if why != "":
			_body.add_child(_lbl(why, 11, Color(0.85, 0.65, 0.45)))

func _pipe_cave_water() -> void:
	var ms = _ms()
	var err: String = ms.pipe_cave_water()
	if _msg:
		_msg.text = err if err != "" else "Cave water piped to the still. Bourbon country water, and nobody knows."
	queue_redraw()
	_refresh()

func _build_bill(ms) -> void:
	_body.add_child(_lbl("Mash bill — what goes in the pot", 14, Color(0.9, 0.85, 0.7)))
	# Recipe: all-grain (off-books grain only) or mixed (grain + fruit / potatoes / beets)
	var rh := HBoxContainer.new()
	rh.alignment = BoxContainer.ALIGNMENT_CENTER
	rh.add_theme_constant_override("separation", 8)
	for rk in ["all_grain", "mixed"]:
		var rb := Button.new()
		rb.text = str((Moonshine.RECIPES[rk] as Dictionary).name)
		rb.toggle_mode = true
		rb.set_meta("fk", "recipe:" + rk)
		rb.button_pressed = _recipe == rk
		rb.custom_minimum_size = Vector2(0, 30)
		var pick: String = rk
		rb.pressed.connect(func():
			_recipe = pick
			_refresh())
		rh.add_child(rb)
	if ms.is_legal():
		_recipe = "mixed"        # everything here is on the books
		rh.free()
	else:
		_body.add_child(rh)
	var total := 0.0
	var shown := 0
	for d in Moonshine.INGREDIENTS:
		var key: String = str(d.key)
		var have: float = float(ms.available_for(_recipe, key))
		_bill[key] = clampf(float(_bill.get(key, 0.0)), 0.0, have)
		total += float(_bill[key])
		if have < 0.5:
			continue   # only list what you've actually got
		shown += 1
		var step: float = float(d.step)
		var h := HBoxContainer.new()
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.add_theme_constant_override("separation", 8)
		var l := Label.new()
		var hid: float = float(ms.off_books_of(key))
		var sug := ("  ~%d °Bx" % int(round(float(d.brix)))) if float(d.get("brix", 0.0)) > 0.0 else ("  ~%d%% sugar" % int(round(float(d.sugar) * 100.0)))
		if _recipe == "all_grain":
			l.text = "%s  (%.0f lb off the books)%s" % [d.label, have, sug]
		else:
			l.text = ("%s  (%.0f lb · %.0f off the books)%s" % [d.label, have, hid, sug]) if hid >= 0.5 else ("%s  (%.0f lb on hand)%s" % [d.label, have, sug])
		l.custom_minimum_size = Vector2(330, 0)
		h.add_child(l)
		var minus := Button.new()
		minus.text = "−"
		minus.set_meta("fk", "minus:" + key)
		minus.custom_minimum_size = Vector2(34, 28)
		minus.disabled = float(_bill[key]) <= 0.0
		minus.pressed.connect(func():
			_bill[key] = maxf(float(_bill[key]) - step, 0.0)
			_refresh())
		h.add_child(minus)
		var amt := Label.new()
		amt.text = "%.0f lb" % float(_bill[key])
		amt.custom_minimum_size = Vector2(60, 0)
		amt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		h.add_child(amt)
		var plus := Button.new()
		plus.text = "+"
		plus.set_meta("fk", "plus:" + key)
		plus.custom_minimum_size = Vector2(34, 28)
		plus.disabled = float(_bill[key]) + 0.01 >= have
		plus.pressed.connect(func():
			_bill[key] = minf(float(_bill[key]) + step, float(ms.available_for(_recipe, key)))
			_refresh())
		h.add_child(plus)
		_body.add_child(h)
		# pad: − and + point at each other (the auto-pick jumped from − up to the recipe buttons)
		minus.focus_neighbor_right = minus.get_path_to(plus)
		plus.focus_neighbor_left = plus.get_path_to(minus)
	if shown == 0:
		if _recipe == "all_grain":
			_body.add_child(_lbl("No off-the-books grain. Skim corn, barley, wheat or rye at harvest.", 12, Color(0.85, 0.7, 0.55)))
		else:
			_body.add_child(_lbl("Nothing to mash. Grow or buy corn, grow beets or grain, forage%s." % ("" if ms.is_legal() else ", or plant a hidden patch"), 12, Color(0.85, 0.7, 0.55)))
	elif total > 0.0:
		var st: Dictionary = Moonshine.natural_style(_bill)
		var note: String = str((Moonshine.STYLES.get(st.style, {}) as Dictionary).get("note", ""))
		_body.add_child(_lbl("Makes: %s  (%s)%s" % [st.name, st.why, ("  — " + note) if note != "" else ""], 13, Color(0.75, 0.9, 0.7)))
	var malt: float = Moonshine.malt_needed(_bill)
	_body.add_child(_lbl(ms.malt_text(malt), 11, Color(0.7, 0.7, 0.65)))
	if total > 0.0:
		_build_water_and_notebook(ms)
	var why: String = ms.can_mash(_bill, _recipe, _water_gal())
	_body.add_child(_btn("Mash in  (%s)" % StillTypes.hours_text(ms.mash_minutes()), _start_mash, why != ""))
	if why != "" and total > 0.0:
		_body.add_child(_lbl(why, 11, Color(0.85, 0.65, 0.45)))
	if total > 0.0 and ms.test_wash.is_empty():
		var no_test: String = ms.can_test(_bill, _recipe)
		_body.add_child(_btn("Test run first  (a tenth of it, makes 1 jar)", _start_test, no_test != ""))
		if no_test != "" and no_test != why:
			_body.add_child(_lbl(no_test, 11, Color(0.85, 0.65, 0.45)))

func _start_test() -> void:
	var err: String = _ms().start_test(_bill, _recipe, _water_gal())
	if _msg:
		_msg.text = err if err != "" else "A tenth of it is in the test jug. Run it tomorrow to see how the recipe does."
	_refresh()

func _build_test_row(ms) -> void:
	if ms.test_wash.is_empty():
		return
	_body.add_child(HSeparator.new())
	var what := Moonshine.recipe_line(ms.test_wash.bill)
	if not ms.test_ready():
		_body.add_child(_lbl("Test jug: %s. Fermenting, ready in about %d h." % [what, ceili(ms.ferment_hours_left(ms.test_wash))], 12, Color(0.85, 0.8, 0.7)))
		return
	_body.add_child(_lbl("Test jug: %s. Ready." % what, 12, Color(0.6, 0.9, 0.6)))
	_body.add_child(_btn("Run the test" if ms.is_legal() else "Run the test  (+%d suspicion, no charred wood)" % int(Moonshine.SUS_TEST_RUN), _run_test))

func _run_test() -> void:
	var ms = _ms()
	var bill: Dictionary = ms.test_wash.bill
	var gal: float = float(ms.test_wash.spirit_gal)
	_close()
	CutsMinigame.open(gal / Moonshine.QUART_GAL, Moonshine.TEST_MASH, _on_test_done, gal, ms.runs_done,
			Moonshine.hearts_start_for(bill), float(ms.note_for(bill).get("hearts_start", -1.0)))

func _on_test_done(res: Dictionary) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if res.is_empty():
		if gm:
			gm.show_toast("You let the test go cold. It's still in the jug.", 2.5)
		return
	var out: Dictionary = _ms().run_test(res.start, res.end, res.hearts_start, res.hearts_end)
	if gm:
		gm.show_toast(str(out.error) if out.has("error") else "Test run: %d★ %s. %s The notebook has this recipe now, so its next run shows where to start and stop." % [
				int(out.star), out.style_name, "One jar to keep." if int(out.jars) > 0 else "No empty jar, so you just tasted it."], 6.0)

func _open_stills() -> void:
	_close()
	var shop := StillShop.new()
	shop.state = _ms()
	shop.on_close = interact_from_manager
	get_tree().current_scene.add_child(shop)

func _open_notes() -> void:
	_close()
	var nb := StillNotebook.new()
	nb.state = _ms()
	nb.on_use = _use_note
	nb.on_close = interact_from_manager
	get_tree().current_scene.add_child(nb)

## Put a noted recipe in the pot: as much of it as there's grain for, never more than last time.
func _use_note(note: Dictionary) -> void:
	var ms = _ms()
	_recipe = str(note.recipe)
	var fit := 1.0
	for k in note.bill:
		fit = minf(fit, float(ms.available_for(_recipe, str(k))) / float(note.bill[k]))
	_bill = {}
	for k in note.bill:
		_bill[k] = float(note.bill[k]) * fit
	_water = float(note.water_gal) if fit >= 1.0 else -1.0

func _start_mash() -> void:
	var bill := _bill.duplicate()
	var recipe: String = _recipe
	var water: float = _water_gal()
	_close()
	MashMinigame.open(func(score: float):
		var gm = get_node_or_null("/root/GameManager")
		if score < 0.0:
			if gm:
				gm.show_toast("Mash abandoned — nothing used.", 2.5)
			return
		var ms = _ms()
		var err: String = ms.start_mash(bill, score, recipe, water)
		if gm:
			gm.show_toast(err if err != "" else "Mash scored %d%% — %.1f °P, about %.1f%% ABV once it ferments overnight." % [int(score * 100.0), float(ms.wash.get("plato", 0.0)), float(ms.wash.get("abv", 0.0)) * 100.0], 4.0)
		_bill = {}
		_water = -1.0)

func _run() -> void:
	var ms = _ms()
	var potential: float = ms.potential_jars()
	var score: float = float(ms.wash.get("mash_score", 0.5))
	var spirit: float = ms.wash_spirit_gal()
	var runs: int = ms.runs_done
	_close()
	var bill: Dictionary = ms.wash.get("bill", {})
	CutsMinigame.open(potential, score, _on_cut_done.bind(_mode), spirit, runs,
			Moonshine.hearts_start_for(bill) + ms.hearts_shift(), ms.noted_hearts(bill), ms.hearts_extra())

func _on_cut_done(res: Dictionary, mode: String) -> void:
	var ms = _ms()
	var gm = get_node_or_null("/root/GameManager")
	if res.is_empty():
		if gm:
			gm.show_toast("You let the still go cold. The wash is still there.", 2.5)
		return
	var out: Dictionary = ms.run_still(res.start, res.end, res.hearts_start, res.hearts_end, mode)
	if gm == null:
		return
	if out.has("error"):
		gm.show_toast(str(out.error), 3.0)
		return
	var gl: Dictionary = out.get("glass", {})
	gm.show_toast("Kept %.1f gal at ~%d proof → %d quarts of %d★ %s (%s)%s. %s Tossed ~%.1f gal of heads, ~%.1f gal of tails.%s" % [
			float(out.get("kept_gal", 0.0)), int(out.get("proof", 0.0)), int(out.jars), int(out.star), out.style_name, out.style_why,
			" + cave limestone water" if out.has("water_bonus") else "", "Into the tank." if ms.is_legal() else "Into %d jugs + %d jars." % [int(gl.get("jugs", 0)), int(gl.get("jars", 0))],
			float(out.get("heads_tossed_gal", 0.0)), float(out.get("tails_tossed_gal", 0.0)),
			("  Ran out of glass: %d quarts lost." % int(out.short_jars)) if out.has("short_jars") else ""], 7.0)

## Suspicion bar: green → yellow → red, with a 100 mark.
class SusMeter extends Control:
	var value: float = 0.0
	func _draw() -> void:
		var r := Rect2(Vector2(20, 2), Vector2(size.x - 40, size.y - 4))
		draw_rect(r, Color(0.1, 0.1, 0.1))
		var t := clampf(value / 100.0, 0.0, 1.0)
		var col := Color(0.4, 0.8, 0.45).lerp(Color(0.95, 0.8, 0.25), clampf(t / 0.6, 0.0, 1.0)) if t < 0.6 \
				else Color(0.95, 0.8, 0.25).lerp(Color(0.9, 0.25, 0.2), (t - 0.6) / 0.4)
		draw_rect(Rect2(r.position, Vector2(r.size.x * t, r.size.y)), col)
		draw_rect(r, Color(0.85, 0.8, 0.7, 0.8), false, 1.0)

# ── Water + the notebook (user 11-30) ────────────────────────────────────────
# Off the books there's no brewery computer: the numbers come from the
# player's pencil notebook — rough ranges that tighten with every run made.

func _water_gal() -> float:
	return _water if _water >= 0.0 else Moonshine.default_water_gal(_bill, _ms().pot_gal())

func _set_water(g: float) -> void:
	_water = clampf(g, 0.0, _ms().pot_gal())
	_refresh()

func _build_water_and_notebook(ms) -> void:
	var w := _water_gal()
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = "Water from the %s  (the pot takes up to %d gal)" % ["town main" if ms.is_legal() else "header tank", int(ms.pot_gal())]
	l.custom_minimum_size = Vector2(330, 0)
	h.add_child(l)
	var minus := Button.new()
	minus.text = "−"
	minus.set_meta("fk", "minus:water")
	minus.custom_minimum_size = Vector2(34, 28)
	minus.disabled = w <= 0.0
	minus.pressed.connect(func(): _set_water(_water_gal() - Moonshine.WATER_STEP_GAL))
	h.add_child(minus)
	var amt := Label.new()
	amt.text = "%.0f gal" % w
	amt.custom_minimum_size = Vector2(60, 0)
	amt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(amt)
	var plus := Button.new()
	plus.text = "+"
	plus.set_meta("fk", "plus:water")
	plus.custom_minimum_size = Vector2(34, 28)
	plus.disabled = w + 0.01 >= ms.pot_gal()
	plus.pressed.connect(func(): _set_water(_water_gal() + Moonshine.WATER_STEP_GAL))
	h.add_child(plus)
	_body.add_child(h)
	minus.focus_neighbor_right = minus.get_path_to(plus)
	plus.focus_neighbor_left = plus.get_path_to(minus)
	# the notebook: a decent mash assumed (the real one depends on your temperatures)
	var n: Dictionary = Moonshine.wash_numbers(_bill, w, 0.8)
	var note: Dictionary = ms.note_for(_bill)
	var all_gal: float = float(n.spirit_gal) * ms.yield_mult()
	var g: Dictionary = Moonshine.cut_guess(all_gal, 0.8, float(note.get("hearts_start", Moonshine.TYPICAL_HEADS)) + ms.hearts_shift(), ms.hearts_extra())
	var pct := int(round(ms.notebook_spread() * 100.0))
	var nb := VBoxContainer.new()
	nb.add_theme_constant_override("separation", 2)
	var pad := PanelContainer.new()
	pad.add_child(nb)
	_body.add_child(pad)
	var ink := Color(0.82, 0.86, 0.95)
	nb.add_child(_lbl("Your notebook  (pencil math · ±%d%% — gets sharper every run)" % pct, 12, Color(0.95, 0.85, 0.55)))
	if note.is_empty():
		nb.add_child(_lbl("Never made this one. A test run would show where its hearts fall.", 11, Color(0.7, 0.72, 0.8)))
	else:
		nb.add_child(_lbl("You've made this: best %d★. Its hearts are marked for the next run." % int(note.star), 11, Color(0.6, 0.9, 0.6)))
	nb.add_child(_lbl("Sugar ~%s lb in ~%s gal of wash  →  %s °Plato  →  %s%% ABV" % [
			ms.nb_range(float(n.sugar_lbs)), ms.nb_range(float(n.wash_gal)), ms.nb_range(float(n.plato), "%.1f"),
			ms.nb_range(float(n.abv) * 100.0, "%.1f")], 12, ink))
	if float(n.abv_potential) > Moonshine.YEAST_MAX_ABV:
		nb.add_child(_lbl("Too strong: the yeast quits around %d%% — ~%s lb of sugar left unfermented. Add water." % [
				int(Moonshine.YEAST_MAX_ABV * 100.0), ms.nb_range(float(n.wasted_sugar_lbs))], 11, Color(1.0, 0.65, 0.45)))
	elif float(n.abv) < 0.04:
		nb.add_child(_lbl("Thin wash: lots of boiling for not much spirit. Less water, or more sugar.", 11, Color(0.95, 0.8, 0.5)))
	nb.add_child(_lbl("Off the still: ~%s gal (all of it, ~%d proof on average)" % [ms.nb_range(all_gal, "%.1f"), int(n.proof_avg)], 12, ink))
	nb.add_child(_lbl("Heads ~%s gal to toss  ·  Hearts ~%s gal ≈ %s jars at ~%d proof  ·  Tails ~%s gal" % [
			ms.nb_range(float(g.heads.gal), "%.1f"), ms.nb_range(float(g.hearts.gal), "%.1f"), ms.nb_range(float(g.hearts.gal) / Moonshine.QUART_GAL),
			int(g.hearts.proof), ms.nb_range(float(g.tails.gal), "%.1f")], 12, ink))
	nb.add_child(_lbl("Keep the edges too and it's up to ~%s jars — more, but rougher." % ms.nb_range(float(g.all.gal) / Moonshine.QUART_GAL), 11, Color(0.7, 0.72, 0.8)))

## "22 gal of wash at 14.3 °P, ~7.6% ABV → ~3.0 gal off the still" (the
## wash's real numbers once it's mashed — your mash temperatures are in them).
func _wash_line(ms) -> String:
	var w: Dictionary = ms.wash
	if not w.has("plato"):
		return "(%.0f lb of sugar, ~%.1f gal off the still)" % [float(w.get("sugar_lbs", 0.0)), ms.wash_spirit_gal()]
	return "%.0f gal of wash at %.1f °P, ~%.1f%% ABV  →  ~%.1f gal off the still (heads + hearts + tails)" % [
			float(w.wash_gal), float(w.plato), float(w.abv) * 100.0, ms.wash_spirit_gal()]
