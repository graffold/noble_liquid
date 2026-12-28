# beer_keg.gd — Standard beer keg for packaging from the Bright Tank
# Comes in two sizes:
#   1/6 BBL (Sixtel)  — 5.16 gal / ~41 pints  — same footprint as a yeast keg
#   1/2 BBL (Full)    — 15.5 gal / ~124 pints  — twice as wide, same height
#
# Player carries the keg to a keg coupler on the BBT's parts pathway,
# snaps it on, then triggers "Keg Out" from the BBT menu.
extends StaticBody2D
class_name BeerKeg

signal beer_filled(keg)

enum KegState { EMPTY, FILLING, FULL }
enum KegSize { SIXTEL, HALF_BBL }

@export var keg_id: int = 0
@export var keg_size: int = KegSize.SIXTEL
@export var is_clean: bool = true

var state: int = KegState.EMPTY
var batch_data: Dictionary = {}   # Copy of beer batch data when filled
var pints_in_keg: float = 0.0     # Actual pints currently in keg
var fill_date: String = ""        # Date string when keg was filled (from TimeManager)
var quality_score: float = 0.0    # Overall quality score (0-100) from BeerQualityCalculator
var true_to_brand: float = 0.0    # True to Brand score (0-100) from brewhouse
var in_cooler: bool = false       # True if the keg is currently in a cooler zone
var nights_warm: int = 0          # Number of nights spent outside the cooler while full
var days_in_keg: int = 0          # Calendar days since filled — drives serve freshness
var _col_node: CollisionShape2D = null   # cached, so _physics_process doesn't node-lookup every frame

## Carry state
var is_being_carried: bool = false
var _carrier: CharacterBody2D = null
var _carry_offset: Vector2 = Vector2(18, 0)

## True for the brief moment after being put down, while the player is still
## standing on the keg. Collision stays OFF until the player steps clear, so a
## wide (1/2 BBL) keg can't eject the player when its collision turns back on.
var _settling: bool = false

## True while this keg is connected to a bar tap (taproom serving).
## When on tap, the VesselInteractionManager ignores it so [E] pours instead
## of picking the keg back up.
var is_on_tap: bool = false

## Pallet follow state — set by KegStorageManager when kegs are placed on a pallet.
## pallet_offset is in the pallet's LOCAL space (stored unrotated at spawn time).
## While home_pallet.is_being_moved, this keg tracks the pallet's world position.
var home_pallet: Node = null
var pallet_offset: Vector2 = Vector2.ZERO

# ─── Size Constants ─────────────────────────────────────────────────────────

const SIXTEL_CAPACITY_GAL: float = 5.16
const HALF_BBL_CAPACITY_GAL: float = 15.5
const PINTS_PER_GALLON: float = 8.0

# ─── Fill speed (Kegs Packaging skill tree) ──────────────────────────────────
# Was 20 pints per REAL minute — a half-BBL took 6 real minutes and looked dead
# (user 12-17: "kegs take too long to fill"). Now pints per real second: a
# half-BBL (~124 pints) ≈ 20 s, a sixtel (~41 pints) ≈ 7 s at base, all kegs on
# the couplers in parallel. PackagingKegs Speed skill tree makes it faster.
const BASE_PINTS_PER_SECOND: float = 6.2

## Real-time fill tracking — see fill_with_beer()/_process()/_complete_fill().
var _fill_elapsed: float = 0.0
var _fill_duration: float = 0.0
var _pending_batch_data: Dictionary = {}
var _pending_pints: float = 0.0
var _pending_fill_date: String = ""
var _pending_quality: float = 0.0
var _pending_ttb: float = 0.0
var _fill_source: Node = null        # the tank this keg is drawing from (its level counts our pending beer)
var _gauge: Control = null           # see-through fill gauge drawn over the keg art while filling

## PackagingKegs Speed skill tree ("faster keg filling") — the only branch
## on this tree.
func _effective_pints_per_second() -> float:
	var speed_pct: float = SkillTreeDatabase.max_effect("PackagingKegs", "KEG SPEED", "percent", SkillTreeProgress.unlocked)
	return BASE_PINTS_PER_SECOND * (1.0 + speed_pct / 100.0)

## 0..1 of the keg's capacity that's in it right now (rises while FILLING).
func fill_fraction() -> float:
	match state:
		KegState.FILLING:
			var p: float = clampf(_fill_elapsed / maxf(_fill_duration, 0.01), 0.0, 1.0)
			return clampf(_pending_pints * p / maxf(get_capacity_pints(), 1.0), 0.0, 1.0)
		KegState.FULL:
			return clampf(pints_in_keg / maxf(get_capacity_pints(), 1.0), 0.0, 1.0)
	return 0.0

## Pints per second flowing in while filling (0 otherwise).
func fill_rate_pints_per_sec() -> float:
	if state != KegState.FILLING:
		return 0.0
	return _pending_pints / maxf(_fill_duration, 0.01)

func fill_seconds_left() -> float:
	if state != KegState.FILLING:
		return 0.0
	return maxf(_fill_duration - _fill_elapsed, 0.0)

## Beer this keg has been promised from `tank` but hasn't taken in yet.
func pending_pints_from(tank: Node) -> float:
	if state != KegState.FILLING or _fill_source != tank:
		return 0.0
	var p: float = clampf(_fill_elapsed / maxf(_fill_duration, 0.01), 0.0, 1.0)
	return _pending_pints * (1.0 - p)

## Beer colour for the gauge (the batch's SRM).
func fill_color() -> Color:
	var bd: Dictionary = _pending_batch_data if state == KegState.FILLING else batch_data
	var srm: float = float(bd.get("actual_srm", bd.get("srm", 6.0))) if bd is Dictionary else 6.0
	return KoPathwayOverlay.liquid_color(bd, srm if srm > 0.0 else 6.0)

# Visual dimensions — matches yeast keg (14×28 for sixtel, 28×28 for half BBL)
const SIXTEL_WIDTH: float = 14.0
const SIXTEL_HEIGHT: float = 28.0
const HALF_BBL_WIDTH: float = 28.0     # twice as wide as sixtel
const HALF_BBL_HEIGHT: float = 28.0    # same height

# ─── Colors ─────────────────────────────────────────────────────────────────

const COLOR_CLEAN    := Color(0.6, 0.6, 0.65, 1)       # stainless steel
const COLOR_DIRTY    := Color(0.45, 0.42, 0.38, 1)     # dirty/brownish
const COLOR_FULL     := Color(0.55, 0.45, 0.30, 1)     # amber/brown (beer inside)
const COLOR_FILLING  := Color(0.60, 0.50, 0.35, 1)     # lighter amber

## Bakes the delivery van's toon keg (CargoLook) into 2D side/top textures.
const KEG_ART := preload("res://scripts/brewing/keg_art_baker.gd")
const KEG_LOGO := preload("res://scripts/brewing/keg_logo.gd")
var _art_active: bool = false   # true once the baked keg art replaces the flat rect
## Keg art scale: a 48" pallet deck = Pallet.PALLET_WIDTH (64 px).
const ART_PX_PER_IN: float = 64.0 / 48.0

func _ready() -> void:
	# Menus pause the tree. A fill that pauses with them looks stuck the moment
	# you open the tank to check on it.
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("beer_kegs")
	_update_visual()
	# Connect to daily tick for cooler penalty
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed") and not tm.day_changed.is_connected(_on_day_changed):
		tm.day_changed.connect(_on_day_changed)

## Called each game day — checks if a full keg is in a cooler zone.
## If not, increments nights_warm and applies a quality penalty.
func _on_day_changed(_day: int, _month: int = 0, _year: int = 0) -> void:
	if state != KegState.FULL:
		return
	days_in_keg += 1   # calendar age (even when cooled) — serve freshness factor
	quality_score = BeerQualityCalculator.aged(quality_score, batch_data, days_in_keg)      # peak freshness
	# A keg mounted on a tap sits in the bar's cold line — always refrigerated,
	# never accrues warm nights.
	if is_on_tap:
		in_cooler = true
		nights_warm = 0
		return
	_check_cooler_zone()
	if not in_cooler:
		nights_warm += 1
		# Penalty: -3 quality per warm night — only -1 in an UNDER-COOLED cold box
		# (not enough ceiling units for its size: still cool-ish, not cold).
		var per_night: float = 1.0 if _in_warm_cold_box else 3.0
		quality_score = maxf(quality_score - per_night, 0.0)
		print("[BeerKeg] Keg #%d spent night %d outside cooler — quality now %.0f" % [
			keg_id, nights_warm, quality_score])

## Check if this keg overlaps any cooler zone (Area2D in "cooler_zones" group).
var _in_warm_cold_box: bool = false

func _check_cooler_zone() -> void:
	in_cooler = false
	_in_warm_cold_box = false
	# The brewery's cold box (walk-in) is a cooler when it has enough cooling units.
	var sg = get_node_or_null("/root/SiteGrid")
	if sg != null and sg.has_method("cold_box_rect") and sg.cold_box_rect().has_point(global_position):
		if sg.cold_is_cooled():
			in_cooler = true
			return
		_in_warm_cold_box = true
	var coolers = get_tree().get_nodes_in_group("cooler_zones")
	for cooler in coolers:
		if not is_instance_valid(cooler) or not (cooler is Area2D):
			continue
		# Simple distance check — keg is "in cooler" if within the zone
		var cooler_shape = cooler.get_node_or_null("CollisionShape2D")
		if cooler_shape and cooler_shape.shape is RectangleShape2D:
			var rect_size = (cooler_shape.shape as RectangleShape2D).size
			var rect = Rect2(cooler.global_position - rect_size / 2.0, rect_size)
			if rect.has_point(global_position):
				in_cooler = true
				return
		else:
			# Fallback: distance-based check
			if global_position.distance_to(cooler.global_position) < 80.0:
				in_cooler = true
				return

## Called deferred by KegStorageManager to hide Visual when keg shows top-down view.
func _hide_visual_for_pallet() -> void:
	var vis = get_node_or_null("Visual")
	if vis:
		vis.visible = false

func _update_visual() -> void:
	var visual = get_node_or_null("Visual") as ColorRect
	if visual == null:
		# Auto-create a visual if none exists
		visual = ColorRect.new()
		visual.name = "Visual"
		add_child(visual)

	# Size based on keg type
	if keg_size == KegSize.HALF_BBL:
		visual.size = Vector2(HALF_BBL_WIDTH, HALF_BBL_HEIGHT)
	else:
		visual.size = Vector2(SIXTEL_WIDTH, SIXTEL_HEIGHT)
	visual.position = -visual.size / 2.0

	match state:
		KegState.EMPTY:
			visual.color = COLOR_CLEAN if is_clean else COLOR_DIRTY
		KegState.FILLING:
			visual.color = Color(COLOR_CLEAN, 0.35)   # see-through; the gauge shows the beer
		KegState.FULL:
			# Tint the keg body to the beer brand's label color so the player
			# can see at a glance which brand is in each keg.
			var lc_str: String = batch_data.get("label_color", "") \
									if batch_data is Dictionary else ""
			if lc_str != "":
				# Body is a darker shade of the brand color so the exact
				# brand-color outline (drawn in _draw) reads as a clear ring.
				visual.color = Color(lc_str).darkened(0.35)
			else:
				visual.color = COLOR_FULL

	# Real keg art (the driving/delivery toon keg) drawn inside the same rect.
	_apply_keg_art(visual)
	_update_fill_gauge(visual)

	# Dark border so keg doesn't look like a flat block
	_update_border(visual)

	# Trigger _draw() for the brand-color outline (replaces old ColorRect outline)
	queue_redraw()

	# Collision shape — use top-down diameter while on pallet, side-view when carried
	var col = get_node_or_null("Col") as CollisionShape2D
	if col == null:
		col = CollisionShape2D.new()
		col.name = "Col"
		var shape = RectangleShape2D.new()
		col.shape = shape
		add_child(col)
	if col.shape is RectangleShape2D:
		if has_meta("on_pallet") and get_meta("on_pallet"):
			var td: float = get_meta("top_diam") if has_meta("top_diam") else 10.0
			(col.shape as RectangleShape2D).size = Vector2(td, td)
		else:
			(col.shape as RectangleShape2D).size = visual.size

## Keg-art look for the current state: brand (Color, or null = plain steel) + modulate.
func keg_art_look() -> Dictionary:
	match state:
		KegState.FULL:
			var lc_str: String = batch_data.get("label_color", "") \
									if batch_data is Dictionary else ""
			var brand: Color = Color(lc_str) if lc_str != "" else COLOR_FULL
			# the beer's logo (its label design, or a simple badge for unlabelled beers)
			return {"brand": brand, "mod": Color.WHITE,
				"logo": KEG_LOGO.design_for_batch(batch_data) if batch_data is Dictionary else {}}
		KegState.FILLING:
			# see-through steel while filling — the KegFillGauge draws the beer rising
			# inside it (user 12-17: "have the kegs be transparent")
			return {"brand": null, "mod": Color(1.0, 1.0, 1.0, 0.38)}
		_:
			return {"brand": null, "mod": Color.WHITE if is_clean else Color(0.78, 0.70, 0.58)}

func _apply_keg_art(visual: ColorRect) -> void:
	var look: Dictionary = keg_art_look()
	var tex: Texture2D = KEG_ART.request(keg_size == KegSize.HALF_BBL, false, look["brand"], _on_keg_art_baked,
			look.get("logo", {}))
	var art := visual.get_node_or_null("KegArt") as TextureRect
	if tex == null and art == null:
		_art_active = false
		return   # not baked yet (or headless) — keep the flat-colour keg
	if art == null:
		art = TextureRect.new()
		art.name = "KegArt"
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		visual.add_child(art)
	if tex != null:
		art.texture = tex
	# True scale (a 48" pallet = 64 px), same size everywhere. On a pallet the keg's
	# node sits at its BASE (see KegStorageManager._keg_slots) so the art rises from
	# it; elsewhere the art is centred on the keg like the old box.
	var on_pal: bool = has_meta("on_pallet") and get_meta("on_pallet")
	var half: bool = keg_size == KegSize.HALF_BBL
	var art_size: Vector2 = KEG_ART.side_size_in(half) * ART_PX_PER_IN
	var centre := Vector2.ZERO
	if on_pal:
		centre.y = -KEG_ART.side_center_above_base_in() * ART_PX_PER_IN
	art.size = art_size
	art.position = centre - art_size * 0.5 - visual.position
	# Above the pallet deck; back→front draw order comes from spawn order.
	art.z_index = 2 if on_pal else 0
	# Fade only the art itself (self_modulate), not its children — the fill gauge
	# sits on the art and must stay fully opaque over the see-through steel.
	var mod: Color = look["mod"]
	art.modulate = Color(mod.r, mod.g, mod.b, 1.0)
	art.self_modulate = Color(1, 1, 1, mod.a)
	visual.color = Color(0, 0, 0, 0)
	_art_active = true

## While FILLING: a see-through gauge over the keg (beer rising + % and time).
## Sits on the keg art when there is art (so it turns with it), else on the box.
func _update_fill_gauge(visual: ColorRect) -> void:
	if state != KegState.FILLING:
		if _gauge != null and is_instance_valid(_gauge):
			_gauge.queue_free()
		_gauge = null
		return
	var host: Control = visual
	var art := visual.get_node_or_null("KegArt") as Control
	if art != null and _art_active:
		host = art
	if _gauge != null and is_instance_valid(_gauge) and _gauge.get_parent() != host:
		_gauge.queue_free()
		_gauge = null
	if _gauge == null or not is_instance_valid(_gauge):
		_gauge = KegFillGauge.new()
		_gauge.name = "FillGauge"
		host.add_child(_gauge)
	(_gauge as KegFillGauge).setup(self, host == art)
	_gauge.queue_redraw()

func _on_keg_art_baked() -> void:
	if is_instance_valid(self) and is_inside_tree():
		_update_visual()

func _update_border(visual: ColorRect) -> void:
	var border = get_node_or_null("KegBorder") as ColorRect
	if border == null:
		border = ColorRect.new()
		border.name = "KegBorder"
		border.z_index = -1
		add_child(border)
	# Thin dark border (2px on each side) — the keg art has its own ink outline
	border.color = Color(0, 0, 0, 0) if _art_active else Color(0.25, 0.25, 0.28, 1.0)
	border.size = visual.size + Vector2(2, 2)
	border.position = visual.position - Vector2(1, 1)
	border.visible = visual.visible

## Drawn directly on the keg canvas — always on top, always visible.
## Full kegs get a thick colored border; empty/filling kegs show nothing.
func _draw() -> void:
	if state != KegState.FULL or _art_active:
		return   # the keg art shows "full" as the brand-tinted steel, like the van kegs
	var w := HALF_BBL_WIDTH  if keg_size == KegSize.HALF_BBL else SIXTEL_WIDTH
	var h := HALF_BBL_HEIGHT if keg_size == KegSize.HALF_BBL else SIXTEL_HEIGHT
	# Outline is the beer's exact BRAND COLOR (from recipe creation).
	# Neutral steel fallback only if a keg somehow has no brand color — never green.
	var lc_str: String = batch_data.get("label_color", "") \
							if batch_data is Dictionary else ""
	var outline_col: Color
	if lc_str != "":
		outline_col = Color(lc_str)                   # exact brand color
	else:
		outline_col = Color(0.60, 0.60, 0.65, 1.0)    # neutral steel fallback
	# Thick 3-px border drawn slightly outside the keg rect — always on top
	var pad := 3.0
	draw_rect(Rect2(-w * 0.5 - pad, -h * 0.5 - pad, w + pad * 2.0, h + pad * 2.0),
			  outline_col, false, 3.0)
	# Small filled square in top-left corner as extra "full" indicator dot
	var dot := 4.0
	draw_rect(Rect2(-w * 0.5 - pad, -h * 0.5 - pad, dot, dot), outline_col, true)

# ─── Capacity Helpers ───────────────────────────────────────────────────────

func get_capacity_gallons() -> float:
	if keg_size == KegSize.HALF_BBL:
		return HALF_BBL_CAPACITY_GAL
	return SIXTEL_CAPACITY_GAL

func get_capacity_pints() -> float:
	return get_capacity_gallons() * PINTS_PER_GALLON

func get_size_label() -> String:
	if keg_size == KegSize.HALF_BBL:
		return "1/2 BBL"
	return "1/6 BBL"

# ─── Carry System ───────────────────────────────────────────────────────────

func _physics_process(_delta: float) -> void:
	_upright_art()
	var on_moving_pallet: bool = home_pallet != null and is_instance_valid(home_pallet) and home_pallet.is_being_moved == true

	if is_being_carried and _carrier:
		global_position = _carrier.global_position + _carry_offset
		rotation        = 0.0   # carried kegs are always upright, never tilted
	elif on_moving_pallet:
		# Only track the pallet while it's actually being moved. A static keg on a
		# still pallet does NOTHING here — big win with a full pallet of kegs.
		var p2d := home_pallet as Node2D
		if p2d != null:
			global_position = p2d.global_position + pallet_offset.rotated(p2d.rotation)
			rotation        = p2d.rotation

	# ── Collision authority (cheap — uses a cached Col reference) ─────────────
	# Disabled while carried / on a tap / on a moving pallet / reparented under
	# the player; enabled while resting in the world. Prevents the player being
	# ejected by a keg, and the comparison is a no-op when nothing changed.
	if _col_node == null:
		_col_node = get_node_or_null("Col") as CollisionShape2D
	if _col_node:
		var want_disabled: bool = is_being_carried or is_on_tap or on_moving_pallet or (get_parent() is CharacterBody2D)
		# Just put down → stay non-solid until the player steps off, so a wide keg
		# (1/2 BBL) doesn't shove the player when its collision turns back on.
		if _settling:
			if _player_clear_of_keg():
				_settling = false
			else:
				want_disabled = true
		if _col_node.disabled != want_disabled:
			_col_node.disabled = want_disabled

func pickup(player: CharacterBody2D) -> void:
	# Block pickup while pallet is moving (don't grab kegs off a forklift)
	if home_pallet != null and is_instance_valid(home_pallet) and home_pallet.is_being_moved:
		return

	_detach_from_coupler()

	# Detach from home pallet and update its cargo count. Only a KEG pallet counts
	# its kegs in cargo_qty — on a mixed pallet (cases + kegs) the count is cases.
	if home_pallet != null and is_instance_valid(home_pallet):
		if str(home_pallet.get("cargo_var")).begins_with("kegs") and home_pallet.has_method("unload_cargo"):
			home_pallet.unload_cargo(1)
		if home_pallet.get("cargo_nodes") != null:
			(home_pallet.cargo_nodes as Array).erase(self)
	home_pallet    = null
	pallet_offset  = Vector2.ZERO
	rotation       = 0.0   # straighten the keg — pallets can be set down tilted

	# If picking up off a pallet, switch from top-down to side-view
	if has_meta("on_pallet") and get_meta("on_pallet"):
		set_meta("on_pallet", false)
	is_being_carried = true
	_settling = false
	_carrier = player
	player.is_carrying_keg = true
	player.carried_keg = self
	if state == KegState.FULL:
		player.speed_modifier = 0.25
	var col_node = get_node_or_null("Col")
	if col_node:
		col_node.set_deferred("disabled", true)
	# Show the normal side-view visual
	var vis = get_node_or_null("Visual")
	if vis:
		vis.visible = true
	_update_visual()
	print("[BeerKeg] Keg #%d (%s) picked up" % [keg_id, get_size_label()])

func _detach_from_coupler() -> void:
	var parts = get_tree().get_nodes_in_group("connectable_parts")
	for part in parts:
		if not is_instance_valid(part):
			continue
		if part is KegCoupler and (part as KegCoupler).attached_keg == self:
			(part as KegCoupler).detach_from_keg()
			break

const KEG_SNAP_DISTANCE: float = 60.0

func putdown() -> void:
	if _carrier:
		_carrier.speed_modifier = 1.0
		_carrier.is_carrying_keg = false
		_carrier.carried_keg = null
	is_being_carried = false
	_carrier = null
	_settling = true   # stay non-solid until the player steps clear (no eject)
	rotation = 0.0   # set the keg down straight (upright), never tilted
	# NOTE: collision is NOT re-enabled here. The _physics_process collision
	# authority turns it back on once the keg is actually resting in the world
	# AND the player has stepped off it (and keeps it OFF if it snaps onto a
	# tap), which prevents the player being ejected through the wall on putdown.
	call_deferred("_try_snap_to_coupler")
	call_deferred("_try_snap_to_tap")
	call_deferred("_try_ride_pallet")
	print("[BeerKeg] Keg #%d put down at %s" % [keg_id, global_position])

# ── Riding a case / empty pallet (user 12-18) ──────────────────────────────────
# "I could not put a keg on that pallet with the case (which we need to do, most
# comps you send kegs to pour beer for and cases for testing or to show on the
# table)". A keg set down ON a case pallet or an empty pallet rides it: it takes a
# keg spot at the FRONT of the deck (cases stack from the back), moves with the
# pallet on the forklift / jack, and is saved riding it.

## The pallet this keg was set down on (case pallet / empty one), or null.
func _pallet_under() -> Node:
	for p in get_tree().get_nodes_in_group("pallets"):
		if not is_instance_valid(p) or not (p is Node2D) or bool(p.get("is_being_moved")):
			continue
		if not p.has_method("_pw") or p.get("cargo_nodes") == null:
			continue
		var cv: String = str(p.get("cargo_var"))
		if cv.begins_with("kegs") or (cv != "" and not cv.ends_with("cases_full")):
			continue     # keg-storage / empties pallets keep their own layout
		var pn := p as Node2D
		var local: Vector2 = (global_position - pn.global_position).rotated(-pn.rotation)
		var half := Vector2(float(p._pw()), float(p._pd())) * 0.5 + Vector2(6, 6)
		if absf(local.x) <= half.x and absf(local.y) <= half.y:
			return p
	return null

func _try_ride_pallet() -> void:
	if is_being_carried or is_on_tap or home_pallet != null:
		return
	for part in get_tree().get_nodes_in_group("connectable_parts"):
		if part is KegCoupler and (part as KegCoupler).attached_keg == self:
			return     # it's on a coupler, not a pallet
	var p := _pallet_under()
	if p != null:
		ride_pallet(p)

## Put this keg on `pal` at the free keg spot nearest where it is now, front of
## the deck first (cases stack from the back). False if the deck has no room.
func ride_pallet(pal: Node, pallet_pos = null) -> bool:
	var pn := pal as Node2D
	if pn == null or pal.get("cargo_nodes") == null:
		return false
	var ksm = get_tree().get_first_node_in_group("keg_storage_manager")
	var slots: Array = ksm._keg_slots(keg_size) if ksm != null and ksm.has_method("_keg_slots") \
			else [Vector2(-20, 30), Vector2(0, 30), Vector2(20, 30), Vector2(-20, 12), Vector2(0, 12), Vector2(20, 12)]
	var has_cases: bool = int(pal.get("cargo_qty")) > 0 and str(pal.get("cargo_var")).ends_with("cases_full")
	# A pallet made this frame still reads (0,0) until physics catches up — the
	# caller passes where it put it.
	var ppos: Vector2 = pallet_pos if pallet_pos is Vector2 else pn.global_position
	var here: Vector2 = (global_position - ppos).rotated(-pn.rotation)
	var taken: Array = []
	for n in pal.cargo_nodes:
		if is_instance_valid(n) and n != self and n.get("pallet_offset") != null:
			taken.append(n.pallet_offset)
	var best = null
	var best_score := INF
	for s in slots:
		var sv: Vector2 = s
		if has_cases and sv.y <= 0.0:
			continue          # the back half is the case stack
		var clash := false
		for t in taken:
			if (t as Vector2).distance_to(sv) < 10.0:
				clash = true
				break
		if clash:
			continue
		var score: float = sv.distance_to(here)
		if score < best_score:
			best_score = score
			best = sv
	if best == null:
		return false
	home_pallet = pal
	pallet_offset = best
	global_position = ppos + pallet_offset.rotated(pn.rotation)
	set_meta("on_pallet", true)
	if not (pal.cargo_nodes as Array).has(self):
		pal.cargo_nodes.append(self)
	_update_visual()
	print("[BeerKeg] Keg #%d rides pallet %s at %s" % [keg_id, pal.name, pallet_offset])
	return true

## True when no player is standing close enough to be ejected if this keg's
## collision turns solid. Clearance = keg half-width + player half-width margin.
func _player_clear_of_keg() -> bool:
	var half_w: float = (HALF_BBL_WIDTH if keg_size == KegSize.HALF_BBL else SIXTEL_WIDTH) * 0.5
	var clearance: float = half_w + 24.0
	for p in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(p) and global_position.distance_to((p as Node2D).global_position) < clearance:
			return false
	return true

## Snap onto a nearby bar tap when put down — same idea as _try_snap_to_coupler.
## Lets the player load kegs onto the brewery taps without a separate UI.
const TAP_SNAP_DISTANCE: float = 100.0

func _try_snap_to_tap() -> void:
	if is_on_tap or state != KegState.FULL:
		return
	# Inside the patio walk-in container the BAYS feed the taps (PatioKegBays).
	var ps := get_node_or_null("/root/PatioState")
	if ps and ps.world_in_container(global_position):
		return
	var best_slot: Node = null
	var best_dist: float = TAP_SNAP_DISTANCE
	for slot in get_tree().get_nodes_in_group("tap_slot"):
		if not is_instance_valid(slot):
			continue
		if slot.get("connected_keg") != null or slot.get_parent().get("bb_container") == true:
			continue
		var d: float = global_position.distance_to(slot.global_position)
		if d < best_dist:
			best_dist = d
			best_slot = slot
	if best_slot and best_slot.has_method("snap_loose_keg"):
		best_slot.snap_loose_keg(self)
		print("[BeerKeg] Keg #%d snapped onto tap (dist %.0f)" % [keg_id, best_dist])

## Flag the keg as connected to / removed from a bar tap.
## Tells its interaction child to stop registering with the VesselInteractionManager.
func set_on_tap(value: bool) -> void:
	is_on_tap = value
	# Collision is handled by the _physics_process authority (disabled while
	# on a tap so the keg can't eject the player).
	for child in get_children():
		if child.has_method("notify_on_tap"):
			child.notify_on_tap(value)

func _try_snap_to_coupler() -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return
	var best_coupler: Node = null
	var best_dist: float = KEG_SNAP_DISTANCE
	var parts = get_tree().get_nodes_in_group("connectable_parts")
	for part in parts:
		if not is_instance_valid(part):
			continue
		if not (part is KegCoupler):
			continue
		var coupler = part as KegCoupler
		if coupler.attached_keg != null:
			continue
		var dist = global_position.distance_to(coupler.global_position)
		if dist < best_dist:
			best_dist = dist
			best_coupler = coupler
	if best_coupler == null:
		return
	var coupler = best_coupler as KegCoupler
	var keg_visual = get_node_or_null("Visual") as ColorRect
	var keg_half_h: float = 15.0
	if keg_visual:
		keg_half_h = keg_visual.size.y / 2.0
	global_position = Vector2(
		coupler.global_position.x,
		coupler.global_position.y + coupler.COUPLER_HEIGHT / 2.0 + keg_half_h + 2.0
	)
	coupler.attach_to_keg(self)
	print("[BeerKeg] Keg #%d snapped to coupler %s!" % [keg_id, coupler.name])

# ─── Public API ─────────────────────────────────────────────────────────────

## Returns true if this keg can receive beer right now.
func can_receive() -> bool:
	return state == KegState.EMPTY and is_clean

## Returns true if this is a beer keg (used to distinguish from YeastKeg).
func is_beer_keg() -> bool:
	return true

## Fill this keg with beer from a bright tank. Takes real time (see
## BASE_PINTS_PER_MINUTE / PackagingKegs Speed) — the keg shows "Filling..."
## and flips to FULL once _complete_fill() runs. Pass instant=true to skip
## the timer (used only for scripted/starter-stock kegs, not real gameplay).
## Returns the number of pints actually taken from the BBT (available right
## away, even though the keg itself finishes a moment later).
## keg_fill_date: formatted date string from TimeManager.formatted_date()
## keg_quality: overall quality score from BeerQualityCalculator (0-100)
## keg_ttb: True to Brand score from the brewhouse stage (0-100)
func fill_with_beer(bbt_batch_data: Dictionary, available_pints: float,
		keg_fill_date: String = "", keg_quality: float = 0.0, keg_ttb: float = 0.0,
		instant: bool = false, source: Node = null) -> float:
	if not can_receive():
		return 0.0
	var capacity = get_capacity_pints()
	var pints_to_fill = minf(capacity, available_pints)
	if pints_to_fill <= 0.0:
		return 0.0
	is_clean = false
	if instant:
		_apply_fill(bbt_batch_data, pints_to_fill, keg_fill_date, keg_quality, keg_ttb)
		return pints_to_fill
	state = KegState.FILLING
	_pending_batch_data = bbt_batch_data.duplicate(true)
	_pending_pints = pints_to_fill
	_pending_fill_date = keg_fill_date
	_pending_quality = keg_quality
	_pending_ttb = keg_ttb
	_fill_source = source
	_fill_elapsed = 0.0
	_fill_duration = maxf(2.0, pints_to_fill / _effective_pints_per_second())
	_update_visual()
	print("[BeerKeg] Keg #%d (%s) filling — %.0f pints, ~%.0f sec" % [
		keg_id, get_size_label(), pints_to_fill, _fill_duration])
	return pints_to_fill

func _process(delta: float) -> void:
	if state == KegState.FILLING:
		# Floor at 1x like the filter runs: the slowed testing clock must not
		# make kegs crawl; a sped-up clock still speeds them up.
		var tm = get_node_or_null("/root/TimeManager")
		var tscale: float = maxf(float(tm.time_scale), 1.0) if tm and tm.get("time_scale") != null else 1.0
		_fill_elapsed += delta * tscale
		if _gauge != null and is_instance_valid(_gauge):
			_gauge.queue_redraw()
		if _fill_elapsed >= _fill_duration:
			_complete_fill()

func _complete_fill() -> void:
	_fill_source = null
	_apply_fill(_pending_batch_data, _pending_pints, _pending_fill_date, _pending_quality, _pending_ttb)

## Actually applies a finished fill's results — shared by the instant path
## and the timed _complete_fill() path above.
func _apply_fill(bbt_batch_data: Dictionary, pints: float, keg_fill_date: String,
		keg_quality: float, keg_ttb: float) -> void:
	state = KegState.FULL
	batch_data = bbt_batch_data.duplicate(true)
	pints_in_keg = pints
	fill_date = keg_fill_date
	quality_score = keg_quality
	true_to_brand = keg_ttb
	_update_visual()

	# Practice the Kegging skill (Packaging → Kegs skill tree) — a cleaner
	# fill (higher keg_quality) teaches more, same idea as canning_run.gd's
	# practice weighting.
	LearningSystem.add_practice("kegging", 1.0, LearningSystem.PLAYER, clampf(keg_quality / 100.0, 0.0, 1.0))
	# Also record real bbl into the shared Packaging Level ladder (display-only —
	# see LearningSystem.record_bbl; the skill grant above already happened).
	LearningSystem.record_bbl("packaging", pints / 248.0, LearningSystem.PLAYER)
	beer_filled.emit(self)
	print("[BeerKeg] Keg #%d (%s) filled with %.0f pints of %s (quality: %.0f, TTB: %.0f)" % [
		keg_id, get_size_label(), pints_in_keg,
		batch_data.get("recipe_name", "beer"), quality_score, true_to_brand])

## Empty the keg (e.g., pour it all, or discard).
func empty_keg() -> void:
	batch_data = {}
	pints_in_keg = 0.0
	fill_date = ""
	quality_score = 0.0
	true_to_brand = 0.0
	in_cooler = false
	nights_warm = 0
	days_in_keg = 0
	state = KegState.EMPTY
	is_clean = false
	_update_visual()

## Clean the keg after use.
func clean() -> void:
	state = KegState.EMPTY
	batch_data = {}
	pints_in_keg = 0.0
	fill_date = ""
	quality_score = 0.0
	true_to_brand = 0.0
	in_cooler = false
	nights_warm = 0
	days_in_keg = 0
	is_clean = true
	_update_visual()

## Display-friendly status string.
func get_status_text() -> String:
	match state:
		KegState.EMPTY:
			return "Empty — Clean" if is_clean else "Empty — Dirty"
		KegState.FILLING:
			return "Filling..."
		KegState.FULL:
			var recipe = batch_data.get("recipe_name", "Beer")
			return "%s (%.0f pints)" % [recipe, pints_in_keg]
	return "Unknown"

# ─── Save / Load ────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	# Mid-fill: the beer already left the BBT when the fill started, so save the
	# keg as the full keg it's about to be (it used to reload EMPTY and the beer
	# just vanished).
	var filling: bool = state == KegState.FILLING
	return {
		"keg_id": keg_id,
		"keg_size": keg_size,
		"is_clean": is_clean,
		"state": KegState.FULL if filling else state,
		"batch_data": (_pending_batch_data if filling else batch_data).duplicate(true),
		"pints_in_keg": _pending_pints if filling else pints_in_keg,
		"fill_date": _pending_fill_date if filling else fill_date,
		"quality_score": _pending_quality if filling else quality_score,
		"true_to_brand": _pending_ttb if filling else true_to_brand,
		"in_cooler": in_cooler,
		"nights_warm": nights_warm,
		"days_in_keg": days_in_keg,
		# Position so a filled keg the player moved (floor / cooler / tap) stays put.
		"position_x": global_position.x,
		"position_y": global_position.y,
		# Whether it's still riding its home pallet vs pulled off (floor/tap), and
		# whether it's mounted on a bar tap — so it doesn't snap back on load.
		"on_home_pallet": home_pallet != null and is_instance_valid(home_pallet),
		# which pallet it rides + where on it, so kegs on ANY pallet (not just the
		# keg-storage home pallets) re-attach after a load
		"pallet_name": str(home_pallet.name) if home_pallet != null and is_instance_valid(home_pallet) else "",
		"pallet_off_x": pallet_offset.x,
		"pallet_off_y": pallet_offset.y,
		"is_on_tap": is_on_tap,
	}

func load_save_data(data: Dictionary) -> void:
	keg_id = data.get("keg_id", 0)
	keg_size = data.get("keg_size", KegSize.SIXTEL)
	is_clean = data.get("is_clean", true)
	state = data.get("state", KegState.EMPTY)
	if state == KegState.FILLING:
		# A keg mid-fill can't resume correctly across a save/load — the fill
		# timer and pending batch data below aren't saved. Treat it as still
		# empty rather than get stuck "Filling..." forever (or worse, insta-
		# complete with empty pending data next frame).
		state = KegState.EMPTY
		is_clean = true
	batch_data = data.get("batch_data", {})
	pints_in_keg = data.get("pints_in_keg", 0.0)
	fill_date = data.get("fill_date", "")
	quality_score = data.get("quality_score", 0.0)
	true_to_brand = data.get("true_to_brand", 0.0)
	in_cooler = data.get("in_cooler", false)
	nights_warm = data.get("nights_warm", 0)
	days_in_keg = int(data.get("days_in_keg", 0))
	# Restore saved position only if one was stored (older saves won't have it).
	if data.has("position_x") and data.has("position_y"):
		global_position = Vector2(data["position_x"], data["position_y"])
	# If it was pulled OFF its pallet, clear the manager's home-pallet link so it
	# stays at the saved spot instead of snapping back onto the pallet.
	if not bool(data.get("on_home_pallet", true)):
		home_pallet = null
		pallet_offset = Vector2.ZERO
	is_on_tap = bool(data.get("is_on_tap", false))
	_update_visual()

# ── Kegs always stand bottom-south on screen (user 12-07) ───────────────────────
# The keg art is a side view, so any on-screen turn tipped it over: the turned taproom
# camera (bottom pointed east), a pallet turning on the forklift/jack, the keg loading
# zone's 90° lay-down. Spin only the Visual (art + box) about the keg's origin — its
# BASE on a pallet — against the keg's whole screen rotation. Collision is untouched.
var _vis_ref: Control = null

func _upright_art() -> void:
	if _vis_ref == null or not is_instance_valid(_vis_ref):
		_vis_ref = get_node_or_null("Visual") as Control
		if _vis_ref == null:
			return
	# ALWAYS bottom-south (user 12-07: "all the kegs, all the times"): cancel the keg's
	# whole on-screen rotation — its own (riding a turning pallet on the forklift/jack)
	# plus the camera's (turned taproom view) — so the art never tips over.
	var screen_rot: float = get_global_transform_with_canvas().get_rotation()
	var want: float = wrapf(-screen_rot, -PI, PI)
	if absf(wrapf(_vis_ref.rotation - want, -PI, PI)) > 0.001:
		_vis_ref.pivot_offset = -_vis_ref.position
		_vis_ref.rotation = want
	# Back→front on a pallet: order by how far down the SCREEN the keg's base sits
	# from the pallet centre, so a turned view / a turning pallet never draws the
	# back kegs over the front ones (they looked stacked). z 2..4, still under the player.
	var art := _vis_ref.get_node_or_null("KegArt") as CanvasItem
	if art == null or not (has_meta("on_pallet") and get_meta("on_pallet")):
		return
	var z: int = 2
	if home_pallet != null and is_instance_valid(home_pallet):
		var cam_rot: float = screen_rot - global_rotation   # the canvas (camera) turn
		var down: Vector2 = Vector2.DOWN.rotated(-cam_rot)  # screen-down, in world space
		var depth: float = (global_position - (home_pallet as Node2D).global_position).dot(down)
		z = 3 + clampi(roundi(depth / 20.0), -1, 1)
	if art.z_index != z:
		art.z_index = z
