# brewhouse_commerce.gd
# Buy-side already lives on the computer catalog. This helper owns MOVE guards
# and SELL, with the hard invariant that the player always keeps at least one
# brewhouse (`brewhouse_count >= 1`). Selling is blocked when it would drop below 1.
class_name BrewhouseCommerce
extends RefCounted

const SELL_FRACTION := 0.5
const MIN_BREWHOUSES := 1

static func owned_sites(tree: SceneTree) -> Array:
	if tree == null:
		return []
	return tree.get_nodes_in_group("brewhouse_site")

static func brewhouse_count(tree: SceneTree) -> int:
	return owned_sites(tree).size()

## True when selling `site` would still leave at least one brewhouse.
static func can_sell(tree: SceneTree, site: Node) -> bool:
	if site == null or tree == null:
		return false
	if brewhouse_count(tree) <= MIN_BREWHOUSES:
		return false
	return sell_block_reason(tree, site) == ""

static func sell_block_reason(tree: SceneTree, site: Node) -> String:
	if tree == null or site == null:
		return "No brewhouse selected."
	# Invariant: always own ≥ 1 brewhouse.
	if brewhouse_count(tree) <= MIN_BREWHOUSES:
		return "You must keep at least 1 brewhouse."
	if not site_is_idle(site):
		return "Finish the brew and empty every vessel before selling this brewhouse."
	return ""

static func move_block_reason(site: Node) -> String:
	if site == null:
		return "No brewhouse selected."
	if not site_is_idle(site):
		return "Finish the brew and empty every vessel before moving this brewhouse."
	return ""

static func site_is_idle(site: Node) -> bool:
	if site == null:
		return false
	if site.has_method("manager"):
		var mgr = site.manager()
		if mgr != null:
			if bool(mgr.get("is_brewing")):
				return false
			if bool(mgr.get("grain_out_pending")):
				return false
	for v in site.get_children():
		if v == null or not is_instance_valid(v):
			continue
		if "contents_type" in v:
			# Vessel.ContentsType.EMPTY == 0
			if int(v.contents_type) != 0:
				return false
	return true

static func sell_value(site: Node) -> float:
	if site == null:
		return 0.0
	var bbl := int(site.get("size_bbl"))
	return BrewhouseLayout.brewhouse_price(bbl) * SELL_FRACTION

## Sell `site`. Returns "" on success, otherwise a player-facing reason.
static func sell(site: Node) -> String:
	if site == null or not is_instance_valid(site):
		return "No brewhouse selected."
	var tree := site.get_tree()
	var why := sell_block_reason(tree, site)
	if why != "":
		return why
	# Re-check the invariant immediately before mutating.
	if brewhouse_count(tree) <= MIN_BREWHOUSES:
		return "You must keep at least 1 brewhouse."

	var value := sell_value(site)
	var was_primary := bool(site.get("is_primary"))
	var remaining: Array = []
	for s in owned_sites(tree):
		if s != site and is_instance_valid(s):
			remaining.append(s)

	site.remove_from_group("brewhouse_site")
	if site.get_parent():
		site.get_parent().remove_child(site)
	site.free()

	if remaining.is_empty():
		# Should be unreachable because of the invariant; fail closed.
		push_error("[BrewhouseCommerce] sell would leave 0 brewhouses")
		return "You must keep at least 1 brewhouse."

	if was_primary:
		_promote_primary(remaining[0])

	var em = tree.root.get_node_or_null("/root/EconomyManager")
	if em != null and em.has_method("add_money"):
		em.add_money(value)

	var gm = tree.root.get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("show_toast"):
		gm.show_toast("Sold brewhouse for $%d. %d remaining." % [int(value), remaining.size()], 3.5)
	return ""

static func _promote_primary(site: Node) -> void:
	if site == null or not is_instance_valid(site):
		return
	site.set("is_primary", true)
	if site.has_method("_attach_wort_pump"):
		site.call_deferred("_attach_wort_pump")
	# Bought rigs already have SiteInteract; keep it so the promoted rig stays clickable.
	if site.has_method("_setup_site_interaction"):
		var was_primary = site.get("is_primary")
		site.set("is_primary", false)
		site.call("_setup_site_interaction", int(site.get("size_bbl")))
		site.set("is_primary", was_primary)
	var tree := site.get_tree()
	if tree == null or tree.current_scene == null:
		return
	var bhi = tree.current_scene.find_child("BrewhouseInteraction", true, false)
	if bhi is Node2D:
		(bhi as Node2D).global_position = (site as Node2D).global_position
		bhi.set("brewhouse_size_bbl", int(site.get("size_bbl")))
		if "mill_type" in site:
			bhi.set("mill_type", str(site.effective_mill_type()) if site.has_method("effective_mill_type") else str(site.get("mill_type")))
