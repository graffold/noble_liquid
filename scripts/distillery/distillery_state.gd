# distillery_state.gd — Autoload "DistilleryState" (class_name Distillery): the LEGAL distillery in the yard.
#
# It works like the hidden still (Moonshine, which this extends): the same mash, stills, test runs and
# cuts. What's different is everything round it:
#   permit      apply at the lot in the yard, wait for the paperwork, then pay the builders
#   grain       only what's on the brewery's books, with ordinary 2-row to convert it
#   water, heat from the town: no pumping and no charred wood, just a gas bill
#   smoke       nobody minds. There's no suspicion here
#   spirit      runs into tanks (`jars`, in quarts), then gets bottled under your own label
#   tax         on every bottle, added to the brewery's Monday bill (BookkeepingState)
#   customers   drinks at your taproom bar, and bars and shops on the routes you already drive
# The two never mix: nothing from the hidden still can be bottled here. If the agent catches you at
# that one, he shuts this one for a while as well (Moonshine._agent_visit → suspend).
class_name Distillery
extends Moonshine

const LOT := Rect2(3100, 920, 400, 260)   # in outside.tscn
const PERMIT_PRICE := 500.0
const PERMIT_DAYS := 3
const BUILD_PRICE := 12000.0
const BUILD_DAYS := 2
const FIRST_STILL := "pot_100"            # comes with the building
const TOO_SMALL := ["pot_50", "alembic_25"]
const GAS_PRICE := 20.0                   # for each load of wood it would have taken
const MALT := "two_row_lbs"
const SHUT_DAYS := 7                      # after the agent's caught you at the other still

const QUARTS_PER_CASE := 4                # ... make BOTTLES_PER_CASE bottles of 750 ml
const BOTTLES_PER_CASE := 5
const GLASS := "liquor_bottle"            # empty 750s (CraftingInventory): bought, or blown at the glass station
const GLASS_CASE := 12
const GLASS_CASE_PRICE := 12.0
const GLASS_PALLET := 240                 # needs the line: it has the room and the pallet spot
const GLASS_PALLET_PRICE := 168.0
const DRESS_COST := 0.5                   # cork and label
const BOTTLE_MINUTES := 1.0               # each, by hand at the bench
const LINE_PRICE := 4500.0
const LINE_SPEED := 3.0                   # bottles a minute, while you do something else
## Federal tax for a small distillery: $2.70 a proof gallon. A 750 ml bottle at 80 proof is 0.1585 of one.
const TAX_PER_BOTTLE := 2.70 * 0.1585

const SELL_STAR := 3                      # nobody pays for rough spirit with a name on it
const BOTTLE_PRICE := 20.0                # what a bar pays for a 3★ bottle; ±20% a star, × the style
const DRINKS_PER_BOTTLE := 14
const DRINK_CHANCE := 0.12                # how many guests want a cocktail beside their pint

## How many bottles each kind of place takes at a drop-off. Markets can't sell spirits.
const ORDER := {"bottle_shop": 12, "craft_bar": 6, "restaurant": 6, "pub": 8, "dive_bar": 8}
## What each kind likes ("" = anything good), and the ones that won't take a 3★.
const TASTE := {"bottle_shop": "", "craft_bar": "", "restaurant": "fruit", "pub": "whiskey", "dive_bar": "clear"}
const PICKY := {"craft_bar": 4}
const PITCH_DROPS := 2                    # they want to have had this many beer drop-offs from you
const MISSES := 3                         # in a row, and they find somebody else
const FAMILIES := {"whiskey": "whiskey", "fruit": "fruit spirits", "clear": "clear spirits"}
const WHISKEYS := ["corn_whiskey", "bourbon", "rye_whiskey", "wheat_whiskey", "malt_whiskey", "blended_whiskey"]

var permit_day: int = -1                  # the day it comes through (-1 = not applied)
var permit_told: bool = false
var open_day: int = -1                    # the day the builders finish (-1 = not started)
var shut_until: int = -1
var labels: Dictionary = {}               # style → {name, color}, only the ones you've changed
var bottles: Dictionary = {}              # "style|star" → count
var line_owned: bool = false
var line: Dictionary = {}                 # what the bottling line is running: {key, left (cases), done (bottles), at (minute), part}
var bar: Dictionary = {}                  # the same, on the taproom's back bar
var open_bottle: Dictionary = {}          # {key, drinks} the one being poured from
var tax_owed: float = 0.0                 # goes on the next Monday bill
var accounts: Dictionary = {}             # place → {style, missed, sold}
var bottles_sold: int = 0
var drinks_sold: int = 0


# ── Getting it open ──────────────────────────────────────────────────────────

func has_permit() -> bool:
	return permit_day >= 0 and today() >= permit_day

func permit_block_reason() -> String:
	if permit_day >= 0:
		return "You've already applied."
	var ms = get_node_or_null("/root/MoonshineState")
	if ms and int(ms.agent_day) >= 0:
		return "Not while the revenue agent's on his way to the other still."
	if _bill_overdue():
		return "Pay the brewery's overdue bill first. They check."
	return _short_of(PERMIT_PRICE)

func apply_for_permit() -> String:
	var why := permit_block_reason()
	if why != "":
		return why
	_pay(PERMIT_PRICE)
	permit_day = today() + PERMIT_DAYS
	changed.emit()
	return ""

func build_block_reason() -> String:
	if not has_permit():
		return "You need the permit first."
	if open_day >= 0:
		return "The builders are on it."
	var fs = get_node_or_null("/root/FarmState")
	if fs:
		for i in int(fs.cell_count()):
			if fs.tile_world_rect(i).intersects(LOT):
				return "There's farmland on the lot. Clear it first."
	return _short_of(BUILD_PRICE)

func build() -> String:
	var why := build_block_reason()
	if why != "":
		return why
	_pay(BUILD_PRICE)
	open_day = today() + BUILD_DAYS
	changed.emit()
	return ""

func _open() -> void:
	still_found = true
	still_fixed = true
	still_id = FIRST_STILL
	stills_owned = [FIRST_STILL]
	var ms = get_node_or_null("/root/MoonshineState")
	if ms:                                # what you learned up in the woods comes with you
		recipe_notes = ms.recipe_notes.duplicate(true)
		runs_done = ms.runs_done
	_text("Theo", ["Saw the sign go up. A still with a front door, I never thought I'd see it.",
			"Keep the two apart, mind. If they catch you up in the valley now, they'll shut the one with the door as well."])

## The agent caught you at the other still. Returns how many days this one's shut.
func suspend() -> int:
	shut_until = today() + SHUT_DAYS
	changed.emit()
	return SHUT_DAYS

func _bill_overdue() -> bool:
	var bk = get_node_or_null("/root/BookkeepingState")
	return bk != null and bk.is_bill_overdue()

## Why you can't make, bottle or sell anything today ("" = you can).
func shut_reason() -> String:
	if not still_fixed:
		return "The distillery isn't open yet."
	if today() < shut_until:
		var d := shut_until - today()
		return "Shut by the revenue agent for %d more %s." % [d, "day" if d == 1 else "days"]
	if _bill_overdue():
		return "The brewery's bill is overdue, and the spirits tax is on it. Pay it to open up again."
	return ""

func _short_of(price: float) -> String:
	var em = get_node_or_null("/root/EconomyManager")
	return "It costs $%d." % int(price) if em and not em.can_afford(price) else ""

func _pay(price: float) -> void:
	var em = get_node_or_null("/root/EconomyManager")
	if em:
		em.spend_money(price)


# ── What's different at this still ───────────────────────────────────────────

func is_legal() -> bool:
	return true

func still_choices() -> Array:
	return StillTypes.STILLS.keys().filter(func(id): return not id in TOO_SMALL)

func fuel_text() -> String:
	return "$%d of gas" % int(GAS_PRICE * fuel_per_run())

func fuel_block_reason() -> String:
	return "The gas for a run costs $%d." % int(GAS_PRICE * fuel_per_run()) if _short_of(GAS_PRICE * fuel_per_run()) != "" else ""

func _burn_fuel() -> void:
	_pay(GAS_PRICE * fuel_per_run())

func water_block_reason(_need: float = 0.0) -> String:
	return ""

func _use_water(_drain: float) -> void:
	pass

func add_suspicion(_amount: float, _why: String) -> void:
	pass

func _notify(_event: String) -> void:
	pass                                  # Theo's lessons are about the other still

func off_books_of(_key: String) -> float:
	return 0.0

func malt_on_hand() -> float:
	var i = _ing()
	return float(i.get(MALT)) + float(i.farm_malt(MALT)) if i else 0.0

func malt_text(m: float) -> String:
	return "Needs %.0f lb of 2-row malt to convert the starch (%.0f on hand)." % [m, malt_on_hand()]

func malt_short(m: float) -> String:
	return "Need %.0f lb of 2-row malt to convert the starch (%.0f on hand)." % [m, malt_on_hand()]

func _use_ingredients(bill: Dictionary) -> void:
	var i = _ing()
	var c = _craft()
	for k in bill:
		var lbs := float(bill[k])
		var d := ingredient(str(k))
		if lbs <= 0.0:
			continue
		if d.has("raw"):
			i.consume_raw_grain(str(d.raw), lbs)
		else:
			c.remove(str(d.craft), int(round(lbs)))
	var m := malt_needed(bill)
	var own: float = minf(m, float(i.farm_malt(MALT)))   # your own malt first
	if own > 0.0:
		i.consume_farm_malt(MALT, own)
	if m - own > 0.0:
		i.consume(MALT, minf(m - own, float(i.get(MALT))))

func can_mash(bill: Dictionary, recipe: String = "mixed", water_gal: float = -1.0) -> String:
	return shut_reason() if shut_reason() != "" else super(bill, recipe, water_gal)

func can_test(bill: Dictionary, recipe: String = "mixed") -> String:
	return shut_reason() if shut_reason() != "" else super(bill, recipe)

func can_run(mode: String = "natural") -> String:
	return shut_reason() if shut_reason() != "" else super(mode)

## It runs into steel tanks, so there's always room and no jars to find.
func empty_jars() -> int:
	return 1

func empty_quarts() -> int:
	return 100000

func _use_glass(_q: int) -> Dictionary:
	return {}


# ── Bottles with your label ──────────────────────────────────────────────────

static func split_key(key: String) -> Dictionary:
	var p := key.split("|")
	return {"style": p[0], "star": int(p[1])}

func label_for(style: String) -> Dictionary:
	if labels.has(style):
		return labels[style]
	var gm = get_node_or_null("/root/GameManager")
	return {"name": "%s %s" % [str(gm.brewery_name) if gm else "House", style_name(style)], "color": "efe4c8"}

func set_label(style: String, label_name: String, color: Color) -> void:
	var nm := label_name.strip_edges()
	labels[style] = {"name": nm if nm != "" else str(label_for(style).name), "color": color.to_html(false)}
	changed.emit()

## Bottle `cases` lots of 4 quarts into 5 bottles each. Returns "" on success.
func bottle(style: String, star: int, cases: int) -> String:
	if shut_reason() != "":
		return shut_reason()
	cases = mini(cases, jars_of(style, star) / QUARTS_PER_CASE)
	if cases <= 0:
		return "It takes %d quarts to fill %d bottles." % [QUARTS_PER_CASE, BOTTLES_PER_CASE]
	var n := cases * BOTTLES_PER_CASE
	var why := _dress(n)
	if why != "":
		return why
	_fill(jar_key(style, star), cases)
	_spend(BOTTLE_MINUTES * n)
	changed.emit()
	return ""

func glass() -> int:
	return int(_craft().get_count(GLASS))

func buy_glass(pallet: bool) -> String:
	if pallet and not line_owned:
		return "There's nowhere to stand a pallet until you have the bottling line."
	var price := GLASS_PALLET_PRICE if pallet else GLASS_CASE_PRICE
	if _short_of(price) != "":
		return _short_of(price)
	_pay(price)
	_craft().add(GLASS, GLASS_PALLET if pallet else GLASS_CASE)
	changed.emit()
	return ""

## Take `n` empty bottles, and pay for their corks and labels. Returns "" on success.
func _dress(n: int) -> String:
	if glass() < n:
		return "You need %d empty liquor bottles (%d here)." % [n, glass()]
	if _short_of(DRESS_COST * n) != "":
		return "Corks and labels for %d cost $%d." % [n, ceili(DRESS_COST * n)]
	_pay(DRESS_COST * n)
	_craft().remove(GLASS, n)
	return ""

func _fill(k: String, cases: int) -> void:
	jars[k] = int(jars[k]) - cases * QUARTS_PER_CASE
	if int(jars[k]) <= 0:
		jars.erase(k)
		jar_flavors.erase(k)
	_move(bottles, k, cases * BOTTLES_PER_CASE)
	tax_owed += TAX_PER_BOTTLE * cases * BOTTLES_PER_CASE


# ── The bottling line ────────────────────────────────────────────────────────
# Rinses, fills, corks, labels and boxes by itself while you're off doing something else (drawn by
# liquor_line.gd). It takes its glass, corks and labels when you start it, and the spirit as it goes.

func buy_line() -> String:
	if line_owned:
		return "It's already here."
	var why := shut_reason() if shut_reason() != "" else _short_of(LINE_PRICE)
	if why != "":
		return why
	_pay(LINE_PRICE)
	line_owned = true
	changed.emit()
	return ""

func start_line(style: String, star: int, cases: int) -> String:
	if not line_owned:
		return "You don't have a bottling line."
	if shut_reason() != "":
		return shut_reason()
	if not line.is_empty():
		return "It's still running the last lot."
	cases = mini(cases, jars_of(style, star) / QUARTS_PER_CASE)
	if cases <= 0:
		return "It takes %d quarts to fill %d bottles." % [QUARTS_PER_CASE, BOTTLES_PER_CASE]
	var why := _dress(cases * BOTTLES_PER_CASE)
	if why != "":
		return why
	line = {"key": jar_key(style, star), "left": cases, "done": 0, "at": _now(), "part": 0.0}
	changed.emit()
	return ""

## Stop early. The glass, corks and labels it hadn't used come back.
func stop_line() -> void:
	if line.is_empty():
		return
	var n := int(line.left) * BOTTLES_PER_CASE
	line = {}
	if n > 0:
		_craft().add(GLASS, n)
		var em = get_node_or_null("/root/EconomyManager")
		if em:
			em.add_money(DRESS_COST * n)
	changed.emit()

func line_running() -> bool:
	return not line.is_empty() and shut_reason() == ""

func _now() -> float:
	return today() * 1440.0 + _minute()

func _process(_delta: float) -> void:
	if line.is_empty():
		return
	var now := _now()
	var gone := maxf(now - float(line.at), 0.0)
	line.at = now
	if gone > 0.0 and shut_reason() == "":
		run_line(gone)

## The line works for `minutes`.
func run_line(minutes: float) -> void:
	if line.is_empty():
		return
	line.part = float(line.part) + minutes * LINE_SPEED / BOTTLES_PER_CASE
	var s := split_key(str(line.key))
	var n := mini(int(float(line.part)), int(line.left))
	n = mini(n, jars_of(str(s.style), int(s.star)) / QUARTS_PER_CASE)
	if n > 0:
		line.part = float(line.part) - n
		line.left = int(line.left) - n
		line.done = int(line.done) + n * BOTTLES_PER_CASE
		_fill(str(line.key), n)
	if int(line.left) <= 0 or jars_of(str(s.style), int(s.star)) < QUARTS_PER_CASE:
		_toast("The bottling line's done: %d bottles of %s." % [int(line.done), label_for(str(s.style)).name])
		stop_line()                       # gives back what it didn't need, if you bottled some by hand
	elif n > 0:
		changed.emit()

static func _move(into: Dictionary, key: String, n: int) -> void:
	into[key] = int(into.get(key, 0)) + n
	if int(into[key]) <= 0:
		into.erase(key)

## The Monday bill takes what's owed (BookkeepingState._generate_bill).
func take_tax() -> float:
	var t := tax_owed
	tax_owed = 0.0
	return t

static func bottle_price(style: String, star: int) -> float:
	return roundf(BOTTLE_PRICE * (1.0 + 0.2 * float(star - 3)) * style_mult(style))


# ── The taproom's back bar ───────────────────────────────────────────────────

static func drink_price(style: String, star: int) -> float:
	return roundf(9.0 + 1.5 * float(star - 3) + 4.0 * (style_mult(style) - 1.0))

## Put `n` bottles behind the bar (or bring them back, with a minus).
func stock_bar(key: String, n: int) -> String:
	if n > 0 and int(split_key(key).star) < SELL_STAR:
		return "Your bartenders won't pour anything under %d★." % SELL_STAR
	n = clampi(n, -int(bar.get(key, 0)), int(bottles.get(key, 0)))
	if n == 0:
		return "None left to move."
	_move(bottles, key, -n)
	_move(bar, key, n)
	changed.emit()
	return ""

## A guest just paid for a pint (OrderManager). Some have a drink from the back bar too: what they paid, or 0.
func maybe_pour(roll: float = -1.0) -> float:
	if (open_bottle.is_empty() and bar.is_empty()) or shut_reason() != "":
		return 0.0
	if (randf() if roll < 0.0 else roll) >= DRINK_CHANCE:
		return 0.0
	if open_bottle.is_empty():
		var key: String = bar.keys().pick_random()
		_move(bar, key, -1)
		open_bottle = {"key": key, "drinks": DRINKS_PER_BOTTLE}
	var s := split_key(str(open_bottle.key))
	var paid := drink_price(str(s.style), int(s.star))
	open_bottle.drinks = int(open_bottle.drinks) - 1
	if int(open_bottle.drinks) <= 0:
		open_bottle = {}
		if bar.is_empty():
			_toast("The back bar just poured its last drink. There's more to bottle at the distillery." if bottles.is_empty()
					else "The back bar just poured its last drink. You've got bottles at the distillery.")
	drinks_sold += 1
	var em = get_node_or_null("/root/EconomyManager")
	if em:
		em.add_money(paid)
		em.note_taproom_income(paid)
	changed.emit()
	return paid

func _toast(t: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.show_toast(t, 4.0)


# ── Bars and shops ───────────────────────────────────────────────────────────
# The places on the daily beer routes (DeliveryRoutes.NH_ACCOUNTS). Bring one a sample of something it
# likes, and from then on every beer drop-off there takes some bottles too, off the same van.

static func family_of(style: String) -> String:
	var s := style.trim_prefix("aged_")
	if s in WHISKEYS:
		return "whiskey"
	return "fruit" if s == "blended_fruit" or BRANDY_FOR.values().has(s) else "clear"

static func least_star(type: String) -> int:
	return int(PICKY.get(type, SELL_STAR))

## Everywhere on your routes that could sell spirits: [{name, type, taste, star, n, drops}], most drop-offs first.
func places() -> Array:
	var dr = get_node_or_null("/root/DeliveryRoutes")
	var out: Array = []
	if dr == null:
		return out
	for nm in dr.NH_ACCOUNTS:
		var type := str(dr.NH_ACCOUNTS[nm].type)
		var acc: Dictionary = dr.nh_accounts.get(nm, {})
		if ORDER.has(type) and (accounts.has(nm) or int(acc.get("delivered", 0)) > 0):
			out.append({"name": nm, "type": type, "taste": TASTE[type], "star": least_star(type), "n": int(ORDER[type]), "drops": int(acc.get("delivered", 0))})
	out.sort_custom(func(a, b): return int(a.drops) > int(b.drops))
	return out

func pitch_block_reason(place: Dictionary, key: String) -> String:
	if shut_reason() != "":
		return shut_reason()
	if int(place.drops) < PITCH_DROPS:
		return "They want to know you first: %d beer drop-offs (%d so far)." % [PITCH_DROPS, int(place.drops)]
	if int(bottles.get(key, 0)) <= 0:
		return "You need a bottle to pour them a taste."
	var s := split_key(key)
	if int(s.star) < int(place.star):
		return "It has to be %d★ or better." % int(place.star)
	if str(place.taste) != "" and family_of(str(s.style)) != str(place.taste):
		return "They're after %s." % FAMILIES[place.taste]
	return ""

## Pour them a sample. They take that spirit at every drop-off from now on. Returns "" on success.
func pitch(place: Dictionary, key: String) -> String:
	var why := pitch_block_reason(place, key)
	if why != "":
		return why
	var fresh := not accounts.has(place.name)
	_move(bottles, key, -1)
	accounts[place.name] = {"style": str(split_key(key).style), "missed": 0, "sold": int((accounts.get(place.name, {}) as Dictionary).get("sold", 0))}
	var br = get_node_or_null("/root/BreweryReputation")
	if fresh and br:
		br.boost(0.5)                     # your name's on another shelf
	changed.emit()
	return ""

func drop_account(nm: String) -> void:
	accounts.erase(nm)
	changed.emit()

## The van just dropped beer at `s` (DeliveryRoutes.nh_after_delivery). Their bottles come off too.
## Returns what to add to the delivery's line ("" = they don't buy spirits).
func deliver(s: Dictionary) -> String:
	var nm := str(s.get("name", ""))
	if not accounts.has(nm) or shut_reason() != "":
		return ""
	var acc: Dictionary = accounts[nm]
	var want := int(ORDER[str(s.type)])
	var left := want
	var paid := 0.0
	for star in range(5, least_star(str(s.type)) - 1, -1):
		var key := jar_key(str(acc.style), star)
		var n := mini(left, int(bottles.get(key, 0)))
		if n > 0:
			_move(bottles, key, -n)
			left -= n
			paid += bottle_price(str(acc.style), star) * n
	var what := str(label_for(str(acc.style)).name)
	if left == want:
		acc.missed = int(acc.missed) + 1
		if int(acc.missed) >= MISSES:
			accounts.erase(nm)
			changed.emit()
			return ". They've stopped waiting for %s" % what
		return ". No %s for them this time" % what
	acc.missed = 0
	acc.sold = int(acc.sold) + want - left
	bottles_sold += want - left
	var em = get_node_or_null("/root/EconomyManager")
	if em:
		em.add_wholesale(paid)
	changed.emit()
	return " + %d bottles of %s, $%d" % [want - left, what, int(paid)]


# ── Night, save ──────────────────────────────────────────────────────────────

func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	if has_permit() and not permit_told:
		permit_told = true
		_text("Theo", ["There's a letter for you with a government stamp on it. You got the permit.",
				"The lot's yours to build on. Go tell the builders."])
	if not still_fixed and open_day >= 0 and today() >= open_day:
		_open()
	changed.emit()

func get_save_data() -> Dictionary:
	return super().merged({"permit_day": permit_day, "permit_told": permit_told, "open_day": open_day, "shut_until": shut_until, "labels": labels.duplicate(true),
			"bottles": bottles.duplicate(), "line_owned": line_owned, "line": line.duplicate(), "bar": bar.duplicate(), "open_bottle": open_bottle.duplicate(), "tax_owed": tax_owed,
			"accounts": accounts.duplicate(true), "bottles_sold": bottles_sold, "drinks_sold": drinks_sold})

func load_save_data(d: Dictionary) -> void:
	permit_day = int(d.get("permit_day", -1))
	permit_told = bool(d.get("permit_told", false))
	open_day = int(d.get("open_day", -1))
	shut_until = int(d.get("shut_until", -1))
	labels = (d.get("labels", {}) as Dictionary).duplicate(true)
	bottles = _counts(d.get("bottles", {}))
	line_owned = bool(d.get("line_owned", false))
	line = (d.get("line", {}) as Dictionary).duplicate()
	bar = _counts(d.get("bar", {}))
	open_bottle = (d.get("open_bottle", {}) as Dictionary).duplicate()
	tax_owed = float(d.get("tax_owed", 0.0))
	accounts = (d.get("accounts", {}) as Dictionary).duplicate(true)
	bottles_sold = int(d.get("bottles_sold", 0))
	drinks_sold = int(d.get("drinks_sold", 0))
	super(d)

static func _counts(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[str(k)] = int(d[k])
	return out

func reset() -> void:
	permit_day = -1
	permit_told = false
	open_day = -1
	shut_until = -1
	labels = {}
	bottles = {}
	line_owned = false
	line = {}
	bar = {}
	open_bottle = {}
	tax_owed = 0.0
	accounts = {}
	bottles_sold = 0
	drinks_sold = 0
	super()
