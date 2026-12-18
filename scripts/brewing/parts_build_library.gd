# parts_build_library.gd — Autoload singleton. Register as "PartsBuildLibrary".
# Stores named part build configurations so players don't have to rebuild
# the same assembly over and over.
#
# Each saved build is a graph array — the same format the PartsBuilder3D
# uses when confirming a build:
#   [{ "part_key": String, "parent_graph_idx": int, "parent_port_idx": int }, ...]
#
# The first entry (parent_graph_idx == -1) is the part that connects directly
# to the vessel valve. Each subsequent entry references its parent by index.
extends Node

signal library_changed

## Dictionary of saved builds: { build_name: String -> graph: Array }
var _builds: Dictionary = {}

# ─── Public API ───────────────────────────────────────────────────────────

## Save a build graph with the given name. Overwrites if name already exists.
func save_build(build_name: String, graph: Array) -> void:
	# Deep copy the graph so it's independent of the builder
	var clean_graph: Array = []
	for entry in graph:
		clean_graph.append({
			"part_key": entry.get("part_key", ""),
			"parent_graph_idx": entry.get("parent_graph_idx", -1),
			"parent_port_idx": entry.get("parent_port_idx", 0),
		})
	_builds[build_name] = clean_graph
	library_changed.emit()
	print("[PartsBuildLibrary] Saved build '%s' (%d parts)" % [build_name, clean_graph.size()])

## Load a build graph by name. Returns the graph array, or empty if not found.
func load_build(build_name: String) -> Array:
	if _builds.has(build_name):
		return _builds[build_name].duplicate(true)
	return []

## Delete a saved build by name.
func delete_build(build_name: String) -> void:
	if _builds.has(build_name):
		_builds.erase(build_name)
		library_changed.emit()
		print("[PartsBuildLibrary] Deleted build '%s'" % build_name)

## Rename a saved build.
func rename_build(old_name: String, new_name: String) -> void:
	if _builds.has(old_name) and not _builds.has(new_name):
		_builds[new_name] = _builds[old_name]
		_builds.erase(old_name)
		library_changed.emit()

## Get all saved build names.
func get_build_names() -> Array:
	return _builds.keys()

## Get a summary for display: { name: String, part_count: int, parts_list: String }
func get_build_summaries() -> Array:
	var summaries: Array = []
	for build_name in _builds:
		var graph = _builds[build_name]
		var parts_text: String = ""
		var counts: Dictionary = {}
		for entry in graph:
			var key = entry.get("part_key", "?")
			counts[key] = counts.get(key, 0) + 1
		for key in counts:
			var pdef = PartsDatabase.get_part_by_key(key)
			var display = pdef.display_name if pdef else key
			if parts_text != "":
				parts_text += ", "
			parts_text += "%dx %s" % [counts[key], display]
		summaries.append({
			"name": build_name,
			"part_count": graph.size(),
			"parts_list": parts_text,
		})
	return summaries

## Check if the player has enough parts in inventory to place a saved build.
func can_afford_build(build_name: String) -> bool:
	var graph = load_build(build_name)
	if graph.is_empty():
		return false
	var pi = get_node_or_null("/root/PartsInventory")
	if pi == null:
		return false
	# Count how many of each part the build needs
	var needed: Dictionary = {}
	for entry in graph:
		var key = entry.get("part_key", "")
		if key != "":
			needed[key] = needed.get(key, 0) + 1
	# Check inventory
	for key in needed:
		if pi.get_count(key) < needed[key]:
			return false
	return true

# ─── Save / Load (integrates with SaveSystem) ────────────────────────────

func get_save_data() -> Dictionary:
	return { "builds": _builds.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	if data.has("builds"):
		_builds = data["builds"].duplicate(true)
	library_changed.emit()
