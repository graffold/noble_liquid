# coolship.gd
# The coolship in the Sour Warehouse (an Area2D interaction zone on the Coolship
# body). Wort routed from the brewery's Outside Transfer Panel (held in
# SourTransfer) is received here, then transferred — already cool — into a foeder
# to begin souring.
#
# Menu (E / click):
#   • Receive Batch  — pull the pending KO'd wort from SourTransfer
#   • Attach Hose    — drag a hose from the coolship valve to a foeder
#   • Transfer to <Foeder> — push the batch (with all data + scoring) into a
#     hose-connected foeder. No cooling step — it's already cool from the coolship.
#
# Size (user 12-21): the coolship is rated in BBL like the brewhouses (starts at
# 5). A batch bigger than it waits at the transfer panel until a bigger coolship
# is built at the computer (SourVesselSpec).
extends Area2D
class_name Coolship

var current_batch: Dictionary = {}
## Rated size (BBL). A batch only goes in if it fits (SourVesselSpec.fits).
var capacity_bbl: float = SourVesselSpec.STARTER_BBL
## Absolute TimeManager day-count when hot wort landed in the pan (0 = none).
## The wort cools passively overnight — the player never chills it here.
var cool_start_day: int = 0
## Nights the wort must sit in the open pan before it's cool enough to rack: one
## cold night, two if the first night is warm (see SourTimeline — coolships are
## a cold-season tool).
const COOL_NIGHTS: int = SourTimeline.COOLSHIP_NIGHTS
## Night air is this much colder than the day's air temperature.
const NIGHT_DROP_F := 15.0

var _valve = null
var _status: Label
var _fill: ColorRect = null

func _ready() -> void:
	input_pickable = true
	# The Coolship body is a solid StaticBody2D the same size as this interact area,
	# so the player can't walk INTO it — they'd never trigger body_entered. Grow the
	# detection zone well past the body (like the foeder's proximity ring) and make
	# sure it scans the player's physics layer.
	collision_layer = 0
	collision_mask = 1
	monitoring = true
	_enlarge_interact_area()

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	input_event.connect(_on_input_event)

	# A valve so hoses/parts can connect to the coolship (like a FV).
	_valve = TankValve.new()
	_valve.name = "FrontValve"
	_valve.valve_id = "racking_arm"
	_valve.valve_size = 14.0
	_valve.valve_offset = Vector2(0, 60)
	add_child(_valve)
	_valve.valve_clicked.connect(func(_v): _open_menu())

	# Wort-in-the-pan visual (shallow layer across the coolship). Hidden when empty.
	_fill = ColorRect.new()
	_fill.name = "WortFill"
	_fill.offset_left = -190; _fill.offset_top = -44
	_fill.offset_right = 190; _fill.offset_bottom = 44
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill.z_index = 1
	_fill.visible = false
	add_child(_fill)

	_status = Label.new()
	_status.position = Vector2(-200, -96)
	_status.custom_minimum_size = Vector2(400, 0)
	_status.add_theme_font_size_override("font_size", 11)
	_status.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_status)

	add_to_group("coolships")

	var st = get_node_or_null("/root/SourTransfer")
	if st and not st.changed.is_connected(_refresh):
		st.changed.connect(_refresh)

	# Self-restore held wort from the save cache (sour-warehouse scene has no root
	# script to drive SaveSystem.load_scene_data()).
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("get_pending_coolship_data"):
		var d: Dictionary = ss.get_pending_coolship_data()
		if not d.is_empty():
			load_save_data(d)

	# Auto-pull a batch that was knocked out to the sour program, so the player
	# walks in to find the hot wort already in the pan (no "Receive" click needed).
	if current_batch.is_empty():
		_pull(true)

	set_capacity.call_deferred(capacity_bbl)
	_refresh()

## Replace this Area2D's collision shape with one larger than the solid coolship
## body so the player can approach and trigger it.
func _enlarge_interact_area() -> void:
	var col := get_node_or_null("C") as CollisionShape2D
	if col == null:
		for c in get_children():
			if c is CollisionShape2D:
				col = c
				break
	if col == null:
		col = CollisionShape2D.new()
		add_child(col)
	var s := RectangleShape2D.new()
	s.size = Vector2(540, 260)
	col.shape = s

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("register"):
			vim.register(self, self, "Coolship")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("unregister"):
			vim.unregister(self)

func _on_input_event(_vp, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_menu()

func interact_from_manager() -> void:
	_open_menu()


# ─── Menu ────────────────────────────────────────────────────────────────────
func _open_menu() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("CoolshipMenu", true, false) != null:
		return

	var layer := CanvasLayer.new()
	layer.name = "CoolshipMenu"
	layer.layer = 90
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	bg.anchor_right = 1.0; bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left = -180; panel.offset_right = 180
	panel.offset_top = -160;  panel.offset_bottom = 160
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Coolship"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var status := Label.new()
	status.text = _menu_status()
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status)

	var tonight := Label.new()
	tonight.name = "Tonight"
	tonight.text = tonight_text()
	tonight.add_theme_font_size_override("font_size", 11)
	tonight.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	tonight.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tonight.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tonight.custom_minimum_size = Vector2(330, 0)
	vbox.add_child(tonight)

	var st = get_node_or_null("/root/SourTransfer")

	# Receive a routed batch from the brewery.
	if current_batch.is_empty() and st and st.has_pending():
		_add_btn(vbox, "Receive Batch (%s)" % str(st.peek_batch().get("recipe_name", st.peek_batch().get("name", "wort"))), func():
			_close(layer)
			_pull())

	# Attach a hose from the coolship valve.
	_add_btn(vbox, "Attach Hose", func():
		_close(layer)
		_start_hose())

	# Transfer the held batch into a hose-connected foeder — only once it's cooled.
	if not current_batch.is_empty():
		if not is_cooled():
			var cnote := Label.new()
			cnote.text = "Still cooling — let the wort sit overnight (%d/%d nights)." % [nights_cooling(), nights_needed()]
			cnote.add_theme_font_size_override("font_size", 11)
			cnote.add_theme_color_override("font_color", Color(1.0, 0.7, 0.4))
			cnote.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cnote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vbox.add_child(cnote)
		else:
			var foeder = _connected_foeder()
			if foeder != null:
				_add_btn(vbox, "Transfer to %s" % foeder.get_display_name(), func():
					_close(layer)
					_transfer_to(foeder))
			else:
				var note := Label.new()
				note.text = "Cooled & ready — hose the coolship to a foeder to transfer."
				note.add_theme_font_size_override("font_size", 11)
				note.add_theme_color_override("font_color", Color(0.6, 0.8, 0.6))
				note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				vbox.add_child(note)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func(): _close(layer))
	vbox.add_child(close_btn)

	scene.add_child(layer)

func _add_btn(vbox: VBoxContainer, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 36)
	b.pressed.connect(cb)
	vbox.add_child(b)

func _close(layer: CanvasLayer) -> void:
	layer.queue_free()

func _menu_status() -> String:
	if not current_batch.is_empty():
		var nm := str(current_batch.get("recipe_name", current_batch.get("name", "wort")))
		if is_cooled():
			var over := nights_cooling() >= SourTimeline.COOLSHIP_OVERSTAY_NIGHTS
			return ("Bubbling — rack it NOW, it's turning to vinegar: %s" if over else "Bubbling & ready to rack: %s") % nm
		return "Cooling hot wort: %s  (%d/%d nights)" % [nm, nights_cooling(), nights_needed()]
	var st = get_node_or_null("/root/SourTransfer")
	if st and st.has_pending():
		var big := pending_too_big_text()
		return "Batch waiting from the brewery" + ("\n" + big if big != "" else "")
	return "Empty · %.0f BBL coolship" % capacity_bbl


# ─── Cooling ──────────────────────────────────────────────────────────────────
## Nights the wort has been sitting in the open pan (calendar-derived, so it keeps
## counting while the warehouse is unloaded).
func nights_cooling() -> int:
	if current_batch.is_empty() or cool_start_day <= 0:
		return 0
	var tm = get_node_or_null("/root/TimeManager")
	return max(0, (tm.total_day_count() if tm else 0) - cool_start_day)

## Night air OUTSIDE (°F) on a given calendar night.
func outside_night_f(day: int) -> float:
	var wm = get_node_or_null("/root/WeatherManager")
	return (float(wm.air_temp_on_day(day)) if wm and wm.has_method("air_temp_on_day") else 50.0) - NIGHT_DROP_F

## Night air over the pan (°F): the outside night, cooled by the yeast vents'
## cave air when they're blowing (CaveAirline.warehouse_night_f, user 12-21) —
## what lets the coolship run in summer.
func night_temp_f(day: int) -> float:
	var outside := outside_night_f(day)
	var al = get_node_or_null("/root/CaveAirline")
	return al.warehouse_night_f(outside, day) if al and al.has_method("warehouse_night_f") else outside

## "Tonight over the pan: 58°F (71°F outside — the cave air is cooling it)."
func tonight_text() -> String:
	var tm = get_node_or_null("/root/TimeManager")
	var day: int = tm.total_day_count() if tm else 1
	var inside := night_temp_f(day)
	var outside := outside_night_f(day)
	var verdict := "A cold night, good for the coolship" if inside <= SourTimeline.COOLSHIP_WARM_F else "A warm night: slower to cool, a little vinegar risk"
	if outside - inside >= 1.0:
		return "Tonight over the pan: %d°F (%d°F outside, the cave air is cooling it). %s." % [roundi(inside), roundi(outside), verdict]
	return "Tonight over the pan: %d°F. %s." % [roundi(inside), verdict]

## Nights this batch needs in the pan: 1, or 2 when its first night is warm.
func nights_needed() -> int:
	if cool_start_day <= 0:
		return COOL_NIGHTS
	return SourTimeline.COOLSHIP_WARM_NIGHTS if night_temp_f(cool_start_day) > SourTimeline.COOLSHIP_WARM_F else COOL_NIGHTS

## The wort is cool enough to rack into a foeder once it's sat overnight.
func is_cooled() -> bool:
	return not current_batch.is_empty() and nights_cooling() >= nights_needed()

## Vinegar the open pan has picked up: warm nights + overstaying (3+ nights).
func coolship_vinegar() -> float:
	if current_batch.is_empty() or cool_start_day <= 0:
		return 0.0
	var n := nights_cooling()
	var warm := 0.0
	for d in range(cool_start_day, cool_start_day + mini(n, 6)):
		warm += maxf(0.0, night_temp_f(d) - SourTimeline.COOLSHIP_WARM_F)
	return SourTimeline.coolship_fault(n, warm)

## What the pan shows: "empty", "hot" (steaming, just knocked out) or
## "bubbling" (cooled overnight — the wild yeast have woken up).
func visual_state() -> String:
	if current_batch.is_empty():
		return "empty"
	return "bubbling" if is_cooled() else "hot"

## Cave-derived wild-yeast notes absorbed so far — the coolship is wide open
## to the room air, so it has the strongest pickup of any vessel (sensitivity
## 1.0) and fills fast: one night gets most of it. See CaveAirline.compute_notes().
const CAVE_SENSITIVITY := 1.0
const CAVE_FILL_DAYS := 1.0
func cave_notes() -> Dictionary:
	var al = get_node_or_null("/root/CaveAirline")
	if al == null or current_batch.is_empty() or cool_start_day <= 0:
		return {}
	return al.compute_notes(current_batch.get("cave_notes_prior", {}), cool_start_day, CAVE_SENSITIVITY, CAVE_FILL_DAYS)

## The wort's flavor right now: the recipe's flavor plus the cave notes it's
## picked up overnight.
func current_flavor() -> Dictionary:
	return FlavorProfile.merged(current_batch.get("flavor_profile", {}), [cave_notes()]) if not current_batch.is_empty() else {}

# ─── Actions ─────────────────────────────────────────────────────────────────
## The waiting batch is too big for this coolship: "" if it fits (or none).
func pending_too_big_text() -> String:
	var st = get_node_or_null("/root/SourTransfer")
	if st == null or not st.has_pending():
		return ""
	var bbl := float(st.peek_batch().get("bbl", 0.0))
	if SourVesselSpec.fits(bbl, capacity_bbl):
		return ""
	return "The waiting batch is %.0f BBL, but this coolship holds %.0f BBL. Build a bigger coolship at the computer (Equipment → Sour Warehouse)." % [bbl, capacity_bbl]

func _pull(quiet: bool = false) -> void:
	if not current_batch.is_empty():
		return
	var st = get_node_or_null("/root/SourTransfer")
	if st and st.has_pending():
		var big := pending_too_big_text()
		if big != "":
			if not quiet:
				GameManager.show_toast(big)
			_refresh()
			return
		current_batch = st.take_batch()
		# Hot wort just landed — start the overnight cool-down clock.
		var tm = get_node_or_null("/root/TimeManager")
		cool_start_day = tm.total_day_count() if tm else 0
		_refresh()
		var lr = get_node_or_null("/root/LessonRunner")
		if lr:
			lr.notify("coolship_filled", {"coolship": self})

func _start_hose() -> void:
	if _valve == null or _valve.port_connected:
		return
	var drag = HoseDrag.new()
	get_tree().current_scene.add_child(drag)
	drag.start_drag(_valve, self)

## A foeder hose-connected to this coolship, or null.
func _connected_foeder() -> Node:
	for hose in get_tree().get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(hose):
			continue
		var so = hose.get("source_owner")
		var to = hose.get("target_owner")
		if so == self or to == self:
			var other = to if so == self else so
			if other is Foeder:
				return other
	return null

## Push the cooled batch into the foeder with all its data + scoring.
func _transfer_to(foeder) -> void:
	if current_batch.is_empty() or foeder == null:
		return
	if not is_cooled():
		GameManager.show_toast("The wort is still hot — let it cool overnight first.")
		return
	var bbl := float(current_batch.get("bbl", 0.0))
	if "capacity_bbl" in foeder and not SourVesselSpec.fits(bbl, float(foeder.capacity_bbl)):
		GameManager.show_toast("This batch is %.0f BBL, but %s holds %.0f BBL. Hose it to a bigger foeder, or build one at the computer." % [bbl, foeder.get_display_name(), float(foeder.capacity_bbl)])
		return
	# Bake in whatever cave-air exposure the coolship picked up before handing
	# off — the foeder starts its own fresh exposure window on top of this.
	current_batch["cave_notes_prior"] = cave_notes()
	# Warm nights / overstaying the open pan leave vinegar behind (SourTimeline).
	var vin := coolship_vinegar()
	if vin > 0.0:
		current_batch["sour_notes_prior"] = SourTimeline.add_notes(current_batch.get("sour_notes_prior", {}), {"vinegar": vin})
	current_batch["coolship_nights"] = nights_cooling()
	foeder.receive_batch(current_batch)
	current_batch = {}
	cool_start_day = 0
	_refresh()
	var lr = get_node_or_null("/root/LessonRunner")
	if lr:
		lr.notify("coolship_racked", {"vinegar": vin})

# ─── Save / Load ─────────────────────────────────────────────────────────────
# The script lives on the interaction Area2D; the movable body is its parent, so
# position is saved/restored on the parent ("Coolship").
func get_save_data() -> Dictionary:
	var d: Dictionary = {
		"current_batch": current_batch.duplicate(true),
		"cool_start_day": cool_start_day,
		"capacity_bbl": capacity_bbl,
		"placed_for_bbl": placed_for_bbl,
	}
	var body := get_parent()
	if body is Node2D:
		d["position_x"] = (body as Node2D).global_position.x
		d["position_y"] = (body as Node2D).global_position.y
	return d

func load_save_data(data: Dictionary) -> void:
	current_batch = data.get("current_batch", {})
	cool_start_day = int(data.get("cool_start_day", 0))
	capacity_bbl = saved_capacity(data)
	placed_for_bbl = float(data.get("placed_for_bbl", capacity_bbl if data.has("position_x") else 0.0))
	var body := get_parent()
	if body is Node2D and data.has("position_x") and data.has("position_y"):
		(body as Node2D).global_position = Vector2(float(data["position_x"]), float(data["position_y"]))
	_refresh()

## The size a saved coolship had. Saves from before sizes existed get 10 BBL
## (what the foeders were then); a fresh game, the 5 BBL starter.
static func saved_capacity(data: Dictionary) -> float:
	if data.has("capacity_bbl"):
		return float(data["capacity_bbl"])
	return 10.0 if not data.is_empty() and (data.has("cool_start_day") or data.has("position_x")) else SourVesselSpec.STARTER_BBL

## Rebuild at a new size (SourVesselSpec.build): bigger pan, same spot.
func set_capacity(bbl: float) -> void:
	capacity_bbl = bbl
	apply_size_visual()
	_keep_in_room()
	_refresh()

## A bigger pan has to fit: slide to the nearest clear spot on the floor.
## Only when its size changed since it was last placed (so a player's layout
## is never shuffled on load).
var placed_for_bbl: float = 0.0
func _keep_in_room() -> void:
	var body := get_parent() as Node2D
	if body == null or not body.is_inside_tree() or is_equal_approx(placed_for_bbl, capacity_bbl):
		return
	var c := SourVesselSpec.find_spot(body, SourVesselSpec.foot_px("coolship", capacity_bbl))
	if c != Vector2.INF:
		body.global_position = c
		placed_for_bbl = capacity_bbl

## Real size (SourVesselSpec.COOLSHIP_FT): its own Blender sprite set
## ("coolship_15"…) and a footprint to match.
func apply_size_visual() -> void:
	var body := get_parent() as Node2D
	if body == null:
		return
	var foot := SourVesselSpec.foot_px("coolship", capacity_bbl)
	var half := foot / 2.0
	var art := body.get_node_or_null("SourArt")
	if art and art.has_method("set_kind"):
		art.set_kind(SourEquipmentArt.sized_kind("coolship", SourVesselSpec.art_size(capacity_bbl)), half)
	for c in [body.get_node_or_null("V"), _fill]:
		if c is Control:
			(c as Control).offset_left = -half.x; (c as Control).offset_top = -half.y
			(c as Control).offset_right = half.x; (c as Control).offset_bottom = half.y
	var col := body.get_node_or_null("C") as CollisionShape2D
	if col:
		var sh := RectangleShape2D.new()
		sh.size = foot
		col.shape = sh
	var mine := get_node_or_null("C") as CollisionShape2D
	if mine:
		var ish := RectangleShape2D.new()
		ish.size = foot + Vector2(260, 160)
		mine.shape = ish
	if _valve:
		_valve.valve_offset = Vector2(0, half.y + 10.0)
	if _status:
		_status.position = Vector2(-200, -half.y - 40.0)

func _refresh() -> void:
	# Pan fill visual: hot amber while cooling, settled amber once cooled.
	if _fill != null and not _fill.has_meta("keep_hidden"):   # the Blender pan shows the wort itself
		if current_batch.is_empty():
			_fill.visible = false
		else:
			_fill.visible = true
			_fill.color = Color(0.62, 0.55, 0.30, 0.92) if is_cooled() else Color(0.90, 0.48, 0.14, 0.92)
	if _status == null:
		return
	if not current_batch.is_empty():
		if is_cooled():
			_status.text = "Bubbling — hose to a foeder & transfer"
		else:
			_status.text = "Cooling overnight… (%d/%d nights)" % [nights_cooling(), nights_needed()]
		return
	var st = get_node_or_null("/root/SourTransfer")
	if st and st.has_pending() and pending_too_big_text() != "":
		_status.text = "Batch waiting — too big for this %.0f BBL coolship" % capacity_bbl
	elif st and st.has_pending():
		_status.text = "[E] Batch waiting — receive it"
	else:
		_status.text = "empty — route a knockout here from the brewery"
