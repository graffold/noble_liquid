# release_day.gd — runs one bottle release while the taproom is open.
#
# main_scene adds this under TaproomSystems on release day, so it (and its guests)
# go away when the taproom closes. The player opens sales from the FoldingTable's
# menu; guests line up in front of the table and the player hands each one their
# beer with E. Stock is REAL: units come out of the pallet standing at the table,
# one case at a time, and that same pallet has to sell out before the next one is
# used.
#
# Step 1 of docs/bottle_release_design.md: a plain straight line. Rope barriers,
# patience, tours, the "line ends here" sign and hype come later.
extends Node
class_name ReleaseDay

signal finished

const LINE_MAX := 24              # people standing in line at once; the rest wait outside
const ROW_LEN := 8                # people per row before the line folds back
const SPOT_GAP := 46.0
const ROW_GAP := 46.0
const FIRST_GAP := 46.0           # table edge → first person's centre
const EARLY_SHARE := 0.4          # already waiting when the table opens
const SERVE_COOLDOWN := 0.35
## Crowd at reputation 0 → 100. Cans are a harder sell than bottles.
const CROWD_MIN := 14.0
const CROWD_MAX := 50.0
const CAN_CROWD := 0.65
const WRONG_STYLE_CROWD := 0.5
const ROOM := Rect2(20, 20, 1980, 1180)

var table: FoldingTable = null
var selling := false
var pallet: Node = null           # the pallet being sold; swapped only once it's empty
var line: Array = []              # ReleaseGuests, front first
var _spots: Array = []
var _arrivals: Array = []         # seconds from opening, sorted
var _t := 0.0
var _cooldown := 0.0
var _check := 0.0
var _told := ""                   # last stock problem we toasted
var door := Vector2(1000, 1204)

func _ready() -> void:
	add_to_group("release_day")

func _tes():
	return get_node_or_null("/root/TaproomEventsState")

func _state() -> Dictionary:
	var tes = _tes()
	return tes.bottle_release if tes else {}

# ── Opening / closing ────────────────────────────────────────────────────────

## "" when sales can open now, else why not (shown to the player).
func open_block_reason() -> String:
	if selling:
		return "Already selling."
	var tes = _tes()
	if tes == null or tes.bottle_release_today() == "":
		return "No bottle release today."
	if bool(_state().get("done", false)):
		return "Today's release is over."
	if table == null or not is_instance_valid(table):
		return "Set up the folding table first."
	var p = table.find_pallet()
	if p == null:
		return "Park a pallet of full cases right behind the table."
	return ""

func open_sales() -> String:
	var why := open_block_reason()
	if why != "":
		return why
	pallet = table.find_pallet()
	if pallet.has_method("finish_conditioning"):
		pallet.finish_conditioning()
	table.note_selling(pallet)      # units, price and card follow what's really there
	selling = true
	_t = 0.0
	_told = ""
	_spots = _build_spots()
	_plan_arrivals(crowd_size())
	return ""

func close_sales(why: String = "") -> void:
	if not selling:
		return
	selling = false
	_arrivals.clear()
	var st := _state()
	st["done"] = true
	var missed := line.size()
	for g in line:
		if is_instance_valid(g):
			g.go_home("Aw, none left…" if stock_units() <= 0 else "Guess I'm too late.")
	line.clear()
	st["missed"] = int(st.get("missed", 0)) + missed
	var msg := "🍾 %s Sold %d for $%.0f." % [why if why != "" else "Release over.",
			int(st.get("sold", 0)), float(st.get("revenue", 0.0))]
	if missed > 0:
		msg += " %d went home without any." % missed
	_toast(msg, 6.0)
	finished.emit()

# ── The crowd ────────────────────────────────────────────────────────────────

func crowd_size() -> int:
	var brep = get_node_or_null("/root/BreweryReputation")
	var rep: float = float(brep.overall) if brep and brep.get("overall") != null else 30.0
	var n: float = lerpf(CROWD_MIN, CROWD_MAX, clampf(rep / 100.0, 0.0, 1.0))
	if pallet != null and str(pallet.get("cargo_var")) == "can_cases_full":
		n *= CAN_CROWD
	if not style_matches(str(_state().get("style", "")), FoldingTable.beer_of(pallet)):
		n *= WRONG_STYLE_CROWD
	return maxi(4, roundi(n * randf_range(0.9, 1.1)))

## Is this the beer (or at least the family) people were promised?
static func style_matches(announced: String, beer: Dictionary) -> bool:
	var promised := _key(announced)
	var got := _key(str(beer.get("target_style", beer.get("style", ""))))
	if promised == "" or got == "" or promised == got:
		return true
	var fam := StyleSimilarity.family_of(promised)
	return fam != "other" and fam == StyleSimilarity.family_of(got)

static func _key(s: String) -> String:
	return s.strip_edges().to_lower().replace(" ", "_").replace("-", "_")

func _plan_arrivals(n: int) -> void:
	_arrivals.clear()
	var early := roundi(n * EARLY_SHARE)
	# Leave the tail of the shift to work the line down.
	var span := 120.0
	var sp = get_tree().get_first_node_in_group("customer_spawner")
	if sp != null and sp.get("shift_real_sec") != null:
		span = clampf((float(sp.shift_real_sec) - float(sp.get("_open_time_sec"))) * 0.6, 20.0, 300.0)
	for i in n:
		_arrivals.append(i * 0.6 if i < early else randf_range(early * 0.6, span))
	_arrivals.sort()

func _spawn_guest() -> void:
	var sp = get_tree().get_first_node_in_group("customer_spawner")
	var type: int = _roll_type(sp)
	var g: Node2D = load("res://scenes/taproom/customer_base.tscn").instantiate()
	g.set_script(load("res://scripts/taproom/release_guest.gd"))
	g.setup(type, randi() % CustomerBase.Borough.size())
	g.position = door
	add_child(g)
	line.append(g)
	g.join_line(_spots[line.size() - 1], door)

func _roll_type(sp) -> int:
	if sp != null and sp.has_method("_roll_customer_type"):
		return int(sp._roll_customer_type())   # release day already favours flippers / whales / collectors
	return randi() % CustomerBase.CustomerType.size()

## Standing spots: straight out from the table's front, folding back in rows and
## staying inside the room.
func _build_spots() -> Array:
	var out: Array = []
	var fwd: Vector2 = table.front_vec()
	var side := Vector2(-fwd.y, fwd.x)
	var fp: Vector2 = table.footprint()
	var half: float = absf(fwd.x) * fp.x * 0.5 + absf(fwd.y) * fp.y * 0.5
	var first: Vector2 = table.global_position + fwd * (half + FIRST_GAP)
	# Fold toward whichever side has more room.
	if not ROOM.has_point(first + side * ROW_GAP * 3.0):
		side = -side
	var room := ROOM.grow(-24.0)
	var len_ok := 1
	while len_ok < ROW_LEN and room.has_point(first + fwd * SPOT_GAP * len_ok):
		len_ok += 1
	for i in LINE_MAX:
		var row := i / len_ok
		var k := i % len_ok
		if row % 2 == 1:
			k = len_ok - 1 - k
		var p: Vector2 = first + fwd * SPOT_GAP * k + side * ROW_GAP * row
		out.append(Vector2(clampf(p.x, room.position.x, room.end.x), clampf(p.y, room.position.y, room.end.y)))
	return out

func _close_up_line() -> void:
	for i in line.size():
		line[i].move_to_spot(_spots[i])

func _process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	if not selling:
		return
	_t += delta
	while not _arrivals.is_empty() and _t >= float(_arrivals[0]) and line.size() < LINE_MAX:
		_arrivals.pop_front()
		_spawn_guest()
	_front_decides()
	_check -= delta
	if _check <= 0.0:
		_check = 0.5
		_check_stock()

# ── Buying ───────────────────────────────────────────────────────────────────

## Whoever reaches the table reads the price and says what they want (or leaves).
func _front_decides() -> void:
	if line.is_empty():
		return
	var g = line[0]
	if not g.at_spot() or g.wants >= 0:
		return
	g.wants = units_wanted(int(g.customer_type), table.price(), table.fair_price(), table.limit())
	if g.wants <= 0:
		line.pop_front()
		var st := _state()
		st["too_dear"] = int(st.get("too_dear", 0)) + 1
		g.go_home("$%d? Too rich for me." % table.price())
		_close_up_line()
		return
	g.say("%d %s, please!" % [g.wants, table.unit_name(g.wants)])

static func units_wanted(type: int, price: float, fair: float, limit: int) -> int:
	var over: float = price / maxf(fair, 0.01) - 1.0
	if over > 0.0 and randf() < clampf(over * float(ReleaseGuest.PRICE_SENSE.get(type, 1.0)), 0.0, 0.95):
		return 0
	if type == CustomerBase.CustomerType.FLIPPER:
		return limit
	var d: float = float(ReleaseGuest.DESIRE.get(type, 1.0))
	var n := int(floor(d)) + (1 if randf() < d - floor(d) else 0)
	if over < 0.0 and randf() < -over:
		n += 1                      # a bargain
	return clampi(n, 1, limit)

## Someone's at the table and ready to be handed their beer.
func can_serve() -> bool:
	return selling and not line.is_empty() and line[0].at_spot() and int(line[0].wants) > 0

## Hand the front guest their beer. Returns units sold (0 = couldn't).
func serve_next() -> int:
	if not can_serve() or _cooldown > 0.0:
		return 0
	_check_stock()
	if not selling:
		return 0
	var got := _take_units(int(line[0].wants))
	if got <= 0:
		_toast("Nothing on the table to sell — %s" % stock_problem(), 3.0)
		return 0
	_cooldown = SERVE_COOLDOWN
	var g = line.pop_front()
	g.bought = got
	var money: float = got * float(table.price())
	var em = get_node_or_null("/root/EconomyManager")
	if em:
		em.add_money(money)
	var st := _state()
	st["sold"] = int(st.get("sold", 0)) + got
	st["revenue"] = float(st.get("revenue", 0.0)) + money
	st["buyers"] = int(st.get("buyers", 0)) + 1
	g.go_home("Thanks! 🍾" if got >= g.wants else "Last ones — lucky me!")
	_toast("+$%.0f  (%d %s)" % [money, got, table.unit_name(got)], 1.2)
	_close_up_line()
	_check_stock()
	return got

# ── Stock: straight off the pallet ───────────────────────────────────────────

func _pallet_live() -> bool:
	return pallet != null and is_instance_valid(pallet) and FoldingTable.is_sellable(pallet)

## Units left in the open case + the pallet at the table.
func stock_units() -> int:
	var n: int = int(_state().get("loose", 0))
	if _pallet_live():
		n += int(pallet.cargo_qty) * table.units_per_case()
	return n

func _take_units(want: int) -> int:
	var st := _state()
	var got := 0
	while got < want:
		if int(st.get("loose", 0)) <= 0:
			if not _pallet_live() or not table.in_reach(pallet):
				break
			var per: int = table.units_per_case()   # read before the last case clears the pallet
			if not pallet.take_case():
				break
			st["loose"] = per
		st["loose"] = int(st["loose"]) - 1
		got += 1
	return got

func stock_problem() -> String:
	if _pallet_live():
		return "" if table.in_reach(pallet) else "bring the pallet back behind the table."
	return "this pallet is empty. Bring the next one!"

## Move on to the next pallet only when this one is sold out; end the release when
## there's no more of the beer anywhere.
func _check_stock() -> void:
	if not selling:
		return
	if not _pallet_live():
		var next = table.find_pallet(table.sold_beer, table.sold_cargo)
		if next != null:
			pallet = next
			if pallet.has_method("finish_conditioning"):
				pallet.finish_conditioning()
			_told = ""
		elif int(_state().get("loose", 0)) <= 0 and not _more_somewhere():
			close_sales("SOLD OUT!")
			return
	table.note_selling(pallet if _pallet_live() else null)
	var why := stock_problem()
	if why == "" or int(_state().get("loose", 0)) > 0:
		_told = ""
	elif why != _told:
		_told = why
		_toast("🍾 " + why.left(1).to_upper() + why.substr(1), 4.0)
	# Everybody's been and gone → wrap up.
	if line.is_empty() and _arrivals.is_empty():
		close_sales("That's everyone!")

func _more_somewhere() -> bool:
	for p in get_tree().get_nodes_in_group("pallets"):
		if FoldingTable.is_sellable(p) and str(p.cargo_var) == table.sold_cargo \
				and str(FoldingTable.beer_of(p).get("recipe_name", "")) == table.sold_beer:
			return true
	return false

func _toast(msg: String, secs: float) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, secs)
