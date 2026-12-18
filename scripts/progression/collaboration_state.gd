# collaboration_state.gd — Autoload "CollaborationState".
#
# Brewing WITH another brewer. Generalises the day-1 Ron collab into a
# repeatable mechanic: befriend a brewer, brew a beer in a family they're known
# for, and walk away with their knowledge, a co-branded beer, and access to
# things you didn't have.
#
# ── Gate ─────────────────────────────────────────────────────────────────────
# Rapport ≥ Friend with that brewer (see BrewerRelations). Ron starts you there.
#
# ── Two modes (cost-differentiated agreements) ───────────────────────────────
# THEY_COME — they brew on YOUR system; you supply the ingredients; it ferments
#             in your tanks. Low friction, costs supplies + part of a day.
# YOU_GO    — you spend a full game-day at their place. Your taproom needs
#             covering that day (this is one of the reasons to hire people).
#             In return you can brew a family you're not even set up for, and
#             the knowledge lands harder.
#
# ── Payoff (through the LearningSystem, so the ceiling rule holds) ────────────
# • Skill XP in the family's skills, plus a ceiling raise up to the BREWER's own
#   mastery in that family — you cannot out-learn your teacher.
# • The collab STYLE is learned (LearnedStyles).
# • A signature-family collab with a master UNLOCKS that family's mentor-only
#   capability (wild fermentation, palate, etc.). A dabbler can't teach it.
# • A co-branded beer that carries BOTH breweries' reputation.
# • Access to a strain/ingredient you didn't have.
extends Node

signal collab_proposed(collab: Dictionary)
signal collab_completed(collab: Dictionary)

enum Mode { THEY_COME, YOU_GO }

## THEY_COME: you buy the ingredients. Rough supply bill for one collab batch.
const SUPPLY_COST: float = 320.0
## THEY_COME eats part of a day; YOU_GO eats the whole thing.
const THEY_COME_HOURS: float = 4.0

## Completed collabs — the co-branded beers, kept for reputation + history.
var collab_beers: Array = []
## npc_name -> true once a collab has given you access to their strain.
var strain_access: Dictionary = {}
## Pending proposal awaiting the player to run it (or a scene, later).
var pending: Dictionary = {}


func _relations():
	return get_node_or_null("/root/BrewerRelations")


func _learning():
	return get_node_or_null("/root/LearningSystem")


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 1


# ─── Availability ────────────────────────────────────────────────────────────

## Brewers you're close enough with to collaborate.
func available_partners() -> Array:
	var rel = _relations()
	var out := []
	for npc_name in NpcSpecialty.collab_brewers():
		if rel and rel.is_friend(npc_name):
			out.append(npc_name)
	return out


func can_collab(npc_name: String) -> bool:
	var rel = _relations()
	return rel != null and rel.is_friend(npc_name) \
		and not NpcSpecialty.for_npc(npc_name).families.is_empty()


## The families this brewer will collaborate in (what they're known for).
func families_with(npc_name: String) -> Array:
	return NpcSpecialty.for_npc(npc_name).families.duplicate()


## Real styles in a family the collab could brew. Resolves display names via
## FlagshipTracker (StyleSimilarity.family_of is keyed by NORMALISED style keys,
## not display names, so it can't be used here directly).
func styles_in_family(family: String) -> Array:
	var out := []
	var ft = get_node_or_null("/root/FlagshipTracker")
	for s in BeerStyleDatabase.all_styles():
		if _family_of(ft, s.style_name) == family:
			out.append(s.style_name)
	return out


func _family_of(ft, style_name: String) -> String:
	if ft and ft.has_method("family_of_style"):
		return ft.family_of_style(style_name)
	return ""


func mode_label(mode: int) -> String:
	return "They brew at yours" if mode == Mode.THEY_COME else "You brew at theirs"


# ─── Proposing ───────────────────────────────────────────────────────────────

## Draft a collab. Doesn't commit it — returns a preview the UI shows before
## the player agrees (cost, what they'll learn, the ceiling they'll hit).
func preview(npc_name: String, mode: int, family: String, style: String) -> Dictionary:
	if not can_collab(npc_name):
		return {"ok": false, "reason": "You're not close enough with %s yet." % npc_name}
	var spec := NpcSpecialty.for_npc(npc_name)
	if not spec.teaches(family):
		return {"ok": false, "reason": "%s doesn't brew %s." %
			[npc_name, NpcSpecialty.family_display(family)]}

	var ceil: float = spec.ceiling_for(family)
	var ls = _learning()
	var skills := NpcSpecialty.skills_for_family(family)
	var learn_lines := []
	for sk in skills:
		var cur: float = ls.skill(sk) if ls else 0.0
		var will_unlock: bool = ceil >= 100.0 and ls and not ls.is_unlocked(sk)
		learn_lines.append({
			"skill": sk,
			"display": LearningSystemDisplay(sk),
			"current": cur,
			"ceiling": ceil,
			"unlocks": will_unlock,
		})

	var cost := SUPPLY_COST if mode == Mode.THEY_COME else 0.0
	return {
		"ok": true,
		"npc_name": npc_name, "mode": mode, "family": family, "style": style,
		"ceiling": ceil,
		"supply_cost": cost,
		"hours": THEY_COME_HOURS if mode == Mode.THEY_COME else 0.0,
		"full_day": mode == Mode.YOU_GO,
		"learn": learn_lines,
		"unlocks_capability": ceil >= 100.0,
	}


func LearningSystemDisplay(skill_id: String) -> String:
	var ls = _learning()
	return ls.display_name(skill_id) if ls else skill_id


## Commit and RUN the collab (abstracted brew). Applies every payoff. Returns
## the completed collab record, or { ok:false, reason }.
func run_collab(npc_name: String, mode: int, family: String, style: String) -> Dictionary:
	var pv := preview(npc_name, mode, family, style)
	if not bool(pv.get("ok", false)):
		return pv

	# ── Cost ────────────────────────────────────────────────────────────────
	if mode == Mode.THEY_COME:
		var em = get_node_or_null("/root/EconomyManager")
		if em and em.has_method("spend_money") and not em.spend_money(SUPPLY_COST):
			return {"ok": false, "reason": "Can't cover the ingredient bill ($%d)." % int(SUPPLY_COST)}
		_advance_clock(THEY_COME_HOURS)
	else:
		# YOU_GO: gone the whole day. Warn if the taproom has nobody to run it.
		_advance_clock(10.0)

	# ── Learning payoff ─────────────────────────────────────────────────────
	var ls = _learning()
	var ceil: float = float(pv["ceiling"])
	var unlocked := []
	if ls:
		for sk in NpcSpecialty.skills_for_family(family):
			# Raise the ceiling to what this brewer can actually teach.
			var src := "mentor" if ceil >= 100.0 else "research"
			# A dabbler (ceiling 80) never unlocks a mentor-only capability —
			# only a master in their signature family does.
			var info: Dictionary = ls.SKILLS.get(sk, {})
			var is_capability: bool = bool(info.get("mentor_only", false))
			if is_capability and ceil < 100.0:
				continue
			var was_locked: bool = not ls.is_unlocked(sk)
			ls.raise_ceiling(sk, src)
			if is_capability and was_locked:
				unlocked.append(sk)
			# A collab teaches a real chunk — weighted to their specialty.
			ls.grant(sk, 14.0)

	# ── Learn the style ─────────────────────────────────────────────────────
	var learned = get_node_or_null("/root/LearnedStyles")
	if learned and learned.has_method("learn"):
		learned.learn(style)

	# ── Co-branded beer + reputation ────────────────────────────────────────
	var record := _make_collab_beer(npc_name, style, family, mode)
	collab_beers.append(record)
	var brep = get_node_or_null("/root/BreweryReputation")
	if brep and brep.has_method("boost_family"):
		brep.boost_family(family, 6.0)

	# ── Access ──────────────────────────────────────────────────────────────
	strain_access[npc_name] = true

	# ── Rapport ─────────────────────────────────────────────────────────────
	var rel = _relations()
	if rel and rel.has_method("note_collab"):
		rel.note_collab(npc_name)

	record["unlocked_capabilities"] = unlocked
	collab_completed.emit(record)
	return {"ok": true, "record": record, "unlocked": unlocked}


func _make_collab_beer(npc_name: String, style: String, family: String, mode: int) -> Dictionary:
	var gm = get_node_or_null("/root/GameManager")
	var mine: String = gm.brewery_name if gm and "brewery_name" in gm else "Liquid Bliss"
	var npc = NpcDirectory.get_by_name(npc_name)
	var theirs: String = npc.npc_name if npc else npc_name
	return {
		"brand": "%s × %s" % [mine, theirs],
		"partner": npc_name,
		"style": style,
		"family": family,
		"mode": mode,
		"day": _today(),
	}


func _advance_clock(hours: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	if "minute_of_day" in tm:
		tm.minute_of_day = minf(tm.minute_of_day + hours * 60.0, 24.0 * 60.0 - 1.0)
	if "hour" in tm:
		tm.hour = clampi(tm.hour + int(hours), 0, 23)


## Does the player have taproom coverage for a full day away? Used to warn on
## YOU_GO. Coverage = at least one bartender on staff (delegation will make this
## bite mechanically; for now it's the warning).
func has_taproom_cover() -> bool:
	var roster = get_node_or_null("/root/StaffRoster")
	if roster == null or not roster.has_method("get_by_role"):
		return false
	return not roster.get_by_role(Employee.Role.BARTENDER).is_empty()


func has_strain_access(npc_name: String) -> bool:
	return bool(strain_access.get(npc_name, false))


# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"collab_beers": collab_beers.duplicate(true),
		"strain_access": strain_access.duplicate(),
	}


func load_save_data(data: Dictionary) -> void:
	collab_beers = (data.get("collab_beers", []) as Array).duplicate(true)
	strain_access = (data.get("strain_access", {}) as Dictionary).duplicate()
