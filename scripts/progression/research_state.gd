# research_state.gd — Autoload "ResearchState".
#
# Runs the Research tab: what's been studied, at what depth, what it cost, and
# what the player walked away believing.
#
# ── The three-way choice ─────────────────────────────────────────────────────
#                 time      money    ceiling   trap risk
#   Skim          ~2 hrs    free     70        full
#   Deep dive     ~7 hrs    free     80        catchable
#   Institute     full day  $$$      100       none
#
# Deep dive giving a HIGHER ceiling than a skim is the important number. If the
# careful option were purely defensive — "spend five more hours to avoid a
# penalty" — it would read as a tax and players would resent it. Instead
# cross-referencing genuinely teaches you more, so care is rewarded twice.
#
# Time is the real currency: five extra hours is most of a working day you
# could have spent brewing, and on a brew day or the day before a FEST you
# genuinely won't have it.
extends Node

signal topic_studied(topic_id: String, depth: int, score: int)
signal claim_contested(topic_id: String, misconception_id: String)
signal misconception_planted(topic_id: String, misconception_id: String)
signal first_trap_taught
## Fired when the player's own experience settles a piece of read advice —
## worked = true → verified, false → suspicious. Drives a toast + the reveal.
signal claim_tested(topic_id: String, worked: bool)

enum Depth { NONE, SKIM, DEEP, INSTITUTE }

const SKIM_HOURS: float  = 2.0
const DEEP_HOURS: float  = 7.0
const INSTITUTE_HOURS: float = 10.0

const SKIM_CEILING: float      = 70.0
const DEEP_CEILING: float      = 80.0
const INSTITUTE_CEILING: float = 100.0

## Knowledge granted = quiz score (0..1) × this.
const SKIM_GRANT: float      = 12.0
const DEEP_GRANT: float      = 18.0
const INSTITUTE_GRANT: float = 25.0

## Topic skill needed to adjudicate a contested claim unaided.
const ADJUDICATE_SKILL: float = 40.0

const INSTITUTE_BASE_COST: float = 850.0

# topic_id -> { depth, score, day, source_name }
var studied: Dictionary = {}
## topic_ids where a deep dive surfaced a contested claim the player has not
## yet resolved. Drives the ⚠ contested marker in the notebook.
var contested: Dictionary = {}   # topic_id -> misconception_id

var _taught_trap_rule: bool = false


func _learning():
	return get_node_or_null("/root/LearningSystem")


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0


# ─── Queries ─────────────────────────────────────────────────────────────────

func depth_of(topic_id: String) -> int:
	var e: Dictionary = studied.get(topic_id, {})
	return int(e.get("depth", Depth.NONE))


func score_of(topic_id: String) -> int:
	var e: Dictionary = studied.get(topic_id, {})
	return int(e.get("score", 0))


func source_of(topic_id: String) -> String:
	var e: Dictionary = studied.get(topic_id, {})
	return str(e.get("source_name", ""))


func is_contested(topic_id: String) -> bool:
	return contested.has(topic_id)


static func depth_label(d: int) -> String:
	match d:
		Depth.SKIM:      return "skimmed"
		Depth.DEEP:      return "researched"
		Depth.INSTITUTE: return "certified"
	return "unstudied"


func institute_cost(topic_id: String) -> float:
	var t = ResearchDatabase.get_topic(topic_id)
	if t == null:
		return INSTITUTE_BASE_COST
	# Process and family courses cost more than a single-ingredient module.
	match t.category:
		ResearchDatabase.Category.PROCESS: return INSTITUTE_BASE_COST * 1.6
		ResearchDatabase.Category.FAMILY:  return INSTITUTE_BASE_COST * 1.3
	return INSTITUTE_BASE_COST


func hours_for(depth: int) -> float:
	match depth:
		Depth.SKIM:      return SKIM_HOURS
		Depth.DEEP:      return DEEP_HOURS
		Depth.INSTITUTE: return INSTITUTE_HOURS
	return 0.0


# ─── The deep dive ───────────────────────────────────────────────────────────

## Cross-reference a free article. ALWAYS narrows the risk to a single claim —
## that alone is most of the value. Whether you can then call it depends on
## what you already know.
##
## Returns:
##   { contested: bool, misconception_id, claim_index,
##     can_adjudicate: bool, truth: String, reason: String }
func deep_dive(article) -> Dictionary:
	var out := {
		"contested": false, "misconception_id": "", "claim_index": -1,
		"can_adjudicate": false, "truth": "", "reason": "",
	}
	if article == null or not article.has_trap():
		out["reason"] = "You cross-reference three other sources. Everything here checks out."
		return out

	out["contested"]        = true
	out["misconception_id"] = article.misconception_id
	out["claim_index"]      = article.false_claim_index
	out["can_adjudicate"]   = can_adjudicate(article.topic_id)

	var m = MisconceptionDatabase.get_by_id(article.misconception_id)
	if m:
		out["truth"] = m.truth

	if out["can_adjudicate"]:
		out["reason"] = "…and the weight of evidence is against it. %s" % out["truth"]
	else:
		out["reason"] = "Sources disagree, and you don't know enough to say who's right."
	return out


## You can call a contested claim if you have real depth in the topic, or
## breadth through an adjacent one. Breadth pays off, not just depth.
func can_adjudicate(topic_id: String) -> bool:
	var t = ResearchDatabase.get_topic(topic_id)
	var ls = _learning()
	if t == null or ls == null:
		return false
	if ls.skill(t.skill) >= ADJUDICATE_SKILL:
		return true
	for adj in t.adjacent:
		if depth_of(str(adj)) >= Depth.DEEP:
			return true
	return false


# ─── Committing a study session ──────────────────────────────────────────────

## Called when the player finishes the quiz.
##
## `answers` maps ResearchArticle.Slot -> chosen option index.
## `defer_contested` is only meaningful after a deep dive that found a
## contested claim the player couldn't adjudicate: true means "set it aside",
## which guarantees no misconception at the cost of the claim's benefit.
##
## Returns { score, of, ceiling, gained, planted, deferred }.
func complete_study(article, depth: int, answers: Dictionary,
		defer_contested: bool = false) -> Dictionary:
	var ls = _learning()
	var topic = ResearchDatabase.get_topic(article.topic_id)
	if ls == null or topic == null:
		return {}

	# ── Score: the two STRAIGHT questions only. The trap never counts.
	var score := 0
	for slot in [ResearchArticle.Slot.SIMPLE, ResearchArticle.Slot.HARD]:
		var q = article.question(slot)
		if q and int(answers.get(slot, -1)) == q.correct_index:
			score += 1

	var ceiling := SKIM_CEILING
	var grant := SKIM_GRANT
	match depth:
		Depth.DEEP:      ceiling = DEEP_CEILING;      grant = DEEP_GRANT
		Depth.INSTITUTE: ceiling = INSTITUTE_CEILING; grant = INSTITUTE_GRANT

	# 0/2 teaches nothing — the time is spent either way.
	var gained := 0.0
	if score > 0:
		var frac: float = float(score) / 2.0
		_raise_to(topic.skill, ceiling)
		gained = grant * frac
		ls.grant(topic.skill, gained)

	# ── The trap, resolved silently.
	var planted := false
	var deferred := false
	var trap_q = article.question(ResearchArticle.Slot.TRAP)
	if article.has_trap() and trap_q != null:
		var chose: int = int(answers.get(ResearchArticle.Slot.TRAP, -1))
		var protected: bool = _is_protected(article.misconception_id)

		if defer_contested:
			ls.defer_claim(article.misconception_id)
			contested[article.topic_id] = article.misconception_id
			deferred = true
			claim_contested.emit(article.topic_id, article.misconception_id)
		elif protected:
			pass   # experience beats reading — you knew better
		elif chose == trap_q.trap_index:
			ls.add_misconception(article.misconception_id, LearningSystem.PLAYER,
				article.source_name)
			planted = true
			misconception_planted.emit(article.topic_id, article.misconception_id)
			# The FIRST trap teaches the RULE without naming the fact. That's
			# the difference between a system and a gotcha.
			if not _taught_trap_rule:
				_taught_trap_rule = true
				first_trap_taught.emit()
	elif depth == Depth.INSTITUTE:
		# A course corrects whatever you walked in believing about this topic.
		for m in ResearchDatabase.traps_for(article.topic_id):
			ls.clear_misconception(m.id)
			contested.erase(article.topic_id)

	studied[article.topic_id] = {
		"depth": maxi(depth_of(article.topic_id), depth),
		"score": maxi(score_of(article.topic_id), score),
		"day": _today(),
		"source_name": article.source_name,
	}
	topic_studied.emit(article.topic_id, depth, score)

	return {"score": score, "of": 2, "ceiling": ceiling,
		"gained": gained, "planted": planted, "deferred": deferred}


func _raise_to(skill_id: String, ceiling: float) -> void:
	var ls = _learning()
	if ls == null:
		return
	# LearningSystem exposes research (80) and mentor (100) tiers; a skim's 70
	# is handled by granting research and letting the grant cap do the rest.
	if ceiling >= INSTITUTE_CEILING:
		ls.raise_ceiling(skill_id, "mentor")
	else:
		ls.raise_ceiling(skill_id, "research")


## Practice inoculates you against bad information. If you've actually done the
## thing, you know the article is wrong and you dodge the trap automatically.
## Proxy for now: real skill in the topic means you've been doing the work.
func _is_protected(misconception_id: String) -> bool:
	var m = MisconceptionDatabase.get_by_id(misconception_id)
	var ls = _learning()
	if m == null or ls == null:
		return false
	for topic_id in m.topics:
		var t = ResearchDatabase.get_topic(str(topic_id))
		if t == null:
			continue
		if ls.skill(t.skill) >= 45.0:
			return true
	return false


# ─── Correction channels ─────────────────────────────────────────────────────

## A judge names the SYMPTOM, never the cause — a clue with a direction. Reads
## the `tell` field already written into every trap.
func judge_symptoms() -> Array:
	var ls = _learning()
	if ls == null:
		return []
	var out := []
	for key in ls.all_misconceptions():
		var m = MisconceptionDatabase.get_by_id(key)
		if m and m.tell != "":
			out.append({"misconception_id": key, "tell": m.tell})
	return out


## Plant doubt from any source (a judge's note, a contradictory result, an NPC
## or an employee who knows better). Flips HELD → DISPUTED and marks the topic
## contested in the notebook.
func raise_doubt(misconception_id: String) -> bool:
	var ls = _learning()
	if ls == null or not ls.dispute_misconception(misconception_id):
		return false
	var m = MisconceptionDatabase.get_by_id(misconception_id)
	if m:
		for topic_id in m.topics:
			if ResearchDatabase.get_topic(str(topic_id)) != null:
				contested[str(topic_id)] = misconception_id
				claim_contested.emit(str(topic_id), misconception_id)
	return true


## An employee who is better than you at something you're wrong about will
## say so. This is a concrete reason to hire people better than you and to
## train them past yourself — and it means a well-run brewery self-corrects.
func employee_pushback() -> Array:
	var ls = _learning()
	var roster = get_node_or_null("/root/StaffRoster")
	if ls == null or roster == null:
		return []
	var out := []
	for key in ls.all_misconceptions():
		var m = MisconceptionDatabase.get_by_id(key)
		if m == null:
			continue
		for topic_id in m.topics:
			var t = ResearchDatabase.get_topic(str(topic_id))
			if t == null:
				continue
			var mine: float = ls.skill(t.skill)
			for e in roster.all_employees():
				var emp: Employee = e
				if emp.skill_in(t.skill) > mine + 10.0:
					out.append({
						"misconception_id": key,
						"employee_id": emp.id,
						"line": "%s: \"%s\"" % [emp.employee_name, m.truth],
					})
					break
			if not out.is_empty() and out[out.size() - 1]["misconception_id"] == key:
				break
	return out


# ─── Practice verifies belief ────────────────────────────────────────────────
# The player reads something (unverified), tries it, and sees what happens.
# Works → verified. Fails → suspicious. This is how the truth surfaces through
# the player's OWN batches instead of being handed to them: good advice keeps
# working, bad advice keeps failing, and the notebook label follows.

## Record that the player put a studied topic to the test and saw a result.
## Updates the notebook label and, on a failure, disputes any misconception
## they were holding on that topic so they stop acting on it.
func record_experience(topic_id: String, worked: bool) -> void:
	var nb = get_node_or_null("/root/BrewersNotebook")
	var key := "research_" + topic_id
	if nb and nb.has_method("record_try_result"):
		nb.record_try_result(key, worked)

	var ls = _learning()
	if ls:
		for m in ResearchDatabase.traps_for(topic_id):
			if worked:
				# A technique that WORKED can't be the misconception's lie —
				# clear any doubt/belief so the entry reads clean.
				if ls.belief_state(m.id) != ls.Belief.NONE:
					ls.clear_misconception(m.id)
			else:
				# It failed. If they were acting on the false claim, stop them.
				if ls.has_misconception(m.id):
					ls.dispute_misconception(m.id)
				contested[topic_id] = m.id

	claim_tested.emit(topic_id, worked)


## Evaluate a completed batch against every studied-but-unverified topic whose
## outcome this batch can actually settle. Coarse on purpose: a claim is only
## judged when the batch carries a signal that bears on it (see PREDICATES),
## so we never verify something the batch says nothing about.
func verify_from_batch(batch: Dictionary) -> void:
	if batch.is_empty():
		return
	for topic_id in studied.keys():
		# Institute-certified topics are already true; don't re-litigate them.
		if depth_of(topic_id) == Depth.INSTITUTE:
			continue
		var verdict: Dictionary = _evaluate_batch_for_topic(topic_id, batch)
		if bool(verdict.get("applies", false)):
			record_experience(topic_id, bool(verdict.get("worked", false)))


## Per-topic batch predicates. Each reads the batch DEFENSIVELY — if the field
## it needs isn't present, it returns applies=false and nothing happens. That
## keeps the loop honest: a claim only gets tested by an outcome that genuinely
## bears on it, and predicates self-activate as the sim exposes more fields.
##   { applies: bool, worked: bool }
func _evaluate_batch_for_topic(topic_id: String, batch: Dictionary) -> Dictionary:
	var no := {"applies": false, "worked": false}
	# Which trap(s) attach here tells us what outcome to look for.
	for m in ResearchDatabase.traps_for(topic_id):
		match m.id:
			"thick_mash_always_better":
				# Studied "thicker is always better"? A stuck mash is the tell.
				if batch.has("had_stuck_mash"):
					return {"applies": true, "worked": not bool(batch["had_stuck_mash"])}
			"longer_whirlpool_rest":
				# DMS from over-resting is the tell (whirlpool time claims).
				if batch.has("dms_level"):
					return {"applies": true, "worked": float(batch["dms_level"]) < 0.25}
			"crash_at_terminal":
				if batch.has("diacetyl_at_transfer"):
					return {"applies": true,
						"worked": float(batch["diacetyl_at_transfer"]) < 0.2}
	# Fallback: an execution-quality topic can be judged by how the brew day
	# actually went, when the batch reports it.
	if batch.has("true_to_brand") and _is_execution_topic(topic_id):
		return {"applies": true, "worked": float(batch["true_to_brand"]) >= 65.0}
	return no


func _is_execution_topic(topic_id: String) -> bool:
	return topic_id in ["process_mashing", "process_lautering", "process_boil",
		"process_whirlpool", "process_knockout", "process_hop_utilization"]


## The reveal. Turns a punishment into a story — and names the source, which
## retroactively justifies the provenance system and teaches wariness.
func correction_report(misconception_id: String) -> Dictionary:
	var ls = _learning()
	var m = MisconceptionDatabase.get_by_id(misconception_id)
	if ls == null or m == null:
		return {}
	return {
		"title": "You were wrong about this.",
		"claim": m.claim,
		"truth": m.truth,
		"days_held": ls.belief_age_days(misconception_id),
		"source": ls.belief_source(misconception_id),
		"consequence": m.consequence,
	}


# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"studied": studied.duplicate(true),
		"contested": contested.duplicate(),
		"taught_trap_rule": _taught_trap_rule,
	}


func load_save_data(data: Dictionary) -> void:
	studied          = (data.get("studied", {}) as Dictionary).duplicate(true)
	contested        = (data.get("contested", {}) as Dictionary).duplicate()
	_taught_trap_rule = bool(data.get("taught_trap_rule", false))
