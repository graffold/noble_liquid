# pantry_spot.gd — one walk-up spot in the OG's pantry (pantry_scene.gd). User 11-26.
#   kind "shelf": what's on it (fresh / green / going soft, banana gas warning),
#                 unload your carrier onto it, take a lot back to move it.
#   kind "crate": the OG's stash (once): jars, barrels, grain.
#   kind "rack":  barrels — the cave cellar menu (CaveCellarState) at this
#                 rack's cave cell.
#   kind "hooks": swap basket / backpack (the wheelbarrow can't come down here).
#   kind "dig":   a rock tile next to the floor — dig it out (2 h).
#   kind "build": empty floor — build a shelf or a barrel rack.
extends ForestMenuNode

var tile: Vector2i = Vector2i.ZERO
var kind: String = "shelf"

func _p():
	return get_node_or_null("/root/PantryState")

func _carry():
	return get_node_or_null("/root/CarryState")

func _ready() -> void:
	zone_size = Vector2(PantryScene.TILE + 24.0, PantryScene.TILE + 24.0)
	prompt = {"shelf": "Shelf", "crate": "The OG's crates", "rack": "Barrel rack", "hooks": "Carrier hooks",
			"dig": "Dig out rock", "build": "Empty floor"}.get(kind, "Look")
	super._ready()

func interact_from_manager() -> void:
	if kind == "rack":
		var p = _p()
		var m := CellarMenu.new()
		m.name = "CellarMenu"
		m.cell = p.rack_cell(tile) if p else CaveState.PANTRY_DOOR_CELL
		get_tree().current_scene.add_child(m)
		return
	open_menu()

func _title() -> String:
	return {"shelf": "Pantry shelf", "crate": "The OG's crates", "hooks": "Carrier hooks",
			"dig": "Rock wall", "build": "Empty floor"}.get(kind, "Pantry")

func _subtitle() -> String:
	match kind:
		"shelf": return "Holds %d lb. Cold and dark: ripe fruit keeps about a month." % int(Pantry.SHELF_LBS)
		"crate": return "Dusty crates, stencilled with the OG's initials."
		"dig": return "Packed earth and soft limestone. The OG chalked an X on it."
		"build": return "Room for one more thing."
	return ""

func _fill(body: VBoxContainer) -> void:
	var p = _p()
	var c = _carry()
	if p == null:
		return
	match kind:
		"shelf": _fill_shelf(body, p, c)
		"crate":
			if p.stash_taken:
				body.add_child(_lbl("Empty now. You took everything worth having.", 12, Color(0.7, 0.68, 0.6)))
			else:
				body.add_child(_lbl("Something's still in here…", 12, Color(0.85, 0.82, 0.7)))
				body.add_child(_btn("Go through the crates  (15 min)", func():
					_do(p.take_stash(), "%d glass jars, %d barrels, and sacks of corn, rye and malt — all off the books." % [
							Pantry.STASH_JARS, Pantry.STASH_BARRELS])))
		"hooks":
			body.add_child(_lbl("Carrying: %s" % c.hud_text(), 13, Color(0.85, 0.82, 0.7)))
			var row := HBoxContainer.new()
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			row.add_theme_constant_override("separation", 8)
			for t in ["basket", "backpack"]:
				var tier: String = t
				var label := "%s (%d lb)%s" % [c.tier_name(t), int(Carry.TIERS[t].cap), " ✓" if c.tier == t else ""]
				row.add_child(_btn(label, func(): _do(c.switch_to(tier), "Swapped to the %s." % c.tier_name(tier)),
						c.switch_block_reason(t) != ""))
			body.add_child(row)
			body.add_child(_lbl("The wheelbarrow stays up top — it won't fit down here.", 11, Color(0.7, 0.68, 0.6)))
		"dig":
			body.add_child(_btn("Dig it out  (%d h)" % int(Pantry.DIG_MINUTES / 60.0), _dig_out))
		"build":
			for k in ["shelf", "rack"]:
				var kk: String = k
				var cost: Dictionary = Pantry.SHELF_COST if k == "shelf" else Pantry.RACK_COST
				var what: String = ("Shelf (+%d lb of storage)" % int(Pantry.SHELF_LBS)) if k == "shelf" else "Barrel rack (ages spirit)"
				var why: String = p.build_block_reason(tile, k)
				body.add_child(_btn("Build a %s — %s" % [what, Pantry._cost_text(cost)], _build_here.bind(kk), why != ""))
				if why != "" and why.begins_with("Needs"):
					body.add_child(_lbl(why, 11, Color(0.85, 0.65, 0.45)))

func _fill_shelf(body: VBoxContainer, p, c) -> void:
	var k := Pantry.tkey(tile)
	var lots: Array = p.shelf_lots(k)
	var eth: bool = p.ethylene_at(k)
	body.add_child(_lbl("%.0f / %.0f lb" % [p.shelf_load(k), Pantry.SHELF_LBS], 13, Color(0.85, 0.82, 0.7)))
	if eth:
		body.add_child(_lbl("Bananas on or next to this shelf — ripe fruit here goes off twice as fast (green fruit ripens 3× faster).",
				11, Color(1.0, 0.85, 0.35)))
	for i in lots.size():
		var l: Dictionary = lots[i]
		var idx: int = i
		var rate := Carry.RATE_PANTRY * (Carry.ETHYLENE_MULT if eth and not bool(l.green) else 1.0)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var lb := _lbl("%s%s  %.0f lb — %s" % [Carry.item_name(str(l.item)), " (green)" if bool(l.green) else "", float(l.lbs),
				Carry.lot_status(l, rate)], 12, Color(0.8, 0.8, 0.72))
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lb)
		row.add_child(_btn("Take", func(): _do(p.lot_to_carrier(k, idx), "Back in your %s." % c.tier_name().to_lower())))
		body.add_child(row)
	if lots.is_empty():
		body.add_child(_lbl("Empty.", 12, Color(0.6, 0.6, 0.55)))
	body.add_child(_btn("Unload your %s here  (%.0f lb)" % [c.tier_name().to_lower(), c.load_lbs()], _unload_here,
			c.lots.is_empty() or p.shelf_space(k) < 0.5))

func _dig_out() -> void:
	var p = _p()
	var err: String = p.dig(tile)
	_do(err, "Dug out. New floor to build on.")
	if err == "":
		_close()

func _build_here(kind_to_build: String) -> void:
	var p = _p()
	var err: String = p.build(tile, kind_to_build)
	_do(err, "Built.")
	if err == "":
		_close()

func _unload_here() -> void:
	var p = _p()
	var c = _carry()
	var k := Pantry.tkey(tile)
	var n: float = p.store_lots_at(k, c.lots)
	c.changed.emit()
	var rest := (" — %.0f lb still with you" % c.load_lbs()) if c.load_lbs() >= 1.0 else ""
	_do("" if n > 0.0 else "No room on this shelf.", "Stacked %.0f lb on the shelf%s." % [n, rest])
