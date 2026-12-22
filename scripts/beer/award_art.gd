# award_art.gd
# The full-colour CUP trophies and FEST medals (Blender: tools/blender/awards/picks.py).
# FEST = one medal picture; CUP = a gold, a silver and a bronze trophy.
# Used on the winning beer's label (LiveryCanvas) and on the taproom wall (TaproomWallDecor).
class_name AwardArt
extends RefCounted

const DIR := "res://assets/awards/"

static func is_cup(event: String) -> bool:
	return event in LiveryAwardStamps.CUPS

## Picture name for a result ("irish_fest", "brew_town_usa_gold"), "" if there is no prize.
static func art_id(event: String, medal: String) -> String:
	if is_cup(event):
		var m := medal.to_lower()
		return LiveryAwardStamps.slug(event) + "_" + m if m in ["gold", "silver", "bronze"] else ""
	if event in LiveryAwardStamps.FESTS and medal == "Won":
		return LiveryAwardStamps.slug(event)
	return ""

static func texture(id: String) -> Texture2D:
	var p := DIR + id + ".png"
	return load(p) if id != "" and ResourceLoader.exists(p) else null

static func display_name(event: String, medal: String) -> String:
	return "%s %s trophy" % [event, medal.to_lower()] if is_cup(event) else event + " medal"

## Every prize won, newest first: [{event, medal, beer, year, art}]. `only_beer` = just that beer's.
static func won(only_beer := "") -> Array:
	var out: Array = []
	var ml := Engine.get_main_loop()
	var bs: Node = (ml as SceneTree).root.get_node_or_null("BeerStats") if ml is SceneTree else null
	if bs == null or not (bs.get("beers") is Dictionary):
		return out
	var seen := {}
	for beer in bs.beers:
		if only_beer != "" and str(beer) != only_beer:
			continue
		for a in bs.awards(str(beer)):
			if not (a is Dictionary):
				continue
			var row := {"event": str(a.get("event", "")), "medal": str(a.get("medal", "")),
					"beer": str(beer), "year": int(a.get("year", 1))}
			row["art"] = art_id(row["event"], row["medal"])
			if row["art"] == "" or seen.has(key(row)):
				continue
			seen[key(row)] = true
			out.append(row)
	out.sort_custom(func(x, y): return int(x["year"]) > int(y["year"]))
	return out

## One prize = one key, so the same trophy can't be on the wall twice.
static func key(a: Dictionary) -> String:
	return "%s|%s|%s|%d" % [str(a.get("event", "")), str(a.get("medal", "")), str(a.get("beer", "")), int(a.get("year", 1))]
