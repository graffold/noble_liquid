class_name PostPhoto
extends RefCounted
## The PHOTO on a social post — a plain JSON-safe Dictionary the Photo Studio edits,
## PostPhotoView draws, and SocialMediaState keeps in post history.
##
## Everything positional is in FRAME units (0..1, square frame, y down):
##   items: [ { kind glass/package, beer, glass_id, x, y (= where its BASE stands), scale (= height / frame) } ]  — the lineup
##   caption:         { text, font, bold, size (px on a 1000-px frame), color, shadow, x, y (= centre) }
## Lighting = the time of day the shot was taken + exposure / warmth tweaks + which
## side the sun is on (shadows fall the other way).
##
## score(photo) turns the shot into a 0..1 photo quality (it multiplies post reach)
## plus a short critique — what's working and what isn't — so editing matters.

const FRAME_PX: float = 1000.0

## Where the shot is taken. `surface` = frame y where things stand (bar top, rock…),
## `horizon` = frame y of the horizon line (for caption legibility).
## The Heights photo spots (rail yard, campus, library, observatory, Main St), finding them by
## driving, and the Heights marketing boost — PARKED (user 12-17: "the heights parts will need
## more work lets leave that out for now"). Off = the spots never show, nothing unlocks,
## nothing counts as shot in the Heights. The renders + code stay for later.
const HEIGHTS_SPOTS := false

const BACKDROPS := {
	"plain":    { "label": "Taproom table",   "outdoor": false, "surface": 0.80, "horizon": 0.80 },
	"bar":      { "label": "The bar top",     "outdoor": false, "surface": 0.80, "horizon": 0.80 },
	"mountain": { "label": "Mountain vista",  "outdoor": true,  "surface": 0.80, "horizon": 0.50 },
	"river":    { "label": "Riverside",       "outdoor": true,  "surface": 0.80, "horizon": 0.50 },
	"sunset":   { "label": "Hilltop meadow",  "outdoor": true,  "surface": 0.80, "horizon": 0.50 },
	"board":    { "label": "Chalkboard tap list", "outdoor": false, "surface": 0.80, "horizon": 0.80 },
	# The Heights (user 12-17) — Blender scenes built from the map's own trains + buildings;
	# found by driving (SocialMediaState.SPOTS); `heights` = counts as shot in the Heights.
	"railyard":    { "label": "Rail yard graffiti", "outdoor": true, "surface": 0.80, "horizon": 0.50, "heights": true },
	"campus":      { "label": "University Hall",    "outdoor": true, "surface": 0.80, "horizon": 0.50, "heights": true },
	"library":     { "label": "Campus library",     "outdoor": true, "surface": 0.80, "horizon": 0.50, "heights": true },
	"observatory": { "label": "The observatory",    "outdoor": true, "surface": 0.80, "horizon": 0.50, "heights": true },
	"mainst":      { "label": "Main Street",        "outdoor": true, "surface": 0.80, "horizon": 0.50, "heights": true },
}

## Time of day the photo is taken. `light` = how bright the scene is before any
## exposure fix (1.0 = perfect), `warm` = its colour temperature, `shadow` = how
## long shadows stretch, `sun_y` = sun/moon height in the frame (sky only).
const TIMES := {
	"dawn":    { "label": "Dawn",        "hour": 6,  "light": 0.70, "warm": 0.25,  "shadow": 1.8, "sun_y": 0.46,
				 "sky_top": Color(0.33, 0.40, 0.62), "sky_bot": Color(0.98, 0.72, 0.62), "sun": Color(1.0, 0.82, 0.62) },
	"morning": { "label": "Morning",     "hour": 9,  "light": 0.95, "warm": 0.05,  "shadow": 1.0, "sun_y": 0.22,
				 "sky_top": Color(0.42, 0.66, 0.93), "sky_bot": Color(0.80, 0.90, 0.98), "sun": Color(1.0, 0.98, 0.88) },
	"noon":    { "label": "High noon",   "hour": 12, "light": 1.25, "warm": -0.05, "shadow": 0.35, "sun_y": 0.06,
				 "sky_top": Color(0.30, 0.58, 0.95), "sky_bot": Color(0.72, 0.86, 1.00), "sun": Color(1.0, 1.0, 0.95) },
	"golden":  { "label": "Golden hour", "hour": 18, "light": 0.95, "warm": 0.55,  "shadow": 2.2, "sun_y": 0.40,
				 "sky_top": Color(0.45, 0.50, 0.78), "sky_bot": Color(1.00, 0.74, 0.40), "sun": Color(1.0, 0.80, 0.45) },
	"dusk":    { "label": "Dusk",        "hour": 20, "light": 0.55, "warm": 0.15,  "shadow": 2.8, "sun_y": 0.50,
				 "sky_top": Color(0.16, 0.16, 0.38), "sky_bot": Color(0.86, 0.46, 0.50), "sun": Color(1.0, 0.62, 0.50) },
	"night":   { "label": "Night",       "hour": 22, "light": 0.30, "warm": -0.20, "shadow": 0.0, "sun_y": 0.14,
				 "sky_top": Color(0.03, 0.04, 0.12), "sky_bot": Color(0.10, 0.12, 0.26), "sun": Color(0.92, 0.94, 1.0) },
}
const TIME_ORDER := ["dawn", "morning", "noon", "golden", "dusk", "night"]

## How well a time of day suits each place (added straight to photo quality).
const TIME_FIT := {
	"plain":    { "dawn": -0.04, "morning": 0.00, "noon": 0.00, "golden": 0.04, "dusk": 0.06, "night": 0.08 },
	"bar":      { "dawn": -0.06, "morning": -0.02, "noon": 0.00, "golden": 0.04, "dusk": 0.08, "night": 0.12 },
	"mountain": { "dawn": 0.10, "morning": 0.04, "noon": -0.06, "golden": 0.15, "dusk": 0.06, "night": -0.12 },
	"river":    { "dawn": 0.12, "morning": 0.05, "noon": -0.05, "golden": 0.14, "dusk": 0.05, "night": -0.12 },
	"sunset":   { "dawn": 0.06, "morning": 0.03, "noon": -0.06, "golden": 0.18, "dusk": 0.10, "night": -0.10 },
	"board":    { "dawn": -0.04, "morning": 0.00, "noon": 0.00, "golden": 0.04, "dusk": 0.06, "night": 0.08 },
	"railyard": { "dawn": 0.06, "morning": 0.03, "noon": -0.04, "golden": 0.14, "dusk": 0.10, "night": -0.10 },
	"campus":   { "dawn": 0.06, "morning": 0.08, "noon": -0.03, "golden": 0.14, "dusk": 0.06, "night": -0.10 },
	"library":  { "dawn": 0.04, "morning": 0.08, "noon": -0.03, "golden": 0.12, "dusk": 0.06, "night": -0.08 },
	"observatory": { "dawn": 0.04, "morning": 0.02, "noon": -0.05, "golden": 0.10, "dusk": 0.14, "night": -0.06 },
	"mainst":   { "dawn": 0.00, "morning": 0.04, "noon": -0.03, "golden": 0.10, "dusk": 0.12, "night": -0.08 },
}

## Glasses that have a see-through sprite (assets/glassware).
const GLASSES := ["shaker_pint", "nonic_pint", "willi_becher", "pilsner_glass", "weizen_glass",
	"tulip_glass", "teku", "snifter", "goblet", "ipa_glass", "stout_glass", "stemmed_sour",
	"dimple_mug", "stein", "taster"]


# ── A new photo ───────────────────────────────────────────────────────────────
## A sensible first shot of `beer` (see beer_info) at `backdrop`, taken at the
## time of day closest to `hour` (pass the in-game hour).
static func new_photo(beer: Dictionary, backdrop: String = "plain", hour: int = 12) -> Dictionary:
	var bd: String = backdrop if BACKDROPS.has(backdrop) else "plain"
	var surf: float = float(BACKDROPS[bd]["surface"])
	var packaged: bool = bool(beer.get("packaged", false)) and has_label(beer)
	var its: Array = []
	if str(beer.get("name", "")) != "":
		if packaged:
			its.append(make_item("package", beer, 0.36, surf - 0.01, 0.36))
		its.append(make_item("glass", beer, 0.62 if packaged else 0.5, surf, 0.42))
	return {
		"backdrop": bd,
		"time": time_for_hour(hour),
		"exposure": 0.0,
		"warmth": 0.0,
		"sun_left": true,
		"beer": beer.duplicate(true),
		"items": its,
		"caption": { "text": str(beer.get("name", "")), "font": "impact", "bold": 0.0,
					 "size": 72.0, "color": "#ffffff", "shadow": true, "x": 0.5, "y": 0.94 if bd == "board" else 0.14 },   # under the beer on the board (the list is up top)
	}

static func time_for_hour(hour: int) -> String:
	var best: String = "noon"
	var best_d: int = 99
	for t: String in TIME_ORDER:
		var d: int = absi(int(TIMES[t]["hour"]) - posmod(hour, 24))
		d = mini(d, 24 - d)     # the clock wraps — 1 am is closer to night than dawn
		if d < best_d:
			best_d = d
			best = t
	return best

## The post's beer changed: every pint / can of the OLD beer becomes the new one
## (positions + lighting stay; other beers in the lineup are left alone).
static func set_beer(photo: Dictionary, beer: Dictionary) -> void:
	var old_name: String = str((photo.get("beer", {}) as Dictionary).get("name", ""))
	var its: Array = items(photo)
	photo["beer"] = beer.duplicate(true)
	var label_ok: bool = has_label(beer)
	var has_pkg: bool = false
	var has_glass: bool = false
	for i in range(its.size() - 1, -1, -1):
		var it: Dictionary = its[i]
		if str((it.get("beer", {}) as Dictionary).get("name", "")) != old_name:
			continue
		if str(it.get("kind", "")) == "package":
			if not label_ok:
				its.remove_at(i)
				continue
			has_pkg = true
		else:
			has_glass = true
			if not is_blown(str(it.get("glass_id", ""))):
				it["glass_id"] = str(beer.get("glass_id", "shaker_pint"))
		it["beer"] = _slim(beer)
	var surf: float = float((BACKDROPS.get(str(photo.get("backdrop", "plain")), BACKDROPS["plain"]) as Dictionary)["surface"])
	if label_ok and bool(beer.get("packaged", false)) and not has_pkg:
		its.push_front(make_item("package", beer, 0.36, surf - 0.01, 0.36))
	if not has_glass and not is_shot(photo):
		its.append(make_item("glass", beer, 0.62 if (label_ok and bool(beer.get("packaged", false))) else 0.5, surf, 0.42))
	var cap: Dictionary = photo.get("caption", {})
	if str(cap.get("text", "")) == old_name:
		cap["text"] = str(beer.get("name", ""))


# ── The lineup: every pint, can and bottle in the shot ────────────────────────
## photo["items"] = [ item, … ], drawn back-to-front by how low they stand.
##   item = { kind: "glass" | "package", beer: {name, style, srm, livery, package_kind, packaged},
##            glass_id (glass: a GLASSES key, or "blown:<key>" = one the player blew),
##            x, y (= where its base stands), scale (= height / frame), aspect (package) }
## Old photos (one "glass" + one "package") are converted the first time they're read.
const MAX_ITEMS: int = 12

static func items(photo: Dictionary) -> Array:
	if not (photo.get("items") is Array):
		_migrate(photo)
	return photo["items"]

static func _migrate(photo: Dictionary) -> void:
	var out: Array = []
	var beer: Dictionary = photo.get("beer", {}) if photo.get("beer") is Dictionary else {}
	if str(beer.get("name", "")) != "":
		var pk: Dictionary = photo.get("package", {}) if photo.get("package") is Dictionary else {}
		if bool(pk.get("show", false)) and has_label(beer):
			var it: Dictionary = make_item("package", beer, float(pk.get("x", 0.36)), float(pk.get("y", 0.79)), float(pk.get("scale", 0.36)))
			if pk.has("aspect"):
				it["aspect"] = float(pk["aspect"])
			out.append(it)
		var g: Dictionary = photo.get("glass", {}) if photo.get("glass") is Dictionary else {}
		if not g.is_empty() and bool(g.get("show", true)):
			out.append(make_item("glass", beer, float(g.get("x", 0.5)), float(g.get("y", 0.8)), float(g.get("scale", 0.42)),
				str(photo.get("glass_id", beer.get("glass_id", "shaker_pint")))))
	photo["items"] = out
	for k: String in ["glass", "package", "glass_id"]:
		photo.erase(k)

## A pint (kind "glass") or a can / bottle (kind "package") of `beer`.
static func make_item(kind: String, beer: Dictionary, x: float, y: float, scale: float, glass_id: String = "") -> Dictionary:
	var it: Dictionary = { "kind": kind, "beer": _slim(beer), "x": x, "y": y, "scale": scale }
	if kind == "glass":
		it["glass_id"] = glass_id if glass_id != "" else str(beer.get("glass_id", best_glass(str(beer.get("style", "")))))
	return it

static func _slim(beer: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: String in ["name", "style", "srm", "livery", "package_kind", "packaged", "glass_id"]:
		if beer.has(k):
			out[k] = beer[k] if not (beer[k] is Dictionary) else (beer[k] as Dictionary).duplicate(true)
	return out

## Has this beer got a can / bottle label designed?
static func has_label(beer: Dictionary) -> bool:
	return beer.get("livery") is Dictionary and not (beer["livery"] as Dictionary).is_empty()

## Selection key for item `i` ("i0", "i1", …) — the view / editor select by key.
static func item_key(i: int) -> String:
	return "i%d" % i

static func item_index(which: String) -> int:
	if which.length() >= 2 and which.begins_with("i") and which.substr(1).is_valid_int():
		return int(which.substr(1))
	return -1

## The dict behind a selection key: an item, or the caption.
static func element(photo: Dictionary, which: String) -> Dictionary:
	if which == "caption":
		return photo.get("caption", {})
	var i: int = item_index(which)
	var its: Array = items(photo)
	return its[i] if i >= 0 and i < its.size() else {}

## "pint of Pale Never Fails", "can of …", "bottle of …" — for notes + lists.
## "IPA glass · Pale Never Fails", "Can · …", "Bottle · …" — for the studio list.
static func item_name(it: Dictionary) -> String:
	var b: String = str((it.get("beer", {}) as Dictionary).get("name", "beer"))
	if str(it.get("kind", "")) == "package":
		return "%s · %s" % [_pkg_kind(it).capitalize(), b]
	return "%s · %s" % [glass_label(str(it.get("glass_id", "shaker_pint"))), b]

static func _pkg_kind(it: Dictionary) -> String:
	return "bottle" if str((it.get("beer", {}) as Dictionary).get("package_kind", "can")) == "bottle" else "can"


# ── The player's own hand-blown glasses ───────────────────────────────────────
## glass ids "blown:<type>" = the best glass the player blew of that type
## (GlassblowingSkill keeps its outline + colour dip + embossed logo).
static func is_blown(glass_id: String) -> bool:
	return glass_id.begins_with("blown:")

static func base_glass(glass_id: String) -> String:
	return glass_id.trim_prefix("blown:")

static func _skill() -> Node:
	var ml := Engine.get_main_loop()
	return (ml as SceneTree).root.get_node_or_null("GlassblowingSkill") if ml is SceneTree else null

## { widths, heights, volume_oz, has_foot } of a blown glass, or {}.
static func blown_design(glass_id: String) -> Dictionary:
	var sk: Node = _skill()
	if sk == null or not is_blown(glass_id):
		return {}
	var d: Dictionary = sk.call("blown_design_for", base_glass(glass_id))
	return d if (d.get("widths", []) as Array).size() >= 2 else {}

## Every glass type the player has blown one of → ["blown:<type>", …].
static func my_glasses() -> Array:
	var out: Array = []
	var sk: Node = _skill()
	if sk == null:
		return out
	for k in (sk.get("blown_design") as Dictionary).keys():
		if str(k) == "crowler":
			continue                      # that one's an aluminium can
		if not blown_design("blown:" + str(k)).is_empty():
			out.append("blown:" + str(k))
	out.sort()
	return out

## Half-width / height of a blown glass's outline at `frac` (0 base … 1 rim).
static func blown_half_width(design: Dictionary, frac: float) -> float:
	return 0.5 * GlassBlowingMinigame.sample_width_at(design.get("widths", []), design.get("heights", []), 1.0 - clampf(frac, 0.0, 1.0))

## Width / height of a glass's picture.
static func glass_aspect(glass_id: String) -> float:
	if is_blown(glass_id):
		var d: Dictionary = blown_design(glass_id)
		if not d.is_empty():
			var m: float = 0.0
			for i in 21:
				m = maxf(m, blown_half_width(d, float(i) / 20.0))
			return clampf(m * 2.0 + 0.04, 0.15, 1.6)
		glass_id = base_glass(glass_id)
	var meta: Dictionary = GlassProfiles.sprite_meta(glass_id)
	if not meta.is_empty():
		return float(meta.get("w", 246)) / maxf(1.0, float(meta.get("h", 424)))
	return 0.55


# ── Beer details from the recipe book ─────────────────────────────────────────
## { name, style, srm, glass_id, livery (dict, may be empty), packaged (bool),
##   package_kind ("can"/"bottle"/"") } for a beer by recipe name.
static func beer_info(beer_name: String, style_hint: String = "") -> Dictionary:
	var ml := Engine.get_main_loop()
	var root: Node = (ml as SceneTree).root if ml is SceneTree else null
	var rec: Dictionary = {}
	var lib: Node = root.get_node_or_null("RecipeLibrary") if root else null
	if lib != null:
		for r in lib.call("get_all_recipes"):
			if r is Dictionary and str(r.get("name", "")) == beer_name:
				rec = r
				break
	var style: String = str(rec.get("style", style_hint))
	if style == "":
		style = style_hint
	var srm: float = 6.0
	for k: String in ["actual_srm", "srm", "est_srm"]:
		if rec.has(k) and str(rec[k]).to_float() > 0.0:
			srm = str(rec[k]).to_float()
			break
	var livery: Dictionary = rec.get("livery", {}) if rec.get("livery") is Dictionary else {}
	var kind: String = ""
	if not livery.is_empty():
		var c: int = int(livery.get("container", 0))
		kind = "bottle" if c == LiveryDesign.ContainerType.BOTTLE or c == LiveryDesign.ContainerType.BOTTLE_22 else "can"
	var packaged: bool = false
	var va: Node = root.get_node_or_null("VenueAccounts") if root else null
	if va != null and va.has_method("stock_detail"):
		var sd: Variant = va.call("stock_detail")
		if sd is Dictionary and (sd as Dictionary).has(beer_name):
			var e: Dictionary = (sd as Dictionary)[beer_name]
			packaged = int(e.get("can_cases", 0)) + int(e.get("bottle_cases", 0)) > 0
	if not packaged and bool(rec.get("starter_brand", false)):
		packaged = true
	return {
		"name": beer_name, "style": style, "srm": srm,
		"glass_id": best_glass(style), "livery": livery.duplicate(true),
		"packaged": packaged, "package_kind": kind,
	}

## The ideal glass for a style that we have a sprite for (else a shaker pint).
static func best_glass(style: String) -> String:
	if style != "":
		var fam: String = StyleSimilarity.family_of(style)
		for g in GlassMatch.IDEAL.get(fam, []):
			if str(g) in GLASSES:
				return str(g)
	return "shaker_pint"

const GLASS_NAMES := {
	"shaker_pint": "Shaker pint", "nonic_pint": "Nonic pint", "willi_becher": "Willi becher",
	"pilsner_glass": "Pilsner glass", "weizen_glass": "Weizen glass", "tulip_glass": "Tulip",
	"teku": "Teku", "snifter": "Snifter", "goblet": "Goblet", "ipa_glass": "IPA glass",
	"stout_glass": "Stout glass", "stemmed_sour": "Stemmed sour glass", "dimple_mug": "Dimple mug",
	"stein": "Stein", "taster": "Taster",
}

static func glass_label(key: String) -> String:
	if is_blown(key):
		return glass_label(base_glass(key)) + " (yours)"
	return str(GLASS_NAMES.get(key, key.replace("_", " ").capitalize()))


# ── Lighting helpers (shared by the view + the score) ─────────────────────────
## Final brightness of the shot: the time's light × the exposure fix (1.0 = ideal).
static func brightness(photo: Dictionary) -> float:
	if is_shot(photo):     # a real photo: its own light is already in the pixels
		return pow(2.0, float(photo.get("exposure", 0.0)))
	var t: Dictionary = TIMES.get(str(photo.get("time", "noon")), TIMES["noon"])
	var light: float = float(t["light"])
	# indoor shots have their own lights — night barely matters inside
	if not bool(BACKDROPS.get(str(photo.get("backdrop", "plain")), BACKDROPS["plain"])["outdoor"]):
		light = lerpf(light, 0.95, 0.7)
	return light * pow(2.0, float(photo.get("exposure", 0.0)))

static func warmth_total(photo: Dictionary) -> float:
	if is_shot(photo):
		return float(photo.get("warmth", 0.0))
	var t: Dictionary = TIMES.get(str(photo.get("time", "noon")), TIMES["noon"])
	return float(t["warm"]) + float(photo.get("warmth", 0.0))

## Brightness (0..1) of the picture behind frame height `y` — used to judge whether
## a caption reads against it. Sampled from the real image (render or camera shot)
## when there is one.
static func backdrop_luma(photo: Dictionary, y: float) -> float:
	var img: Image = photo_image(photo)
	if img != null:
		var h: int = img.get_height()
		var y0: int = clampi(int((y - 0.06) * h), 0, h - 1)
		var y1: int = clampi(int((y + 0.06) * h), y0 + 1, h)
		var sum: float = 0.0
		var n: int = 0
		for yy in range(y0, y1, maxi(1, (y1 - y0) / 6)):
			for xx in range(0, img.get_width(), maxi(1, img.get_width() / 12)):
				sum += img.get_pixel(xx, yy).get_luminance()
				n += 1
		return clampf(sum / maxf(1.0, float(n)) * brightness(photo), 0.0, 1.0)
	var bd: Dictionary = BACKDROPS.get(str(photo.get("backdrop", "plain")), BACKDROPS["plain"])
	var t: Dictionary = TIMES.get(str(photo.get("time", "noon")), TIMES["noon"])
	var l: float
	if bool(bd["outdoor"]) and y < float(bd["horizon"]):
		var c: Color = (t["sky_top"] as Color).lerp(t["sky_bot"] as Color, clampf(y / float(bd["horizon"]), 0.0, 1.0))
		l = c.get_luminance()
	elif bool(bd["outdoor"]):
		l = 0.38
	else:
		l = 0.30 if str(photo.get("backdrop", "")) == "bar" else 0.36
	return clampf(l * brightness(photo), 0.0, 1.0)


# ── Pictures behind the photo ─────────────────────────────────────────────────
## Blender renders of the places (art work/social backdrops 3d/build_backdrops.py),
## one per time of day, sun on the LEFT (the view mirrors it for a right-hand sun).
const BACKDROP_DIR := "res://assets/social/backdrops/"

static func is_shot(photo: Dictionary) -> bool:
	return str(photo.get("kind", "")) == "shot"

static func backdrop_path(photo: Dictionary) -> String:
	if is_shot(photo):
		return str((photo.get("shot", {}) as Dictionary).get("path", ""))
	var bd: String = str(photo.get("backdrop", "plain"))
	if bd == "board":       # the chalkboard hangs over the taproom table render
		bd = "plain"
	return "%s%s_%s.png" % [BACKDROP_DIR, bd, str(photo.get("time", "noon"))]

## Shot in the Heights? (a Heights stock spot, or your own car photo taken on the Heights map)
## — SocialMediaState makes the post land harder there.
static func in_heights(photo: Dictionary) -> bool:
	if not HEIGHTS_SPOTS:
		return false
	if photo.is_empty():
		return false
	if is_shot(photo):
		return "heights" in ((photo.get("shot", {}) as Dictionary).get("tags", []) as Array)
	return bool((BACKDROPS.get(str(photo.get("backdrop", "")), {}) as Dictionary).get("heights", false))

static var _tex_cache: Dictionary = {}
static var _img_cache: Dictionary = {}

## The picture's texture (render via the importer, camera shots straight off disk).
static func photo_texture(photo: Dictionary) -> Texture2D:
	var p: String = backdrop_path(photo)
	if p == "":
		return null
	if _tex_cache.has(p):
		return _tex_cache[p]
	var tex: Texture2D = null
	if p.begins_with("res://"):
		if ResourceLoader.exists(p):
			tex = load(p)
	elif FileAccess.file_exists(p):
		var img := Image.load_from_file(p)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_tex_cache[p] = tex
	return tex

static func photo_image(photo: Dictionary) -> Image:
	var p: String = backdrop_path(photo)
	if p == "":
		return null
	if _img_cache.has(p):
		return _img_cache[p]
	var img: Image = null
	var tex: Texture2D = photo_texture(photo)
	if tex != null:
		img = tex.get_image()
		if img != null:
			if img.is_compressed():
				img.decompress()
			img = img.duplicate()
			img.resize(96, 96, Image.INTERPOLATE_BILINEAR)
	_img_cache[p] = img
	return img

## A photo built on a camera-roll shot (PhotoCamera). Caption starts as `caption`.
static func new_shot_photo(shot: Dictionary, caption: String = "") -> Dictionary:
	return {
		"kind": "shot",
		"shot": shot.duplicate(true),
		"exposure": 0.0,
		"warmth": 0.0,
		"sun_left": true,
		"beer": {},
		"items": [],
		"caption":{ "text": caption, "font": "impact", "bold": 0.0,
					 "size": 68.0, "color": "#ffffff", "shadow": true, "x": 0.5, "y": 0.86 },
	}


## Same beer, glass, can and caption — now on one of your own camera photos.
static func to_shot(photo: Dictionary, shot: Dictionary) -> Dictionary:
	var p: Dictionary = new_shot_photo(shot, "")
	_carry_props(photo, p)
	return p

## Same beer, glass, can and caption — back on a ready-made place.
static func to_place(photo: Dictionary, backdrop: String, hour: int) -> Dictionary:
	var p: Dictionary = new_photo((photo.get("beer", {}) as Dictionary).duplicate(true), backdrop, hour)
	_carry_props(photo, p)
	set_on_surface(p)
	return p

## Stand the whole lineup on the place's table / rock / bar (keeps them in a row,
## a little stagger kept so front / back order survives).
static func set_on_surface(photo: Dictionary) -> void:
	var surf: float = float((BACKDROPS.get(str(photo.get("backdrop", "plain")), BACKDROPS["plain"]) as Dictionary)["surface"])
	var its: Array = items(photo)
	if its.is_empty():
		return
	var lowest: float = -9.0
	for it in its:
		lowest = maxf(lowest, float(it.get("y", surf)))
	for it in its:
		it["y"] = clampf(surf - (lowest - float(it.get("y", surf))), surf - 0.08, surf)

static func _carry_props(from: Dictionary, to: Dictionary) -> void:
	to["beer"] = (from.get("beer", {}) as Dictionary).duplicate(true)
	to["items"] = items(from).duplicate(true)
	if from.get("caption") is Dictionary:
		to["caption"] = (from["caption"] as Dictionary).duplicate(true)


# ── Geometry (frame units) ────────────────────────────────────────────────────
## Bounding rect (frame units, x,y = top-left) of an element by selection key.
static func subject_rect(photo: Dictionary, which: String) -> Rect2:
	if which == "caption":
		return caption_rect(photo)
	return item_rect(element(photo, which))

static func item_rect(s: Dictionary) -> Rect2:
	if s.is_empty():
		return Rect2()
	var h: float = float(s.get("scale", 0.4))
	var aspect: float
	if str(s.get("kind", "glass")) == "glass":
		aspect = glass_aspect(str(s.get("glass_id", "shaker_pint")))
	else:
		aspect = float(s.get("aspect", 0.30 if _pkg_kind(s) == "bottle" else 0.52))
	var w: float = h * aspect
	return Rect2(float(s.get("x", 0.5)) - w * 0.5, float(s.get("y", 0.8)) - h, w, h)

## Caption rect in frame units, measured with its real font.
static func caption_rect(photo: Dictionary) -> Rect2:
	var c: Dictionary = photo.get("caption", {})
	var txt: String = str(c.get("text", ""))
	if txt.strip_edges() == "":
		return Rect2(float(c.get("x", 0.5)), float(c.get("y", 0.15)), 0.0, 0.0)
	var font: Font = LiveryFontLibrary.get_font_weighted(str(c.get("font", "sans")), float(c.get("bold", 0.0)))
	var px: int = int(float(c.get("size", 64.0)))
	var lines: PackedStringArray = txt.split("\n")
	var w: float = 0.0
	for ln in lines:
		w = maxf(w, font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	var h: float = font.get_height(px) * float(lines.size())
	var wf: float = w / FRAME_PX
	var hf: float = h / FRAME_PX
	return Rect2(float(c.get("x", 0.5)) - wf * 0.5, float(c.get("y", 0.15)) - hf * 0.5, wf, hf)


# ── The score ─────────────────────────────────────────────────────────────────
## { score 0..1, notes: [{text, good}] }. `backdrop_bonus` is the location's own
## draw (SocialMediaState.BACKDROPS bonus) so scenic places still matter most.
static func score(photo: Dictionary, backdrop_bonus: float = 0.0) -> Dictionary:
	if is_shot(photo):
		return _score_shot(photo)
	var notes: Array = []
	var q: float = 0.30 + backdrop_bonus * 0.6
	var bd_id: String = str(photo.get("backdrop", "plain"))
	var bd: Dictionary = BACKDROPS.get(bd_id, BACKDROPS["plain"])
	var t_id: String = str(photo.get("time", "noon"))

	# Light — the right time for the place
	var fit: float = float((TIME_FIT.get(bd_id, {}) as Dictionary).get(t_id, 0.0))
	q += fit
	if fit >= 0.10:
		notes.append({ "text": "%s light suits %s" % [TIMES[t_id]["label"], str(bd["label"]).to_lower()], "good": true })
	elif fit <= -0.06:
		var why: String = "harsh, flat light" if t_id == "noon" else "too dark out there"
		notes.append({ "text": "%s at %s — %s" % [TIMES[t_id]["label"], str(bd["label"]).to_lower(), why], "good": false })

	# Your own taproom behind it (TaproomBackdrop): the board's tap list, the wall's decor
	if TaproomBackdrop.uses_wall(photo):
		if bd_id == "board":
			var lines: Array = photo["board"] if photo.get("board") is Array else TaproomBackdrop.board_lines()
			if lines.size() >= 3:
				q += 0.05
				notes.append({ "text": "The whole tap list on the board — %d beers with ABV, IBU and glass" % lines.size(), "good": true })
			elif lines.is_empty():
				q -= 0.06
				notes.append({ "text": "Nothing on tap — the board just says fresh beer soon", "good": false })
		else:
			var dv: Array = TaproomBackdrop.decor_in_view(photo)
			if not dv.is_empty():
				q += 0.02 * minf(3.0, float(dv.size()))
				var kinds: Array = []
				for k in dv:
					if not (k in kinds):
						kinds.append(k)
				notes.append({ "text": "Shows off your wall — %s behind the beer" % ", ".join(kinds.slice(0, 3)), "good": true })
	if in_heights(photo):
		notes.append({ "text": "Shot in the Heights — locals will know the spot", "good": true })

	# Exposure
	var b: float = brightness(photo)
	var dev: float = absf(b - 1.0)
	if dev > 0.18:
		q -= minf(0.22, (dev - 0.18) * 0.45)
		notes.append({ "text": "Too dark — raise the exposure" if b < 1.0 else "Blown out — lower the exposure", "good": false })
	elif dev < 0.08:
		q += 0.03
		notes.append({ "text": "Exposure is spot on", "good": true })

	# Colour
	var w: float = warmth_total(photo)
	if absf(w) > 0.85:
		q -= 0.05
		notes.append({ "text": "Colours look off (too %s)" % ("orange" if w > 0.0 else "blue"), "good": false })
	elif w > 0.2 and w <= 0.7:
		q += 0.02

	# The beer — composition, glass, can
	var pr: Dictionary = _score_props(photo, notes, float(bd["surface"]))
	q += float(pr["q"])
	var hero: String = str(pr["hero"])
	if hero == "":
		q -= 0.25
		notes.append({ "text": "There's no beer in the shot!", "good": false })

	q += _score_caption(photo, subject_rect(photo, hero) if hero != "" else Rect2(), notes)
	return { "score": clampf(q, 0.05, 1.0), "notes": notes }


## The lineup (pints / cans / bottles): framing of the hero (the biggest one),
## nothing cut off or floating, right glasses, can + pour, a whole range of beers.
## `surf` < 0 skips the "floating" check (a camera photo has no known table line).
static func _score_props(photo: Dictionary, notes: Array, surf: float) -> Dictionary:
	var q: float = 0.0
	var its: Array = items(photo)
	if its.is_empty():
		return { "q": 0.0, "hero": "" }
	# the hero = the biggest thing in the shot (front-most on a tie)
	var hi: int = 0
	for i in its.size():
		var a: Dictionary = its[i]
		var b: Dictionary = its[hi]
		if float(a.get("scale", 0.4)) > float(b.get("scale", 0.4)) + 0.001 \
				or (absf(float(a.get("scale", 0.4)) - float(b.get("scale", 0.4))) <= 0.001 and float(a.get("y", 0.8)) > float(b.get("y", 0.8))):
			hi = i
	var hero: Dictionary = its[hi]
	var frame := Rect2(0.0, 0.0, 1.0, 1.0)
	# cut off / floating — any of them
	var cut: String = ""
	var floating: bool = false
	for it in its:
		var r: Rect2 = item_rect(it)
		var inside: Rect2 = r.intersection(frame)
		var vis: float = (inside.get_area() / maxf(0.0001, r.get_area())) if inside.has_area() else 0.0
		if vis < 0.85 and cut == "":
			cut = "%s of %s" % [_short_word(it), str((it.get("beer", {}) as Dictionary).get("name", "beer"))]
		if surf >= 0.0 and float(it.get("y", 0.8)) < surf - 0.06:
			floating = true
	if cut != "":
		q -= 0.15
		notes.append({ "text": ("The beer is cut off at the edge" if its.size() == 1 else "The %s is cut off at the edge" % cut), "good": false })
	if floating:
		q -= 0.08
		notes.append({ "text": "Something's floating — set it down", "good": false })
	# framing — the hero on a third (one subject) / the lineup spread across (many)
	var hx: float = float(hero.get("x", 0.5))
	if its.size() >= 3:
		var x0: float = 9.0
		var x1: float = -9.0
		for it in its:
			var r2: Rect2 = item_rect(it)
			x0 = minf(x0, r2.position.x)
			x1 = maxf(x1, r2.end.x)
		var mid: float = (x0 + x1) * 0.5
		if absf(mid - 0.5) < 0.08 and x1 - x0 > 0.45:
			q += 0.06
			notes.append({ "text": "The lineup fills the frame nicely", "good": true })
	else:
		var third: float = minf(absf(hx - 1.0 / 3.0), absf(hx - 2.0 / 3.0))
		if third < 0.07:
			q += 0.08
			notes.append({ "text": "Rule of thirds — nice framing", "good": true })
		elif absf(hx - 0.5) < 0.04:
			q += 0.03
			notes.append({ "text": "Centred — a classic hero shot", "good": true })
	var hs: float = float(hero.get("scale", 0.4))
	if hs < 0.22 and its.size() < 4:
		q -= 0.06
		notes.append({ "text": "The beer is tiny — get closer", "good": false })
	elif hs < 0.14:
		q -= 0.05
		notes.append({ "text": "Everything is tiny — make them bigger", "good": false })
	elif hs > 0.75:
		q -= 0.04
		notes.append({ "text": "Too close — it's all glass, no scene", "good": false })

	# Right glasses (each beer judged by its own style)
	var right: String = ""
	var wrong: String = ""
	var mine: String = ""
	for it in its:
		if str(it.get("kind", "")) != "glass":
			continue
		var gid: String = str(it.get("glass_id", "shaker_pint"))
		if is_blown(gid) and mine == "":
			mine = _lc_first(glass_label(base_glass(gid)))
		var style: String = str((it.get("beer", {}) as Dictionary).get("style", ""))
		if style == "":
			continue
		var gq: float = GlassMatch.quality(gid, style)
		if gq >= 1.0 and right == "":
			right = glass_label(base_glass(gid))
		elif gq <= 0.0 and wrong == "":
			wrong = "%s is the wrong glass for a %s" % [glass_label(base_glass(gid)), style]
	if right != "":
		q += 0.06
		notes.append({ "text": ("%s is the right glass for this style" % right) if its.size() <= 2 else "Right glass for the style", "good": true })
	if wrong != "":
		q -= 0.05
		notes.append({ "text": wrong, "good": false })
	if mine != "":
		q += 0.04
		notes.append({ "text": "Poured in your own hand-blown %s" % mine, "good": true })

	# Can / bottle next to its pour — and nothing hiding anything
	var paired: String = ""
	for a2 in its:
		if str(a2.get("kind", "")) != "package":
			continue
		for g2 in its:
			if str(g2.get("kind", "")) == "glass" and str((g2.get("beer", {}) as Dictionary).get("name", "")) == str((a2.get("beer", {}) as Dictionary).get("name", "")):
				paired = _pkg_kind(a2)
				break
		if paired != "":
			break
	var hidden: String = ""
	var order: Array = its.duplicate()
	order.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x.get("y", 0.8)) < float(y.get("y", 0.8)))
	for i in order.size():
		for j in range(i + 1, order.size()):
			var rb: Rect2 = item_rect(order[i])    # behind
			var rf: Rect2 = item_rect(order[j])    # in front
			var ov: Rect2 = rb.intersection(rf)
			if ov.has_area() and ov.get_area() / maxf(0.0001, rb.get_area()) > 0.45:
				hidden = "The %s hides the %s" % [_short_word(order[j]), _short_word(order[i])]
				break
		if hidden != "":
			break
	if hidden != "":
		q -= 0.05
		notes.append({ "text": hidden, "good": false })
	elif paired != "":
		q += 0.06
		notes.append({ "text": "%s + pour — shows what to buy" % paired.capitalize(), "good": true })

	# The range
	var names: Dictionary = {}
	for it in its:
		names[str((it.get("beer", {}) as Dictionary).get("name", ""))] = true
	if names.size() >= 3:
		q += 0.06
		notes.append({ "text": "The whole lineup — %d beers in one shot" % names.size(), "good": true })
	elif names.size() == 2:
		q += 0.03
		notes.append({ "text": "Two beers side by side", "good": true })
	if its.size() > 9:
		q -= 0.04
		notes.append({ "text": "Crowded — too much going on", "good": false })

	return { "q": q, "hero": item_key(hi) }

static func _short_word(it: Dictionary) -> String:
	return _pkg_kind(it) if str(it.get("kind", "")) == "package" else _lc_first(glass_label(base_glass(str(it.get("glass_id", "")))))

## "Shaker pint" → "shaker pint", but "IPA glass" stays.
static func _lc_first(s: String) -> String:
	if s.length() > 1 and s[1] == s[1].to_lower():
		return s[0].to_lower() + s.substr(1)
	return s


## A camera-roll shot: what's in it + how it was framed (judged when it was
## taken, see PhotoCamera._describe), then exposure / colour / caption.
static func _score_shot(photo: Dictionary) -> Dictionary:
	var shot: Dictionary = photo.get("shot", {})
	var notes: Array = (shot.get("notes", []) as Array).duplicate(true)
	var q: float = 0.30 + 0.50 * float(shot.get("subject_score", 0.4))
	var l: float = float(shot.get("luma", 0.45)) * brightness(photo)
	if l < 0.16:
		q -= 0.12
		notes.append({ "text": "Too dark — raise the exposure", "good": false })
	elif l > 0.80:
		q -= 0.10
		notes.append({ "text": "Blown out — lower the exposure", "good": false })
	elif l > 0.28 and l < 0.65:
		q += 0.03
	if absf(float(photo.get("warmth", 0.0))) > 0.8:
		q -= 0.04
		notes.append({ "text": "That filter is a bit much", "good": false })
	elif absf(float(photo.get("warmth", 0.0))) > 0.15:
		q += 0.02
	# a beer staged into your own photo (the Photo Studio's "Beer in the shot")
	var hero: String = ""
	if has_beer(photo):
		var pr: Dictionary = _score_props(photo, notes, -1.0)
		hero = str(pr["hero"])
		if hero != "":
			q += 0.06 + float(pr["q"]) * 0.8
			notes.append({ "text": "Your beer, out in your world", "good": true })
	var hero_rect: Rect2 = subject_rect(photo, hero) if hero != "" else Rect2(0.3, 0.3, 0.4, 0.4)
	q += _score_caption(photo, hero_rect, notes, "the beer" if hero != "" else "the subject")
	return { "score": clampf(q, 0.05, 1.0), "notes": notes }

## Is a beer set on this photo (a camera shot may have none)?
static func has_beer(photo: Dictionary) -> bool:
	return not items(photo).is_empty()


## Caption legibility / placement → quality delta (notes appended).
static func _score_caption(photo: Dictionary, hero_rect: Rect2, notes: Array, hero_word: String = "the beer") -> float:
	var q: float = 0.0
	var cap: Dictionary = photo.get("caption", {})
	var txt: String = str(cap.get("text", "")).strip_edges()
	if txt == "":
		return 0.0
	var cr: Rect2 = caption_rect(photo)
	var tc := Color(str(cap.get("color", "#ffffff")))
	var bg: float = backdrop_luma(photo, cr.get_center().y)
	var contrast: float = absf(tc.get_luminance() - bg)
	if bool(cap.get("shadow", false)):
		contrast += 0.18
	if contrast < 0.30:
		q -= 0.08
		notes.append({ "text": "Caption is hard to read on that background", "good": false })
	elif contrast > 0.5:
		q += 0.02
	if hero_rect.has_area() and cr.intersects(hero_rect.grow(-0.02)):
		q -= 0.06
		notes.append({ "text": "The caption covers %s" % hero_word, "good": false })
	if float(cap.get("size", 64.0)) < 34.0:
		q -= 0.03
		notes.append({ "text": "Caption is tiny on a phone", "good": false })
	if cr.position.x < -0.01 or cr.end.x > 1.01 or cr.position.y < -0.01 or cr.end.y > 1.01:
		q -= 0.05
		notes.append({ "text": "Caption runs off the photo", "good": false })
	if txt.length() > 48:
		q -= 0.03
		notes.append({ "text": "Long caption — nobody reads that much", "good": false })
	return q

