# brewer_relations.gd — Autoload "BrewerRelations".
#
# Your standing with every brewer in the valley. Rapport gates collaboration
# (see CollaborationState) and is built the way real brewing-scene friendships
# are: showing up, sharing, and helping someone out of a jam.
#
# ── The favor mechanic (the heart of it) ─────────────────────────────────────
# Brewers periodically get stuck — out of DE mid-filter, short a few ounces of
# hops for a dry hop THAT DAY. A request appears with a deadline. You choose:
#   • GIVE it free      — costs you the goods, buys the most goodwill.
#   • TRADE for it       — you hand it over, they give something back (a strain,
#                          an ingredient you don't have). Fair, solid goodwill.
#   • SELL at a markup   — they're desperate, so they'll overpay. You profit, but
#                          gouging a friend in a jam earns you little or nothing —
#                          the tension is money vs the relationship.
#   • DECLINE            — small ding; you had your reasons.
# Miss the deadline and the request lapses like a decline.
#
# Ron starts you at "friend" — he was the previous owner's closest thing to a
# friend, which is your relationship head-start (see day1-ron-collab).
extends Node

signal rapport_changed(npc_name: String, new_value: float)
signal tier_changed(npc_name: String, new_tier: int)
signal favor_requested(request: Dictionary)
signal favor_resolved(npc_name: String, how: String)
signal favor_expired(npc_name: String)

# Signed relationship: -100 (Nemesis) … 0 (Neutral) … +100 (Close ally).
# Stored in `rapport` (name kept for save-compat; it now holds the signed value).
enum Tier { NEMESIS, RIVAL, COLD, NEUTRAL, WARM, FRIEND, CLOSE }

## Lower bound of each tier on the signed scale.
const TIER_FLOOR := {
	Tier.NEMESIS: -100.0, Tier.RIVAL: -80.0, Tier.COLD: -45.0, Tier.NEUTRAL: -15.0,
	Tier.WARM: 15.0, Tier.FRIEND: 45.0, Tier.CLOSE: 80.0,
}

## Starting standings; everyone else defaults to 0 (Neutral). Ron is the day-1
## mentor; Liz trends ally (she's "the one who knows"); Leslie reads warm on the
## surface — her true edge only shows when her lager slot is threatened (Phase 3).
const SEED_STANDING := { "Taproom Ron": 58.0, "Taproom Liz": 25.0, "Leslie": 40.0 }

## Some brewers read rosier than they truly are. What you SEE = true + inflation,
## until you see through it (the "tell"). Leslie is the sneaky-nice one.
const DISPLAY_INFLATION := { "Leslie": 15.0 }
## A strong first impression (Thuban's fork) resists change + decay for a while.
const STICKY_DAYS := 60
const STICKY_DAMPEN := 0.30   # while sticky, standing changes count for this fraction

## Rapport gains by action.
const GAIN_FAVOR_GIVE:  float = 12.0
const GAIN_FAVOR_TRADE: float = 8.0
const GAIN_FAVOR_SELL:  float = 1.0    # they remember you charged them
const GAIN_GIFT_BEER:   float = 6.0
const GAIN_GIFT_MATCH:  float = 4.0    # bonus if it's a style they love
const GAIN_BUY_BEER:    float = 3.0
const GAIN_SOCIAL_BOOST:float = 5.0
const GAIN_COLLAB:      float = 15.0
const LOSS_DECLINE:     float = 3.0
const LOSS_EXPIRE:      float = 4.0

## Summit / competition standing shifts (Phase 3 hooks). Magnitudes — the caller
## applies the sign, or uses adjust_standing() directly.
const GAIN_BACK_BEER:  float = 10.0   # backed their beer for the town slot
const GAIN_CONCEDE:    float = 6.0    # conceded a slot to them
const GAIN_DEFER:      float = 3.0    # deferred to their clear win
const GAIN_HONOR_DEAL: float = 8.0    # honored a struck deal
const LOSS_BEAT_SLOT:  float = 8.0    # beat them for a slot
const LOSS_EXPOSE:     float = 12.0   # exposed / blocked their beer
const LOSS_PROXY:      float = 15.0   # proxy-attacked them
const LOSS_RENEGE:     float = 20.0   # reneged on a deal

## Standing decays toward Neutral with neglect (grudges soften, warmth needs
## upkeep). Only after this many days with no interaction.
const DECAY_AFTER_DAYS: int = 7
const DECAY_PER_DAY: float = 1.5

## Favor items a brewer might run short on. inv = which inventory autoload,
## var = the property to consume, cost = rough $/unit (drives the sell price).
const FAVOR_ITEMS := [
	{"var": "pale_malt_lbs",    "inv": "ingredient", "display": "Pale malt",     "unit": "lb", "qty": 50.0, "cost": 1.2},
	{"var": "pilsner_malt_lbs", "inv": "ingredient", "display": "Pilsner malt",  "unit": "lb", "qty": 50.0, "cost": 1.3},
	{"var": "munich_lbs",       "inv": "ingredient", "display": "Munich malt",   "unit": "lb", "qty": 25.0, "cost": 1.6},
	{"var": "vanilla_oz",       "inv": "ingredient", "display": "Vanilla beans", "unit": "oz", "qty": 4.0,  "cost": 9.0},
	{"var": "lactose_lbs",      "inv": "ingredient", "display": "Lactose",       "unit": "lb", "qty": 5.0,  "cost": 3.0},
	{"var": "gasket",           "inv": "crafting",   "display": "Gaskets",       "unit": "",   "qty": 3.0,  "cost": 4.0},
]

## Things a brewer offers BACK in a trade — flavourful, and worth having.
const TRADE_RETURNS := [
	{"kind": "strain",     "display": "a jar of their house yeast"},
	{"kind": "ingredient", "display": "a bag of specialty malt", "var": "munich_dark_lbs", "inv": "ingredient", "qty": 25.0},
	{"kind": "ingredient", "display": "a few ounces of a rare hop", "var": "vienna_lbs", "inv": "ingredient", "qty": 10.0},
	{"kind": "tip",        "display": "a genuinely useful process tip"},
]

## npc_name -> rapport 0..100
var rapport: Dictionary = {}
## Active favor requests, one at most per NPC.
## { npc_name, item(FAVOR_ITEMS entry), qty, due_day, sell_price, markup }
var favor_requests: Array = []
## Rough cadence: a chance each morning that some brewer needs a hand.
const FAVOR_CHANCE_PER_DAY: float = 0.5
const FAVOR_WINDOW_DAYS: int = 2
var _rng := RandomNumberGenerator.new()
## npc_name -> day of last interaction, for standing decay.
var _last_touch: Dictionary = {}
## npc_name -> day a sticky first impression expires (resists change + decay).
var _sticky_until: Dictionary = {}
## npc_name -> true once a first impression has been set (fork already happened).
var _met: Dictionary = {}
## Your deal-keeping reputation across the whole valley. Reneging tanks it (word
## spreads); honoring builds it. Gates how readily brewers will deal with you.
var reliability: int = 0


func _ready() -> void:
	_rng.randomize()
	for npc in SEED_STANDING:
		if not rapport.has(npc):
			rapport[npc] = float(SEED_STANDING[npc])


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 1


# ─── Rapport ─────────────────────────────────────────────────────────────────

func get_rapport(npc_name: String) -> float:
	return float(rapport.get(npc_name, 0.0))


func get_tier(npc_name: String) -> int:
	return _tier_from(get_rapport(npc_name))

func _tier_from(r: float) -> int:
	if r >= TIER_FLOOR[Tier.CLOSE]:   return Tier.CLOSE
	if r >= TIER_FLOOR[Tier.FRIEND]:  return Tier.FRIEND
	if r >= TIER_FLOOR[Tier.WARM]:    return Tier.WARM
	if r >= TIER_FLOOR[Tier.NEUTRAL]: return Tier.NEUTRAL
	if r >= TIER_FLOOR[Tier.COLD]:    return Tier.COLD
	if r >= TIER_FLOOR[Tier.RIVAL]:   return Tier.RIVAL
	return Tier.NEMESIS


# ── First impressions (Thuban's fork) & display tell (Leslie) ─────────────────

## Set a sticky first impression — resists change + decay for STICKY_DAYS. Logic
## (collab gates, summit votes) always uses the TRUE value; only the UI inflates.
func set_first_impression(npc_name: String, value: float, sticky_days: int = STICKY_DAYS) -> void:
	var old_tier := get_tier(npc_name)
	rapport[npc_name] = clampf(value, -100.0, 100.0)
	_sticky_until[npc_name] = _today() + sticky_days
	_met[npc_name] = true
	_last_touch[npc_name] = _today()
	rapport_changed.emit(npc_name, rapport[npc_name])
	if get_tier(npc_name) != old_tier:
		tier_changed.emit(npc_name, get_tier(npc_name))

## Thuban's first-meeting fork. vibe=true -> Warm ally; false -> Rival. Sticky.
func thuban_first_impression(vibe: bool) -> void:
	set_first_impression("Hipster Thuban", 30.0 if vibe else -30.0)

func has_met(npc_name: String) -> bool:
	return bool(_met.get(npc_name, false))


## Apply a first-meeting outcome: shift standing by `delta` from where it is (seed
## included), mark the brewer met, and — for a scripted fork — make it sticky so
## the impression resists change + decay for STICKY_DAYS. Generalises
## thuban_first_impression() to every brewer (see FirstMeetings).
func apply_first_meeting(npc_name: String, delta: float, sticky: bool = false) -> void:
	var old_tier := get_tier(npc_name)
	rapport[npc_name] = clampf(get_rapport(npc_name) + delta, -100.0, 100.0)
	_met[npc_name] = true
	_last_touch[npc_name] = _today()
	if sticky:
		_sticky_until[npc_name] = _today() + STICKY_DAYS
	rapport_changed.emit(npc_name, rapport[npc_name])
	if get_tier(npc_name) != old_tier:
		tier_changed.emit(npc_name, get_tier(npc_name))

func is_sticky(npc_name: String) -> bool:
	return int(_sticky_until.get(npc_name, 0)) > _today()

## The standing to SHOW the player: inflated for sneaky brewers unless see_through
## (a perceptive read). Distinct from get_standing(), which is always the truth.
func display_standing(npc_name: String, see_through: bool = false) -> float:
	var t := get_standing(npc_name)
	if see_through:
		return t
	return clampf(t + float(DISPLAY_INFLATION.get(npc_name, 0.0)), -100.0, 100.0)

func display_tier(npc_name: String, see_through: bool = false) -> int:
	return _tier_from(display_standing(npc_name, see_through))

## True if this brewer's shown standing is inflated (there's a tell to catch).
func has_tell(npc_name: String) -> bool:
	return DISPLAY_INFLATION.has(npc_name) and absf(float(DISPLAY_INFLATION[npc_name])) > 0.0

## Record a kept/broken deal. Reneging hurts more than honoring helps (a burned
## bridge is remembered). Clamped so it recovers but bad reps linger.
func note_deal(kept: bool) -> void:
	reliability = clampi(reliability + (1 if kept else -2), -6, 6)

## Whether a NON-friend will still cut a deal — a reneger has burned that goodwill.
func will_deal(npc_name: String) -> bool:
	if is_friend(npc_name):
		return true                 # friends give you the benefit of the doubt
	return reliability >= 0 and get_tier(npc_name) >= Tier.NEUTRAL


func is_friend(npc_name: String) -> bool:
	return get_tier(npc_name) >= Tier.FRIEND


func is_rival(npc_name: String) -> bool:
	return get_tier(npc_name) <= Tier.RIVAL


## The signed standing value (-100..+100). Alias of get_rapport for clarity.
func get_standing(npc_name: String) -> float:
	return get_rapport(npc_name)


## Public standing shift for the Phase 3 summit hooks (delta carries its sign).
func adjust_standing(npc_name: String, delta: float) -> void:
	_add_rapport(npc_name, delta)


static func tier_label(t: int) -> String:
	match t:
		Tier.NEMESIS: return "Nemesis"
		Tier.RIVAL:   return "Rival"
		Tier.COLD:    return "Cold"
		Tier.NEUTRAL: return "Neutral"
		Tier.WARM:    return "Warm"
		Tier.FRIEND:  return "Friend"
		Tier.CLOSE:   return "Close"
	return "—"


func _add_rapport(npc_name: String, amount: float, is_interaction: bool = true) -> void:
	# A sticky first impression resists being moved.
	if is_interaction and is_sticky(npc_name):
		amount *= STICKY_DAMPEN
	var old_tier := get_tier(npc_name)
	rapport[npc_name] = clampf(get_rapport(npc_name) + amount, -100.0, 100.0)
	if is_interaction:
		_last_touch[npc_name] = _today()
	rapport_changed.emit(npc_name, rapport[npc_name])
	var new_tier := get_tier(npc_name)
	if new_tier != old_tier:
		tier_changed.emit(npc_name, new_tier)


# ─── Rapport-building actions ────────────────────────────────────────────────

## Gift a packaged beer. Bonus if it's a family they love.
func gift_beer(npc_name: String, recipe: String, container: String, style_family: String = "") -> Dictionary:
	var pbi = get_node_or_null("/root/PackagedBeerInventory")
	if pbi == null or not pbi.has_method("remove"):
		return {"ok": false, "reason": "Nothing to gift."}
	if not pbi.remove(recipe, container, 1):
		return {"ok": false, "reason": "You don't have that beer packaged."}
	var gain := GAIN_GIFT_BEER
	var spec := NpcSpecialty.for_npc(npc_name)
	if style_family != "" and spec.teaches(style_family):
		gain += GAIN_GIFT_MATCH
	_add_rapport(npc_name, gain)
	return {"ok": true, "gain": gain}


## Visit their taproom and buy a round. Costs money + a little time.
func buy_beer(npc_name: String) -> Dictionary:
	var em = get_node_or_null("/root/EconomyManager")
	var cost := 24.0
	if em and em.has_method("spend_money") and not em.spend_money(cost):
		return {"ok": false, "reason": "Not enough money."}
	_advance_clock(1.0)
	_add_rapport(npc_name, GAIN_BUY_BEER)
	return {"ok": true, "gain": GAIN_BUY_BEER, "cost": cost}


## Amplify them on social — post or repost their beer. Costs a post's time.
func social_boost(npc_name: String) -> Dictionary:
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm and sm.has_method("make_post"):
		# A generic "shout out another brewer" post; borough is theirs if known.
		var npc = NpcDirectory.get_by_name(npc_name)
		var borough: String = npc.borough if npc and npc.borough != "" and npc.borough != "—" else ""
		sm.make_post("meme", borough, 0.6, 10)
	else:
		_advance_clock(0.25)
	_add_rapport(npc_name, GAIN_SOCIAL_BOOST)
	return {"ok": true, "gain": GAIN_SOCIAL_BOOST}


func note_collab(npc_name: String) -> void:
	_add_rapport(npc_name, GAIN_COLLAB)


# ─── Favors ──────────────────────────────────────────────────────────────────

func active_favor(npc_name: String) -> Dictionary:
	for f in favor_requests:
		if str((f as Dictionary).get("npc_name", "")) == npc_name:
			return f
	return {}


func all_favors() -> Array:
	return favor_requests


## Spawn a favor request. Called from the daily tick; also directly usable.
func _spawn_favor() -> void:
	var brewers: Array = NpcSpecialty.collab_brewers()
	if brewers.is_empty():
		return
	# Don't stack two requests on one brewer.
	var candidates := []
	for n in brewers:
		if active_favor(n).is_empty():
			candidates.append(n)
	if candidates.is_empty():
		return
	var npc_name: String = candidates[_rng.randi() % candidates.size()]
	var item: Dictionary = FAVOR_ITEMS[_rng.randi() % FAVOR_ITEMS.size()]
	var qty: float = float(item["qty"])
	var base_cost: float = qty * float(item["cost"])
	# Desperate: they'll pay a markup because they need it TODAY.
	var markup: float = _rng.randf_range(1.4, 2.2)
	var req := {
		"npc_name": npc_name,
		"item": item,
		"qty": qty,
		"due_day": _today() + FAVOR_WINDOW_DAYS,
		"base_cost": base_cost,
		"sell_price": round(base_cost * markup),
		"markup": markup,
		"reason": _favor_reason(item),
	}
	favor_requests.append(req)
	favor_requested.emit(req)


func _favor_reason(item: Dictionary) -> String:
	match str(item["var"]):
		"vanilla_oz":  return "mid-batch on a pastry stout and out of vanilla"
		"lactose_lbs": return "needs lactose for a milkshake IPA today"
		"gasket":      return "a gasket blew and the filter's down"
		"pilsner_malt_lbs": return "short on pils malt for a lager they're mashing in"
		"munich_lbs":  return "a few pounds shy on Munich for today's brew"
	return "run dry on %s and brewing today" % str(item["display"]).to_lower()


func _have_item(item: Dictionary, qty: float) -> bool:
	var inv = _inv_for(item)
	if inv == null:
		return false
	if str(item["inv"]) == "crafting":
		return inv.get_count(str(item["var"])) >= int(qty)
	var have = inv.get(str(item["var"]))
	return have != null and float(have) >= qty


func _take_item(item: Dictionary, qty: float) -> bool:
	var inv = _inv_for(item)
	if inv == null:
		return false
	if str(item["inv"]) == "crafting":
		return inv.remove(str(item["var"]), int(qty))
	var have = inv.get(str(item["var"]))
	if have == null or float(have) < qty:
		return false
	inv.set(str(item["var"]), float(have) - qty)
	return true


func _give_item(item: Dictionary, qty: float) -> void:
	var inv = _inv_for(item)
	if inv == null:
		return
	if str(item["inv"]) == "crafting":
		inv.add(str(item["var"]), int(qty))
	else:
		var have = inv.get(str(item["var"]))
		inv.set(str(item["var"]), (float(have) if have != null else 0.0) + qty)


func _inv_for(item: Dictionary):
	if str(item["inv"]) == "crafting":
		return get_node_or_null("/root/CraftingInventory")
	return get_node_or_null("/root/IngredientInventory")


## Resolve a favor. `how` = "give" | "trade" | "sell" | "decline".
## Returns { ok, gain, reason, trade_return }.
func resolve_favor(npc_name: String, how: String) -> Dictionary:
	var req := active_favor(npc_name)
	if req.is_empty():
		return {"ok": false, "reason": "No open request."}
	var item: Dictionary = req["item"]
	var qty: float = float(req["qty"])

	match how:
		"decline":
			_close_favor(npc_name)
			_add_rapport(npc_name, -LOSS_DECLINE)
			favor_resolved.emit(npc_name, "decline")
			return {"ok": true, "gain": -LOSS_DECLINE}
		"give":
			if not _have_item(item, qty):
				return {"ok": false, "reason": "You don't have %s to spare." % str(item["display"])}
			_take_item(item, qty)
			_close_favor(npc_name)
			_add_rapport(npc_name, GAIN_FAVOR_GIVE)
			favor_resolved.emit(npc_name, "give")
			return {"ok": true, "gain": GAIN_FAVOR_GIVE}
		"trade":
			if not _have_item(item, qty):
				return {"ok": false, "reason": "You don't have %s to trade." % str(item["display"])}
			_take_item(item, qty)
			var ret: Dictionary = _grant_trade_return()
			_close_favor(npc_name)
			_add_rapport(npc_name, GAIN_FAVOR_TRADE)
			favor_resolved.emit(npc_name, "trade")
			return {"ok": true, "gain": GAIN_FAVOR_TRADE, "trade_return": ret}
		"sell":
			if not _have_item(item, qty):
				return {"ok": false, "reason": "You don't have %s to sell." % str(item["display"])}
			_take_item(item, qty)
			var em = get_node_or_null("/root/EconomyManager")
			if em and em.has_method("add_money"):
				em.add_money(float(req["sell_price"]))
			_close_favor(npc_name)
			# Gouging a friend in a jam barely moves the needle — that's the point.
			_add_rapport(npc_name, GAIN_FAVOR_SELL)
			favor_resolved.emit(npc_name, "sell")
			return {"ok": true, "gain": GAIN_FAVOR_SELL, "earned": float(req["sell_price"])}
	return {"ok": false, "reason": "Unknown response."}


func _grant_trade_return() -> Dictionary:
	var ret: Dictionary = TRADE_RETURNS[_rng.randi() % TRADE_RETURNS.size()]
	if str(ret.get("kind", "")) == "ingredient":
		_give_item(ret, float(ret.get("qty", 0.0)))
	return ret


func _close_favor(npc_name: String) -> void:
	for i in favor_requests.size():
		if str((favor_requests[i] as Dictionary).get("npc_name", "")) == npc_name:
			favor_requests.remove_at(i)
			return


func _advance_clock(hours: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	if "minute_of_day" in tm:
		tm.minute_of_day = minf(tm.minute_of_day + hours * 60.0, 24.0 * 60.0 - 1.0)
	if "hour" in tm:
		tm.hour = clampi(tm.hour + int(hours), 0, 23)


# ─── Daily tick ──────────────────────────────────────────────────────────────

func tick_day() -> void:
	var today := _today()
	# Expire lapsed requests (a missed favor stings like a decline).
	var kept := []
	for f in favor_requests:
		var req: Dictionary = f
		if today > int(req["due_day"]):
			_add_rapport(str(req["npc_name"]), -LOSS_EXPIRE)
			favor_expired.emit(str(req["npc_name"]))
		else:
			kept.append(req)
	favor_requests = kept
	# Standing decays toward Neutral with neglect. Passing is_interaction=false so
	# decay itself doesn't reset the neglect clock. (keys() returns a copy, so
	# mutating values mid-loop is safe.)
	for npc in rapport.keys():
		if is_sticky(npc):
			continue   # first impressions don't fade while sticky
		var last := int(_last_touch.get(npc, 0))
		if last <= 0 or today - last < DECAY_AFTER_DAYS:
			continue
		var s: float = float(rapport[npc])
		if absf(s) <= DECAY_PER_DAY:
			if s != 0.0:
				_add_rapport(npc, -s, false)
		else:
			_add_rapport(npc, -signf(s) * DECAY_PER_DAY, false)
	# Maybe someone needs a hand today.
	if _rng.randf() < FAVOR_CHANCE_PER_DAY:
		_spawn_favor()


# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"rapport": rapport.duplicate(),
		"favor_requests": favor_requests.duplicate(true),
		"last_touch": _last_touch.duplicate(),
		"sticky_until": _sticky_until.duplicate(),
		"met": _met.duplicate(),
		"reliability": reliability,
	}


func load_save_data(data: Dictionary) -> void:
	rapport = (data.get("rapport", {}) as Dictionary).duplicate()
	favor_requests = (data.get("favor_requests", []) as Array).duplicate(true)
	_last_touch = (data.get("last_touch", {}) as Dictionary).duplicate()
	_sticky_until = (data.get("sticky_until", {}) as Dictionary).duplicate()
	_met = (data.get("met", {}) as Dictionary).duplicate()
	reliability = int(data.get("reliability", 0))
	for npc in SEED_STANDING:
		if not rapport.has(npc):
			rapport[npc] = float(SEED_STANDING[npc])
