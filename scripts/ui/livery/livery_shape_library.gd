# livery_shape_library.gd
# A procedural starter set of "vinyl" shapes for the livery editor.
#
# Every shape is returned as an Array of PackedVector2Array polygons in UNIT
# space — points live roughly in [-0.5, 0.5] on both axes, centered on the
# origin. Multi-part silhouettes (e.g. a pint glass with a separate base) return
# more than one polygon; the renderer fills them all with the element's color.
#
# This is the seed catalog. A later pass can add an art-pack loader that drops
# more shapes (PNG/SVG) into the same category structure, but these vector
# primitives make the editor fully usable today with zero external assets.
class_name LiveryShapeLibrary
extends RefCounted

# Category → ordered list of shape ids. Drives the palette grouping in the UI.
const CATEGORIES := {
	"Primitives": ["circle", "square", "triangle", "diamond", "star", "hexagon", "octagon", "half_circle", "heart", "cross"],
	"Patterns":   ["checker", "stripes"],
	"Brewing": [
		"hop", "hop_long", "barley", "pint", "pint_glass", "barrel", "barrel_side", "cask",
		"mash_paddle", "fermentor_vertical", "fermentor_horizontal", "brewhouse", "tri_clamp",
		"tri_clamp_open", "beer_mug", "beer_mug_dimpled", "bottle", "can", "tap_fountain",
		"side_pull_tap", "bottle_opener", "bottle_cap", "bottle_cap_plain",
	],
	"Lauter": [
		"lauter_plate", "lauter_plate_round", "lauter_pint",
	],
	"Nature": [
		"leaf", "leaf_oak", "leaf_twig", "mountain", "mountain_trail", "sun", "sun_wavy", "sunrise",
		"moon", "moon_stars", "raindrop", "raindrops", "raindrop_ripple", "cloud", "cloud_rain",
		"cloud_sun", "waves", "wave_big", "ripples", "tree", "tree_bubbly", "tree_apple", "pine",
		"spruce", "pine_snow", "pine_tree", "pine_hill", "pine_badge", "tall_grass", "cattails",
		"grass_tufts", "campfire", "campfire_stones",
	],
	"Animals": [
		"paw", "paw_claws", "paw_prints", "fish", "bird", "bird_swallow", "owl", "cat", "cat_face",
		"cat_sleeping", "wolf", "rabbit", "rabbit_face", "bee", "bee_buzz", "bee_hex",
	],
	"Dogs": [
		"dog_lab", "dachshund", "dog_pup", "dog_shepherd",
	],
	"Symbols": [
		"flag", "flag_banner", "bunting", "compass", "compass_pocket", "compass_star", "anchor",
		"anchor_rope", "anchor_badge", "spiderweb", "spiderweb_round", "spiderweb_spider", "beehive",
		"beehive_bees", "bridge", "bridge_footbridge", "bridge_modern", "bridge_girder",
		"bridge_covered", "bridge_suspension", "bridge_stone_arch",
	],
	"Farm": [
		"barn", "barn_silo", "field", "field_fence", "ufo", "road", "road_sign", "river",
		"river_pines",
	],
	"Crest": [
		"shield", "shield_quartered", "shield_round", "lion", "lion_shield",
	],
	"Bar Games & Sports": [
		"dartboard", "dart", "cornhole_board", "cornhole_bags", "cornhole_bag_stack", "football",
		"soccer_ball", "football_goal", "hockey_sticks",
	],
	"Framing & Can Design": [
		"shield", "crest", "crest_crowned", "seal", "ribbon", "ribbon_bow", "ribbon_wave", "banner",
		"banner_folded", "banner_hanging", "wheat_stalks", "wheat_bundle", "wheat_wreath", "hop_vines",
		"hop_vine_corner", "hop_wreath", "oak_leaves", "oak_wreath", "oak_crossed", "beer_mascot",
		"can_mascot", "pint_cap_mascot", "celtic_knot", "celtic_square", "celtic_ring", "celtic_line",
		"celtic_border", "celtic_corner", "celtic_corner_knot", "flames", "flame_big", "flames_hotrod",
		"mosaic_cave", "mosaic_round", "mosaic_arch", "stripes_bold", "checker_band", "chess_board",
		"sunburst", "color_block", "prohibition",
	],
	"Characters & Props": [
		"skull", "skull_bones", "skull_foam", "hop_head_skull", "hop_crown_skull", "hop_skull_face",
		"eyeglasses", "eyeglasses_square", "aviators", "safety_goggles", "goggles_vents",
		"goggles_band", "hat", "beanie", "trucker_cap", "hardhat", "hardhat_star", "hardhat_lamp",
	],
	"Competition Unlocks": [],
}

const DISPLAY_NAMES := {
	"pine": "Pine",
	"pine_tree": "Pine Trees",
	"bridge": "Truss Bridge",
	"bridge_modern": "Arch Bridge",
	"bridge_covered": "Covered Bridge",
	"bridge_suspension": "Suspension Bridge",
	"bridge_stone_arch": "Stone Arch Bridge",
	"pint": "Pint",
	"pint_glass": "Pint Glass",
	"half_circle": "Half Circle",
	"hop_long": "Hop Long",
	"tall_grass": "Tall Grass",
	"hop": "Hop",
	"barley": "Barley",
	"barrel": "Barrel",
	"barrel_side": "Barrel, Side",
	"tri_clamp_open": "Tri-clamp Open",
	"beer_mug_dimpled": "Dimpled Mug",
	"bottle_cap_plain": "Plain Cap",
	"lauter_plate": "Lauter Logo",
	"lauter_plate_round": "Lauter Round Logo",
	"lauter_pint": "Lauter Pint",
	"leaf": "Leaf",
	"leaf_oak": "Oak Leaf",
	"leaf_twig": "Leaves on a Twig",
	"mountain": "Mountain",
	"mountain_trail": "Mountain Trail",
	"sun": "Sun",
	"sun_wavy": "Wavy Sun",
	"sunrise": "Sunrise",
	"moon": "Moon",
	"moon_stars": "Moon and Stars",
	"raindrop": "Raindrop",
	"raindrops": "Raindrops",
	"raindrop_ripple": "Drop and Ripple",
	"cloud": "Cloud",
	"cloud_rain": "Rain Cloud",
	"cloud_sun": "Sun and Cloud",
	"waves": "Waves",
	"wave_big": "Big Wave",
	"ripples": "Ripples",
	"tree": "Tree",
	"tree_bubbly": "Bubbly Tree",
	"tree_apple": "Apple Tree",
	"spruce": "Spruce",
	"pine_snow": "Snowy Pine",
	"pine_hill": "Pine on a Hill",
	"pine_badge": "Pine Badge",
	"cattails": "Cattails",
	"grass_tufts": "Grass Tufts",
	"campfire": "Campfire",
	"campfire_stones": "Campfire, Stones",
	"paw": "Paw",
	"paw_claws": "Paw with Claws",
	"paw_prints": "Paw Prints",
	"fish": "Fish (trout)",
	"bird": "Songbird",
	"bird_swallow": "Swallow",
	"owl": "Owl",
	"cat": "Cat",
	"cat_face": "Cat Face",
	"cat_sleeping": "Sleeping Cat",
	"wolf": "Wolf Head",
	"rabbit": "Rabbit",
	"rabbit_face": "Rabbit Face",
	"bee": "Bee",
	"bee_buzz": "Buzzing Bee",
	"bee_hex": "Bee on Honeycomb",
	"dog_lab": "Lab",
	"dachshund": "Dachshund",
	"dog_pup": "Pup Face",
	"dog_shepherd": "Shepherd",
	"flag": "Flag",
	"flag_banner": "Banner Flag",
	"bunting": "Bunting",
	"compass": "Compass Rose",
	"compass_pocket": "Pocket Compass",
	"compass_star": "Compass Star",
	"anchor": "Anchor",
	"anchor_rope": "Anchor and Rope",
	"anchor_badge": "Anchor Badge",
	"spiderweb": "Corner Web",
	"spiderweb_round": "Round Web",
	"spiderweb_spider": "Web and Spider",
	"beehive": "Box Hive",
	"beehive_bees": "Skep and Bees",
	"bridge_footbridge": "Footbridge",
	"bridge_girder": "Girder Bridge",
	"barn": "Barn",
	"barn_silo": "Barn and Silo",
	"field": "Field",
	"field_fence": "Field and Fence",
	"ufo": "UFO",
	"road": "Winding Road",
	"road_sign": "Road Sign",
	"river": "River",
	"river_pines": "River and Pines",
	"shield": "Shield",
	"shield_quartered": "Quartered Shield",
	"shield_round": "Round Shield",
	"lion": "Lion",
	"lion_shield": "Lion Shield",
	"cornhole_bag_stack": "Cornhole Bags",
	"soccer_ball": "Soccer Ball",
	"football_goal": "Field Goal",
	"skull_bones": "Skull and Crossbones",
	"skull_foam": "Foamy Skull",
	"hop_crown_skull": "Hop-crown Skull",
	"hop_skull_face": "Hop with a Face",
	"eyeglasses_square": "Square Frames",
	"aviators": "Aviators",
	"goggles_vents": "Vented Goggles",
	"goggles_band": "Goggles on a Band",
	"beanie": "Beanie",
	"trucker_cap": "Trucker Cap",
	"hardhat_star": "Hard Hat, Star",
	"hardhat_lamp": "Hard Hat, Headlamp",
	"crest_crowned": "Crowned Crest",
	"seal": "Round Seal",
	"ribbon_bow": "Bow",
	"ribbon_wave": "Wavy Ribbon",
	"banner_folded": "Folded Banner",
	"banner_hanging": "Hanging Banner",
	"wheat_bundle": "Wheat Bundle",
	"wheat_wreath": "Wheat Wreath",
	"hop_vine_corner": "Hop Vine Corner",
	"hop_wreath": "Hop Wreath",
	"oak_wreath": "Oak Wreath",
	"oak_crossed": "Crossed Oak Leaves",
	"can_mascot": "Can Buddy",
	"pint_cap_mascot": "Pint in a Cap",
	"celtic_square": "Four-loop Knot",
	"celtic_ring": "Ringed Knot",
	"celtic_line": "Celtic Braid",
	"celtic_border": "Celtic Border",
	"celtic_corner": "Celtic Corner",
	"celtic_corner_knot": "Celtic Corner Knot",
	"flame_big": "Big Flame",
	"flames_hotrod": "Hot-rod Flames",
	"mosaic_round": "Mosaic Medallion",
	"mosaic_arch": "Mosaic Cave Mouth",
	"chess_board": "Chess Board",
}

# "glass:<recipe_var>" — a placeable glass silhouette generated from the SAME
# profile the player blows in the glass-blowing minigame, so the glass on a label
# looks exactly like the one they can craft.
const GLASS_PREFIX := "glass:"

## Ids for every craftable glass, as vinyl-shape ids ("glass:shaker_pint", …).
static func glass_ids() -> Array:
	var out: Array = []
	for r in CraftingRecipeDatabase.glass_shape_recipes():
		out.append(GLASS_PREFIX + r.output)
	return out

## Categories including Glassware and the live Competition Unlocks stamp list.
static func categories() -> Dictionary:
	var c: Dictionary = CATEGORIES.duplicate(true)
	c["Glassware"] = glass_ids()
	c["Competition Unlocks"] = LiveryAwardStamps.all_ids()
	return c

## Shape ids the palette should show for a category filter + search string.
static func filtered_ids(category: String, query: String) -> Array:
	var cats := categories()
	var ids: Array = []
	if category == "" or category == "All":
		for cat in cats:
			for id in cats[cat]:
				if not ids.has(id):
					ids.append(id)
	elif cats.has(category):
		ids = (cats[category] as Array).duplicate()
	var q := query.strip_edges().to_lower()
	if q == "":
		return ids
	var out: Array = []
	for id in ids:
		var label := display_name(str(id)).to_lower()
		if q in str(id).to_lower() or q in label:
			out.append(id)
	return out

static func all_ids() -> Array:
	var out: Array = []
	for cat in categories():
		for id in categories()[cat]:
			out.append(id)
	return out

static func display_name(id: String) -> String:
	if id.begins_with(GLASS_PREFIX):
		var r = CraftingRecipeDatabase.find_glass_shape(id.substr(GLASS_PREFIX.length()))
		return r.display_name if r else id.capitalize()
	if LiveryAwardStamps.is_award_id(id):
		return LiveryAwardStamps.display_name(id)
	if LiveryShapeExtra.has(id):
		return LiveryShapeExtra.display_name(id)
	if DISPLAY_NAMES.has(id):
		return str(DISPLAY_NAMES[id])
	return id.capitalize()

# Returns Array[PackedVector2Array] in unit space for the given shape id.
static func polygons(id: String) -> Array:
	# Drawn silhouettes (data/livery_vinyls.json) win over the code-drawn fallbacks below,
	# so every id keeps working for saved designs while it shows the new art.
	if has_baked(id):
		return _baked(id)
	match id:
		"circle":   return [_ngon(40)]
		"square":   return [PackedVector2Array([Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)])]
		"triangle": return [PackedVector2Array([Vector2(0, -0.5), Vector2(0.5, 0.45), Vector2(-0.5, 0.45)])]
		"diamond":  return [PackedVector2Array([Vector2(0, -0.5), Vector2(0.42, 0), Vector2(0, 0.5), Vector2(-0.42, 0)])]
		"star":     return [_star(5, 0.5, 0.21)]
		"hexagon":  return [_ngon(6, 0.5, -PI / 2.0)]
		"octagon":  return [_ngon(8, 0.5, -PI / 2.0 + PI / 8.0)]
		"half_circle": return [_half_circle()]
		"heart":    return [_heart()]
		"cross":    return [_cross()]
		"checker":  return _checker()
		"stripes":  return _stripes()
		"hop_wide": return _baked("hop")   # retired; old saved designs fall back to the hop
		"barley":   return _barley()
		"pint":     return [_pint()]
		"mountain": return [_mountain()]
		"sun":      return [_star(12, 0.5, 0.30)]
		"moon":     return [_moon()]
		"raindrop": return [_raindrop()]
		"cloud":    return _cloud()
		"waves":    return _waves()
		"tree":     return _tree()
		"pine", "pine_tree": return _pine()
		"tall_grass": return _tall_grass()
		"campfire": return _campfire()
		"paw":      return _paw()
		"fish":     return [_fish()]
		"bird":     return [_bird()]
		"cat":      return _cat()
		"wolf":     return [_wolf()]
		"rabbit":   return _rabbit()
		"bee":      return _bee()
		"flag":     return _flag()
		"compass":  return _compass()
		"anchor":   return _anchor()
		"spiderweb": return _spiderweb()
		"beehive":  return _beehive()
		"bridge", "bridge_stone_arch": return _bridge_stone_arch()
		"bridge_modern": return _bridge_modern()
		"bridge_covered": return _bridge_covered()
		"bridge_suspension": return _bridge_suspension()
		"barn":     return [_barn()]
		"field":    return _field()
		"road":     return [_road()]
		"river":    return [_river()]
		"shield":   return [_shield()]
		"lion":     return _lion()
		_:
			if LiveryAwardStamps.is_award_id(id):
				return LiveryAwardStamps.polygons(id)
			if LiveryShapeExtra.has(id):
				# Blender silhouettes (tools/blender/livery_silhouettes.py) win over
				# the hand-coded fallbacks once they've been traced into the data file.
				if has_baked(id):
					return _baked(id)
				return LiveryShapeExtra.polygons(id)
			if id.begins_with(GLASS_PREFIX):
				var r = CraftingRecipeDatabase.find_glass_shape(id.substr(GLASS_PREFIX.length()))
				if r:
					return [_glass_from_profile(r.target_widths, r.target_heights)]
			return [_ngon(40)]

## Polygons the renderer should stroke in outline mode: overlapping parts are
## unioned so only the outer silhouette is drawn (no interior triangle / circle seams).
static func draw_polygons(id: String, outline: bool) -> Array:
	if outline and LiveryAwardStamps.has_silhouette(id):
		return LiveryAwardStamps.outline_rings(id)
	var polys := polygons(id)
	if outline:
		return outline_polygons(polys)
	return polys

static func outline_polygons(polys: Array) -> Array:
	return union_overlapping(polys)

## Union overlapping polygons with Geometry2D.merge_polygons. Disjoint parts
## (checker squares, stripe bands) stay separate so their own outlines remain.
static func union_overlapping(polys: Array) -> Array:
	var items: Array = []
	for p in polys:
		if p is PackedVector2Array and (p as PackedVector2Array).size() >= 3:
			items.append(_clean_poly(p))
	if items.size() <= 1:
		return items
	var guard := 0
	var changed := true
	while changed and guard < 48:
		changed = false
		guard += 1
		var next: Array = []
		var used: Array = []
		used.resize(items.size())
		for i in items.size():
			used[i] = false
		for i in items.size():
			if bool(used[i]):
				continue
			var a: PackedVector2Array = items[i]
			used[i] = true
			for j in range(i + 1, items.size()):
				if bool(used[j]):
					continue
				var merged: Array = Geometry2D.merge_polygons(a, items[j])
				if merged.size() == 1 and merged[0] is PackedVector2Array and (merged[0] as PackedVector2Array).size() >= 3:
					a = merged[0]
					used[j] = true
					changed = true
			next.append(a)
		items = next
	return items

static func _clean_poly(p: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for v in p:
		if out.is_empty() or out[out.size() - 1].distance_to(v) > 0.00001:
			out.append(v)
	if out.size() >= 2 and out[0].distance_to(out[out.size() - 1]) <= 0.00001:
		out.remove_at(out.size() - 1)
	return out

# ─── Baked clip-art vinyls ───────────────────────────────────────────────────
# Detailed shapes (hops traced from hand-drawn art, barrel, leaf) live in a data
# file as flat [x, y, x, y, …] rings. Detail comes from the GAPS between pieces,
# so filled and outline modes both read as line art. Loaded once, then cached.
const BAKED_PATH := "res://data/livery_vinyls.json"
static var _baked_cache: Dictionary = {}

## True when the baked data file has an outline for `id`.
static func has_baked(id: String) -> bool:
	_baked("")
	return _baked_cache.has(id)

static func _baked(id: String) -> Array:
	if _baked_cache.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BAKED_PATH))
		if parsed is Dictionary:
			for key: String in parsed:
				var polys: Array = []
				for flat: Array in parsed[key]:
					var p := PackedVector2Array()
					for i in range(0, flat.size() - 1, 2):
						p.append(Vector2(float(flat[i]), float(flat[i + 1])))
					polys.append(p)
				_baked_cache[key] = polys
	if _baked_cache.has(id):
		return _baked_cache[id]
	return [_ngon(40)]

# ─── Generators ──────────────────────────────────────────────────────────────

static func _ngon(sides: int, r: float = 0.5, start: float = -PI / 2.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(sides):
		var a := start + TAU * float(i) / float(sides)
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts

# A half-disc / dome — curved top, flat bottom.
static func _half_circle() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := 26
	for i in range(n + 1):
		var a := PI * float(i) / float(n)          # 0 → PI, sweeps the top edge
		pts.append(Vector2(cos(a) * 0.5, -sin(a) * 0.5 + 0.22))
	return pts

# A crescent moon: a big circle with a second, offset circle "biting" out of its
# right side, leaving a thin sliver that opens to the right.
static func _moon() -> PackedVector2Array:
	var r := 0.5                # outer disc
	var dx := 0.35             # inner (bite) circle centre, offset right
	var ri := 0.62             # inner (bite) circle radius
	# The two circles cross at (ix, ±iy).
	var ix := (r * r - ri * ri + dx * dx) / (2.0 * dx)
	var iy := sqrt(maxf(r * r - ix * ix, 0.0))
	# Centre the sliver horizontally in the unit box (its x-range is [-r, ix]).
	var off := Vector2(-((-r + ix) * 0.5), 0.0)

	var pts := PackedVector2Array()
	var n := 30
	# Outer arc: top crossing → left → bottom crossing (CCW, the long way past π).
	var a0 := atan2(iy, ix)
	var a1 := atan2(-iy, ix) + TAU
	for i in range(n + 1):
		var t := lerpf(a0, a1, float(i) / float(n))
		pts.append(Vector2(cos(t) * r, sin(t) * r) + off)
	# Inner arc: bottom crossing → left → top crossing, along the bite circle.
	var b0 := atan2(-iy, ix - dx)
	var b1 := atan2(iy, ix - dx)
	if b0 < b1:
		b0 += TAU
	for i in range(n + 1):
		var t := lerpf(b0, b1, float(i) / float(n))
		pts.append(Vector2(dx + cos(t) * ri, sin(t) * ri) + off)
	return pts

static func _star(points: int, outer: float, inner: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := points * 2
	for i in range(n):
		var a := -PI / 2.0 + TAU * float(i) / float(n)
		var r: float = outer if i % 2 == 0 else inner
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts

static func _heart() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(48):
		var t := TAU * float(i) / 48.0
		var x := 16.0 * pow(sin(t), 3.0)
		var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
		pts.append(Vector2(x / 34.0, -y / 34.0))
	return pts

# An ellipse polygon, optionally rotated, centered at `c`.
static func _oval(c: Vector2, rx: float, ry: float, rot: float = 0.0, steps: int = 22) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps):
		var a := TAU * float(i) / float(steps)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	return pts

static func _barley() -> Array:
	# An ear of barley: a slim central stalk, paired kernels stepping down, and
	# long awns fanning off the top. Built from several ovals + thin spikes.
	var polys: Array = []
	# Stalk.
	polys.append(_oval(Vector2(0.0, 0.34), 0.018, 0.16))
	# Kernel pairs along the head.
	var rows := 5
	for r in range(rows):
		var t := float(r) / float(rows - 1)
		var y := lerpf(-0.18, 0.22, t)
		var off := lerpf(0.055, 0.12, t)
		var kr := lerpf(0.085, 0.06, t)
		polys.append(_oval(Vector2(-off, y), kr * 0.55, kr, deg_to_rad(22)))
		polys.append(_oval(Vector2(off, y), kr * 0.55, kr, deg_to_rad(-22)))
	# Top kernel.
	polys.append(_oval(Vector2(0.0, -0.26), 0.05, 0.1))
	# Awns (long bristles) fanning up.
	for a: float in [-0.26, -0.12, 0.0, 0.12, 0.26]:
		var tipx := a
		var basex := a * 0.35
		polys.append(PackedVector2Array([
			Vector2(basex - 0.012, -0.24),
			Vector2(basex + 0.012, -0.24),
			Vector2(tipx, -0.5),
		]))
	return polys

# ─── Animals ─────────────────────────────────────────────────────────────────

static func _paw() -> Array:
	# A paw print: a large pad with four toe beans above it.
	var polys: Array = []
	polys.append(_oval(Vector2(0.0, 0.16), 0.24, 0.2))                 # main pad
	polys.append(_oval(Vector2(-0.24, -0.16), 0.09, 0.11, deg_to_rad(18)))
	polys.append(_oval(Vector2(-0.085, -0.3), 0.085, 0.115))
	polys.append(_oval(Vector2(0.085, -0.3), 0.085, 0.115))
	polys.append(_oval(Vector2(0.24, -0.16), 0.09, 0.11, deg_to_rad(-18)))
	return polys

static func _fish() -> PackedVector2Array:
	# Classic fish: pointed head at left, forked tail at right.
	return PackedVector2Array([
		Vector2(-0.5, 0.0),
		Vector2(-0.28, -0.16),
		Vector2(0.04, -0.22),
		Vector2(0.24, -0.12),
		Vector2(0.28, -0.02),
		Vector2(0.5, -0.2),
		Vector2(0.42, 0.0),
		Vector2(0.5, 0.2),
		Vector2(0.28, 0.02),
		Vector2(0.24, 0.12),
		Vector2(0.04, 0.22),
		Vector2(-0.28, 0.16),
	])

static func _bird() -> PackedVector2Array:
	# A bird in flight — a thick swept "V" (gull silhouette).
	return PackedVector2Array([
		Vector2(-0.5, -0.06),
		Vector2(-0.24, -0.2),
		Vector2(0.0, -0.02),
		Vector2(0.24, -0.2),
		Vector2(0.5, -0.06),
		Vector2(0.24, 0.06),
		Vector2(0.0, 0.2),
		Vector2(-0.24, 0.06),
	])

static func _cat() -> Array:
	# A cat head: round face with two triangular ears.
	var polys: Array = []
	polys.append(_ngon(28, 0.32, -PI / 2.0))                          # face (centered)
	# Shift the face down a touch and add ears.
	var face := polys[0] as PackedVector2Array
	for i in range(face.size()):
		face[i] = face[i] + Vector2(0.0, 0.06)
	polys[0] = face
	polys.append(PackedVector2Array([Vector2(-0.31, -0.12), Vector2(-0.12, -0.2), Vector2(-0.08, 0.04)]))
	polys.append(PackedVector2Array([Vector2(0.31, -0.12), Vector2(0.12, -0.2), Vector2(0.08, 0.04)]))
	return polys

static func _wolf() -> PackedVector2Array:
	# A wolf/fox head facing forward: two ear points up, snout down.
	return PackedVector2Array([
		Vector2(-0.3, -0.34),
		Vector2(-0.12, -0.12),
		Vector2(0.0, -0.2),
		Vector2(0.12, -0.12),
		Vector2(0.3, -0.34),
		Vector2(0.24, 0.04),
		Vector2(0.13, 0.12),
		Vector2(0.07, 0.32),
		Vector2(0.0, 0.4),
		Vector2(-0.07, 0.32),
		Vector2(-0.13, 0.12),
		Vector2(-0.24, 0.04),
	])

static func _rabbit() -> Array:
	# A rabbit: round head with two tall ears.
	var polys: Array = []
	polys.append(_oval(Vector2(0.0, 0.22), 0.22, 0.2))                # head
	polys.append(_oval(Vector2(-0.1, -0.14), 0.07, 0.26, deg_to_rad(-12)))
	polys.append(_oval(Vector2(0.1, -0.14), 0.07, 0.26, deg_to_rad(12)))
	return polys

# Build a glass silhouette (unit space, rim at y=-0.5 → base at y=0.5) by sampling
# the EXACT same smooth taper the glass-blowing minigame draws — so the glass on a
# label is curve-for-curve identical to the one the player blows.
static func _glass_from_profile(widths: Array, heights: Array) -> PackedVector2Array:
	if widths.is_empty():
		return _pint()
	const STEPS := 28
	var right: Array = []
	for i in range(STEPS + 1):
		var ft: float = float(i) / float(STEPS)                       # 0 rim → 1 base
		var w: float = GlassBlowingMinigame.sample_width_at(widths, heights, ft)
		right.append(Vector2(w * 0.5, ft - 0.5))                     # ×0.5 → unit box
	# Right edge top→bottom, then mirror back up the left edge.
	var pts: PackedVector2Array = PackedVector2Array()
	for p in right:
		pts.append(p)
	for i in range(right.size() - 1, -1, -1):
		var p: Vector2 = right[i]
		pts.append(Vector2(-p.x, p.y))
	return pts

static func _pint() -> PackedVector2Array:
	# A pint glass silhouette: a tapered tumbler (nonic-ish profile).
	return PackedVector2Array([
		Vector2(-0.26, -0.5), Vector2(0.26, -0.5),
		Vector2(0.30, -0.15), Vector2(0.22, -0.05),
		Vector2(0.30, 0.05), Vector2(0.18, 0.5),
		Vector2(-0.18, 0.5), Vector2(-0.30, 0.05),
		Vector2(-0.22, -0.05), Vector2(-0.30, -0.15),
	])

static func _mountain() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-0.5, 0.45),
		Vector2(-0.15, -0.2),
		Vector2(-0.02, 0.0),
		Vector2(0.12, -0.5),
		Vector2(0.5, 0.45),
	])

static func _shield() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-0.42, -0.45), Vector2(0.42, -0.45),
		Vector2(0.42, 0.05), Vector2(0.30, 0.30),
		Vector2(0.0, 0.5), Vector2(-0.30, 0.30),
		Vector2(-0.42, 0.05),
	])

# ─── Rotation helpers ─────────────────────────────────────────────────────────
static func _rot_rect(c: Vector2, w: float, h: float, ang: float) -> PackedVector2Array:
	var base := [Vector2(-w * 0.5, -h * 0.5), Vector2(w * 0.5, -h * 0.5), Vector2(w * 0.5, h * 0.5), Vector2(-w * 0.5, h * 0.5)]
	var out := PackedVector2Array()
	for p in base:
		out.append(c + (p as Vector2).rotated(ang))
	return out

static func _rotate_poly(p: PackedVector2Array, ang: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for v in p:
		out.append(v.rotated(ang))
	return out

# ─── Primitives / patterns ────────────────────────────────────────────────────
static func _cross() -> PackedVector2Array:
	var a := 0.17
	var b := 0.5
	return PackedVector2Array([
		Vector2(-a, -b), Vector2(a, -b), Vector2(a, -a), Vector2(b, -a),
		Vector2(b, a), Vector2(a, a), Vector2(a, b), Vector2(-a, b),
		Vector2(-a, a), Vector2(-b, a), Vector2(-b, -a), Vector2(-a, -a),
	])

static func _checker() -> Array:
	var polys: Array = []
	var n := 4
	var cs := 1.0 / float(n)
	for gy in range(n):
		for gx in range(n):
			if (gx + gy) % 2 == 0:
				var x := -0.5 + float(gx) * cs
				var y := -0.5 + float(gy) * cs
				polys.append(PackedVector2Array([Vector2(x, y), Vector2(x + cs, y), Vector2(x + cs, y + cs), Vector2(x, y + cs)]))
	return polys

static func _stripes() -> Array:
	var polys: Array = []
	var n := 5
	var h := 1.0 / float(2 * n - 1)
	for i in range(n):
		var y := -0.5 + float(i) * 2.0 * h
		polys.append(PackedVector2Array([Vector2(-0.5, y), Vector2(0.5, y), Vector2(0.5, y + h), Vector2(-0.5, y + h)]))
	return polys

# ─── Brewing / nature ─────────────────────────────────────────────────────────
static func _cubic(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return p0 * (u * u * u) + p1 * (3.0 * u * u * t) + p2 * (3.0 * u * t * t) + p3 * (t * t * t)

# Smooth teardrop: cubic-bezier shoulders into a circular bulb, no kinked joins.
static func _raindrop() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var tip := Vector2(0.0, -0.50)
	var left := Vector2(-0.32, 0.10)
	var right := Vector2(0.32, 0.10)
	var n := 16
	for i in range(n + 1):
		pts.append(_cubic(tip, Vector2(-0.02, -0.28), Vector2(-0.30, -0.10), left, float(i) / float(n)))
	var bulb_n := 22
	for i in range(1, bulb_n):
		var a := lerpf(PI, 0.0, float(i) / float(bulb_n))
		pts.append(Vector2(cos(a) * 0.32, 0.10 + sin(a) * 0.32))
	for i in range(n + 1):
		pts.append(_cubic(right, Vector2(0.30, -0.10), Vector2(0.02, -0.28), tip, float(i) / float(n)))
	return pts

static func _cloud() -> Array:
	return [
		_oval(Vector2(-0.24, 0.04), 0.20, 0.16),
		_oval(Vector2(0.0, -0.06), 0.27, 0.22),
		_oval(Vector2(0.26, 0.04), 0.20, 0.16),
		_oval(Vector2(-0.02, 0.13), 0.34, 0.13),
	]

# Stylized curling ocean / river crests — each layer is a filled ribbon with a
# hooked lip, stacked so the silhouette reads as water rather than sine strips.
static func _waves() -> Array:
	return [
		_wave_crest(-0.28, 0.00, 1.00),
		_wave_curl(-0.28, 1.00),
		_wave_crest(-0.02, 0.18, 0.92),
		_wave_curl(-0.02, 0.92),
		_wave_crest(0.24, 0.34, 0.84),
		_wave_curl(0.24, 0.84),
	]

static func _wave_crest(y_base: float, phase: float, scale: float) -> PackedVector2Array:
	var top := PackedVector2Array()
	var bot := PackedVector2Array()
	var steps := 26
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var x := lerpf(-0.50, 0.38, t) * scale
		var y := y_base + sin((t + phase) * TAU) * 0.055 * scale
		top.append(Vector2(x, y))
		bot.append(Vector2(x, y + 0.12 * scale))
	var pts := PackedVector2Array()
	for p in top:
		pts.append(p)
	for i in range(bot.size() - 1, -1, -1):
		pts.append(bot[i])
	return pts

static func _wave_curl(y_base: float, scale: float) -> PackedVector2Array:
	# Separate hooked lip that overlaps the crest so outline union hides the seam.
	var pts := PackedVector2Array()
	var c := Vector2(0.34 * scale, y_base - 0.02 * scale)
	var n := 14
	for i in range(n + 1):
		var a := lerpf(PI * 0.05, PI * 1.35, float(i) / float(n))
		pts.append(c + Vector2(cos(a) * 0.13, -sin(a) * 0.13) * scale)
	for i in range(n, -1, -1):
		var a := lerpf(PI * 0.05, PI * 1.35, float(i) / float(n))
		pts.append(c + Vector2(cos(a) * 0.05, -sin(a) * 0.05) * scale)
	return pts

static func _tree() -> Array:
	return [
		_oval(Vector2(0.0, -0.12), 0.34, 0.34),
		PackedVector2Array([Vector2(-0.06, 0.14), Vector2(0.06, 0.14), Vector2(0.06, 0.5), Vector2(-0.06, 0.5)]),
	]

static func _pine() -> Array:
	return [
		PackedVector2Array([Vector2(0.0, -0.5), Vector2(0.22, -0.16), Vector2(-0.22, -0.16)]),
		PackedVector2Array([Vector2(0.0, -0.30), Vector2(0.31, 0.06), Vector2(-0.31, 0.06)]),
		PackedVector2Array([Vector2(0.0, -0.06), Vector2(0.40, 0.32), Vector2(-0.40, 0.32)]),
		PackedVector2Array([Vector2(-0.06, 0.32), Vector2(0.06, 0.32), Vector2(0.06, 0.5), Vector2(-0.06, 0.5)]),
	]

static func _blade(bx: float, tipy: float, tipdx: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(bx - 0.035, 0.5), Vector2(bx + 0.035, 0.5), Vector2(bx + tipdx, tipy)])

static func _tall_grass() -> Array:
	return [
		_blade(-0.34, -0.28, 0.06), _blade(-0.15, -0.48, -0.05),
		_blade(0.03, -0.5, 0.05), _blade(0.20, -0.42, 0.09), _blade(0.36, -0.24, -0.05),
	]

static func _campfire() -> Array:
	return [
		PackedVector2Array([
			Vector2(0.0, -0.5), Vector2(0.13, -0.18), Vector2(0.20, 0.06), Vector2(0.08, 0.20),
			Vector2(0.0, 0.06), Vector2(-0.08, 0.20), Vector2(-0.20, 0.06), Vector2(-0.13, -0.18)]),
		_rot_rect(Vector2(0.0, 0.36), 0.46, 0.10, deg_to_rad(16.0)),
		_rot_rect(Vector2(0.0, 0.36), 0.46, 0.10, deg_to_rad(-16.0)),
	]

# ─── Animals / symbols / farm / crest ─────────────────────────────────────────
static func _bee() -> Array:
	return [
		_oval(Vector2(0.06, 0.08), 0.28, 0.20),
		_oval(Vector2(-0.28, -0.02), 0.11, 0.09, deg_to_rad(-20.0)),
		_oval(Vector2(-0.02, -0.22), 0.16, 0.10, deg_to_rad(-35.0)),
		_oval(Vector2(0.18, -0.22), 0.16, 0.10, deg_to_rad(-55.0)),
	]

static func _flag() -> Array:
	var polys: Array = []
	polys.append(PackedVector2Array([Vector2(-0.42, -0.5), Vector2(-0.35, -0.5), Vector2(-0.35, 0.5), Vector2(-0.42, 0.5)]))
	var flag := PackedVector2Array()
	var steps := 16
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		flag.append(Vector2(lerpf(-0.35, 0.46, t), -0.42 + sin(t * TAU) * 0.05))
	for i in range(steps, -1, -1):
		var t := float(i) / float(steps)
		flag.append(Vector2(lerpf(-0.35, 0.46, t), -0.04 + sin(t * TAU) * 0.05))
	polys.append(flag)
	return polys

static func _compass() -> Array:
	return [_star(4, 0.5, 0.10), _rotate_poly(_star(4, 0.34, 0.09), PI / 4.0)]

static func _anchor() -> Array:
	return [
		_oval(Vector2(0.0, -0.42), 0.10, 0.10),
		PackedVector2Array([Vector2(-0.05, -0.36), Vector2(0.05, -0.36), Vector2(0.05, 0.30), Vector2(-0.05, 0.30)]),
		PackedVector2Array([Vector2(-0.28, -0.18), Vector2(0.28, -0.18), Vector2(0.28, -0.10), Vector2(-0.28, -0.10)]),
		PackedVector2Array([
			Vector2(0.0, 0.5), Vector2(0.36, 0.26), Vector2(0.29, 0.18), Vector2(0.09, 0.34),
			Vector2(0.0, 0.24), Vector2(-0.09, 0.34), Vector2(-0.29, 0.18), Vector2(-0.36, 0.26)]),
	]

static func _spiderweb() -> Array:
	var polys: Array = []
	var spokes := 8
	for i in range(spokes):
		var a := TAU * float(i) / float(spokes)
		var dir := Vector2(cos(a), sin(a))
		var perp := Vector2(-dir.y, dir.x) * 0.012
		polys.append(PackedVector2Array([perp, dir * 0.5 + perp, dir * 0.5 - perp, -perp]))
	for rf: float in [0.20, 0.34, 0.48]:
		for i in range(spokes):
			var a0 := TAU * float(i) / float(spokes)
			var a1 := TAU * float(i + 1) / float(spokes)
			var p0 := Vector2(cos(a0), sin(a0)) * rf
			var p1 := Vector2(cos(a1), sin(a1)) * rf
			var nrm := (p1 - p0).normalized()
			var perp2 := Vector2(-nrm.y, nrm.x) * 0.010
			polys.append(PackedVector2Array([p0 + perp2, p1 + perp2, p1 - perp2, p0 - perp2]))
	return polys

static func _beehive() -> Array:
	var polys: Array = []
	var bands := 5
	for i in range(bands):
		var t := float(i) / float(bands - 1)
		polys.append(_oval(Vector2(0.0, lerpf(0.40, -0.34, t)), lerpf(0.42, 0.13, t), 0.10))
	return polys

static func _bridge_stone_arch() -> Array:
	# Masonry arch: thick voussoir ring, deck, and squat piers.
	var polys: Array = []
	polys.append(PackedVector2Array([Vector2(-0.50, -0.28), Vector2(0.50, -0.28), Vector2(0.50, -0.14), Vector2(-0.50, -0.14)]))
	var arch := PackedVector2Array()
	var n := 22
	for i in range(n + 1):
		var a := lerpf(0.0, PI, float(i) / float(n))
		arch.append(Vector2(cos(a) * 0.40, -0.14 + sin(a) * 0.42))
	for i in range(n, -1, -1):
		var a := lerpf(0.0, PI, float(i) / float(n))
		arch.append(Vector2(cos(a) * 0.26, -0.14 + sin(a) * 0.28))
	polys.append(arch)
	polys.append(PackedVector2Array([Vector2(-0.50, -0.14), Vector2(-0.34, -0.14), Vector2(-0.34, 0.46), Vector2(-0.50, 0.46)]))
	polys.append(PackedVector2Array([Vector2(0.34, -0.14), Vector2(0.50, -0.14), Vector2(0.50, 0.46), Vector2(0.34, 0.46)]))
	return polys

static func _bridge_modern() -> Array:
	# Flat girder deck on slim piers with a shallow under-curve.
	return [
		PackedVector2Array([Vector2(-0.50, -0.18), Vector2(0.50, -0.18), Vector2(0.50, -0.08), Vector2(-0.50, -0.08)]),
		PackedVector2Array([Vector2(-0.46, -0.08), Vector2(-0.38, -0.08), Vector2(-0.38, 0.46), Vector2(-0.46, 0.46)]),
		PackedVector2Array([Vector2(0.38, -0.08), Vector2(0.46, -0.08), Vector2(0.46, 0.46), Vector2(0.38, 0.46)]),
		PackedVector2Array([Vector2(-0.08, -0.08), Vector2(0.08, -0.08), Vector2(0.06, 0.46), Vector2(-0.06, 0.46)]),
		PackedVector2Array([
			Vector2(-0.38, -0.08), Vector2(0.38, -0.08), Vector2(0.30, 0.10), Vector2(-0.30, 0.10),
		]),
	]

static func _bridge_covered() -> Array:
	# Barn-like covered span: pitched roof, side walls, deck, and short piers.
	return [
		PackedVector2Array([
			Vector2(-0.48, -0.08), Vector2(-0.36, -0.36), Vector2(0.36, -0.36), Vector2(0.48, -0.08),
		]),
		PackedVector2Array([Vector2(-0.44, -0.08), Vector2(-0.36, -0.08), Vector2(-0.36, 0.22), Vector2(-0.44, 0.22)]),
		PackedVector2Array([Vector2(0.36, -0.08), Vector2(0.44, -0.08), Vector2(0.44, 0.22), Vector2(0.36, 0.22)]),
		PackedVector2Array([Vector2(-0.48, 0.18), Vector2(0.48, 0.18), Vector2(0.48, 0.28), Vector2(-0.48, 0.28)]),
		PackedVector2Array([Vector2(-0.40, 0.28), Vector2(-0.30, 0.28), Vector2(-0.30, 0.48), Vector2(-0.40, 0.48)]),
		PackedVector2Array([Vector2(0.30, 0.28), Vector2(0.40, 0.28), Vector2(0.40, 0.48), Vector2(0.30, 0.48)]),
	]

static func _bridge_suspension() -> Array:
	# Twin towers, catenary main cables, hangers, and a thin deck.
	var polys: Array = []
	polys.append(PackedVector2Array([Vector2(-0.50, 0.10), Vector2(0.50, 0.10), Vector2(0.50, 0.20), Vector2(-0.50, 0.20)]))
	polys.append(PackedVector2Array([Vector2(-0.28, -0.46), Vector2(-0.18, -0.46), Vector2(-0.18, 0.46), Vector2(-0.28, 0.46)]))
	polys.append(PackedVector2Array([Vector2(0.18, -0.46), Vector2(0.28, -0.46), Vector2(0.28, 0.46), Vector2(0.18, 0.46)]))
	var cable := PackedVector2Array()
	var n := 20
	for i in range(n + 1):
		var t := float(i) / float(n)
		var x := lerpf(-0.50, 0.50, t)
		var y := -0.42 + 0.46 * pow(2.0 * t - 1.0, 2.0)
		cable.append(Vector2(x, y))
	for i in range(n, -1, -1):
		var t := float(i) / float(n)
		var x := lerpf(-0.50, 0.50, t)
		var y := -0.42 + 0.46 * pow(2.0 * t - 1.0, 2.0) + 0.05
		cable.append(Vector2(x, y))
	polys.append(cable)
	for t: float in [0.18, 0.32, 0.50, 0.68, 0.82]:
		var x := lerpf(-0.50, 0.50, t)
		var y := -0.42 + 0.46 * pow(2.0 * t - 1.0, 2.0)
		polys.append(PackedVector2Array([
			Vector2(x - 0.012, y), Vector2(x + 0.012, y), Vector2(x + 0.012, 0.10), Vector2(x - 0.012, 0.10),
		]))
	return polys

static func _barn() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-0.42, 0.5), Vector2(-0.42, -0.05), Vector2(-0.34, -0.28),
		Vector2(0.0, -0.44), Vector2(0.34, -0.28), Vector2(0.42, -0.05), Vector2(0.42, 0.5),
	])

static func _field() -> Array:
	var polys: Array = []
	var strips := 6
	for i in range(strips):
		if i % 2 == 0:
			var t0 := float(i) / float(strips)
			var t1 := float(i + 1) / float(strips)
			polys.append(PackedVector2Array([
				Vector2(lerpf(-0.5, 0.5, t0), 0.5), Vector2(lerpf(-0.5, 0.5, t1), 0.5),
				Vector2(lerpf(-0.28, 0.28, t1), -0.3), Vector2(lerpf(-0.28, 0.28, t0), -0.3)]))
	return polys

static func _road() -> PackedVector2Array:
	return PackedVector2Array([Vector2(-0.12, -0.5), Vector2(0.12, -0.5), Vector2(0.44, 0.5), Vector2(-0.44, 0.5)])

static func _river() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var steps := 24
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		pts.append(Vector2(sin(t * TAU * 1.2) * 0.22 - 0.12, lerpf(-0.5, 0.5, t)))
	for i in range(steps, -1, -1):
		var t := float(i) / float(steps)
		pts.append(Vector2(sin(t * TAU * 1.2) * 0.22 + 0.12, lerpf(-0.5, 0.5, t)))
	return pts

static func _lion() -> Array:
	return [_star(12, 0.5, 0.34), _oval(Vector2(0.0, 0.04), 0.26, 0.28)]
