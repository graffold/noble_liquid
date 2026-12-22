# livery_award_stamps.gd
# Competition award vinyls for the Livery / Label Maker.
#
# Every FEST and CUP in CupsFestsDatabase gets outlined Cup, Medal, and Ribbon
# stamps. They stay locked until the matching result is recorded:
#   • FEST win  → that fest's Cup, Medal, and Ribbon
#   • CUP Gold / Silver / Bronze → that cup's matching Medal, plus Cup + Ribbon
# Unlocks persist on GameManager.unlocked_award_stamps and are also rebuilt
# from BeerStats award rows so a loaded save stays in sync.
class_name LiveryAwardStamps
extends RefCounted

const PREFIX := "award_"

const FESTS := [
	"Big FEST", "Sweetheart Sour FEST", "Irish FEST", "Pale FEST", "Lager FEST",
	"Kölsch FEST", "Hazy FEST", "Harvest FEST", "Wet Hop FEST", "OktoFEST",
	"Pumpkin FEST", "Czech FEST", "Xmas FEST",
]
const CUPS := [
	"Brew Town USA", "Stars & Steins Cup", "Continental Beer Cup", "Midnight Malt Cup",
	"Wood & Barrel-Aged Beer",
]


static func slug(event_name: String) -> String:
	var s := event_name.to_lower()
	s = s.replace("ö", "o").replace("ä", "a").replace("ü", "u")
	s = s.replace("&", "and")
	var out := ""
	for i in s.length():
		var ch := s[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif out != "" and not out.ends_with("_"):
			out += "_"
	return out.trim_suffix("_")


static func stamp_id(event_name: String, kind: String) -> String:
	return PREFIX + slug(event_name) + "_" + kind


static func is_award_id(id: String) -> bool:
	return id.begins_with(PREFIX)


static func all_ids() -> Array:
	var out: Array = []
	for fest in FESTS:
		for kind in ["cup", "medal", "ribbon"]:
			out.append(stamp_id(fest, kind))
	for cup in CUPS:
		for kind in ["cup", "gold", "silver", "bronze", "ribbon"]:
			out.append(stamp_id(cup, kind))
	return out


static func parse_id(id: String) -> Dictionary:
	if not is_award_id(id):
		return {}
	var body := id.substr(PREFIX.length())
	for fest in FESTS:
		var sl := slug(fest)
		if body.begins_with(sl + "_"):
			return {"event": fest, "kind": body.substr(sl.length() + 1), "family": "fest"}
	for cup in CUPS:
		var sl := slug(cup)
		if body.begins_with(sl + "_"):
			return {"event": cup, "kind": body.substr(sl.length() + 1), "family": "cup"}
	return {}


static func display_name(id: String) -> String:
	var p := parse_id(id)
	if p.is_empty():
		return id.capitalize()
	var kind := str(p["kind"])
	var label := kind.capitalize()
	if kind in ["gold", "silver", "bronze"]:
		label = kind.capitalize() + " Medal"
	return "%s %s" % [str(p["event"]), label]


static func lock_reason(id: String) -> String:
	var p := parse_id(id)
	if p.is_empty():
		return "Locked award stamp."
	var event := str(p["event"])
	var kind := str(p["kind"])
	if str(p["family"]) == "fest":
		return "Win %s to unlock this %s." % [event, kind]
	if kind in ["gold", "silver", "bronze"]:
		return "Earn a %s medal at %s to unlock this stamp." % [kind.capitalize(), event]
	return "Earn a Gold, Silver, or Bronze medal at %s to unlock this %s." % [event, kind]


static func _gm() -> Variant:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("GameManager")
	return null


static func _beer_stats() -> Variant:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("BeerStats")
	return null


static func unlocked_ids() -> Array:
	reconcile()
	var gm = _gm()
	if gm == null:
		return []
	var raw = gm.get("unlocked_award_stamps")
	return (raw as Array).duplicate() if raw is Array else []


static func is_unlocked(id: String) -> bool:
	if not is_award_id(id):
		return true
	return unlocked_ids().has(id)


static func unlock(id: String) -> void:
	if not is_award_id(id):
		return
	var gm = _gm()
	if gm == null:
		return
	var cur: Array = gm.unlocked_award_stamps if gm.get("unlocked_award_stamps") is Array else []
	if not cur.has(id):
		cur.append(id)
		gm.unlocked_award_stamps = cur


static func unlock_fest_win(fest_name: String) -> void:
	for kind in ["cup", "medal", "ribbon"]:
		unlock(stamp_id(fest_name, kind))


static func unlock_cup_medal(cup_name: String, medal: String) -> void:
	var m := medal.to_lower()
	if m not in ["gold", "silver", "bronze"]:
		return
	unlock(stamp_id(cup_name, m))
	unlock(stamp_id(cup_name, "cup"))
	unlock(stamp_id(cup_name, "ribbon"))


## Called from BeerStats.note_award so a recorded result unlocks stamps immediately.
static func note_award(event: String, medal: String) -> void:
	if event in FESTS and medal == "Won":
		unlock_fest_win(event)
	elif event in CUPS:
		unlock_cup_medal(event, medal)


## Rebuild unlocks from persisted stamps + every BeerStats award row.
static func reconcile() -> void:
	var gm = _gm()
	if gm == null:
		return
	var seen := {}
	var cur: Array = gm.unlocked_award_stamps if gm.get("unlocked_award_stamps") is Array else []
	for id in cur:
		seen[str(id)] = true
	var bs = _beer_stats()
	if bs != null and bs.get("beers") is Dictionary:
		var beers: Dictionary = bs.beers
		for beer in beers:
			var awards: Array = beers[beer].get("awards", [])
			for row in awards:
				if not (row is Dictionary):
					continue
				var event := str(row.get("event", ""))
				var medal := str(row.get("medal", ""))
				if event in FESTS and medal == "Won":
					for kind in ["cup", "medal", "ribbon"]:
						seen[stamp_id(event, kind)] = true
				elif event in CUPS and medal.to_lower() in ["gold", "silver", "bronze"]:
					seen[stamp_id(event, medal.to_lower())] = true
					seen[stamp_id(event, "cup")] = true
					seen[stamp_id(event, "ribbon")] = true
	var out: Array = []
	for id in all_ids():
		if seen.has(id):
			out.append(id)
	gm.unlocked_award_stamps = out


static func reset() -> void:
	var gm = _gm()
	if gm != null:
		gm.unlocked_award_stamps = []


## Unit-space polygons for a cup / medal / ribbon stamp.
static func polygons(id: String) -> Array:
	var p := parse_id(id)
	if p.is_empty():
		return []
	# The prize itself (a fest's medal, a cup's trophy) has its own simple picture
	if has_silhouette(id):
		var own := _silhouette(slug(str(p["event"])))
		if not own.is_empty():
			return own
	match str(p["kind"]):
		"cup":
			return _cup()
		"ribbon":
			return _ribbon()
		"gold", "silver", "bronze", "medal":
			return _medal()
		_:
			return _medal()


## Bold one-colour versions of the real awards, simple enough to read on a small
## label (tools/blender/awards/silhouettes.py).
const SILHOUETTES := "res://data/award_silhouettes.json"
static var _sil: Dictionary = {}

static func _silhouette(sl: String, part := "fill") -> Array:
	if _sil.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SILHOUETTES))
		if parsed is Dictionary:
			for k: String in parsed:
				for sub: String in parsed[k]:
					var polys: Array = []
					for flat: Array in parsed[k][sub]:
						var pts := PackedVector2Array()
						for i in range(0, flat.size() - 1, 2):
							pts.append(Vector2(float(flat[i]), float(flat[i + 1])))
						polys.append(pts)
					_sil[k + ":" + sub] = polys
	return _sil.get(sl + ":" + part, [])


## The edges of an award's own silhouette, holes included ([] = a plain stamp).
## The filled pieces are cut through their holes, so they can't be outlined themselves.
static func outline_rings(id: String) -> Array:
	return _silhouette(slug(str(parse_id(id)["event"])), "outline") if has_silhouette(id) else []


static func has_silhouette(id: String) -> bool:
	var p := parse_id(id)
	return not p.is_empty() and str(p["kind"]) == ("medal" if str(p["family"]) == "fest" else "cup")


static func _oval(c: Vector2, rx: float, ry: float, steps: int = 22) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps):
		var a := TAU * float(i) / float(steps)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


static func _cup() -> Array:
	# Trophy cup: bowl, two handles, stem, and a stepped base.
	var bowl := PackedVector2Array()
	bowl.append(Vector2(-0.28, -0.28))
	bowl.append(Vector2(0.28, -0.28))
	bowl.append(Vector2(0.22, -0.02))
	bowl.append(Vector2(0.14, 0.10))
	bowl.append(Vector2(-0.14, 0.10))
	bowl.append(Vector2(-0.22, -0.02))
	var left_h := PackedVector2Array([
		Vector2(-0.28, -0.22), Vector2(-0.42, -0.18), Vector2(-0.46, -0.02),
		Vector2(-0.40, 0.10), Vector2(-0.28, 0.06), Vector2(-0.32, -0.04),
		Vector2(-0.34, -0.14),
	])
	var right_h := PackedVector2Array()
	for v in left_h:
		right_h.append(Vector2(-v.x, v.y))
	return [
		bowl,
		left_h,
		right_h,
		PackedVector2Array([Vector2(-0.05, 0.10), Vector2(0.05, 0.10), Vector2(0.05, 0.28), Vector2(-0.05, 0.28)]),
		PackedVector2Array([Vector2(-0.18, 0.28), Vector2(0.18, 0.28), Vector2(0.22, 0.38), Vector2(-0.22, 0.38)]),
		PackedVector2Array([Vector2(-0.26, 0.38), Vector2(0.26, 0.38), Vector2(0.26, 0.48), Vector2(-0.26, 0.48)]),
	]


static func _medal() -> Array:
	# Round medal with a top loop and two ribbon tails.
	return [
		_oval(Vector2(0.0, 0.08), 0.28, 0.28, 28),
		_oval(Vector2(0.0, -0.28), 0.08, 0.08, 16),
		PackedVector2Array([
			Vector2(-0.10, -0.22), Vector2(-0.02, -0.22), Vector2(-0.08, 0.02), Vector2(-0.20, 0.46),
			Vector2(-0.30, 0.40), Vector2(-0.16, -0.02),
		]),
		PackedVector2Array([
			Vector2(0.10, -0.22), Vector2(0.02, -0.22), Vector2(0.08, 0.02), Vector2(0.20, 0.46),
			Vector2(0.30, 0.40), Vector2(0.16, -0.02),
		]),
	]


static func _ribbon() -> Array:
	# Award ribbon: a draped band with a center knot and two swallowtail streamers.
	var band := PackedVector2Array()
	var steps := 16
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		band.append(Vector2(lerpf(-0.46, 0.46, t), -0.28 + sin(t * PI) * 0.08))
	for i in range(steps, -1, -1):
		var t := float(i) / float(steps)
		band.append(Vector2(lerpf(-0.46, 0.46, t), -0.10 + sin(t * PI) * 0.08))
	return [
		band,
		PackedVector2Array([Vector2(-0.10, -0.12), Vector2(0.10, -0.12), Vector2(0.08, 0.06), Vector2(-0.08, 0.06)]),
		PackedVector2Array([
			Vector2(-0.08, 0.04), Vector2(-0.02, 0.04), Vector2(-0.10, 0.48), Vector2(-0.22, 0.40), Vector2(-0.16, 0.22),
		]),
		PackedVector2Array([
			Vector2(0.08, 0.04), Vector2(0.02, 0.04), Vector2(0.10, 0.48), Vector2(0.22, 0.40), Vector2(0.16, 0.22),
		]),
	]
