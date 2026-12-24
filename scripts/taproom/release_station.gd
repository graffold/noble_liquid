# release_station.gd — the serving station for bottle-release lines.
#
# A small draft cart the player stands beside the line with a full keg next to it.
# The player (E) or a member of staff (ReleaseServer) pours trays of pints out of that
# keg, and everyone who passes helps themselves if they fancy one: they wait happier,
# and a drink in hand sells a few more bottles. No pints out, no perk. ReleaseDay calls
# visit() for each person standing near it. (The taproom bar's ServingStation — the
# rubber mat for poured pints — is a different thing.)
extends ReleaseFixture
class_name ReleaseStation

const REACH := 96.0               # cart → person in line
const KEG_REACH := 70.0           # cart edge → keg
## Chance of a pint each time they're offered one; flippers never drink. Belts that lead
## right up to the cart sell a lot more than a cart people just walk by.
const DRINK_CHANCE := 0.75
const WALK_BY_CHANCE := 0.1
const LINE_REACH := 60.0          # cart edge → belts, to count as leading up to it
const OFFER_EVERY := 8.0          # seconds between offers to the same person
const MAX_DRINKS := 4
## Chance a drink sells one more bottle: base × how easily they're tempted × less each time.
const EXTRA_CHANCE := 0.12
const TEMPTED := {
	CustomerBase.CustomerType.CASUAL_DRINKER: 1.4,
	CustomerBase.CustomerType.TOURIST: 1.4,
	CustomerBase.CustomerType.REGULAR: 1.2,
	CustomerBase.CustomerType.ENTHUSIAST: 1.0,
	CustomerBase.CustomerType.COLLECTOR: 0.8,
	CustomerBase.CustomerType.WHALE: 0.8,
}
const TRAY_MAX := 6
const FADE := [1.0, 0.5, 0.25, 0.0]

var tray := 0                     # pints poured and waiting

func _ready() -> void:
	footprint_ns = Vector2(64, 28)
	menu_label = "Serving station"
	super()
	add_to_group("release_station")

## While the release is on, E pours. Tray full (or no keg) → the usual menu.
func claims_interact() -> bool:
	var rd = get_tree().get_first_node_in_group("release_day")
	return rd != null and rd.selling and tray < TRAY_MAX and find_keg() != null

## Fill the tray from the keg. Returns pints poured.
func fill_tray() -> int:
	var k = find_keg()
	var n: int = mini(TRAY_MAX - tray, int(k.pints_in_keg)) if k != null else 0
	if n <= 0:
		return 0
	k.pints_in_keg -= float(n)
	if k.pints_in_keg < 1.0:
		k.empty_keg()
		_toast("The serving station's keg is empty! Stand a full one beside it.")
	tray += n
	_rebuild_art()
	return n

func interact_from_manager() -> void:
	if claims_interact():
		fill_tray()
		return
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:
		fm.open_menu(self, "Serving station", func(): _toast(status()))

func status() -> String:
	var k = find_keg()
	if k == null:
		return "No beer yet. Stand a full keg right beside the cart."
	return "%d pints poured. %s: %d pints left in the keg. %s" % [tray, str(k.batch_data.get("recipe_name", "beer")), int(k.pints_in_keg), line_tip()]

## The nearest full keg standing by the cart.
func find_keg():
	var best = null
	var best_d := KEG_REACH
	var half := footprint() * 0.5
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if not k is BeerKeg or k.is_queued_for_deletion() or k.state != BeerKeg.KegState.FULL \
				or k.pints_in_keg < 1.0 or k.is_being_carried or k.is_on_tap:
			continue
		var d: Vector2 = (k.global_position - global_position).abs() - half
		var gap := Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length()
		if gap <= best_d:
			best_d = gap
			best = k
	return best

func near(p: Vector2) -> bool:
	return p.distance_to(global_position) <= REACH

## Do the player's belts lead right up to the cart?
func has_line() -> bool:
	var table = get_tree().get_first_node_in_group("folding_table")
	if table == null or table.queue == null:
		return false
	var c: PackedVector2Array = table.queue.corners()
	var half := footprint() * 0.5
	for i in range(1, c.size()):
		var at := Geometry2D.get_closest_point_to_segment(global_position, c[i - 1], c[i])
		var gap := (at - global_position).abs() - half
		if Vector2(maxf(gap.x, 0.0), maxf(gap.y, 0.0)).length() <= LINE_REACH:
			return true
	return false

func drink_chance() -> float:
	return DRINK_CHANCE if has_line() else WALK_BY_CHANCE

func line_tip() -> String:
	return "The line leads right up to it, so more people buy a pint." if has_line() \
			else "Most people walk by. Run the belts right up to it to sell more pints."

## Someone in line is by the cart: offer them a drink. Returns true if they took one.
func visit(g: ReleaseGuest, now: float) -> bool:
	if now < g.next_offer:
		return false
	if tray <= 0:
		return false
	g.next_offer = now + OFFER_EVERY
	g.boost("station", ReleaseDay.STATION_BOOST)
	if g.customer_type == CustomerBase.CustomerType.FLIPPER or g.drinks >= MAX_DRINKS or randf() > drink_chance():
		return false
	tray -= 1
	_rebuild_art()
	if tray == 0 and find_keg() != null:
		_toast("🍺 The serving station's out of pints! Press [E] there to pour more.")
	var om = get_node_or_null("/root/OrderManager")
	var em = get_node_or_null("/root/EconomyManager")
	var price: float = float(om._effective_pint_price()) if om else 7.0
	if em:
		em.add_money(price)
		em.note_pint_sold(1)
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes and not tes.bottle_release.is_empty():
		var rec: Dictionary = tes.bottle_release
		rec["line_pints"] = int(rec.get("line_pints", 0)) + 1
		rec["line_money"] = float(rec.get("line_money", 0.0)) + price
	if randf() < EXTRA_CHANCE * float(TEMPTED.get(g.customer_type, 1.0)) * float(FADE[mini(g.drinks, 3)]):
		g.extra += 1
	g.drinks += 1
	g.react("Cheers! 🍺")
	return true

func _draw_art(s: Vector2) -> void:
	var l := -s.x * 0.5
	var h := 26.0
	var front := s.y * 0.5 - h
	_rect(Rect2(l + 2, s.y * 0.5 - 3, s.x, 6), Color(0, 0, 0, 0.22))
	for x in [l + 6, -l - 14]:                                   # wheels
		_rect(Rect2(x, s.y * 0.5 - 7, 8, 9), Color(0.12, 0.12, 0.13))
	_rect(Rect2(l, front, s.x, h - 4), Color(0.50, 0.32, 0.17))  # wooden front
	for i in 4:
		_rect(Rect2(l, front + 4 + i * 5, s.x, 1), Color(0.40, 0.25, 0.13))
	_rect(Rect2(l - 2, front - s.y, s.x + 4, s.y), Color(0.66, 0.45, 0.26))
	_rect(Rect2(l - 2, front - 2, s.x + 4, 3), Color(0.38, 0.23, 0.12))
	_rect(Rect2(-9, front - s.y - 12, 18, 5), Color(0.82, 0.84, 0.87))   # tap tower
	_rect(Rect2(-2, front - s.y - 8, 4, 18), Color(0.70, 0.72, 0.76))
	for x in [-7.0, 3.0]:
		_rect(Rect2(x, front - s.y - 22, 4, 11), Color(0.75, 0.22, 0.18))
		_rect(Rect2(x + 1, front - s.y - 7, 2, 4), Color(0.70, 0.72, 0.76))
	for i in tray:                                               # glasses
		_rect(Rect2(l + 4 + i * 10, front - 14, 4, 8), Color(0.93, 0.70, 0.25))
		_rect(Rect2(l + 4 + i * 10, front - 16, 4, 2.5), Color(1.0, 0.98, 0.92))
