# release_day.gd — runs one bottle release while the taproom is open.
#
# main_scene adds this under TaproomSystems on release day, so it (and its guests)
# go away when the taproom closes. Opening the taproom opens sales too (if there's no
# pallet behind the table yet, people line up and sales start once there is). Everyone
# at the table takes a few seconds to buy, from what's standing ON it: the player keeps
# it stocked with E, a case at a time, and keeps the serving station poured
# (ReleaseStation). Stock is REAL: cases come off the pallet at the table, and that
# pallet has to be empty before the next one is used.
#
# Where people stand is ReleaseLine's job (the belts the player laid). Everyone has
# patience: it runs down while they wait, faster outside, and the serving station,
# staff tours and a line past the brewhouse top it up. While the "line ends here" sign
# is up nobody new joins: they have a pint in the taproom instead.
# When it ends, TaproomEventsState.finish_release() turns how it went into hype for the
# next one, and `finished` lets main_scene show the recap.
extends Node
class_name ReleaseDay

signal finished

const LINE_MAX := 48              # most people walking around for one release
const EARLY_SHARE := 0.5          # there right at the start
const GATHER_AFTER := 4.0          # taproom opens → first person in line
const GATHER_EVERY := 1.2
## Seconds each person takes at the table. Worked out so the line lasts most of the shift.
const PACE_MIN := 3.0
const PACE_MAX := 8.0
const PACE_SHARE := 0.8            # of what's left of the shift
## Crowd at reputation 0 → 100. Cans are a harder sell than bottles.
const CROWD_MIN := 14.0
const CROWD_MAX := 50.0
const CAN_CROWD := 0.65
const WRONG_STYLE_CROWD := 0.5
## Extra patience (share of what they came with) for what the line has going on.
const STATION_BOOST := 0.35
const TOUR_BOOST := 0.25
const BREWHOUSE_BOOST := 0.15
const OUTSIDE_RATE := 1.4         # patience wears out 40% faster outside
const LOW_CASES := 3              # this little beer left → "time to count"
const OUTSIDE_MAX := 70.0         # seconds before someone outside goes home

var table: FoldingTable = null
var selling := false
var gathering := false            # people are turning up, but sales aren't open yet
var pallet: Node = null           # the pallet being sold; swapped only once it's empty
var line: Array = []              # ReleaseGuests, front first
var _arrivals: Array = []         # seconds from opening, sorted
var _t := 0.0
var pace := 0.0                   # fixed seconds per person (0 = work it out)
var _serving := 0.0               # seconds until the front person has their beer
var _wait_told: Node = null       # who's been told the table's empty
var _helpers := {}                # "guide" / "server" → their node
var _check := 0.0
var _told := ""                   # last stock problem we toasted
var _outside_lbl: Label = null
var _sign: ReleaseSign = null     # out = the line is closed to newcomers
var bar_staff: StaffBartender = null
var _temp: Employee = null        # stand-in when nobody's hired for the bar
var _rope: ReleaseRope = null
var _staff_check := 0.0
var _low_told := false
var _open_told := false
var _ask_at := 0.0

func _ready() -> void:
	add_to_group("release_day")

func _tes():
	return get_node_or_null("/root/TaproomEventsState")

func _state() -> Dictionary:
	var tes = _tes()
	return tes.bottle_release if tes else {}

# ── Before sales open ───────────────────────────────────────────────────────

## No beer behind the table yet: people turn up anyway. Nobody minds waiting yet, as
## patience only starts running once there's something to buy.
func _start_gathering() -> void:
	gathering = true
	_t = 0.0
	_watch_line()
	for i in roundi(crowd_size() * EARLY_SHARE):
		_arrivals.append(GATHER_AFTER + i * GATHER_EVERY)

func _watch_line() -> void:
	table.queue.rebuild()
	if not table.queue.path_changed.is_connected(_on_path_changed):
		table.queue.path_changed.connect(_on_path_changed)

func _gather(delta: float) -> void:
	_t += delta
	_let_in()
	_show_outside()
	_check -= delta
	if _check > 0.0:
		return
	_check = 0.5
	table.queue.check_floor()
	if line.is_empty() or not line[0].at_spot():
		return
	if not _open_told:
		_open_told = true
		_toast("🍾 People are lining up! %s Selling starts right away." % open_block_reason(), 6.0)
	if _t > _ask_at:
		_ask_at = _t + 9.0
		line[0].react(["Are you open yet?", "Can't wait!", "Is it time?", "First in line!"].pick_random())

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
	if not table.on_brewery_side():
		return "Move the table over to the brewery side, away from the taproom."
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
	table.queue.stop_editing()
	_watch_line()
	# Whoever's waiting already starts the clock now.
	var waiting := outside()
	selling = true
	gathering = false
	_t = 0.0
	_told = ""
	for g in line:
		g.came_at = 0.0
	_plan_arrivals(crowd_size(), line.size(), waiting)
	put_out_case()                  # the first case, and a tray of pints, are ready to go
	var st = get_tree().get_first_node_in_group("release_station")
	if st != null:
		st.fill_tray()
	_staff_the_line()
	_toast("🍾 The release is on! Press [E] behind the table to put out more, and [E] at the serving station to pour more pints.", 7.0)
	return ""

const SOLD_OUT := "SOLD OUT!"

func close_sales(why: String = "") -> void:
	gathering = false
	if not selling:
		return
	selling = false
	table.queue.stop_editing()
	table.queue._close_tools()
	take_down_sign()
	var missed := line.size() + outside()
	var gave_up := int(_state().get("gave_up", 0))
	_arrivals.clear()
	if _outside_lbl:
		_outside_lbl.visible = false
	var st := _state()
	for g in line:
		if is_instance_valid(g):
			g.go_home("Aw, none left…" if stock_units() <= 0 else "Guess I'm too late.")
	line.clear()
	st["missed"] = int(st.get("missed", 0)) + missed
	st["sold_out"] = why == SOLD_OUT
	st["took"] = _t
	st["beer"] = table.sold_beer
	st["units"] = table.unit_name(2)
	st["cans"] = table.sold_cargo == "can_cases_full"
	st["quality"] = float(table._beer.get("total_score", 60.0))
	st["wrong_style"] = not style_matches(str(st.get("style", "")), table._beer)
	table.queue.remember_layout()
	_tes().finish_release()
	var msg := "🍾 %s Sold %d for $%.0f." % [why if why != "" else "Release over.",
			int(st.get("sold", 0)), float(st.get("revenue", 0.0))]
	if missed > 0:
		msg += " %d went home without any." % missed
	if int(st.get("to_taproom", 0)) > 0:
		msg += " %d had a pint instead." % int(st["to_taproom"])
	if gave_up > 0:
		msg += " %d got tired of waiting." % gave_up
	_toast(msg, 6.0)
	finished.emit()

# ── The crowd ────────────────────────────────────────────────────────────────

func crowd_size() -> int:
	var brep = get_node_or_null("/root/BreweryReputation")
	var rep: float = float(brep.overall) if brep and brep.get("overall") != null else 30.0
	var n: float = lerpf(CROWD_MIN, CROWD_MAX, clampf(rep / 100.0, 0.0, 1.0))
	var p = pallet if pallet != null else table.find_pallet()
	if p != null and str(p.get("cargo_var")) == "can_cases_full":
		n *= CAN_CROWD
	if not style_matches(str(_state().get("style", "")), FoldingTable.beer_of(p)):
		n *= WRONG_STYLE_CROWD
	var tes = _tes()
	if tes:
		n *= tes.release_crowd_mult()
	return maxi(4, roundi(n * randf_range(0.9, 1.1)))

## Is this the beer (or at least the family) people were promised?
static func style_matches(announced: String, beer: Dictionary) -> bool:
	var promised := _key(announced)
	var got := _key(str(beer.get("target_style", beer.get("style", ""))))
	if promised == "" or got == "" or promised == got:
		return true
	var fam := StyleSimilarity.family_of(promised)
	return fam != "other" and fam == StyleSimilarity.family_of(got)

## Which of these announced styles suits this beer best (its index; -1 = none).
static func closest_style(style: String, styles: Array) -> int:
	var best := -1
	for i in styles.size():
		if _key(style) == _key(str(styles[i])):
			return i
		if best < 0 and style_matches(str(styles[i]), {"target_style": style}):
			best = i
	return best

static func _key(s: String) -> String:
	return s.strip_edges().to_lower().replace(" ", "_").replace("-", "_")

## `here` are in line already and `waiting` are at the door.
func _plan_arrivals(n: int, here: int = 0, waiting: int = 0) -> void:
	_arrivals.clear()
	for i in waiting:
		_arrivals.append(0.0)
	n = maxi(0, n - here - waiting)
	var early := maxi(0, roundi((n + here + waiting) * EARLY_SHARE) - here - waiting)
	var slowest := (n + here + waiting) * PACE_MAX * 0.6      # turn up faster than they're served
	# Leave the tail of the shift to work the line down.
	var span := 120.0
	var sp = get_tree().get_first_node_in_group("customer_spawner")
	if sp != null and sp.get("shift_real_sec") != null:
		span = clampf((float(sp.shift_real_sec) - float(sp.get("_open_time_sec"))) * 0.5, 20.0, 300.0)
	span = minf(span, slowest)
	for i in n:
		_arrivals.append(i * 0.6 if i < early else randf_range(early * 0.6, span))
	_arrivals.sort()

func _spawn_guest(waited_outside: float = 0.0) -> void:
	var sp = get_tree().get_first_node_in_group("customer_spawner")
	var type: int = _roll_type(sp)
	var g: Node2D = load("res://scenes/taproom/customer_base.tscn").instantiate()
	g.set_script(load("res://scripts/taproom/release_guest.gd"))
	g.setup(type, randi() % CustomerBase.Borough.size())
	add_child(g)
	line.append(g)
	g.came_at = _t - waited_outside
	g.wait(minf(waited_outside, g.full_patience * 0.75 / OUTSIDE_RATE), OUTSIDE_RATE)   # getting in the door is a fresh start
	g.join_line(table.queue, ReleaseLine.spot(line.size() - 1))

func _roll_type(sp) -> int:
	if sp != null and sp.has_method("_roll_customer_type"):
		return int(sp._roll_customer_type())   # release day already favours flippers / whales / collectors
	return randi() % CustomerBase.CustomerType.size()

func _close_up_line() -> void:
	for i in line.size():
		line[i].move_to_spot(ReleaseLine.spot(i))

## Waiting wears people down; whatever they're standing next to can cheer them up.
func _tick_patience(delta: float) -> void:
	while not _arrivals.is_empty() and _t - float(_arrivals[0]) > OUTSIDE_MAX:
		_arrivals.pop_front()
		_lose_one()
	var st = get_tree().get_first_node_in_group("release_station")
	var left := false
	for g in line.duplicate():
		if table.queue.past_brewhouse and not g.perks.has("brewhouse") and table.queue.by_brewhouse(g.global_position):
			g.boost("brewhouse", BREWHOUSE_BOOST)
			g.react("Look at those kettles!")
		if st != null and st.near(g.global_position):
			st.visit(g, _t)
		if _being_served(g):
			continue
		if not g.wait(delta):
			line.erase(g)
			g.go_home(["This is taking forever.", "I've got places to be.", "Not worth the wait."].pick_random())
			_lose_one()
			left = true
	if left:
		_close_up_line()

func _lose_one() -> void:
	var st := _state()
	st["gave_up"] = int(st.get("gave_up", 0)) + 1

## Rope the taproom off while the release is on, and let people start turning up.
func _check_running() -> void:
	var on: bool = _tes() != null and _tes().release_running()
	if on and not selling:
		if open_block_reason() == "":
			open_sales()
		elif not gathering:
			_start_gathering()
	if on == (_rope != null):
		return
	if on:
		_rope = ReleaseRope.new()
		get_tree().current_scene.get_node("World").add_child(_rope)
	else:
		_rope.queue_free()
		_rope = null
	# The bar isn't yours to run just now, so its tickets stay out of the way.
	for nm in ["OrderTicketsHUD", "PintsReadyHUD", "TaproomCommentLog"]:
		var hud := get_parent().get_node_or_null(nm) as CanvasLayer
		if hud != null:
			hud.visible = not on

func _exit_tree() -> void:
	if _rope != null and is_instance_valid(_rope):
		_rope.queue_free()

## Somebody pours the pints today, so the player can stay at the table: a bartender, else
## whoever's hired, else a temp (those two only for as long as the player can't do it).
func _staff_the_bar() -> void:
	var e := StaffBartender.pick(get_tree())
	if e != null and not get_node("/root/StaffRoster").bartenders().has(e) and not _tes().release_running():
		e = null
	if e == null and _tes().release_running():
		if _temp == null:
			_temp = Employee.new()
			_temp.id = "release_temp"
			_temp.employee_name = "Temp"
		e = _temp
	if is_instance_valid(bar_staff):
		if bar_staff.emp == e:
			return
		bar_staff.leave()
	bar_staff = null
	var main := get_tree().current_scene
	if e != null and main != null and main.has_method("_room_session"):
		bar_staff = StaffBartender.new()
		bar_staff.setup(e)
		main._room_session().add_child(bar_staff)

## Tours and the serving station: whoever the player put on them, for as long as the
## taproom can spare them (FoldingTable.helper).
func _staff_the_line() -> void:
	for job in ["guide", "server"]:
		var e: Employee = table.helper(job) if selling else null
		var n = _helpers.get(job)
		if is_instance_valid(n):
			if n.emp == e:
				continue
			n.queue_free()
		_helpers.erase(job)
		var st = get_tree().get_first_node_in_group("release_station")
		if e != null and (job == "guide" or st != null):
			var who: Node2D = ReleaseGuide.new() if job == "guide" else ReleaseServer.new()
			who.day = self
			(self if job == "guide" else st).add_child(who)
			who.setup(e)
			_helpers[job] = who

# ── "Line ends here" ─────────────────────────────────────────────────────────

func sign_up() -> bool:
	return _sign != null

## Stand the sign behind `last` (null = nobody's in line). Everyone further back, and
## anyone who turns up later, heads for the taproom. If the player counted wrong,
## people in front of it can still miss out.
func put_up_sign(last: ReleaseGuest) -> bool:
	if not selling or sign_up():
		return false
	var i := line.find(last)
	if i < 0 and not line.is_empty():
		return false
	while line.size() > i + 1:
		var g: ReleaseGuest = line.pop_back()
		g.to_bar = g.customer_type != CustomerBase.CustomerType.FLIPPER
		var line_said := "I'll grab a pint instead." if g.to_bar else "No bottles? I'm out."
		g.go_home(line_said if line.size() % 3 == i % 3 else "")     # not all at once
	_sign = ReleaseSign.new()
	_sign.day = self
	add_child(_sign)
	_sign.global_position = _sign.spot()
	return true

func take_down_sign() -> void:
	if _sign != null:
		_sign.queue_free()
		_sign = null

func to_taproom(type: int) -> void:
	var sp = get_tree().get_first_node_in_group("customer_spawner")
	if type != CustomerBase.CustomerType.FLIPPER and sp != null and sp.welcome_from_release(type):
		var st := _state()
		st["to_taproom"] = int(st.get("to_taproom", 0)) + 1

## The belts moved. If there's less room now, the back of the line waits outside
## again (their patience goes with them).
func _on_path_changed() -> void:
	if not (selling or gathering) or sign_up():
		return
	while line.size() > room_in_line():
		var g: ReleaseGuest = line.pop_back()
		var used := clampf((g.full_patience - g.patience) / OUTSIDE_RATE, 0.0, OUTSIDE_MAX * 0.8)
		_arrivals.append(_t - used)
		g.go_home("I'll wait outside.")
	_arrivals.sort()

func room_in_line() -> int:
	return mini(LINE_MAX, table.queue.capacity())

## People who've turned up but can't get in the door yet.
func outside() -> int:
	var n := 0
	for a in _arrivals:
		if _t >= float(a):
			n += 1
	return n

## "+6 waiting outside" at the front door — they count when beer runs low.
func _show_outside() -> void:
	if _outside_lbl == null:
		_outside_lbl = Label.new()
		_outside_lbl.add_theme_font_size_override("font_size", 14)
		_outside_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		_outside_lbl.add_theme_constant_override("outline_size", 5)
		_outside_lbl.z_index = 5
		_outside_lbl.position = table.queue.door() + Vector2(56, -34)
		add_child(_outside_lbl)
	var n := outside()
	_outside_lbl.visible = n > 0
	_outside_lbl.text = "+%d waiting outside" % n

func _process(delta: float) -> void:
	_staff_check -= delta
	if _staff_check <= 0.0:
		_staff_check = 1.0
		_staff_the_bar()
		_check_running()
		_staff_the_line()
	if gathering:
		_gather(delta)
	if not selling:
		return
	_t += delta
	while sign_up() and not _arrivals.is_empty() and _t >= float(_arrivals[0]):
		_arrivals.pop_front()
		to_taproom(_roll_type(get_tree().get_first_node_in_group("customer_spawner")))
	_let_in()
	_tick_patience(delta)
	_show_outside()
	_front_decides()
	_sell(delta)
	if not selling:
		return
	_check -= delta
	if _check <= 0.0:
		_check = 0.5
		table.queue.check_floor()
		_check_stock()

func _let_in() -> void:
	while not _arrivals.is_empty() and _t >= float(_arrivals[0]) and line.size() < room_in_line():
		var came := float(_arrivals.pop_front())
		_spawn_guest(_t - came if selling else 0.0)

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
	g.wants = mini(g.wants + g.extra, table.limit())
	g.say("%d %s, please!" % [g.wants, table.unit_name(g.wants)])
	_serving = pace if pace > 0.0 else _pace() * randf_range(0.8, 1.2)

## How long to spend on each person so the line lasts, but everyone's served by closing.
func _pace() -> float:
	var left := 200.0
	var sp = get_tree().get_first_node_in_group("customer_spawner")
	if sp != null and sp.get("shift_real_sec") != null:
		left = float(sp.shift_real_sec) - float(sp.get("_open_time_sec"))
	return clampf(left * PACE_SHARE / maxi(1, line.size() + _arrivals.size()), PACE_MIN, PACE_MAX)

## At the table with their beer in front of them (so they've stopped minding the wait).
func _being_served(g: ReleaseGuest) -> bool:
	return can_serve() and g == line[0] and _enough_out()

## What's on the table covers the front person's order, or it's the last there is.
func _enough_out() -> bool:
	var out := on_table()
	return out >= int(line[0].wants) or (out > 0 and _units_everywhere() <= out)

## The front person picks up and pays. An empty table holds everybody up.
func _sell(delta: float) -> void:
	if not can_serve():
		return
	if _enough_out():
		_serving -= delta
		if _serving <= 0.0:
			serve_next()
	elif _wait_told != line[0]:
		_wait_told = line[0]
		line[0].say("%d %s, please! Any more?" % [line[0].wants, table.unit_name(line[0].wants)])
		if case_behind():
			_toast("🍾 The table's running out! Press [E] behind it to put out another case.", 3.0)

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

## The front guest gets their beer. Returns units sold (0 = nothing on the table).
func serve_next() -> int:
	if not can_serve():
		return 0
	var got := mini(int(line[0].wants), on_table())
	if got <= 0:
		return 0
	_state()["loose"] = on_table() - got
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
	st["wait_sum"] = float(st.get("wait_sum", 0.0)) + _t - g.came_at
	for k in g.perks:
		st["liked_" + k] = int(st.get("liked_" + k, 0)) + 1
	if not g.perks.is_empty():
		st["liked"] = int(st.get("liked", 0)) + 1
	g.go_home("Thanks! 🍾" if got >= g.wants else "Thanks! I'll take what you've got.")
	_toast("+$%.0f  (%d %s)" % [money, got, table.unit_name(got)], 1.2)
	_close_up_line()
	_check_stock()
	return got

# ── Stock: pallet → table → people ───────────────────────────────────────────

func _pallet_live() -> bool:
	return pallet != null and is_instance_valid(pallet) and FoldingTable.is_sellable(pallet)

## Units standing on the table.
func on_table() -> int:
	return int(_state().get("loose", 0))

## Is there a case behind the table to put out?
func case_behind() -> bool:
	return table.in_reach(pallet) if _pallet_live() else _next_in_reach()

## E behind the table: one case off the pallet, onto the table, once it's half empty.
## "" = done, else why not.
func put_out_case() -> String:
	if not selling:
		return "The release isn't on."
	if not _pallet_live() and _next_in_reach():
		_use_next_pallet()
	var per: int = table.units_per_case()   # read before the last case clears the pallet
	if on_table() * 2 > per and (line.is_empty() or on_table() >= int(line[0].wants)):
		return "The table's still well stocked."
	if not case_behind() or not pallet.take_case():
		return "Nothing to put out: " + stock_problem()
	_state()["loose"] = on_table() + per
	_check_stock()
	return ""

## Units on the table + the pallet behind it.
func stock_units() -> int:
	var n: int = int(_state().get("loose", 0))
	if _pallet_live():
		n += int(pallet.cargo_qty) * table.units_per_case()
	return n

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
		if _next_in_reach():
			_use_next_pallet()
		elif int(_state().get("loose", 0)) <= 0 and not _more_somewhere():
			close_sales(SOLD_OUT)
			return
	table.note_selling(pallet if _pallet_live() else null)
	var why := stock_problem()
	if why == "" or int(_state().get("loose", 0)) > 0:
		_told = ""
	elif why != _told:
		_told = why
		_toast("🍾 " + why.left(1).to_upper() + why.substr(1), 4.0)
	if not _low_told and not sign_up() and not line.is_empty() and _units_everywhere() <= LOW_CASES * table.units_per_case():
		_low_told = true
		_toast("🍾 Beer's getting low. Count the %ss and the people in line. Time for the \"line ends here\" sign?" % table.unit_name(), 6.0)
	# Everybody's been and gone → wrap up.
	if line.is_empty() and _arrivals.is_empty():
		close_sales("That's everyone!")

func _next_in_reach() -> bool:
	return table.find_pallet(table.sold_beer, table.sold_cargo) not in [null, pallet]

func _use_next_pallet() -> void:
	pallet = table.find_pallet(table.sold_beer, table.sold_cargo)
	if pallet.has_method("finish_conditioning"):
		pallet.finish_conditioning()
	_told = ""

func _units_everywhere() -> int:
	var n := int(_state().get("loose", 0))
	for p in get_tree().get_nodes_in_group("pallets"):
		if _same_beer(p):
			n += int(p.cargo_qty) * table.units_per_case()
	return n

func _same_beer(p) -> bool:
	return FoldingTable.is_sellable(p) and ReleaseRope.reachable(get_tree(), p.global_position) and str(p.cargo_var) == table.sold_cargo \
			and str(FoldingTable.beer_of(p).get("recipe_name", "")) == table.sold_beer

func _more_somewhere(skip: Node = null) -> bool:
	for p in get_tree().get_nodes_in_group("pallets"):
		if p != skip and _same_beer(p):
			return true
	return false

func _toast(msg: String, secs: float) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, secs)
