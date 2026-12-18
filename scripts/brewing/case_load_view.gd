extends Node2D
## Finished cases on a brewery pallet, drawn as the delivery van's cardboard cases
## (brand-tinted, the beer's keg-size logo on each top flap), stacked layer by layer
## in a real interlock pattern on a 48" × 40" deck. Child of a Pallet; follows its
## cargo_qty live (cases appear back row first, bottom layer up, as the line packs).
##
## Every case is the same baked texture (KegArtBaker.request_case), so a full pallet
## looks uniform; the stack height shows how full it is.

const KEG_ART := preload("res://scripts/brewing/keg_art_baker.gd")
const KEG_LOGO := preload("res://scripts/brewing/keg_logo.gd")

const CASE_VARS := ["can_cases_full", "bottle_cases_full", "bottle750_cases_full"]

## Case sizes in inches: (width, height, depth) as packed LANDSCAPE (long side across).
## Can + bottle match the delivery van's cases (DeliveryCargoDatabase).
const CASE_SIZE := {
	"can_cases_full":       Vector3(16.0, 4.83, 11.0),    # 24 × 12 oz cans
	"bottle_cases_full":    Vector3(16.0, 9.5, 11.0),     # 24 × 12 oz bottles
	"bottle750_cases_full": Vector3(13.5, 12.75, 10.25),  # 12 × 750 ml
}

## Optional beer data (recipe_name / label_color / target_style) — set by the
## packaging line while it packs; otherwise read from the pallet's packaged_beer_data.
var batch: Dictionary = {}

var _last_sig: String = ""


func _ready() -> void:
	z_index = 2


func _pallet() -> Node:
	return get_parent()


func _beer() -> Dictionary:
	if not batch.is_empty():
		return batch
	var pal := _pallet()
	if pal != null and pal.has_meta("packaged_beer_data"):
		var bd = pal.get_meta("packaged_beer_data")
		if bd is Dictionary:
			return bd
	return {}


func _process(_dt: float) -> void:
	var pal := _pallet()
	if pal == null:
		return
	var sig: String = "%s|%d|%s" % [str(pal.get("cargo_var")), int(pal.get("cargo_qty")),
		str(_beer().get("label_color", ""))]
	if sig != _last_sig:
		_last_sig = sig
		queue_redraw()


## One case slot: {pos (in, deck-local: x across, y depth, back = −), layer, portrait}.
## Layer pattern: a portrait band at the back + landscape rows in front, the same on
## every layer (see all_slots).
static func layer_slots(cargo_var: String) -> Array:
	var s: Vector3 = CASE_SIZE.get(cargo_var, CASE_SIZE["can_cases_full"])
	var w: float = s.x
	var d: float = s.z
	var back: Array = []     # portrait band: long side INTO the pallet
	var front: Array = []    # landscape rows
	if cargo_var == "bottle750_cases_full":
		for i in 4:
			back.append(Vector2((i - 1.5) * d, 0.0))
		for i in 3:
			front.append(Vector2((i - 1.0) * w, 0.0))
		return _stack_bands(back, [front], w, d)
	for i in 4:
		back.append(Vector2((i - 1.5) * d, 0.0))
	var row: Array = []
	for i in 3:
		row.append(Vector2((i - 1.0) * w, 0.0))
	return _stack_bands(back, [row, row], w, d)


## Lay a portrait band (depth w) + landscape rows (depth d each) front-to-back,
## centred on the deck. Returns layer A; layer B is computed by flipping y.
static func _stack_bands(portrait: Array, rows: Array, w: float, d: float) -> Array:
	var total: float = w + d * rows.size()
	var y: float = -total * 0.5
	var out: Array = []
	for p in portrait:
		out.append({"pos": Vector2((p as Vector2).x, y + w * 0.5), "portrait": true})
	y += w
	for r in rows:
		for p in r:
			out.append({"pos": Vector2((p as Vector2).x, y + d * 0.5), "portrait": false})
		y += d
	return out


## Every case position on a full pallet, in fill/draw order (bottom layer first,
## back to front inside a layer).
static func all_slots(cargo_var: String, max_qty: int) -> Array:
	var per: Array = layer_slots(cargo_var)
	var out: Array = []
	var layer := 0
	while out.size() < max_qty:
		# Every layer uses the SAME pattern (user 2026-11-06: the mirrored interlock made
		# bottle cases read as one case 3× too long) — aligned columns keep every case
		# edge visible and the pallet uniform.
		var flip: bool = false
		var lay: Array = []
		for sl in per:
			var p: Vector2 = sl["pos"]
			if flip:
				p.y = -p.y
			lay.append({"pos": p, "portrait": sl["portrait"], "layer": layer})
		lay.sort_custom(func(a, b): return (a["pos"] as Vector2).y < (b["pos"] as Vector2).y)
		for sl in lay:
			if out.size() < max_qty:
				out.append(sl)
		layer += 1
	return out


func _draw() -> void:
	var pal := _pallet()
	if pal == null:
		return
	var cv: String = str(pal.get("cargo_var"))
	if not CASE_VARS.has(cv):
		return
	var qty: int = int(pal.get("cargo_qty"))
	if qty <= 0:
		return
	var ct = PalletCargoDatabase.find(cv)
	var max_qty: int = ct.max_per_pallet if ct != null else qty
	var slots: Array = all_slots(cv, maxi(qty, max_qty))
	var beer: Dictionary = _beer()
	var lc: String = str(beer.get("label_color", ""))
	var brand: Color = Color(lc) if lc != "" and Color.html_is_valid(lc) else Color(0.80, 0.66, 0.46)
	var logo: Dictionary = KEG_LOGO.design_for_batch(beer) if not beer.is_empty() else {}
	var s: Vector3 = CASE_SIZE.get(cv, CASE_SIZE["can_cases_full"])
	var land := Vector3(s.x, s.y, s.z)
	var port := Vector3(s.z, s.y, s.x)
	# cans: logo on the top flap · bottles: logo printed on the side
	var on_side: bool = cv != "can_cases_full"
	var ky: float = depth_k(cv)
	var shift_y: float = y_shift_px(cv, float(pal.call("_pd")) if pal.has_method("_pd") else 90.0)
	var t_land: Texture2D = KEG_ART.request_case(land, brand, queue_redraw, logo, on_side, ky)
	var t_port: Texture2D = KEG_ART.request_case(port, brand, queue_redraw, logo, on_side, ky)
	var kx: float = KEG_ART.ART_PX_PER_IN
	var hz: float = cos(deg_to_rad(KEG_ART.SIDE_TILT_DEG)) * kx     # px per inch of height
	for i in mini(qty, slots.size()):
		var sl: Dictionary = slots[i]
		var p: Vector2 = sl["pos"]
		var portrait: bool = sl["portrait"]
		var size_in: Vector3 = port if portrait else land
		var base := Vector2(p.x * kx, p.y * ky + shift_y)
		var lift: float = (float(sl["layer"]) * s.y + s.y * 0.5) * hz   # case centre above the deck
		var tex: Texture2D = t_port if portrait else t_land
		if tex != null:
			var px: Vector2 = KEG_ART.case_size_px(size_in, ky)
			draw_texture_rect(tex, Rect2(base - Vector2(0, lift) - px * 0.5, px), false)
		else:
			# not baked yet / headless: a flat brand-tinted box for the footprint + front face
			var fw: float = size_in.x * kx
			var fd: float = size_in.z * ky
			var fh: float = s.y * hz
			var top := Rect2(base.x - fw * 0.5, base.y - fd * 0.5 - lift - fh * 0.5, fw, fd)
			draw_rect(top, brand.lightened(0.1))
			draw_rect(Rect2(top.position.x, top.end.y, fw, fh), brand.darkened(0.15))
			draw_rect(Rect2(top.position, Vector2(fw, fd + fh)), Color(0.05, 0.04, 0.03), false, 0.6)


## Screen px per inch of pallet DEPTH for a case type. True proportions (= across)
## look right but leave a lot of deck showing; can + 12 oz bottle pallets use a
## moderately deeper scale (user 2026-11-06: "less of the pallet visible") — not
## the full 90 px / 40" deck scale, which made the long-side-in cases read as one
## long box.
const DEPTH_K := {
	"can_cases_full":       1.9,
	"bottle_cases_full":    1.9,
	"bottle750_cases_full": 64.0 / 48.0,
}
## Loads pushed forward to sit near the deck's front edge (px of wood left showing):
## the 750 stack is tall and shallow, so centred by footprint it looked shoved to
## the back of the pallet (user 2026-11-06).
const FRONT_ALIGN := {"bottle750_cases_full": 6.0}

static func depth_k(cargo_var: String) -> float:
	return float(DEPTH_K.get(cargo_var, 64.0 / 48.0))

## Half the load's depth, in inches (from the layer pattern).
static func load_half_depth_in(cargo_var: String) -> float:
	var s: Vector3 = CASE_SIZE.get(cargo_var, CASE_SIZE["can_cases_full"])
	var m := 0.0
	for sl in layer_slots(cargo_var):
		var d: float = s.x if sl["portrait"] else s.z
		m = maxf(m, absf((sl["pos"] as Vector2).y) + d * 0.5)
	return m

## Pallet-local y offset (px) applied to every case of this type.
static func y_shift_px(cargo_var: String, pallet_depth_px: float) -> float:
	if not FRONT_ALIGN.has(cargo_var):
		return 0.0
	var half_px: float = load_half_depth_in(cargo_var) * depth_k(cargo_var)
	return maxf(pallet_depth_px * 0.5 - float(FRONT_ALIGN[cargo_var]) - half_px, 0.0)
