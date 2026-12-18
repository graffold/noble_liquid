# paint_state.gd — Autoload "PaintState": tank + pipe colours from cave
# minerals (user 12-02, picked: UNLOCK ON FIND + a small pigment cost per paint
# job). Real pigments, really made from these minerals:
#   malachite → malachite green · azurite → azurite blue · cobalt → cobalt blue
#   ochre (iron oxide) → red ochre · manganese → manganese violet
#   zinc → zinc white · gold dust → gold
# Digging a mineral the first time unlocks its colour (CaveState.dig →
# note_mineral). Painting a tank, or all the brewery's pipes, costs ONE of that
# mineral. Painted tanks/pipes are tinted (their art × the colour) and remembered
# by node name, re-applied whenever the brewery loads. Brewery computer → Paint.
extends Node

signal changed

const PIGMENTS := {
	"steel":            {"name": "Bare steel",       "mineral": "",              "color": Color(1, 1, 1)},
	"malachite_green":  {"name": "Malachite green",  "mineral": "malachite",     "color": Color(0.45, 0.85, 0.6)},
	"azurite_blue":     {"name": "Azurite blue",     "mineral": "azurite",       "color": Color(0.5, 0.7, 1.0)},
	"cobalt_blue":      {"name": "Cobalt blue",      "mineral": "cobalt_ore",    "color": Color(0.4, 0.5, 1.0)},
	"red_ochre":        {"name": "Red ochre",        "mineral": "ochre",         "color": Color(1.0, 0.6, 0.45)},
	"manganese_violet": {"name": "Manganese violet", "mineral": "manganese_ore", "color": Color(0.78, 0.6, 0.95)},
	"zinc_white":       {"name": "Zinc white",       "mineral": "zinc_ore",      "color": Color(1.15, 1.15, 1.12)},
	"gold":             {"name": "Gold",             "mineral": "gold_dust",     "color": Color(1.1, 0.9, 0.45)},
}
const ORDER := ["steel", "malachite_green", "azurite_blue", "cobalt_blue", "red_ochre", "manganese_violet", "zinc_white", "gold"]
const COST_PER_JOB := 1
const PAINT_MINUTES := 30.0
const VESSEL_GROUPS := ["fermentor_tanks", "bright_tanks"]

var unlocked: Dictionary = {}      # pigment id -> true
var vessel_paint: Dictionary = {}  # vessel node name -> pigment id
var pipe_paint: String = "steel"

func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv and inv.has_signal("changed"):
		inv.changed.connect(_scan_inventory)

## Holding a pigment's mineral for the first time (dug, panned, bought) unlocks it.
func _scan_inventory() -> void:
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return
	for pid in PIGMENTS:
		var m := String(PIGMENTS[pid]["mineral"])
		if m != "" and not unlocked.has(pid) and int(inv.get_count(m)) > 0:
			note_mineral(m)
			var gm = get_node_or_null("/root/GameManager")
			if gm and gm.has_method("show_toast"):
				gm.show_toast("New paint colour: %s — paint tanks + pipes from the brewery computer (Paint)." % String(PIGMENTS[pid]["name"]), 3.5)

func _on_node_added(n: Node) -> void:
	if n.get_parent() == get_tree().root and String(n.scene_file_path) == "res://scenes/main.tscn":
		_apply_later.call_deferred()

func _apply_later() -> void:
	for i in 3:
		await get_tree().process_frame
	apply_all()

func is_unlocked(pid: String) -> bool:
	return pid == "steel" or unlocked.has(pid)

## A mineral came out of the rock — unlock its colour (returns the new pigment id or "").
func note_mineral(item: String) -> String:
	for pid in PIGMENTS:
		if String(PIGMENTS[pid]["mineral"]) == item and not unlocked.has(pid):
			unlocked[pid] = true
			changed.emit()
			return pid
	return ""

func cost_block(pid: String) -> String:
	if not PIGMENTS.has(pid):
		return "No such colour."
	if not is_unlocked(pid):
		return "Find %s in the cave first." % String(PIGMENTS[pid]["mineral"]).replace("_", " ")
	var m := String(PIGMENTS[pid]["mineral"])
	if m == "":
		return ""
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or int(inv.get_count(m)) < COST_PER_JOB:
		return "Need %d %s for the pigment." % [COST_PER_JOB, m.replace("_", " ")]
	return ""

func _pay(pid: String) -> void:
	var m := String(PIGMENTS[pid]["mineral"])
	var inv = get_node_or_null("/root/CraftingInventory")
	if m != "" and inv:
		inv.remove(m, COST_PER_JOB)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(PAINT_MINUTES)

func paint_vessel(vessel_name: String, pid: String) -> String:
	var why := cost_block(pid)
	if why != "":
		return why
	_pay(pid)
	if pid == "steel":
		vessel_paint.erase(vessel_name)
	else:
		vessel_paint[vessel_name] = pid
	apply_all()
	changed.emit()
	return ""

func paint_pipes(pid: String) -> String:
	var why := cost_block(pid)
	if why != "":
		return why
	_pay(pid)
	pipe_paint = pid
	apply_all()
	changed.emit()
	return ""

func color_of(pid: String) -> Color:
	return Color(PIGMENTS.get(pid, PIGMENTS["steel"])["color"])

## Tanks in the current scene you can paint: [[node name, label], …]
func paintable_vessels() -> Array:
	var out: Array = []
	for g in VESSEL_GROUPS:
		for v in get_tree().get_nodes_in_group(g):
			if is_instance_valid(v) and v.is_inside_tree():
				var label: String = String(v.get("display_name")) if v.get("display_name") != null and String(v.get("display_name")) != "" else String(v.name)
				out.append([String(v.name), label])
	return out

func apply_all() -> void:
	for g in VESSEL_GROUPS:
		for v in get_tree().get_nodes_in_group(g):
			if is_instance_valid(v):
				_tint_vessel(v, color_of(String(vessel_paint.get(String(v.name), "steel"))))
	var pc := color_of(pipe_paint)
	for p in get_tree().get_nodes_in_group("connectable_parts"):
		if is_instance_valid(p) and p is CanvasItem:
			p.self_modulate = pc

## The tank's own art (its baked sprite, or its drawn shell) takes the colour —
## not its labels, fill bar or footprint.
func _tint_vessel(v: Node, c: Color) -> void:
	for ch in v.get_children():
		if ch.name == "Footprint" or ch.name == "Visual":
			continue
		if ch is Sprite2D or ch is Polygon2D:
			(ch as CanvasItem).self_modulate = c

func get_save_data() -> Dictionary:
	return {"unlocked": unlocked.keys(), "vessels": vessel_paint.duplicate(), "pipes": pipe_paint}

func load_save_data(d: Dictionary) -> void:
	unlocked.clear()
	for p in (d.get("unlocked", []) as Array):
		unlocked[String(p)] = true
	vessel_paint = (d.get("vessels", {}) as Dictionary).duplicate()
	pipe_paint = String(d.get("pipes", "steel"))
	changed.emit()

func reset() -> void:
	load_save_data({})
