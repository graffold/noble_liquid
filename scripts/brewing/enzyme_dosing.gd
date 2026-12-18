# enzyme_dosing.gd
# Small stateless helper that runs the shared EnzymePourMinigame for one enzyme
# dose: checks stock, pauses the tree for the pour, consumes the poured oz, and
# reports the result. Used by every stage's dosing panel so the flow is identical
# whether you're at the mash, the whirlpool, or the fermentor.
class_name EnzymeDosing

## Oz of `enzyme_id` currently in stock.
static func stock_oz(host: Node, enzyme_id: String) -> float:
	var e := EnzymeDatabase.get_by_id(enzyme_id)
	if e.is_empty():
		return 0.0
	var ii = host.get_node_or_null("/root/IngredientInventory")
	return float(ii.get(e["inv_var"])) if ii else 0.0

## Launch the pour for `enzyme_id`. On a confirmed pour the poured oz is consumed
## and on_complete(strength: float, oz: float) is called. Returns the pour node, or
## null if there's no stock. The tree is paused for the pour; its prior pause state
## is restored when the pour closes (confirm OR cancel).
static func launch(host: Node, enzyme_id: String, batch_bbl: float, subtitle: String, on_complete: Callable) -> Node:
	var e := EnzymeDatabase.get_by_id(enzyme_id)
	if e.is_empty():
		return null
	var ii = host.get_node_or_null("/root/IngredientInventory")
	var avail: float = float(ii.get(e["inv_var"])) if ii else 0.0
	if avail <= 0.0:
		return null

	var rate: float = float(e.get("dose_per_bbl", 5.0))
	var tree := host.get_tree()
	var was_paused: bool = tree.paused
	tree.paused = true

	var pour := EnzymePourMinigame.new()
	pour.name = "EnzymePourMinigame"
	# Configure BEFORE add_child — _ready() builds the UI synchronously on add, so
	# start() must have set target/stock/title/accent by then.
	pour.start({
		"target_oz": rate * batch_bbl,
		"batch_bbl": batch_bbl,
		"available_oz": avail,
		"rate_per_bbl": rate,
		"title": "Pour %s (%s)" % [e.get("brand", ""), e.get("real_name", "")],
		"subtitle": subtitle,
		"accent": e.get("color", "8fd0ff"),
	})
	tree.root.add_child(pour)
	pour.pour_complete.connect(func(acc: float, oz: float):
		if ii:
			ii.set(e["inv_var"], maxf(0.0, float(ii.get(e["inv_var"])) - oz))
			if ii.has_signal("inventory_changed"):
				ii.inventory_changed.emit()
		tree.paused = was_paused
		on_complete.call(acc, oz)
	)
	pour.pour_cancelled.connect(func():
		tree.paused = was_paused
	)
	return pour
