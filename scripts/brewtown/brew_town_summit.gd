# brew_town_summit.gd — the TOWN SELECTION SUMMIT model (Brew Town USA, Phase 3).
#
# Created per competition. Given the year's 10 styles, it gathers each local
# brewer's candidate beer per slot, runs the council vote, lets the PLAYER
# influence it (vote, expose a flaw, cut a deal), and produces the town's 10
# national entries + the standing fallout. Pure model — no UI. The summit UI
# (Phase 3b) drives this; national scoring consumes `resolve()`'s winners.
#
# See the brew-town-usa-summit / -brewers design memos for the politics.
class_name BrewTownSummit
extends RefCounted

const PLAYER_ID := "You"
# Standing-delta constants live on the BrewerRelations script; preload for the consts.
const BR := preload("res://scripts/progression/brewer_relations.gd")

# BrewTownUSA 8-family index (IPA,Pale,Lager,Wheat,Dark,Belg,Sour,Spec) -> the
# brewer 6-family taxonomy used by NpcSpecialty.
const FAM8_TO_BREWER := ["hoppy", "hoppy", "crisp", "crisp", "dark", "farmhouse", "sour", "dark"]
# Off-style tells a weaker AI beer might carry (something to expose at the table).
const FLAW_POOL := ["too pale in color", "under-bittered", "too sweet / heavy", "too thin-bodied / dry", "too boozy for the style"]
# Which brewer-families can credibly enter a slot of a given family (adjacency).
const FAM_NEIGHBORS := {
	"hoppy": ["hoppy"], "crisp": ["crisp"],
	"dark": ["dark", "strong"], "strong": ["strong", "dark"],
	"farmhouse": ["farmhouse", "sour"], "sour": ["sour", "farmhouse"],
}
# Per-brewer craft skill (0-1 multiplier on their family ceiling). This makes the
# "best brewer in town" for each style KNOWABLE and scoutable rather than random —
# the player studies the field, then must out-brew the local favorite for a slot.
const DEFAULT_SKILL := 0.85
const SKILL := {
	"Taproom Ron": 0.90, "Taproom Liz": 0.85, "Farmer Otis": 0.92, "Brad": 0.82,
	"Hipster Warwick": 0.94, "Hipster Thuban": 0.80, "Leslie": 0.88,
	"Gus 'Keller' Marlow": 0.96, "Wren": 0.95, "Dashiell 'Dash' Okonkwo": 0.90,
}

var year: int = 0
var styles: Array = []
var slots: Array = []                 # [{ style, fam8, fam6, candidates:[cand], player_vote, winner }]
var council: Array = []               # AI brewer names (the local roster)
var brad_motivated: bool = false      # Brad works the room when his styles are drawn
var _bt = null                        # BrewTownUSA instance (for catalog family lookup)
var _rng := RandomNumberGenerator.new()
var _standing_changes: Dictionary = {}   # brewer -> pending delta, committed in resolve()
var _bluff_caught: bool = false           # once caught bluffing, the room doubts your callouts
var _promises: Dictionary = {}            # brewer -> style you owe them a reciprocal vote in
var deals_honored: Array = []
var deals_reneged: Array = []
var reneged: bool = false                 # you broke at least one deal this summit
var _rel = null                          # cached BrewerRelations autoload (may be null in tests)
var _rel_checked: bool = false

# cand := { id, brewer, is_player, quality(0-100), taste, diagnostics:[], exposed:bool }


## Configure the summit. `player_beers` maps style -> { to_style, taste,
## diagnostics(Array), name(String) } for any slot the player is entering.
func setup(bt, p_year: int, p_styles: Array, player_beers: Dictionary = {}, seed: int = 0) -> void:
	_bt = bt
	if bt != null and bt.has_method("ensure_built"):
		bt.ensure_built()
	year = p_year
	styles = p_styles
	if seed != 0:
		_rng.seed = seed
	else:
		_rng.randomize()
	council = NpcSpecialty.collab_brewers()
	_check_brad(player_beers)
	slots.clear()
	for st in styles:
		slots.append(_build_slot(st, player_beers.get(st, {})))
	_plant_accusations()


## Rival brewers may publicly smear a strong competitor to knock it down — sometimes
## a real flaw, sometimes a pure bluff. A player who doesn't know the style can't tell
## which, and may be fooled into voting against a perfectly good beer.
func _plant_accusations() -> void:
	for slot in slots:
		if _rng.randf() > 0.34:
			continue
		var rivals: Array = []
		for c in slot["candidates"]:
			if not c["is_player"] and str(c["brewer"]) != "(town filler)":
				rivals.append(c)
		if rivals.size() < 2:
			continue
		var accuser: Dictionary = rivals[_rng.randi() % rivals.size()]
		var target: Dictionary = {}
		for c in slot["candidates"]:
			if str(c["brewer"]) == str(accuser["brewer"]) or str(c["brewer"]) == "(town filler)":
				continue
			if target.is_empty() or float(c["quality"]) > float(target["quality"]):
				target = c
		if not target.is_empty():
			target["accusation"] = {"by": str(accuser["brewer"]), "true": not (target["diagnostics"] as Array).is_empty()}


func _check_brad(player_beers: Dictionary) -> void:
	# Brad flips from flaky to hard-dealer when 2+ of the slate is his wheelhouse.
	var wheelhouse := 0
	for st in styles:
		var f6 := _fam6(st)
		if f6 == "farmhouse" or f6 == "sour":
			wheelhouse += 1
	brad_motivated = wheelhouse >= 2


func _fam8(style: String) -> int:
	if _bt != null and _bt.catalog.has(style):
		return int(_bt.catalog[style]["fam"])
	return 7   # SPEC fallback

func _fam6(style: String) -> String:
	return FAM8_TO_BREWER[_fam8(style)]


func _build_slot(style: String, player_beer: Dictionary) -> Dictionary:
	var f6 := _fam6(style)
	var cands: Array = []
	# Local brewers whose specialty can credibly enter this slot.
	for brewer in council:
		var strength := _brewer_strength(brewer, f6)
		if strength <= 0.0:
			continue
		# Stable skill-based quality + a small brew-day wobble (scoutable).
		var quality: float = clampf(strength + _rng.randf_range(-4.0, 4.0), 0.0, 100.0)
		var diags: Array = []
		if quality < 74.0:   # a weaker entry drifts off-style — exposable at the table
			diags = [FLAW_POOL[_rng.randi() % FLAW_POOL.size()]]
		cands.append({"id": brewer, "brewer": brewer, "is_player": false,
			"quality": quality, "taste": quality, "diagnostics": diags, "exposed": false})
	# The player's entry, if any.
	if not player_beer.is_empty():
		cands.append({"id": PLAYER_ID, "brewer": PLAYER_ID, "is_player": true,
			"quality": float(player_beer.get("to_style", 50.0)),
			"taste": float(player_beer.get("taste", 50.0)),
			"diagnostics": (player_beer.get("diagnostics", []) as Array).duplicate(),
			"exposed": false})
	# Never leave a slot empty — the town fields a weak filler.
	if cands.is_empty():
		cands.append({"id": "(town filler)", "brewer": "(town filler)", "is_player": false,
			"quality": _rng.randf_range(30.0, 45.0), "taste": 45.0, "diagnostics": [], "exposed": false})
	return {"style": style, "fam8": _fam8(style), "fam6": f6,
		"candidates": cands, "player_vote": "", "winner": ""}


func _best_ceiling(spec, slot_f6: String) -> float:
	var best := 0.0
	for bf in spec.families:
		var neighbors: Array = FAM_NEIGHBORS.get(bf, [bf])
		if slot_f6 in neighbors:
			best = maxf(best, spec.ceiling_for(bf))
	return best

## A brewer's typical (knowable) strength in a slot family = ceiling * craft skill.
func _brewer_strength(brewer: String, slot_f6: String) -> float:
	var ceiling := _best_ceiling(NpcSpecialty.for_npc(brewer), slot_f6)
	if ceiling <= 0.0:
		return 0.0
	return ceiling * float(SKILL.get(brewer, DEFAULT_SKILL))


# ── Scouting: face off against the local field ───────────────────────────────

## The local field for a style, best-first (player excluded). The player must
## out-brew local_favorite() to earn the slot on merit.
func local_field(style: String) -> Array:
	var slot := _slot(style)
	var out: Array = []
	if slot.is_empty():
		return out
	for c in slot["candidates"]:
		if not c["is_player"] and c["brewer"] != "(town filler)":
			out.append({"brewer": c["brewer"], "quality": c["quality"],
				"flawed": not (c["diagnostics"] as Array).is_empty()})
	out.sort_custom(func(a, b): return a["quality"] > b["quality"])
	return out

## The town's best local brewer for a style this year — the bar the player must clear.
func local_favorite(style: String) -> Dictionary:
	var field := local_field(style)
	return field[0] if not field.is_empty() else {}

## Build player_beers from the BrewLog's completed batches for these styles
## (best-to-style pick per slot). Body defaults to 0.5 (BrewLog doesn't store it yet).
func gather_player_beers_from_brewlog(p_styles: Array) -> Dictionary:
	var records: Array = []
	var log = _autoload("BrewLog")
	if log != null and log.has_method("get_completed"):
		for b in log.get_completed():
			if float(b.get("beer_quality", 0.0)) <= 0.0:
				continue
			records.append({
				"name": b.get("beer_name", "Your beer"),
				"abv": float(b.get("target_abv", 0.0)),
				"ibu": float(b.get("ibus", 0.0)),
				"srm": float(b.get("srm", 0.0)),
				"quality": float(b.get("beer_quality", 0.0)),
				"style_match": float(b.get("true_to_style", 0.0)),
			})
	return BrewTownTasting.best_player_entries(records, p_styles)


# ── Player influence levers ──────────────────────────────────────────────────

## Cast (or clear) the player's vote for a slot.
func player_vote(style: String, candidate_id: String) -> void:
	var slot := _slot(style)
	if not slot.is_empty():
		slot["player_vote"] = candidate_id

## Call out a rival's beer. If it has a REAL flaw, the callout lands and sinks its
## support. If it doesn't (a bluff — deliberate, or because your unreliable palate
## imagined a flaw), a brewer who KNOWS that style may debunk you, and it backfires
## on your credibility. Returns { ok, outcome:"exposed"|"bluff_stuck"|"debunked",
## brewer, by }.
func call_out(style: String, candidate_id: String) -> Dictionary:
	var slot := _slot(style)
	if slot.is_empty():
		return {"ok": false}
	for c in slot["candidates"]:
		if c["id"] != candidate_id:
			continue
		if c["is_player"] or bool(c["exposed"]):
			return {"ok": false}
		var real: bool = not (c["diagnostics"] as Array).is_empty()
		if real:
			c["exposed"] = true
			_pending(c["brewer"], -BR.LOSS_EXPOSE)
			return {"ok": true, "outcome": "exposed", "brewer": c["brewer"]}
		# A bluff. A brewer expert in this style will usually (skill-based) catch it.
		var checker := _fact_checker(style, str(c["brewer"]))
		var caught: bool = checker != "" and _rng.randf() < float(SKILL.get(checker, DEFAULT_SKILL))
		if caught:
			_bluff_caught = true
			_pending(c["brewer"], -8.0)   # they resent the smear attempt
			_pending(checker, -5.0)        # the expert who caught you thinks less of you
			return {"ok": true, "outcome": "debunked", "brewer": c["brewer"], "by": checker}
		c["exposed"] = true                # nobody caught it — the bluff sticks
		_pending(c["brewer"], -6.0)
		return {"ok": true, "outcome": "bluff_stuck", "brewer": c["brewer"]}
	return {"ok": false}

## A council brewer (not the accused) whose SIGNATURE family is this slot's family —
## expert enough to catch a false flaw and call the bluff.
func _fact_checker(style: String, exclude: String) -> String:
	var f6 := _fam6(style)
	for b in council:
		if b == exclude:
			continue
		var spec = NpcSpecialty.for_npc(b)
		if spec.signature != "" and f6 in FAM_NEIGHBORS.get(spec.signature, [spec.signature]):
			return b
	return ""

func _expose_penalty() -> float:
	return 12.0 if _bluff_caught else 25.0

## Strike a deal: `brewer` will vote for `candidate_id` in this slot.
## Strike a deal: `brewer` votes for `candidate_id` here. In return you PROMISE to
## back that brewer in their best other slot — break it and you renege (see resolve).
## Returns { ok, brewer, promise_style }.
func make_deal(brewer: String, style: String, candidate_id: String) -> Dictionary:
	var slot := _slot(style)
	if slot.is_empty():
		return {"ok": false}
	if not slot.has("deals"):
		slot["deals"] = {}
	slot["deals"][brewer] = candidate_id
	var promise_style := _best_slot_for(brewer, style)
	if promise_style != "":
		_promises[brewer] = promise_style
	return {"ok": true, "brewer": brewer, "promise_style": promise_style}

## The slot (other than `exclude`) where `brewer` fields their strongest candidate.
func _best_slot_for(brewer: String, exclude: String) -> String:
	var best := ""
	var bestq := -1.0
	for slot in slots:
		if str(slot["style"]) == exclude:
			continue
		for c in slot["candidates"]:
			if str(c["brewer"]) == brewer and float(c["quality"]) > bestq:
				bestq = float(c["quality"]); best = str(slot["style"])
	return best

## Honor/renege on reciprocal promises based on how the player actually voted.
func _settle_deals() -> void:
	for brewer in _promises:
		var y: String = str(_promises[brewer])
		var slot := _slot(y)
		var kept: bool = not slot.is_empty() and str(slot.get("player_vote", "")) == brewer
		if kept:
			_pending(brewer, BR.GAIN_HONOR_DEAL)
			deals_honored.append(brewer)
		else:
			_pending(brewer, -BR.LOSS_RENEGE)   # you stiffed them — standing craters
			deals_reneged.append(brewer)
			reneged = true


# ── Resolution ───────────────────────────────────────────────────────────────

## Run every slot's vote, pick winners, apply the standing fallout, and return
## the town's national slate: { winners: {style->{brewer, quality, is_player}},
## slate_strength: float, standing_changes: {brewer->delta} }.
func resolve() -> Dictionary:
	_settle_deals()   # honor/renege reciprocal promises before the fallout tallies
	var winners: Dictionary = {}
	var strength_sum := 0.0
	for slot in slots:
		var win := _resolve_slot(slot)
		slot["winner"] = win["id"]
		winners[slot["style"]] = {"brewer": win["brewer"], "quality": win["quality"], "is_player": win["is_player"]}
		strength_sum += float(win["quality"])
		_apply_slot_fallout(slot, win)
	var strength: float = strength_sum / float(max(1, slots.size()))
	return {
		"winners": winners, "slate_strength": strength,
		"standing_changes": _standing_changes.duplicate(),
		"deals_honored": deals_honored.duplicate(), "deals_reneged": deals_reneged.duplicate(),
	}


func _resolve_slot(slot: Dictionary) -> Dictionary:
	var cands: Array = slot["candidates"]
	var deals: Dictionary = slot.get("deals", {})
	var tally: Dictionary = {}
	for c in cands:
		tally[c["id"]] = 0
	# Council votes.
	for voter in council:
		var choice_id := ""
		if deals.has(voter) and tally.has(deals[voter]):
			choice_id = str(deals[voter])
		else:
			choice_id = _ai_choice(voter, cands, slot)
		if choice_id != "":
			tally[choice_id] += 1
	# Player's vote.
	if slot["player_vote"] != "" and tally.has(slot["player_vote"]):
		tally[slot["player_vote"]] += 1
	# Brad lobbies an extra supporter when he's motivated and in this slot.
	if brad_motivated and tally.has("Brad"):
		tally["Brad"] += 1
	# Winner = most votes, ties to higher quality.
	var best: Dictionary = cands[0]
	var best_votes := -1
	for c in cands:
		var v: int = tally[c["id"]]
		if v > best_votes or (v == best_votes and c["quality"] > best["quality"]):
			best_votes = v
			best = c
	slot["tally"] = tally
	return best


func _ai_choice(voter: String, cands: Array, slot: Dictionary) -> String:
	var best_id := ""
	var best_score := -1e9
	for c in cands:
		var q: float = c["quality"] + _rng.randfn(0.0, 8.0)
		if c["brewer"] == voter:
			q += 18.0                      # brewers push their own beer
		if c["exposed"]:
			q -= _expose_penalty()         # a called-out flaw sinks perception (weaker if you've been caught bluffing)
		if c["is_player"]:
			var rel = _relations()
			if rel != null:
				q += clampf(rel.get_standing(voter) / 5.0, -20.0, 20.0)
		if q > best_score:
			best_score = q
			best_id = c["id"]
	return best_id


func _apply_slot_fallout(slot: Dictionary, win: Dictionary) -> void:
	var cands: Array = slot["candidates"]
	if win["is_player"]:
		# Beating the field stings the closest local runner-up.
		var runner := _runner_up(slot, cands)
		if runner != "":
			_pending(runner, -BR.LOSS_BEAT_SLOT)
		# Leslie's volatility: taking a lager slot she contested is her trigger.
		if slot["fam8"] == 2 and _has_candidate(cands, "Leslie"):
			_pending("Leslie", -50.0)
	else:
		# Backing the winner (voting for their beer) earns goodwill.
		if slot["player_vote"] == win["id"] and not win["is_player"]:
			_pending(str(win["brewer"]), BR.GAIN_BACK_BEER)


func _runner_up(slot: Dictionary, cands: Array) -> String:
	var tally: Dictionary = slot.get("tally", {})
	var best := ""
	var best_v := -1
	for c in cands:
		if c["is_player"] or c["brewer"] == "(town filler)":
			continue
		var v: int = tally.get(c["id"], 0)
		if v > best_v:
			best_v = v
			best = c["brewer"]
	return best


func _has_candidate(cands: Array, brewer: String) -> bool:
	for c in cands:
		if c["brewer"] == brewer:
			return true
	return false


# ── Helpers ──────────────────────────────────────────────────────────────────

func _slot(style: String) -> Dictionary:
	for s in slots:
		if s["style"] == style:
			return s
	return {}

func _pending(brewer: String, delta: float) -> void:
	_standing_changes[brewer] = float(_standing_changes.get(brewer, 0.0)) + delta

## Commit the standing fallout to BrewerRelations. The controller calls this when
## the summit is finalized (kept out of resolve() so the model stays side-effect
## free and unit-testable).
func apply_standing() -> void:
	var rel = _relations()
	if rel == null:
		return
	for brewer in _standing_changes:
		rel.adjust_standing(brewer, float(_standing_changes[brewer]))
	if rel.has_method("note_deal"):
		for _b in deals_honored:
			rel.note_deal(true)
		for _b in deals_reneged:
			rel.note_deal(false)

func _relations():
	# Autoloads are children of the tree root; use a RELATIVE name (absolute
	# "/root/..." paths throw when queried from a non-node context). Cached.
	if not _rel_checked:
		_rel_checked = true
		_rel = _autoload("BrewerRelations")
	return _rel

## Fetch an autoload by name from a non-node context (relative to the tree root).
func _autoload(n: String):
	var loop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null(n)
	return null
