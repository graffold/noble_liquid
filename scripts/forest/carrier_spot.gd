# carrier_spot.gd — where you swap carriers and move produce (user 11-26).
#   mode "brewery": hooks by the brewery door (outside.tscn). Unload into cold
#     storage (on the books — walking inside does it too), load fruit back OUT
#     of cold storage (e.g. bananas you bought, to take to the pantry), swap
#     basket / backpack / wheelbarrow.
#   mode "hatch": the OG's old hatch beside the cave's back exit, in the still
#     valley (forest). Lower your load straight down to the pantry — with a
#     cleared forest path that's the quick way to stock it, wheelbarrow and
#     all. Park / take the wheelbarrow here.
# The pantry room has the same swap + unload on its shelves (pantry_scene.gd).
extends ForestMenuNode

@export var mode: String = "brewery"

const LOAD_STEP := 20

func _carry():
	return get_node_or_null("/root/CarryState")

func _ready() -> void:
	prompt = "Carrier hooks" if mode == "brewery" else "The OG's hatch"
	zone_size = Vector2(110, 100)
	super._ready()
	var c = _carry()
	if c:
		c.changed.connect(queue_redraw)
	var cs = get_node_or_null("/root/CaveState")
	if mode == "hatch":
		visible = cs != null and cs.spring_found()
		monitoring = visible

func _title() -> String:
	return "Carrier hooks" if mode == "brewery" else "The OG's hatch"

func _subtitle() -> String:
	if mode == "brewery":
		return "Swap what you carry. Fruit you unload here goes in the brewery's cold storage — on the books."
	return "An old trapdoor in the rock, a rope and pulley. It drops straight into the OG's pantry."

func _fill(body: VBoxContainer) -> void:
	var c = _carry()
	if c == null:
		return
	body.add_child(_lbl("Carrying: %s" % _load_text(c), 13, Color(0.85, 0.82, 0.7)))
	if mode == "brewery":
		body.add_child(_btn("Unload into cold storage", func():
			var n: float = c.unload_to_brewery()
			_do("" if n > 0.0 else "Nothing to unload.", "Unloaded %.0f lb into cold storage." % n), c.lots.is_empty()))
		var ci = get_node_or_null("/root/CraftingInventory")
		for it in Carry.CARRY_ITEMS:
			var have := int(ci.get_count(it)) if ci else 0
			if have <= 0:
				continue
			var item: String = it
			var n2 := mini(LOAD_STEP, have)
			body.add_child(_btn("Load %d lb of %s from cold storage  (%d there)" % [n2, Carry.item_name(it), have], func():
				var fit: float = c.add(item, float(n2), false)
				if fit >= 1.0:
					var fs = get_node_or_null("/root/FlavorSupplyState")
					if fs and FruitDB.key_of(item) != "":      # it's as fresh as it was in there
						var was: Dictionary = fs.take_fruit(item, int(round(fit)))
						var lot: Dictionary = c.lots.filter(func(l): return str(l.item) == item)[-1]
						lot.life = minf(float(lot.life), Carry.full_life(item) * float(was["fresh"]))
						lot.wild = float(was["wild"]) > 0.99
					ci.remove(item, int(round(fit)))
				_do("" if fit >= 1.0 else "No room in your %s." % c.tier_name().to_lower(),
						"Loaded %.0f lb of %s." % [fit, Carry.item_name(item)]), c.space_left() < 1.0))
	else:
		var p = get_node_or_null("/root/PantryState")
		var room: float = (p.capacity() - p.stored_lbs()) if p else 0.0
		body.add_child(_lbl("Pantry shelves: %.0f / %.0f lb" % [p.stored_lbs(), p.capacity()] if p else "", 12, Color(0.7, 0.75, 0.8)))
		body.add_child(_btn("Lower it all down to the pantry  (%d min)" % int(Pantry.HATCH_MINUTES), func():
			var n: float = c.unload_to_pantry()
			if n > 0.0:
				var tm = get_node_or_null("/root/TimeManager")
				if tm and tm.has_method("spend_minutes"):
					tm.spend_minutes(Pantry.HATCH_MINUTES)
			_do("" if n > 0.0 else "The shelves are full — dig the pantry out and build more.",
					"Lowered %.0f lb down the hatch%s." % [n, (" — %.0f lb didn't fit" % c.load_lbs()) if c.load_lbs() >= 1.0 else ""]),
				c.lots.is_empty() or room < 1.0))
		body.add_child(_btn("Climb down the ladder into the pantry", func():
			var why: String = c.scene_block_reason(PantryScene.PANTRY_SCENE_PATH)
			if why != "":
				_do(why, "")
				return
			_close()
			var pm = get_node_or_null("/root/PlayerMover")
			if pm:
				pm.go_to(PantryScene.PANTRY_SCENE_PATH, PantryScene.hatch_spawn())))
	body.add_child(_lbl("Carrier", 13, Color(0.9, 0.85, 0.7)))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	for t in Carry.TIER_ORDER:
		var tier: String = t
		var label := "%s (%d lb)" % [c.tier_name(t), int(Carry.TIERS[t].cap)]
		if t == c.tier:
			label += " ✓"
		elif not c.owns(t):
			label += " — " + ("buy: Supplies" if t == "backpack" else "metal shop")
		var b := _btn(label, func(): _do(c.switch_to(tier), "Swapped to the %s." % c.tier_name(tier)),
				c.switch_block_reason(t) != "")
		row.add_child(b)
	body.add_child(row)
	if c.is_wheelbarrow():
		body.add_child(_lbl("The wheelbarrow can't go underground — swap before you head into the cave.", 11, Color(1.0, 0.7, 0.45)))

func _load_text(c) -> String:
	if c.lots.is_empty():
		return "%s, empty (0/%.0f lb)" % [c.tier_name(), c.capacity()]
	var by: Dictionary = {}
	for l in c.lots:
		var k := Carry.item_name(str(l.item)) + (" (green)" if bool(l.green) else "")
		by[k] = float(by.get(k, 0.0)) + float(l.lbs)
	var parts: PackedStringArray = []
	for k in by:
		parts.append("%s %.0f lb" % [k, by[k]])
	return "%s %.0f/%.0f lb — %s" % [c.tier_name(), c.load_lbs(), c.capacity(), ", ".join(parts)]

func _draw() -> void:
	if mode == "brewery":
		# a pegboard of hooks with a basket on it
		draw_rect(Rect2(-26, -34, 52, 40), Color(0.45, 0.32, 0.2))
		for i in 3:
			draw_circle(Vector2(-16 + i * 16, -26), 2.5, Color(0.8, 0.78, 0.7))
		draw_arc(Vector2(-16, -12), 9.0, 0.0, PI, 10, Color(0.75, 0.6, 0.35), 3.0)
		draw_rect(Rect2(6, -22, 14, 18), Color(0.3, 0.42, 0.3))   # backpack
	else:
		# a weathered trapdoor + a pulley frame
		draw_rect(Rect2(-30, -20, 60, 40), Color(0.32, 0.22, 0.14))
		for i in 4:
			draw_line(Vector2(-30, -20 + i * 13), Vector2(30, -20 + i * 13), Color(0.22, 0.15, 0.1), 2.0)
		draw_circle(Vector2(18, 0), 3.0, Color(0.6, 0.58, 0.5))   # ring pull
		draw_line(Vector2(-34, -48), Vector2(-34, 20), Color(0.4, 0.3, 0.2), 4.0)
		draw_line(Vector2(-34, -48), Vector2(0, -48), Color(0.4, 0.3, 0.2), 4.0)
		draw_circle(Vector2(0, -44), 5.0, Color(0.55, 0.5, 0.45))
		draw_line(Vector2(0, -40), Vector2(0, -20), Color(0.75, 0.68, 0.5), 1.5)
