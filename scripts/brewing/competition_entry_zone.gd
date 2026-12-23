# competition_entry_zone.gd
#
# A fixed marked spot in the brewery's cold storage where the player drops the
# beer they want to ENTER into the next CUP or FEST. Any FULL keg or full case
# pallet sitting in this square is an entry — no menu needed. It also shows a
# live countdown to the next competition.
#
# Read at competition resolution by CupTracker (CUPs, up to 6 entries) and
# FlagshipTracker (FESTs, one entry). Spawned by KegStorageManager into the
# cold-storage area. Added to group "competition_entry_zone".
extends Node2D
class_name CompetitionEntryZone

const SIZE := Vector2(70.0, 70.0)

var _info: Label = null

func _ready() -> void:
	add_to_group("competition_entry_zone")
	# A FLOOR decal (user 12-18: "hard to see [the keg] since the yellow was over
	# it"). The cold-box floor is BreweryBuild's floor layer at z −1; this sits at
	# the same z but later in the tree, so it draws on the floor and UNDER any keg,
	# case or pallet (z ≥ 0) set on it. Its labels keep their own absolute z.
	z_index = -1
	_build_labels()
	_update_countdown()
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		if tm.has_signal("day_changed"):
			tm.day_changed.connect(func(_d, _m, _y): _update_countdown())
		if tm.has_signal("hour_changed"):
			tm.hour_changed.connect(func(_h): _update_countdown())
	# Keep a snapshot of the entries in FlagshipTracker: a fest judged away from
	# the brewery (the awards at the host brewery) reads your entry from it.
	var snap := Timer.new()
	snap.wait_time = 2.0
	snap.autostart = true
	snap.timeout.connect(_snapshot)
	add_child(snap)
	_snapshot.call_deferred()

func _snapshot() -> void:
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and "entry_cache" in ft:
		ft.entry_cache = get_entries()

func _draw() -> void:
	var r := Rect2(-SIZE * 0.5, SIZE)
	# Solid-ish gold floor so it pops on the white cold-room floor (a dropped
	# keg/case still draws on top of it).
	draw_rect(r, Color(0.86, 0.68, 0.20, 0.80), true)          # gold floor
	draw_rect(r, Color(0.95, 0.80, 0.30, 0.90), false, 2.0)    # gold border

func _build_labels() -> void:
	# Labels sit BELOW the square (the room's open floor) and float above
	# everything (absolute z) so the gold decal's z = -1 doesn't hide them.
	var title := Label.new()
	title.text = "🏆 Comp Entry"
	title.add_theme_font_size_override("font_size", 9)
	title.add_theme_color_override("font_color", Color(0.98, 0.88, 0.5))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	title.add_theme_constant_override("outline_size", 4)
	title.position = Vector2(-SIZE.x * 0.5, SIZE.y * 0.5 + 2)
	title.z_index = 60
	title.z_as_relative = false
	add_child(title)

	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 8)
	_info.add_theme_color_override("font_color", Color(0.85, 0.9, 1.0))
	_info.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_info.add_theme_constant_override("outline_size", 4)
	_info.position = Vector2(-SIZE.x * 0.5, SIZE.y * 0.5 + 13)
	_info.z_index = 60
	_info.z_as_relative = false
	add_child(_info)

func _update_countdown() -> void:
	if _info == null:
		return
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	var nxt := CupsFestsDatabase.next_event(int(tm.month), int(tm.day))
	if nxt.is_empty():
		_info.text = ""
		return
	var n: int = int(nxt["days_until"])
	var when := "TODAY!" if n == 0 else ("tomorrow" if n == 1 else "in %d days" % n)
	_info.text = "Next: %s %s — %s" % [str(nxt["kind"]), str(nxt["name"]), when]
	var fh = get_node_or_null("/root/FestHosts")
	if fh and str(nxt["kind"]) == "FEST":
		_info.text += "\nat " + str(fh.host_label(str(nxt["name"])))
	queue_redraw()

## Beers physically placed in the zone right now: [{brand, style, quality}].
## Reads FULL kegs (group "beer_kegs") and full-case pallets (meta
## "packaged_beer_data") whose position falls inside the square.
func get_entries() -> Array:
	var rect := Rect2(global_position - SIZE * 0.5, SIZE)
	var out: Array = []

	for keg in get_tree().get_nodes_in_group("beer_kegs"):
		if not is_instance_valid(keg):
			continue
		if int(keg.get("state")) != BeerKeg.KegState.FULL:
			continue
		# on the square, or riding a pallet that sits on it (a fest pallet: kegs to
		# pour + cases for the table — user 12-18)
		var hp = keg.get("home_pallet")
		var on_pal: bool = hp != null and is_instance_valid(hp) and rect.has_point((hp as Node2D).global_position)
		if not rect.has_point(keg.global_position) and not on_pal:
			continue
		var bd = keg.get("batch_data")
		if bd is Dictionary and str(bd.get("recipe_name", "")) != "":
			out.append({
				"brand":   str(bd.get("recipe_name", "")),
				"style":   str(bd.get("target_style", bd.get("style", ""))),
				"quality": judged_quality(float(keg.get("quality_score")), bd),
				"crowd":   float(keg.get("quality_score")),
			}.merged(FestInventory.batch_info(bd)))

	var scene = get_tree().current_scene
	if scene:
		for pal in scene.find_children("*", "Pallet", true, false):
			if not is_instance_valid(pal) or not pal.has_meta("packaged_beer_data"):
				continue
			if not rect.has_point(pal.global_position):
				continue
			var pd = pal.get_meta("packaged_beer_data")
			if pd is Dictionary and str(pd.get("recipe_name", "")) != "":
				out.append({
					"brand":   str(pd.get("recipe_name", "")),
					"style":   str(pd.get("target_style", pd.get("style", ""))),
					"quality": judged_quality(float(pd.get("total_score", 0.0)), pd),
					"crowd":   float(pd.get("total_score", 0.0)),
				}.merged(FestInventory.batch_info(pd)))
	# Kegs to pour + cases for the table of the SAME beer are one entry, not two
	# (keep its best-judged sample).
	var by_brand := {}
	var order: Array = []
	for e in out:
		var b: String = str(e["brand"])
		if not by_brand.has(b):
			by_brand[b] = e
			order.append(b)
		elif float(e["quality"]) > float(by_brand[b]["quality"]):
			by_brand[b] = e
	var merged: Array = []
	for b in order:
		merged.append(by_brand[b])
	return merged

## Judges taste with their own palate: swap the public flavor swing baked into
## the quality score for the judge's (both stamped on the batch at scoring).
static func judged_quality(quality: float, bd: Dictionary) -> float:
	if quality <= 0.0:
		return quality   # unscored — cup_tracker falls back to the brew log
	return clampf(quality - float(bd.get("flavor_adj", 0.0)) + float(bd.get("judge_flavor_adj", 0.0)), 0.0, 100.0)
