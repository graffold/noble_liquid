# foeder.gd — a wooden foeder (large sour fermentation vessel) in the Sour
# Warehouse. A lightweight vessel that reuses the brewery's systems via the same
# calls the fermentor uses: Move (VesselMoveManager), CIP (CipPopup), Build Parts
# (PartsBuilder3D), and Attach Hose (HoseDrag). It carries a front valve so hoses
# and parts can connect.
#
# Attach to a StaticBody2D that has child ColorRect "Visual", CollisionShape2D
# "Col", and Label "Label" (so VesselMoveManager's ghost-move works).
extends StaticBody2D
class_name Foeder

## Sour-warehouse room bounds for moving (inside the walls).
const SOUR_BOUNDS := Rect2(120, 120, 1360, 880)

@export var foeder_id: int = 1
## Rated size (BBL): a coolship batch fills one foeder, so they come in the
## coolship's / brewhouse's sizes (5 to start; bigger built at the computer,
## SourVesselSpec).
@export var capacity_bbl: float = SourVesselSpec.STARTER_BBL
var custom_name: String = ""
var is_clean: bool = true
## The sour batch currently aging in this foeder (empty = no beer). Carries all
## the brew-day data + scoring transferred from the coolship.
var batch_data: Dictionary = {}

## How long a sour batch takes to be drinkable straight from the foeder: 6 months
## (tart & bright). The beer keeps going past this — funk at ~8 months, a young
## blending beer at a year. Stage by stage: see SourTimeline.
const SOUR_READY_DAYS: int = SourTimeline.FOEDER_READY_DAYS
## Absolute TimeManager day-count when the current batch started souring (0 = none).
## Aging is derived from the calendar, so it advances even while this scene is
## unloaded (sleeping in the brewery) — no per-day tick needed.
var souring_start_day: int = 0
## Beer volume currently in the foeder (barrels of liquid), drained as barrels are
## filled or the bottler runs.
var fill_bbl: float = 0.0

## US gallons per beer barrel (BBL).
const GAL_PER_BBL: float = 31.0

var _valve = null
var _area: Area2D = null

func _ready() -> void:
	add_to_group("foeders")
	_spawn_valve()
	_create_proximity_area()
	# Self-restore from the save cache (the sour-warehouse scene has no root script
	# to drive SaveSystem.load_scene_data(), so each foeder pulls its own state).
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("get_pending_foeder_data"):
		var d: Dictionary = ss.get_pending_foeder_data(foeder_id)
		if not d.is_empty():
			load_save_data(d)
	set_capacity.call_deferred(capacity_bbl)   # after the warehouse adds its art

func get_display_name() -> String:
	return custom_name if custom_name != "" else "Foeder %d" % foeder_id

## Called by CipPopup when cleaning completes.
func clean() -> void:
	is_clean = true
	batch_data = {}
	souring_start_day = 0
	fill_bbl = 0.0
	_update_label()

## Receive a (cooled) sour batch transferred from the coolship — carries all the
## brew-day data + scoring. The foeder is now souring; no cooling needed.
func receive_batch(batch: Dictionary) -> void:
	batch_data = batch.duplicate(true) if batch else {}
	is_clean = false
	var tm = get_node_or_null("/root/TimeManager")
	souring_start_day = tm.total_day_count() if tm else 0
	if not batch_data.is_empty() and int(batch_data.get("sour_start_day", 0)) <= 0:
		batch_data["sour_start_day"] = souring_start_day   # the sick window counts from here
	fill_bbl = float(batch_data.get("bbl", capacity_bbl)) if not batch_data.is_empty() else 0.0
	_update_label()

func has_beer() -> bool:
	return not batch_data.is_empty()

## Pull up to `amount` barrels of beer out of the foeder (for filling a barrel or
## running the bottler). Returns how much was actually drained. Empties the foeder
## when it runs dry.
func drain_bbl(amount: float) -> float:
	if not has_beer() or amount <= 0.0:
		return 0.0
	var got: float = minf(amount, fill_bbl)
	fill_bbl -= got
	if fill_bbl <= 0.01:
		fill_bbl = 0.0
		batch_data = {}
		souring_start_day = 0
		is_clean = false   # still needs CIP before reuse
	_update_label()
	return got

## Days the current batch has been souring, derived from the calendar so it keeps
## advancing while the warehouse is unloaded. 0 when empty.
func days_souring() -> int:
	if not has_beer() or souring_start_day <= 0:
		return 0
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0
	return max(0, tm.total_day_count() - souring_start_day)

## 0.0 .. 1.0 maturity toward SOUR_READY_DAYS.
func sour_maturity() -> float:
	return clampf(float(days_souring()) / float(SOUR_READY_DAYS), 0.0, 1.0)

func is_sour_ready() -> bool:
	return has_beer() and days_souring() >= SOUR_READY_DAYS

## Effective souring days. A foeder is a big, steady vessel: one day = one day.
func sour_age() -> float:
	return float(days_souring())

## Calendar day this beer started souring (for its sick window).
func sour_start_day() -> int:
	return int(batch_data.get("sour_start_day", souring_start_day))

## The stage the beer is in (SourTimeline.STAGES entry, or the sick stage while
## its first warm stretch has Pedio going), {} when empty.
func sour_stage() -> Dictionary:
	if not has_beer():
		return {}
	return SourTimeline.stage_for(sour_age(), sour_start_day(), SourTimeline._today())

## What the souring itself has added so far (tart, funk, …) + any coolship fault.
func sour_notes() -> Dictionary:
	if not has_beer():
		return {}
	return SourTimeline.add_notes(batch_data.get("sour_notes_prior", {}), SourTimeline.notes(sour_age(), SourTimeline.FOEDER_O2))

## Visual: "empty", "active" (wild ferment — blow-off bubbling) or "still".
func visual_state() -> String:
	if not has_beer():
		return "empty"
	return "active" if String(sour_stage().get("key", "")) in ["waking", "wild"] else "still"

## Cave-derived wild-yeast notes absorbed so far — a souring foeder is less
## exposed to room air than an open coolship (sensitivity 0.6), and takes a
## season to fill. See CaveAirline.compute_notes() for the actual math.
const CAVE_SENSITIVITY := 0.6
const CAVE_FILL_DAYS := 45.0
func cave_notes() -> Dictionary:
	var al = get_node_or_null("/root/CaveAirline")
	if al == null or not has_beer() or souring_start_day <= 0:
		return {}
	return al.compute_notes(batch_data.get("cave_notes_prior", {}), souring_start_day, CAVE_SENSITIVITY, CAVE_FILL_DAYS)

# ─── Oak (user 12-21) ─────────────────────────────────────────────────────────
# A foeder is oak too, just big and thick: it swings far less than a barrel
# and gives less wood. Like a barrel, every temperature swing pushes beer into
# the staves and back out: the weather's (a little; the room is the weather
# outside unless cave air is pumped in), and above all the yeast vents' —
# each day cold cave air is pumped in or let back out
# (CaveAirline.room_climate_between). Its oak goes along into a barrel.
const OAK_NOTES := {"wood": 0.35, "toffee": 0.1, "coconut": 0.05}
const OAK_SWING_SCALE_F := 400.0
const OUTDOOR_SWING_SHARE := 0.1   # thick staves, lots of beer: the room's day-to-day swing barely reaches it
const STILL_ROOM_SWING_F := 0.5    # °F a day even a still room cycles
const VENT_SWING_SHARE := 0.8      # the vents swing the whole room, foeders included

var _oak_cache: Dictionary = {}

## {swing_f, vent_swing_f, vent_events} since the beer went in.
func oak_climate() -> Dictionary:
	if not has_beer() or souring_start_day <= 0:
		return {"swing_f": 0.0, "vent_swing_f": 0.0, "vent_events": 0}
	var tm = get_node_or_null("/root/TimeManager")
	var today: int = tm.total_day_count() if tm else souring_start_day
	var al = get_node_or_null("/root/CaveAirline")
	var key := "%d|%d|%d" % [today, souring_start_day, int(al.revision) if al else 0]
	if String(_oak_cache.get("key", "")) == key:
		return _oak_cache.val
	var rc: Dictionary = al.room_climate_between(souring_start_day, today) if al and al.has_method("room_climate_between") \
		else {"weather_swing_f": 0.0, "vent_swing_f": 0.0, "events": 0}
	var vent_f: float = float(rc.vent_swing_f) * VENT_SWING_SHARE
	var val := {
		"swing_f": float(rc.weather_swing_f) * OUTDOOR_SWING_SHARE + STILL_ROOM_SWING_F * float(max(0, today - souring_start_day)) + vent_f,
		"vent_swing_f": vent_f, "vent_events": int(rc.events),
	}
	_oak_cache = {"key": key, "val": val}
	return val

## 0–1: how much of the foeder's oak this beer has pulled so far.
func oak_extraction() -> float:
	return 1.0 - exp(-float(oak_climate().swing_f) / OAK_SWING_SCALE_F)

## The oak this beer has picked up in here ({wood, toffee, coconut}).
func oak_notes() -> Dictionary:
	if not has_beer():
		return {}
	var out := {}
	var ex := oak_extraction()
	for k in OAK_NOTES.keys():
		out[k] = float(OAK_NOTES[k]) * ex
	return SourTimeline.add_notes(batch_data.get("oak_notes_prior", {}), out)

## The beer's flavor right now: the recipe's flavor plus every cave note it's
## picked up (coolship + this foeder so far), its oak and its souring.
func current_flavor() -> Dictionary:
	return FlavorProfile.merged(batch_data.get("flavor_profile", {}), [cave_notes(), oak_notes(), sour_notes()]) if has_beer() else {}

# ─── Packaging source interface (used by CanningRun/PackagingLine) ────────────
# Lets the bottler pull directly from a foeder. 1 BBL = 31 gal = 248 US pints.
const PINTS_PER_BBL: float = 248.0
func pkg_ready() -> bool:
	return has_beer() and fill_bbl > 0.0
func pkg_pints() -> float:
	return fill_bbl * PINTS_PER_BBL
func pkg_draw_pints(p: float) -> float:
	return drain_bbl(p / PINTS_PER_BBL) * PINTS_PER_BBL
func pkg_batch() -> Dictionary:
	if not has_beer():
		return batch_data
	var b: Dictionary = batch_data.duplicate(true)
	b["sour_age"] = sour_age()
	b["sour_stage"] = String(sour_stage().get("key", ""))
	b["sour_notes"] = sour_notes()
	b["barrel_notes"] = oak_notes()   # the foeder's oak (packaging reads it like a barrel's)
	b["residual_sugar"] = SourTimeline.sugar(sour_age())
	b["sour_o2"] = SourTimeline.FOEDER_O2
	return b
func pkg_display() -> String:
	return get_display_name()

func _status_text() -> String:
	if has_beer():
		var name_str: String = str(batch_data.get("recipe_name", batch_data.get("name", "sour beer")))
		var d: int = days_souring()
		var st: Dictionary = sour_stage()
		var oak := "Oak %d%% · cave air swung it %d×" % [roundi(oak_extraction() * 100.0), int(oak_climate().vent_events)]
		if is_sour_ready():
			return "Sour & ready: %s (%d days)\n%s — %s\n%s" % [name_str, d, st.name, st.tip, oak]
		return "%s: %s (%d/%d days)\n%s\n%s" % [st.name, name_str, d, SOUR_READY_DAYS, st.tip, oak]
	return ("Clean — empty" if is_clean else "Dirty") + " · %.0f BBL foeder" % capacity_bbl

func _update_label() -> void:
	var l = get_node_or_null("Label") as Label
	if l == null:
		return
	if has_beer():
		var tag: String = " ✓" if is_sour_ready() else ""
		l.text = "%s\n%s%s\n%s" % [get_display_name(), str(batch_data.get("recipe_name", batch_data.get("name", "sour"))), tag, SourTimeline.stage_line(sour_age(), sour_start_day())]
	else:
		l.text = "%s\n%.0f BBL" % [get_display_name(), capacity_bbl]

# ─── Save / Load ─────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"foeder_id": foeder_id,
		"is_clean": is_clean,
		"custom_name": custom_name,
		"capacity_bbl": capacity_bbl,
		"batch_data": batch_data.duplicate(true),
		"souring_start_day": souring_start_day,
		"fill_bbl": fill_bbl,
		"placed_for_bbl": placed_for_bbl,
		"position_x": global_position.x,
		"position_y": global_position.y,
	}

func load_save_data(data: Dictionary) -> void:
	is_clean          = bool(data.get("is_clean", true))
	custom_name       = str(data.get("custom_name", ""))
	capacity_bbl      = saved_capacity(data, capacity_bbl)
	placed_for_bbl    = float(data.get("placed_for_bbl", capacity_bbl if data.has("position_x") else 0.0))
	batch_data        = data.get("batch_data", {})
	souring_start_day = int(data.get("souring_start_day", 0))
	fill_bbl          = float(data.get("fill_bbl", 0.0))
	if data.has("position_x") and data.has("position_y"):
		global_position = Vector2(data["position_x"], data["position_y"])
	_update_label()

## The size a saved foeder had (old saves stored their 10 BBL already).
static func saved_capacity(data: Dictionary, fallback: float = SourVesselSpec.STARTER_BBL) -> float:
	return float(data.get("capacity_bbl", fallback))

## Rebuild at a new size (SourVesselSpec.build): bigger tun, same spot.
func set_capacity(bbl: float) -> void:
	capacity_bbl = bbl
	apply_size_visual()
	# A bigger foeder has to fit: slide to the nearest clear spot (only when its
	# size changed since it was placed, so a player's layout isn't shuffled).
	if is_inside_tree() and not is_equal_approx(placed_for_bbl, bbl):
		var c := SourVesselSpec.find_spot(self, SourVesselSpec.foot_px("foeder", bbl))
		if c != Vector2.INF:
			global_position = c
			placed_for_bbl = bbl
	_update_label()

var placed_for_bbl: float = 0.0

## Real size (SourVesselSpec.FOEDER_FT): its own Blender sprite set
## ("foeder_15"…) and a footprint to match.
func apply_size_visual() -> void:
	if not is_inside_tree():
		return
	var foot := SourVesselSpec.foot_px("foeder", capacity_bbl)
	var r := foot.x / 2.0
	var art := get_node_or_null("SourArt")
	if art and art.has_method("set_kind"):
		art.set_kind(SourEquipmentArt.sized_kind("foeder", SourVesselSpec.art_size(capacity_bbl)), Vector2(r, r))
	var vis := get_node_or_null("Visual") as Control
	if vis:
		vis.offset_left = -r; vis.offset_top = -r; vis.offset_right = r; vis.offset_bottom = r
	var col := get_node_or_null("Col") as CollisionShape2D
	if col:
		var sh := CircleShape2D.new()
		sh.radius = r
		col.shape = sh
	if _area and _area.get_child_count() > 0:
		var ash := RectangleShape2D.new()
		ash.size = Vector2(foot.x + 100.0, foot.x + 100.0)
		(_area.get_child(0) as CollisionShape2D).shape = ash
	if _valve:
		_valve.valve_offset = Vector2(0, r + 8.0)

# ─── Valve + proximity ───────────────────────────────────────────────────────
func _spawn_valve() -> void:
	_valve = TankValve.new()
	_valve.name = "FrontValve"
	_valve.valve_id = "racking_arm"
	_valve.valve_size = 14.0
	_valve.valve_offset = Vector2(0, 55)   # bottom of the foeder
	add_child(_valve)
	_valve.valve_clicked.connect(func(_v): _open_menu())

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "FoederInteractArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(150, 150)
	col.shape = shape
	_area.add_child(col)
	add_child(_area)
	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)
	_area.input_event.connect(_on_area_input)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("register"):
			vim.register(self, self, get_display_name())

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("unregister"):
			vim.unregister(self)

func _on_area_input(_vp, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_menu()

func interact_from_manager() -> void:
	_open_menu()

# ─── Menu ────────────────────────────────────────────────────────────────────
func _open_menu() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("FoederMenu", true, false) != null:
		return

	var layer := CanvasLayer.new()
	layer.name = "FoederMenu"
	layer.layer = 90
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	bg.anchor_right = 1.0; bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left = -210; panel.offset_right = 210
	panel.offset_top = -190;  panel.offset_bottom = 190
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = get_display_name()
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var status := Label.new()
	status.text = _status_text()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(380, 0)
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status)

	var active_drag = HoseDrag.find_active(get_tree())
	if active_drag != null:
		_add_btn(vbox, "Attach Hose to Valve", func():
			_close(layer)
			active_drag.complete_drag(_valve, self))
	else:
		_add_btn(vbox, "Attach Hose", func():
			_close(layer)
			_start_hose_drag())

	_add_btn(vbox, "Build Parts", func():
		_close(layer)
		_build_parts())

	_add_btn(vbox, "Clean (CIP)", func():
		_close(layer)
		_open_cip())

	_add_btn(vbox, "Move Foeder", func():
		_close(layer)
		var vmm = get_node_or_null("/root/VesselMoveManager")
		if vmm and vmm.has_method("start_move"):
			vmm.start_move(self, SOUR_BOUNDS))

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

# ─── Action callbacks (reuse the brewery systems) ────────────────────────────
func _start_hose_drag() -> void:
	if _valve.port_connected:
		return
	var drag = HoseDrag.new()
	get_tree().current_scene.add_child(drag)
	drag.start_drag(_valve, self)

func _build_parts() -> void:
	var builder = PartsBuilder3D.new()
	builder.name = "PartsBuilder3D"
	builder.source_vessel = self
	builder.source_vessel_label = "%s (Racking Arm)" % get_display_name()
	builder.source_valve_id = _valve.valve_id
	get_tree().current_scene.add_child(builder)

func _open_cip() -> void:
	var popup = CipPopup.new()
	popup.name = "CipPopup"
	get_tree().current_scene.add_child(popup)
	popup.open_for_tank(self)
	popup.cip_complete.connect(func(): clean())
