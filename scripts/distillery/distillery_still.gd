# distillery_still.gd — the still inside the legal distillery (distillery.tscn). It's the hidden still's
# own menu (moonshine_still.gd) working for DistilleryState: no suspicion, no pump and no charred wood.
extends "res://scripts/forest/moonshine_still.gd"

func _ms():
	return get_node_or_null("/root/DistilleryState")

func _group() -> String:
	return "distillery_still"

func _title() -> String:
	return "The Distillery"

func _build_top(ms) -> void:
	if ms.shut_reason() != "":
		_body.add_child(_lbl(ms.shut_reason(), 13, Color(1.0, 0.6, 0.45)))
	_body.add_child(_lbl("Everything in here is on the books: your own grain, 2-row malt, town water and gas.", 12, Color(0.7, 0.7, 0.65)))

func _build_stock(ms) -> void:
	var lots: PackedStringArray = []
	for e in ms.jar_entries():
		lots.append("%s %d★, %d quarts" % [e.name, int(e.star), int(e.n)])
	_body.add_child(_lbl("In the tanks: %s." % (";  ".join(lots) if not lots.is_empty() else "nothing yet"), 13, Color(0.85, 0.85, 0.8)))
	if not lots.is_empty():
		_body.add_child(_lbl("Take it to the bottling bench to give it a label.", 11, Color(0.7, 0.72, 0.62)))
