# nursery_art.gd — the Blender-rendered hop nursery art (tools/blender/hop_nursery/).
#
# Every sprite is rendered through the game's projection at 2× the game's
# 54.7 px/m, with an ANCHOR pixel = where the world origin lands (a bed's centre
# on the floor, the greenhouse footprint centre, the room centre). nursery_art
# loads the per-target JSON (assets/hop_nursery/<target>.json) and hands out
# Sprite2Ds already offset so the anchor sits on the node's origin.
#
# Growth: greenhouse beds pick a stage from GreenhouseState.growth() and
# is_ripe(); hop breeding slots pick one from days growing / mature_days().
class_name NurseryArt
extends RefCounted

const DIR := "res://assets/hop_nursery/"
const TARGETS := ["beds", "plants", "hops", "exterior", "interior"]
const RENDER_SCALE := 0.5

## Fruit stages, in growing order (sprites: plants/<fruit>_<stage>.png).
const STAGES := ["sprout", "young", "growing", "fruiting", "ripe"]
## Hop slot stages (sprites: hops/hop_<slot>_<stage>.png).
const HOP_STAGES := ["seedling", "climbing", "flowering", "mature"]

static var _meta: Dictionary = {}


static func meta() -> Dictionary:
	if _meta.is_empty():
		for t in TARGETS:
			var f := FileAccess.open(DIR + t + ".json", FileAccess.READ)
			if f == null:
				continue
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				var sprites: Dictionary = d.get("sprites", {})
				for k in sprites:
					_meta[k] = sprites[k]
					_meta[k]["dir"] = t
	return _meta


static func has(key: String) -> bool:
	return meta().has(key) and ResourceLoader.exists(path(key))


static func path(key: String) -> String:
	var m: Dictionary = meta().get(key, {})
	var sub := str(m.get("dir", ""))
	if sub == "":
		return ""
	return DIR + sub + "/" + key + ".png"


static func anchor(key: String) -> Vector2:
	var a = meta().get(key, {}).get("anchor", [0, 0])
	return Vector2(float(a[0]), float(a[1])) if a is Array and (a as Array).size() == 2 else Vector2.ZERO


## Point `spr` at one rendered sprite (or hide it when the art is missing).
static func apply(spr: Sprite2D, key: String) -> bool:
	if spr == null:
		return false
	if not has(key):
		spr.texture = null
		spr.visible = false
		return false
	spr.texture = load(path(key))
	spr.centered = false
	spr.offset = -anchor(key)
	spr.scale = Vector2(RENDER_SCALE, RENDER_SCALE)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	spr.visible = true
	return true


## A new Sprite2D showing `key`, or null when the art isn't there.
static func make(key: String, node_name: String = "") -> Sprite2D:
	if not has(key):
		return null
	var spr := Sprite2D.new()
	spr.name = node_name if node_name != "" else key.to_pascal_case()
	apply(spr, key)
	return spr


# ── growth → stage ───────────────────────────────────────────────────────────
## Which fruit sprite a greenhouse bed shows. A first crop climbs through every
## stage; a tree / cane that's already cropped stays full grown and just
## flowers, sets fruit, and ripens again.
static func fruit_stage(growth: float, ripe: bool, regrowing: bool) -> String:
	if ripe:
		return "ripe"
	if regrowing:
		return "growing" if growth < 0.5 else "fruiting"
	if growth < 0.2:
		return "sprout"
	if growth < 0.5:
		return "young"
	if growth < 0.8:
		return "growing"
	return "fruiting"


static func fruit_key(fruit: String, stage: String) -> String:
	return "%s_%s" % [fruit, stage]


## The stage greenhouse bed i of GreenhouseState `gs` is at ("" = empty bed).
## The bed sprites, the greenhouse seen from outside, and the fruit flavor
## boost (FruitCoculture) all read this one answer.
static func bed_stage(gs, i: int) -> String:
	if gs == null or gs.is_empty(i):
		return ""
	var regrowing: bool = int(gs.bed(i).get("last", -1)) >= 0
	return fruit_stage(gs.growth(i), gs.is_ripe(i), regrowing)


## Sprite key for bed i ("" = empty bed).
static func bed_key(gs, i: int) -> String:
	var st := bed_stage(gs, i)
	return "" if st == "" else fruit_key(gs.fruit_of(i), st)


## Stage of NurseryState breeding slot i ("" = empty / not unlocked).
static func hop_slot_stage(ns, i: int) -> String:
	if ns == null or i >= ns.slot_count() or i >= ns.slots.size() or ns.slots[i] == null:
		return ""
	return hop_stage(ns.slot_days_growing(i), ns.mature_days())


## Hop seedlings in the breeding slots: the bine climbs the twine as it matures.
static func hop_stage(days_growing: int, mature_days: int) -> String:
	var p := clampf(float(days_growing) / float(maxi(mature_days, 1)), 0.0, 1.0)
	if p >= 1.0:
		return "mature"
	if p >= 0.6:
		return "flowering"
	if p >= 0.25:
		return "climbing"
	return "seedling"
