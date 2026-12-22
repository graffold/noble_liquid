# fest_venues.gd — WHERE you hold a FEST when it's your turn to host.
#
# Every place you own can offer spots: its front lot (big or small, whatever land your
# building additions left free) and its taproom, with the tables put away. The morning
# prompt lists them and the player picks one.
#
# Only the main brewery exists today. When the Heights taprooms can be bought, add them to
# places() with their own lot depth and taproom size: the picker shows them by itself.
class_name FestVenues
extends RefCounted

const MAIN := "brewery"
const DOOR := Vector2(1850, 622)         # in front of the big gable (outside.tscn coordinates)
const GABLE := 222.0                     # the big gable stands this far out from the south wall, and moves with it
const LOT_END := 1980.0                  # the FEST may close the street and use the far verge
const BIG_LOT := 1240.0                  # land each layout needs, front to back
const SMALL_LOT := 880.0
const TAPROOM := Vector2(1200, 800)      # the taproom before additions
const SQUARES_PER_STEP := 8              # this many squares built onto it make it 100 px wider
const MAX_STEPS := 6
const RIVALS := {"lot": 8, "yard": 6, "taproom": 4, "big_taproom": 6}      # tents for visiting breweries

static func _node(n: String):
	return Engine.get_main_loop().root.get_node_or_null(n)

## The places you own that could host: [{ id, name }].
static func places() -> Array:
	return [{"id": MAIN, "name": HomeBrewery.brewery_name()}]

## Where the festival ground starts: the front of the building, or of whatever you built
## out over the lot (rooms or an outside tank farm).
static func front_y() -> float:
	var y := DOOR.y
	var grid = _node("SiteGrid")
	if grid:
		for cell in grid.claimed_squares("brewery"):
			var r: Rect2 = grid.out_cell_rect(cell)
			y = _past(y, r, GABLE if absf(r.get_center().x - DOOR.x) < 250.0 else 30.0)
	var tf := load("res://scripts/brewing/tank_farm_placer.gd")
	for at in tf.placements:
		y = _past(y, Rect2(at, Vector2(tf.MOD_W, tf.MOD_H)))
	return y

static func _past(y: float, r: Rect2, gap := 30.0) -> float:
	var on_lot := r.end.x > DOOR.x - FestGrounds.HALF_W and r.position.x < DOOR.x + FestGrounds.HALF_W and r.end.y > DOOR.y - 60.0
	return maxf(y, r.end.y + gap) if on_lot else y

static func free_depth() -> float:
	return LOT_END - front_y()

## The taproom's size on a FEST day: additions on the taproom side make it wider.
static func taproom_size() -> Vector2:
	var n := 0
	var grid = _node("SiteGrid")
	if grid:
		for cell in grid.claimed_squares("brewery"):
			if grid.interior_cell_rect("brewery", cell).position.x >= 1150.0:
				n += 1
	return TAPROOM + Vector2(100.0 * mini(n / SQUARES_PER_STEP, MAX_STEPS), 0)

## Everything on offer: [{ id, place, kind: "lot"/"yard"/"taproom", title, note, ok }].
static func spots() -> Array:
	var out: Array = []
	var many := places().size() > 1
	for p in places():
		var pre := "%s: " % p["name"] if many else ""
		var room := free_depth()
		var tent := " (heated tent)" if BreweryVenue.is_cold(int(_node("TimeManager").month)) else ""
		if room >= BIG_LOT:
			out.append(_spot(p, "lot", pre + "Front lot" + tent, "%d brewery tents. The biggest crowd." % RIVALS["lot"]))
		elif room >= SMALL_LOT:
			out.append(_spot(p, "yard", pre + "Small front lot" + tent, "Your additions took some land, so it's %d brewery tents." % RIVALS["yard"]))
		else:
			out.append(_spot(p, "lot", pre + "Front lot", "No room left: your building fills it.", false))
		out.append(_spot(p, "taproom", pre + "Inside your taproom", "Tables put away, %d brewery tents indoors. Taproom is closed to regulars today." % rivals("taproom")))
	return out

static func _spot(p: Dictionary, kind: String, title: String, note: String, ok := true) -> Dictionary:
	return {"id": "%s/%s" % [p["id"], kind], "place": p["id"], "kind": kind, "title": title, "note": note, "ok": ok}

static func rivals(kind: String) -> int:
	return RIVALS["big_taproom" if kind == "taproom" and taproom_size().x >= 1400.0 else kind]

static func spot(id: String) -> Dictionary:
	for s in spots():
		if s["id"] == id and s["ok"]:
			return s
	return {}

## What you get if you don't choose: last time's spot if it still fits, or the first that does.
static func pick(wanted: String) -> Dictionary:
	var s := spot(wanted)
	if not s.is_empty():
		return s
	for o in spots():
		if o["ok"]:
			return o
	return {}
