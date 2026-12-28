# sour_blend_tank.gd — the Sour Warehouse's blending tank (user 12-07; design:
# LB_Sour_Blending_Design.md). Sours are slow and every barrel turns out
# different, so brewers TASTE and BLEND: young beer (still has sugar, carbonates
# the bottle) with old beer (deep, sharp, flat on its own), a sharp barrel cut
# with a soft one, a vinegary barrel diluted into a big clean blend.
#
#   1. BENCH TRIAL — pick shares from every foeder / barrel in the room and TASTE
#      the mix (a pint from each, 15 minutes). The flavor chart + notes show what
#      it comes out as; how precisely you read each note depends on how well you
#      know it (FlavorKnowledge). Change a share → taste again.
#   2. BLEND — pump the shares in (the tank has its own pump + hose kit, so no
#      hoses needed in here). Volumes are real: barrels empty, foeders drop.
#   3. SETTLE — SETTLE_DAYS in the tank (the agitator turns, then stops): the
#      barrel sediment drops out and the young beer's sugar starts working again,
#      which eats the air the pumping picked up. Bottled sooner: a touch cloudy
#      (×0.97). Real gueuze blenders bottle within a day or two; the long wait is
#      in the bottle, not the tank.
#   4. Hose it to the sour bottler like a foeder.
#
# Blend math (mix()): every note is volume-weighted, so faults dilute; residual
# sugar is weighted (→ bottle carbonation: SourTimeline.carbonation); the
# youngest beer sets the blend's age (and a sick beer makes the blend sick); more
# distinct notes than any one part had = a complexity bonus, and young + old
# together (the gueuze idea) another. Never leaves the warehouse (sour in sour).
extends StaticBody2D
class_name SourBlendTank

## The starter tank is 15 BBL (465 gal); bigger ones come in the brewhouse
## sizes, built at the computer (SourVesselSpec, user 12-21).
const CAPACITY_GAL := 465.0          # the starter tank (15 BBL)
const SETTLE_DAYS := 2
const TASTE_MINUTES := 15.0
const TASTE_GAL := 0.125             # a pint from each beer in the trial
const PUMP_MINUTES := 20.0           # per source pumped in
const GAL_PER_BBL := 31.0
const PINTS_PER_GAL := 8.0
const UNSETTLED_MULT := 0.97         # bottled before it settled: a touch cloudy
const BONUS_PER_NOTE := 0.03
const BONUS_NOTES_MAX := 0.09
const BONUS_YOUNG_OLD := 0.05
const OLD_SAVE_O2 := 0.2             # beer pumped in before the tank kept track…
const OLD_SAVE_SRM := 6.0            # …of its air and color

var custom_name: String = ""
var capacity_bbl: float = SourVesselSpec.BLEND_STARTER_BBL
## The size the tank was last placed for (it moves to a clear spot when rebuilt bigger).
var placed_for_bbl: float = SourVesselSpec.BLEND_STARTER_BBL
## What's in the tank: [{label, gal, flavor, age, stage, sugar, start_day}] —
## each part as it was when it was pumped in.
var parts: Array = []
## Brew data for packaging (name, style, scores) — from the biggest part.
var base_batch: Dictionary = {}
var blend_day: int = 0               # day of the last pump-in (the settling clock)
var trials: int = 0                  # bench trials run (for the journal / tests)

var _valve = null
var _area: Area2D = null

func _ready() -> void:
	add_to_group("sour_blend_tanks")
	_spawn_valve()
	_create_proximity_area()
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("get_pending_sour_blend_tank_data"):
		var d: Dictionary = ss.get_pending_sour_blend_tank_data()
		if not d.is_empty():
			load_save_data(d)
	set_capacity.call_deferred(capacity_bbl)
	_update_label()

func get_display_name() -> String:
	return custom_name if custom_name != "" else "Blending Tank"

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

# ─── What could go in ─────────────────────────────────────────────────────────
## Every beer in the warehouse that can go into a blend:
##   [{node, idx (-1 foeder / barrel index), label, gal, age, stage, flavor, sugar, start_day, batch}]
func sources() -> Array:
	var out: Array = []
	var today := _today()
	for f in get_tree().get_nodes_in_group("foeders"):
		if not is_instance_valid(f) or not f.has_beer() or f.fill_bbl <= 0.01:
			continue
		var age: float = f.sour_age()
		out.append({"node": f, "idx": -1, "label": f.get_display_name(), "gal": f.fill_bbl * GAL_PER_BBL,
			"age": age, "stage": String(f.sour_stage().get("key", "")), "flavor": f.current_flavor(),
			"sugar": SourTimeline.sugar(age), "start_day": f.sour_start_day(), "batch": f.batch_data,
			"o2": SourTimeline.FOEDER_O2, "srm": FermentorTank.recipe_srm(f.batch_data)})
	for r in get_tree().get_nodes_in_group("barrel_pallets"):
		if not is_instance_valid(r) or not r.has_method("barrel_flavor"):
			continue
		for i in r.barrels.size():
			if not r.barrel_has_beer(i):
				continue
			var age: float = r.sour_age(i)
			var bd: Dictionary = r.barrels[i].get("batch_data", {})
			out.append({"node": r, "idx": i, "label": "Rack %s · barrel %d (%s)" % [String(r.name).trim_prefix("BarrelPallet"), i + 1, r.spot_feel()],
				"gal": r.available_gal(i), "age": age, "stage": String(r.barrel_stage(i).get("key", "")),
				"flavor": r.barrel_flavor(i), "sugar": SourTimeline.sugar(age),
				"start_day": int(bd.get("sour_start_day", 0)), "batch": bd,
				"o2": r.sour_o2(i), "srm": FermentorTank.recipe_srm(bd)})
	return out

# ─── The blend math ───────────────────────────────────────────────────────────
## items: [{flavor, gal, age, stage, sugar}] → the blend:
##   {gal, flavor, sugar, age, stage, notes (perceptible count), best_single,
##    bonus, carbonation, young_old, mean_age, o2, srm}
static func mix(items: Array) -> Dictionary:
	var total := 0.0
	for it in items:
		total += float(it.gal)
	if total <= 0.0:
		return {"gal": 0.0, "flavor": {}, "sugar": 0.0, "age": 0.0, "stage": "", "notes": 0, "best_single": 0,
			"bonus": 0.0, "carbonation": "", "young_old": false}
	var flavor: Dictionary = {}
	var sug := 0.0
	var youngest := INF
	var stage_young := ""
	var sick := false
	var mean_age := 0.0
	var o2 := 0.0
	var srm := 0.0
	var best_single := 0
	var kinds := {}
	for it in items:
		var w: float = float(it.gal) / total
		var fl: Dictionary = it.flavor
		for k in fl.keys():
			flavor[k] = float(flavor.get(k, 0.0)) + float(fl[k]) * w
		sug += float(it.sugar) * w
		mean_age += float(it.age) * w
		o2 += float(it.get("o2", OLD_SAVE_O2)) * w
		srm += float(it.get("srm", OLD_SAVE_SRM)) * w
		if float(it.age) < youngest:
			youngest = float(it.age)
			stage_young = String(it.stage)
		if String(it.stage) == "sick":
			sick = true
		best_single = maxi(best_single, _perceptible(fl))
		kinds[_age_kind(String(it.stage))] = true
	var n := _perceptible(flavor)
	var bonus := clampf(BONUS_PER_NOTE * float(n - best_single), 0.0, BONUS_NOTES_MAX) if items.size() > 1 else 0.0
	var young_old: bool = kinds.has("young") and kinds.has("old")
	if young_old:
		bonus += BONUS_YOUNG_OLD
	var carb: Array = SourTimeline.carbonation(sug)
	return {"gal": total, "flavor": flavor, "sugar": sug, "age": youngest, "stage": "sick" if sick else stage_young,
		"notes": n, "best_single": best_single, "bonus": bonus, "carbonation": String(carb[0]),
		"carb_mult": float(carb[1]), "young_old": young_old, "mean_age": mean_age, "o2": o2, "srm": srm}

static func _perceptible(fl: Dictionary) -> int:
	var n := 0
	for k in fl.keys():
		if float(fl[k]) >= FlavorProfile.PERCEPTION_THRESHOLD:
			n += 1
	return n

## young = still sweet blending stock; old = deep, sharp, dry.
static func _age_kind(stage_key: String) -> String:
	match stage_key:
		"young", "tart", "funk":
			return "young"
		"old", "mature":
			return "old"
	return "green"

## The quality multiplier a mix would bottle at (stage × carbonation). What blending adds is
## points, not a multiplier (SourFinish).
static func mix_mult(m: Dictionary, settled: bool = true) -> float:
	return SourTimeline.quality_mult_for_key(String(m.stage)) * float(m.get("carb_mult", 1.0)) \
		* (1.0 if settled else UNSETTLED_MULT)

# ─── Bench trial + pumping ────────────────────────────────────────────────────
## picks: [{src (a sources() entry), gal}] → the mix those shares would make,
## with whatever is already in the tank. Costs a pint from each picked beer and
## TASTE_MINUTES. {} if nothing picked.
func bench_trial(picks: Array) -> Dictionary:
	var items: Array = _items_for(picks)
	if items.size() == _tank_items().size():
		return {}
	for p in picks:
		if float(p.gal) > 0.0:
			_draw_from(p.src, TASTE_GAL)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(TASTE_MINUTES)
	trials += 1
	return mix(items)

## What these shares would make on paper — every note is the volume-weighted
## average of the beers (75 % of a 2.0-tart beer + 25 % of an 8.0 = 3.5), with
## whatever is already in the tank. Free: the panel redraws it as the sliders
## move. Tasting (bench_trial) is what tells you the rest — bonuses, fizz, sick.
func preview(picks: Array) -> Dictionary:
	return mix(_items_for(picks))

func _items_for(picks: Array) -> Array:
	var items: Array = _tank_items()
	for p in picks:
		if float(p.gal) <= 0.0:
			continue
		items.append({"flavor": p.src.flavor, "gal": float(p.gal), "age": float(p.src.age), "stage": String(p.src.stage), "sugar": float(p.src.sugar),
			"o2": float(p.src.o2), "srm": float(p.src.srm)})
	return items

## Pump the picked shares into the tank. Returns "" or why not.
func pump_in(picks: Array) -> String:
	var want := 0.0
	for p in picks:
		want += maxf(0.0, float(p.gal))
	if want <= 0.0:
		return "Pick some beer to blend first."
	if fill_gal() + want > capacity_gal() + 0.01:
		return "That's %.0f gal — the tank only has room for %.0f more." % [want, capacity_gal() - fill_gal()]
	var biggest := 0.0
	var n := 0
	for p in picks:
		var g: float = float(p.gal)
		if g <= 0.0:
			continue
		var got := _draw_from(p.src, g)
		if got <= 0.0:
			continue
		n += 1
		parts.append({"label": String(p.src.label), "gal": got, "flavor": (p.src.flavor as Dictionary).duplicate(true),
			"age": float(p.src.age), "stage": String(p.src.stage), "sugar": float(p.src.sugar), "start_day": int(p.src.start_day),
			"o2": float(p.src.o2), "srm": float(p.src.srm)})
		if got > biggest and (base_batch.is_empty() or parts.size() == n):
			biggest = got
			base_batch = (p.src.batch as Dictionary).duplicate(true)
	if n == 0:
		return "Nothing could be pumped."
	blend_day = _today()
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(PUMP_MINUTES * n)
	_update_label()
	return ""

## Take gallons out of a source (foeder or one barrel). Returns gallons got.
func _draw_from(src: Dictionary, gal: float) -> float:
	var node = src.node
	if not is_instance_valid(node):
		return 0.0
	if int(src.idx) < 0:
		return float(node.drain_bbl(gal / GAL_PER_BBL)) * GAL_PER_BBL
	return float(node.drain_barrel_gal(gal, int(src.idx)))

# ─── The tank's own blend ─────────────────────────────────────────────────────
func capacity_gal() -> float:
	return capacity_bbl * GAL_PER_BBL

## Rebuilt at a new size (SourVesselSpec.build): new art + footprint, and if it
## no longer fits where it stands, the nearest clear spot on the floor.
func set_capacity(bbl: float) -> void:
	capacity_bbl = bbl
	apply_size_visual()
	if not is_equal_approx(placed_for_bbl, bbl) and is_inside_tree():
		var spot := SourVesselSpec.find_spot(self, SourVesselSpec.foot_px("blend_tank", bbl))
		if spot != Vector2.INF:
			global_position = spot
		placed_for_bbl = bbl
	_update_label()

func apply_size_visual() -> void:
	var foot := SourVesselSpec.foot_px("blend_tank", capacity_bbl)
	var half := foot / 2.0
	var art := get_node_or_null("SourArt")
	if art and art.has_method("set_kind"):
		art.set_kind(SourEquipmentArt.sized_kind("blend_tank", SourVesselSpec.blend_art_size(capacity_bbl)), half)
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col:
		var sh := RectangleShape2D.new()
		sh.size = foot
		col.shape = sh
	if _area and _area.get_child_count() > 0:
		var ish := RectangleShape2D.new()
		ish.size = foot + Vector2(90, 90)
		(_area.get_child(0) as CollisionShape2D).shape = ish
	if _valve:
		_valve.valve_offset = Vector2(0, half.y + 8.0)

## The size in a save (older saves: the 15 BBL starter).
static func saved_capacity(d: Dictionary) -> float:
	return float(d.get("capacity_bbl", SourVesselSpec.BLEND_STARTER_BBL))

func fill_gal() -> float:
	var g := 0.0
	for p in parts:
		g += float(p.gal)
	return g

func has_beer() -> bool:
	return fill_gal() > 0.05

func days_in_tank() -> int:
	return max(0, _today() - blend_day) if has_beer() and blend_day > 0 else 0

func is_settled() -> bool:
	return has_beer() and days_in_tank() >= SETTLE_DAYS

## Parts as mix() items, aged by their days in the tank (stage only — the flavor
## is set; sealed stainless barely changes it in a week or two).
func _tank_items() -> Array:
	var out: Array = []
	var extra := float(days_in_tank())
	var today := _today()
	for p in parts:
		var age: float = float(p.age) + extra
		var st: String = SourTimeline.stage_key_for(age, int(p.get("start_day", 0)), today)
		out.append({"flavor": p.flavor, "gal": float(p.gal), "age": age, "stage": st, "sugar": float(p.sugar),
			"o2": float(p.get("o2", OLD_SAVE_O2)), "srm": float(p.get("srm", OLD_SAVE_SRM))})
	return out

func blend() -> Dictionary:
	return mix(_tank_items())

## "empty", "active" (agitator turning: settling) or "still".
func visual_state() -> String:
	if not has_beer():
		return "empty"
	return "still" if is_settled() else "active"

func blend_name() -> String:
	if custom_name != "":
		return custom_name
	var base := str(base_batch.get("recipe_name", base_batch.get("name", "House Sour")))
	return ("%s Gueuze-style Blend" if bool(blend().get("young_old", false)) else "%s Blend") % base

# ─── Packaging source interface (CanningRun / PackagingLine) ──────────────────
func pkg_ready() -> bool:
	return has_beer()
func pkg_pints() -> float:
	return fill_gal() * PINTS_PER_GAL
func pkg_draw_pints(p: float) -> float:
	var total := fill_gal()
	if total <= 0.0 or p <= 0.0:
		return 0.0
	var gal: float = minf(p / PINTS_PER_GAL, total)
	var keep := 1.0 - gal / total
	for part in parts:
		part["gal"] = float(part.gal) * keep
	if fill_gal() <= 0.05:
		_empty()
	_update_label()
	return gal * PINTS_PER_GAL
func pkg_batch() -> Dictionary:
	if not has_beer():
		return {}
	var m := blend()
	var b: Dictionary = base_batch.duplicate(true)
	for k in ["cave_notes_prior", "sour_notes_prior", "sour_notes", "barrel_notes"]:
		b.erase(k)
	b["name"] = blend_name()
	b["recipe_name"] = blend_name()
	b["flavor_profile"] = m.flavor
	b["sour_age"] = float(m.age)
	b["sour_stage"] = String(m.stage)
	b["residual_sugar"] = float(m.sugar)
	b.merge(finish_facts(m), true)
	b["blend_score_mult"] = 1.0 if is_settled() else UNSETTLED_MULT
	b["blended"] = true
	b["blend_parts"] = parts.map(func(p): return {"label": p.label, "gal": snappedf(float(p.gal), 0.1), "age": int(p.age)})
	return b
## What SourFinish scores a mix on.
static func finish_facts(m: Dictionary) -> Dictionary:
	return {"sour_age": float(m.age), "sour_mean_age": float(m.mean_age), "sour_o2": float(m.o2), "actual_srm": float(m.srm),
		"blend_bonus": float(m.bonus), "flavor_profile": m.flavor}

## The blend already holds every note it picked up — nothing more to bake in.
func pkg_cave_notes() -> Dictionary:
	return {}
func pkg_display() -> String:
	if not has_beer():
		return get_display_name()
	return "%s (%s)" % [get_display_name(), "settled" if is_settled() else "settling %d/%d days" % [days_in_tank(), SETTLE_DAYS]]

func _empty() -> void:
	parts = []
	base_batch = {}
	blend_day = 0

# ─── Save / load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {"custom_name": custom_name, "parts": parts.duplicate(true), "base_batch": base_batch.duplicate(true),
		"blend_day": blend_day, "trials": trials, "capacity_bbl": capacity_bbl, "placed_for_bbl": placed_for_bbl,
		"position_x": global_position.x, "position_y": global_position.y}

func load_save_data(d: Dictionary) -> void:
	custom_name = str(d.get("custom_name", ""))
	parts = (d.get("parts", []) as Array).duplicate(true)
	base_batch = (d.get("base_batch", {}) as Dictionary).duplicate(true)
	blend_day = int(d.get("blend_day", 0))
	trials = int(d.get("trials", 0))
	capacity_bbl = saved_capacity(d)
	placed_for_bbl = float(d.get("placed_for_bbl", capacity_bbl))
	if d.has("position_x") and d.has("position_y"):
		global_position = Vector2(float(d.position_x), float(d.position_y))
	_update_label()

# ─── Label, valve, proximity ──────────────────────────────────────────────────
func _update_label() -> void:
	var l := get_node_or_null("Label") as Label
	if l == null:
		return
	if not has_beer():
		l.text = "%s\n%d BBL" % [get_display_name(), int(capacity_bbl)]
		return
	var m := blend()
	l.text = "%s\n%.0f gal · %s\n%s" % [get_display_name(), fill_gal(),
		"settled" if is_settled() else "settling %d/%d d" % [days_in_tank(), SETTLE_DAYS], String(SourTimeline._stage_name(String(m.stage)))]

func _spawn_valve() -> void:
	_valve = TankValve.new()
	_valve.name = "FrontValve"
	_valve.valve_id = "racking_arm"
	_valve.valve_size = 14.0
	_valve.valve_offset = Vector2(0, 50)
	add_child(_valve)
	_valve.valve_clicked.connect(func(_v): _open_menu())

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "BlendTankInteractArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(150, 150)
	col.shape = shape
	_area.add_child(col)
	add_child(_area)
	_area.body_entered.connect(func(body):
		if body is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim and vim.has_method("register"):
				vim.register(self, self, get_display_name()))
	_area.body_exited.connect(func(body):
		if body is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim and vim.has_method("unregister"):
				vim.unregister(self))
	_area.input_event.connect(func(_vp, event, _i):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_open_menu())

func interact_from_manager() -> void:
	_open_menu()

# ─── Menu ─────────────────────────────────────────────────────────────────────
func _panel(layer_name: String, half: Vector2) -> Array:
	var layer := CanvasLayer.new()
	layer.name = layer_name
	layer.layer = 90
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	bg.anchor_right = 1.0; bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left = -half.x; panel.offset_right = half.x
	panel.offset_top = -half.y;  panel.offset_bottom = half.y
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.1, 0.12, 0.97)
	sb.border_color = Color(0.55, 0.36, 0.5)          # the tank's plum band
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	layer.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	return [layer, vbox]

func _label(text: String, size := 13, col := Color(0.82, 0.8, 0.74), width := 0.0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if width > 0.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(width, 0)
	return l

func _btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 34)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _status_text() -> String:
	if not has_beer():
		return "Empty. Taste and blend beers from the foeders and barrels."
	var m := blend()
	var lines: Array = ["%s — %.0f / %.0f gal" % [blend_name(), fill_gal(), capacity_gal()]]
	for p in parts:
		lines.append("  • %.0f gal  %s  (%d days old)" % [float(p.gal), String(p.label), int(p.age)])
	lines.append("%s · youngest beer %d days · %s in the bottle" % [
		"Settled" if is_settled() else "Settling %d/%d days" % [days_in_tank(), SETTLE_DAYS],
		int(m.age), String(m.carbonation)])
	return "\n".join(lines)

func _open_menu() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("BlendTankMenu", true, false) != null:
		return
	var pv: Array = _panel("BlendTankMenu", Vector2(250, 220))
	var layer: CanvasLayer = pv[0]
	var vbox: VBoxContainer = pv[1]
	var title := _label(get_display_name(), 20, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	vbox.add_child(_label(_status_text(), 13, Color(0.75, 0.7, 0.58), 460))
	_btn(vbox, "Bench trial & blend…", func():
		layer.queue_free()
		open_blend_panel())
	var active_drag = HoseDrag.find_active(get_tree())
	if active_drag != null:
		_btn(vbox, "Attach Hose to Valve", func():
			layer.queue_free()
			active_drag.complete_drag(_valve, self))
	else:
		_btn(vbox, "Attach Hose (to the bottler)", func():
			layer.queue_free()
			if _valve.port_connected:
				return
			var drag = HoseDrag.new()
			get_tree().current_scene.add_child(drag)
			drag.start_drag(_valve, self))
	_btn(vbox, "Close", func(): layer.queue_free())
	scene.add_child(layer)

# ─── The bench-trial panel ────────────────────────────────────────────────────
# Every beer gets a little spider chart on the SAME note spokes, lined up in a
# row with its share slider; the big chart shows the blend you last tasted over
# the one before it (dashed) and the parts you picked (thin, in their colours).
# The notes table says, for each note, which beer has the most and the least of
# it — pour more of one or less of the other to push it up or down.

const PART_COLORS := [Color(0.38, 0.72, 0.98), Color(0.98, 0.78, 0.32), Color(0.55, 0.88, 0.45),
	Color(0.88, 0.5, 0.9), Color(0.98, 0.52, 0.45), Color(0.42, 0.88, 0.82), Color(0.8, 0.8, 0.8), Color(0.68, 0.58, 0.98)]
const BLEND_COLOR := Color(0.95, 0.42, 0.2)
const AXES_MAX := 8

## How well the player reads a note: numbers once it's Familiar, words before.
func _read_note(key: String, v: float, words_only := false) -> String:
	var fk = get_node_or_null("/root/FlavorKnowledge")
	var tier: int = int(fk.tier_of(key)) if fk and fk.has_method("tier_of") else 0
	if tier >= 2 and not words_only:   # FlavorKnowledge.Tier.FAMILIAR
		return "%.2f" % v
	if v < FlavorProfile.PERCEPTION_THRESHOLD:
		return "barely"
	return "faint" if v < 0.25 else ("light" if v < 0.45 else ("clear" if v < 0.7 else "strong"))

## The note spokes every chart shares: the strongest notes across these beers.
static func blend_axes(flavors: Array, n: int = AXES_MAX) -> Array:
	var best := {}
	for fl in flavors:
		for k in (fl as Dictionary).keys():
			best[k] = maxf(float(best.get(k, 0.0)), float(fl[k]))
	var keys: Array = best.keys().filter(func(k): return float(best[k]) >= FlavorProfile.PERCEPTION_THRESHOLD * 0.67)
	keys.sort_custom(func(a, b): return float(best[a]) > float(best[b]))
	if keys.size() < 3:
		var rest: Array = best.keys().filter(func(k): return not keys.has(k))
		rest.sort_custom(func(a, b): return float(best[a]) > float(best[b]))
		for k in rest:
			if keys.size() >= 3:
				break
			keys.append(k)
	for k in ["tart", "barnyard", "wood"]:
		if keys.size() >= 3:
			break
		if not keys.has(k):
			keys.append(k)
	return keys.slice(0, n)

func describe_mix(m: Dictionary) -> String:
	if m.is_empty() or float(m.gal) <= 0.0:
		return ""
	var fl: Dictionary = m.flavor
	var keys: Array = fl.keys().filter(func(k): return float(fl[k]) >= FlavorProfile.PERCEPTION_THRESHOLD)
	keys.sort_custom(func(a, b): return float(fl[a]) > float(fl[b]))
	var notes: Array = keys.map(func(k): return "%s (%s)" % [NoteSpiderChart.note_name(String(k)), _read_note(String(k), float(fl[k]), true)])
	var lines: Array = []
	lines.append("Tastes of: " + (", ".join(notes) if not notes.is_empty() else "not much"))
	if String(m.stage) == "sick":
		lines.append("Youngest beer: %d days — and one beer is sick (ropy), so the whole blend is. Leave it out or wait." % int(m.age))
	else:
		lines.append("Youngest beer: %d days (%s)" % [int(m.age), SourTimeline._stage_name(String(m.stage))])
	lines.append("Sugar left %.0f%% → %s after it conditions in the bottle (~6 months)%s" % [float(m.sugar) * 100.0, String(m.carbonation),
		" — too much: bottles will gush" if String(m.carbonation) == "gusher risk" else (" — needs young beer to carbonate" if String(m.carbonation) == "flat" else "")])
	if int(m.notes) > int(m.best_single):
		lines.append("More going on than any one beer alone (+%d notes)" % (int(m.notes) - int(m.best_single)))
	if bool(m.young_old):
		lines.append("Young and old together — the gueuze idea: sugar from the young, depth from the old")
	var c := SourFinish.check(finish_facts(m))
	lines.append("%s  (+%.1f of the last %.0f points)%s" % [SourFinish.clue(c), float(c["pts"]), SourFinish.BONUS,
		"" if mix_mult(m) >= 1.0 else " · bottling quality x%.2f" % mix_mult(m)])
	return "\n".join(lines)

func open_blend_panel() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("BlendPanel", true, false) != null:
		return
	var pv: Array = _panel("BlendPanel", Vector2(615, 340))
	var layer: CanvasLayer = pv[0]
	var vbox: VBoxContainer = pv[1]
	vbox.add_theme_constant_override("separation", 5)
	var room := capacity_gal() - fill_gal()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	vbox.add_child(head)
	head.add_child(_label("Bench trial — set the shares and watch the blend move, then taste it (a pint of each, %d min)" % int(TASTE_MINUTES), 14, Color.WHITE))
	head.add_child(_label("Room in the tank: %.0f gal%s" % [room, " (holds %.0f gal of blend)" % fill_gal() if has_beer() else ""], 11, Color(0.7, 0.68, 0.6)))

	var srcs := sources()
	var in_tank: Array = _tank_items()
	var tank_fl: Dictionary = mix(in_tank).flavor if not in_tank.is_empty() else {}
	var flavors: Array = srcs.map(func(s): return s.flavor)
	if not tank_fl.is_empty():
		flavors.append(tank_fl)
	var axes: Array = blend_axes(flavors)
	var chart_max := NoteSpiderChart.fit_scale(flavors)

	# ── the row of beers ──
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(1196, 200)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	scroll.add_child(row)
	var picks: Array = []
	var ci := 0
	if srcs.is_empty():
		row.add_child(_label("No beer in the foeders or barrels to blend.", 13))
	if not tank_fl.is_empty():
		row.add_child(_card("Already in the tank", "%.0f gal of blend" % fill_gal(), tank_fl, Color(0.85, 0.85, 0.85), axes, chart_max, null))
	# the big chart + table, so the sliders can redraw them
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 14)
	var big := NoteSpiderChart.new()
	big.custom_minimum_size = Vector2(360, 300)
	big.label_size = 11
	big.label_pad = 52.0
	bottom.add_child(big)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(810, 0)
	right.add_theme_constant_override("separation", 3)
	bottom.add_child(right)
	var table := GridContainer.new()
	table.columns = 3
	table.add_theme_constant_override("h_separation", 22)
	table.add_theme_constant_override("v_separation", 0)
	right.add_child(table)
	var result := _label("The chart is the math. Taste it to find out how it really drinks.", 11, Color(0.88, 0.84, 0.72), 800)
	right.add_child(result)
	var state := {"tasted": {}}
	var tank_gal := fill_gal()

	var redraw := func():
		var live: Dictionary = preview(picks)
		var total: float = float(live.get("gal", 0.0))
		for p in picks:
			(p.val as Label).text = "%d gal · %d%%" % [int(p.gal), int(round(float(p.gal) / total * 100.0))] if total > 0.0 and float(p.gal) > 0.0 else "0 gal"
		var L: Array = []
		for p in picks:
			if float(p.gal) > 0.0:
				L.append({"values": p.src.flavor, "color": p.color, "width": 1.0})
		if not (state.tasted as Dictionary).is_empty():
			L.append({"values": state.tasted, "color": Color(0.75, 0.75, 0.75, 0.9), "dashed": true, "width": 1.5})
		var lf: Dictionary = live.get("flavor", {})
		if total > 0.0:
			L.append({"values": lf, "color": BLEND_COLOR, "fill": true, "width": 2.5})
		big.score_values = lf if total > 0.0 else {}
		big.score_color = BLEND_COLOR
		big.set_chart(axes, L, chart_max)
		_fill_table(table, axes, picks, lf, total, tank_gal, tank_fl, state.tasted)

	for s in srcs:
		var col: Color = PART_COLORS[ci % PART_COLORS.size()]
		ci += 1
		var pick := {"src": s, "gal": 0.0, "color": col}
		picks.append(pick)
		var info := "%s · %d days · %.0f gal" % [SourTimeline._stage_name(String(s.stage)), int(s.age), float(s.gal)]
		var card := _card(String(s.label), info, s.flavor, col, axes, chart_max, pick)
		row.add_child(card)
		var sl: HSlider = card.get_meta("slider")
		sl.max_value = floorf(minf(float(s.gal), room))
		pick["val"] = card.get_meta("value")
		sl.value_changed.connect(func(v):
			pick["gal"] = v
			if not (state.tasted as Dictionary).is_empty() and not result.text.begins_with("(Changed"):
				result.text = "(Changed — taste it again.)\n" + result.text
			redraw.call())

	vbox.add_child(bottom)
	var key := _label("Orange: the blend, moving with the shares (scores 0-10) · thin lines: the beers in it · dashed: the last one you tasted", 10, Color(0.6, 0.6, 0.56))
	right.add_child(key)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	right.add_child(buttons)
	_btn(buttons, "Taste the blend", func():
		var m := bench_trial(picks)
		if m.is_empty():
			result.text = "Pick some beer first."
			return
		state["tasted"] = m.flavor
		result.text = describe_mix(m)
		redraw.call())
	_btn(buttons, "Blend it (pump into the tank)", func():
		var why := pump_in(picks)
		var gm = get_node_or_null("/root/GameManager")
		if why != "":
			result.text = why
			return
		if gm and gm.has_method("show_toast"):
			gm.show_toast("Blended %.0f gal of %s — it settles in %d days." % [fill_gal(), blend_name(), SETTLE_DAYS], 4.0)
		layer.queue_free())
	_btn(buttons, "Close", func(): layer.queue_free())
	redraw.call()
	scene.add_child(layer)

## One beer's card: name, its own little spider chart, and (pick != null) a share slider.
func _card(title: String, info: String, flavor: Dictionary, col: Color, axes: Array, chart_max: float, pick) -> PanelContainer:
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.15, 0.17)
	sb.border_color = col
	sb.border_width_top = 3
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(6)
	card.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	card.add_child(v)
	var t := _label(title, 11, col)
	t.custom_minimum_size = Vector2(158, 0)
	t.clip_text = true
	v.add_child(t)
	v.add_child(_label(info, 10, Color(0.68, 0.66, 0.6)))
	var ch := NoteSpiderChart.new()
	ch.custom_minimum_size = Vector2(158, 122)
	ch.label_size = 9
	ch.label_pad = 22.0
	ch.show_names = false
	ch.score_values = flavor
	ch.score_color = col
	ch.set_chart(axes, [{"values": flavor, "color": col, "fill": true, "width": 1.5}], chart_max)
	v.add_child(ch)
	if pick != null:
		var h := HBoxContainer.new()
		v.add_child(h)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.step = 1.0
		sl.custom_minimum_size = Vector2(80, 18)
		sl.focus_mode = Control.FOCUS_ALL
		h.add_child(sl)
		var val := _label("0 gal", 10)
		val.custom_minimum_size = Vector2(76, 0)
		h.add_child(val)
		card.set_meta("slider", sl)
		card.set_meta("value", val)
	return card

## Note | the blend's score | how it adds up (each beer's score × its share),
## and which beer to pour more of to push it up or down.
func _fill_table(table: GridContainer, axes: Array, picks: Array, live: Dictionary, total: float,
		tank_gal: float, tank_fl: Dictionary, tasted: Dictionary) -> void:
	for ch in table.get_children():
		ch.queue_free()
	for h in ["Note", "Blend", "How it adds up (score × share)  ·  more / less"]:
		table.add_child(_label(h, 10, Color(0.62, 0.6, 0.55)))
	for k in axes:
		table.add_child(_label(NoteSpiderChart.note_name(String(k)), 11, Color(0.88, 0.86, 0.8)))
		var b := NoteSpiderChart.score(float(live.get(k, 0.0)))
		var bl := ("%.1f" % b) if total > 0.0 else "—"
		if total > 0.0 and not tasted.is_empty():
			var d := b - NoteSpiderChart.score(float(tasted.get(k, 0.0)))
			if absf(d) >= 0.1:
				bl += " (%s%.1f)" % ["+" if d > 0 else "", d]
		table.add_child(_label(bl, 11, BLEND_COLOR))
		var rt := RichTextLabel.new()
		rt.bbcode_enabled = true
		rt.fit_content = true
		rt.scroll_active = false
		rt.autowrap_mode = TextServer.AUTOWRAP_OFF
		rt.custom_minimum_size = Vector2(660, 0)
		rt.add_theme_font_size_override("normal_font_size", 11)
		var parts: Array = []
		if total > 0.0 and tank_gal > 0.0:
			parts.append("[color=#d9d9d9]tank %.1f×%d%%[/color]" % [NoteSpiderChart.score(float(tank_fl.get(k, 0.0))), int(round(tank_gal / total * 100.0))])
		var hi = null
		var lo = null
		for p in picks:
			var x := float((p.src.flavor as Dictionary).get(k, 0.0))
			if total > 0.0 and float(p.gal) > 0.0:
				parts.append("[color=#%s]%.1f×%d%%[/color]" % [(p.color as Color).to_html(false), NoteSpiderChart.score(x), int(round(float(p.gal) / total * 100.0))])
			if hi == null or x > float((hi.src.flavor as Dictionary).get(k, 0.0)):
				hi = p
			if lo == null or x < float((lo.src.flavor as Dictionary).get(k, 0.0)):
				lo = p
		var txt := " + ".join(parts) if not parts.is_empty() else "[color=#888888]set some shares[/color]"
		if hi != null and float((hi.src.flavor as Dictionary).get(k, 0.0)) >= 0.03:
			txt += "   [color=#8a8a80]·[/color] more: [color=#%s]%s[/color]" % [(hi.color as Color).to_html(false), String(hi.src.label)]
			if lo != null and lo != hi:
				txt += "  less: [color=#%s]%s[/color]" % [(lo.color as Color).to_html(false), String(lo.src.label)]
		rt.text = txt
		table.add_child(rt)
