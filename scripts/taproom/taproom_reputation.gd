# taproom_reputation.gd — Autoload singleton ("TaproomReputation").
#
# Records what happens in the taproom each day (serves, walkouts) and turns it
# into END-OF-DAY FEEDBACK across several channels:
#   • Worker tips  — staff overhear customers and relay gossip. Needs a BARTENDER;
#                    higher skill = more tips and more specific detail.
#   • Reviews      — a general positive/negative take on the taproom.
#   • Beer reviews — beer-geek customer types (Enthusiast/Collector/Flipper/Whale)
#                    post critical online/app ratings of the actual beer.
#   • Complaints   — only fire on a BIG problem: stale beer on tap, or a messy
#                    taproom (dirty glasses piling up).
#
# generate_day_feedback() returns an Array of { text, tone } for the day report,
# then clears the day. tone ∈ "good" / "bad" / "neutral" / "complaint".
extends Node

## Every line below comes in several wordings (customer_lines.gd) so the report
## doesn't read the same each day.
const CustLines := preload("res://scripts/taproom/customer_lines.gd")

## Recorded serve events this day. Each: see record_serve().
var _serves: Array = []
var _walkouts: int = 0
var _walkout_styles: Array = []

# ─── Recording (called during the taproom day) ───────────────────────────────

func record_serve(e: Dictionary) -> void:
	_serves.append(e)

func record_walkout(wanted_style: String = "") -> void:
	_walkouts += 1
	if wanted_style != "":
		_walkout_styles.append(wanted_style)

## MESSY TAPROOM: used glasses left out on the bar/tables past their grace time
## (FloorInventory.GLASS_GRACE_SEC). Glasses waiting in the SINK don't count — they're
## behind the bar, washed whenever the player gets to them.
var _messy_turnaways: int = 0     # guests who couldn't find a clean seat while glasses sat neglected
var _peak_neglected: int = 0      # most over-grace glasses out at once today

## A guest walked in, found no clean seat, and left — only counts against you once
## the glasses blocking them are past grace.
## HEAVY GEAR IN THE WALKWAY: a guest whose route from the door passed a forklift,
## fermenter, CIP cart… (CustomerBase._check_walkway). label → count today.
var _walkway: Dictionary = {}
## MOST REQUESTED: the style each guest REALLY wanted (CustomerBase._wish_style),
## even when they settled for something on tap — the day report lists the top ones.
var _requests: Dictionary = {}
func record_request(style: String) -> void:
	if style != "":
		_requests[style] = int(_requests.get(style, 0)) + 1

## "📋 Most requested today: Gose ×5 (not on tap) · Pilsner ×3 · …" or "".
func _requests_line(top: int = 4) -> String:
	if _requests.is_empty():
		return ""
	var keys: Array = _requests.keys()
	keys.sort_custom(func(a, b): return int(_requests[a]) > int(_requests[b]))
	var on_tap: Array = CustomerBase.on_tap_styles(get_tree())
	var parts: Array = []
	var missing := 0
	for i in range(mini(top, keys.size())):
		var s: String = str(keys[i])
		var t: String = "%s ×%d" % [CustomerBase.style_label(s), int(_requests[s])]
		if CustomerBase.tap_match(s, on_tap) == "":
			t += " (not on tap)"
			missing += 1
		parts.append(t)
	var line := "📋 Most requested today: " + " · ".join(PackedStringArray(parts))
	if missing > 0:
		line += "  — brew what the area wants!"
	return line

func record_walkway_obstacle(label: String) -> void:
	_walkway[label] = int(_walkway.get(label, 0)) + 1

func _walkway_total() -> int:
	var t := 0
	for k in _walkway:
		t += int(_walkway[k])
	return t

func _walkway_worst() -> String:
	var best := "heavy equipment"
	var n := 0
	for k in _walkway:
		if int(_walkway[k]) > n:
			n = int(_walkway[k]); best = str(k)
	return best

func record_no_clean_seat() -> void:
	_messy_turnaways += 1

func note_neglected(n: int) -> void:
	_peak_neglected = maxi(_peak_neglected, n)

func reset_day() -> void:
	_serves.clear()
	_walkouts = 0
	_walkout_styles.clear()
	_messy_turnaways = 0
	_peak_neglected = 0
	_walkway.clear()
	_requests.clear()

# ─── End-of-day generation ───────────────────────────────────────────────────

func generate_day_feedback() -> Array:
	# Nothing happened in the taproom today → no feedback section at all.
	if _serves.is_empty() and _walkouts == 0 and _messy_turnaways == 0 and _requests.is_empty():
		reset_day()
		return []
	var out: Array = []
	var dirty: int = _dirty_glasses()

	# Complaints first (most urgent). Big triggers only.
	out.append_array(_complaints(dirty))
	# Beer-geek online reviews.
	out.append_array(_beer_reviews())
	# A general taproom review.
	out.append_array(_taproom_reviews(dirty))
	# What the area actually wants: every guest's real wish, most requested first.
	var req := _requests_line()
	if req != "":
		out.append({"tone": "neutral", "text": req})
	# Worker-overheard tips (needs a bartender; scales with skill).
	out.append_array(_worker_tips())

	reset_day()
	return out

# ─── Complaints (big problems only) ──────────────────────────────────────────

func _complaints(dirty: int) -> Array:
	var out: Array = []
	# Stale beer on tap — old kegs.
	var worst_keg := 0.0
	for e in _serves:
		worst_keg = maxf(worst_keg, float(e.get("keg_days", 0.0)))
	if worst_keg >= 45.0:
		out.append({"tone": "complaint",
			"text": "📨 FORMAL COMPLAINT: \"%s\"" % CustLines.pick("formal_stale")})
	# Heavy gear parked in the guests' walkway (forklift, tanks, CIP cart…).
	if _walkway_total() >= 4:
		out.append({"tone": "complaint",
			"text": "📨 FORMAL COMPLAINT: \"%s\"" % CustLines.pick("formal_walkway", _walkway_worst())})
	# Messy taproom — guests kept getting turned away by uncleared glasses.
	if _messy_turnaways >= 4 or dirty >= 8:
		out.append({"tone": "complaint",
			"text": "📨 FORMAL COMPLAINT: \"%s\"" % CustLines.pick("formal_messy")})
	# A truly awful serve (style way off + low satisfaction).
	for e in _serves:
		if float(e.get("sat", 100.0)) <= 20.0 and bool(e.get("style_mismatch", false)):
			out.append({"tone": "complaint",
				"text": "📨 FORMAL COMPLAINT: \"%s\"" % CustLines.pick("formal_mismatch", [
					_pretty(str(e.get("wanted", "a beer"))), _pretty(str(e.get("served", "something else")))])})
			break
	return out

# ─── Beer-geek online/app reviews ────────────────────────────────────────────

func _beer_reviews() -> Array:
	var out: Array = []
	for e in _serves:
		if not bool(e.get("reviewer", false)):
			continue
		var sat: float = float(e.get("sat", 60.0))
		var stars: float = clampf(sat / 20.0, 0.5, 5.0)   # 0–100 → 0.5–5.0
		var note := _beer_note(e)
		var tone := "good" if sat >= 70.0 else ("bad" if sat < 45.0 else "neutral")
		out.append({"tone": tone,
			"text": "🍺 BeerApp — %s rated your %s %.1f★: \"%s\"" % [
				str(e.get("type_name", "Enthusiast")), _pretty(str(e.get("served", "beer"))), stars, note]})
		if out.size() >= 3:
			break   # don't flood the report
	return out

func _beer_note(e: Dictionary) -> String:
	# Mention the most salient flaw, else a compliment.
	if float(e.get("keg_days", 0.0)) >= 30.0:
		return CustLines.pick("note_tired")
	if bool(e.get("undercarb", false)):
		return CustLines.pick("note_undercarb")
	if str(e.get("pour", "")) == "flat":
		return CustLines.pick("note_nohead")
	if str(e.get("pour", "")) == "foamy":
		return CustLines.pick("note_foamy")
	if float(e.get("glass", 1.0)) <= 0.0:
		return CustLines.pick("note_glass")
	if bool(e.get("style_mismatch", false)):
		return CustLines.pick("note_mismatch")
	if float(e.get("sat", 60.0)) >= 80.0:
		return CustLines.pick("note_great")
	return CustLines.pick("note_ok")

# ─── General taproom review ──────────────────────────────────────────────────

func _taproom_reviews(dirty: int) -> Array:
	if _serves.is_empty() and _walkouts == 0 and _messy_turnaways == 0:
		return []
	var out: Array = []
	if _walkway_total() >= 1:
		out.append({"tone": "bad",
			"text": "⭐ Review: \"%s\"" % CustLines.pick("rev_walkway", _walkway_worst())})
	if _messy_turnaways >= 1:
		out.append({"tone": "bad",
			"text": "⭐ Review: \"%s%s\"" % [CustLines.pick("rev_messy"),
				"" if _messy_turnaways < 2 else CustLines.pick("rev_messy_walked", _messy_turnaways)]})
		if _serves.is_empty():
			return out
	var avg := _avg_sat()
	var issue := _top_issue(dirty)
	if issue == "messy" and _messy_turnaways >= 1:
		issue = ""     # already said loud and clear in its own review above
		if avg >= 78.0:
			avg = 77.0  # …so the general review can't call it a spotless "great taproom"
	if avg >= 78.0 and issue == "":
		out.append({"tone": "good",
			"text": "⭐ Review: \"%s\"" % CustLines.pick("rev_great")})
	elif avg >= 55.0:
		var t: String = "⭐ Review: \"" + CustLines.pick("rev_decent")
		if issue != "":
			t += " %s" % _issue_phrase(issue)
		t += "\""
		out.append({"tone": "neutral", "text": t})
	else:
		out.append({"tone": "bad",
			"text": "⭐ Review: \"%s\"" % CustLines.pick("rev_bad", _issue_phrase(issue if issue != "" else "service"))})
	if _walkouts >= 2:
		out.append({"tone": "bad",
			"text": "⭐ Review: \"%s\"" % CustLines.pick("rev_walkouts", _walkouts)})
	return out

# ─── Worker overhearing (needs a bartender; better = more info) ───────────────

func _worker_tips() -> Array:
	var skill := _bartender_skill()
	if skill <= 0:
		return [{"tone": "neutral",
			"text": "👂 (Hire a bartender to overhear what customers are saying.)"}]
	if _serves.is_empty():
		return []
	var max_tips: int = clampi(1 + int(skill / 2.5), 1, 5)   # skill 1→1 … 10→5
	var specific := skill >= 5                                # better staff = specific
	var pool := _tip_pool(specific)
	var out: Array = []
	for tip in pool:
		out.append(tip)
		if out.size() >= max_tips:
			break
	return out

## Build candidate overheard tips from the day's events, most useful first.
func _tip_pool(specific: bool) -> Array:
	var tips: Array = []
	var wrong_glass := 0
	var foamy := 0
	var flat := 0
	var undercarb := 0
	var warm := 0
	var mismatch := 0
	var loved := 0
	var cool_glass := 0
	for e in _serves:
		if float(e.get("glass", 1.0)) <= 0.0: wrong_glass += 1
		elif float(e.get("glass", 0.0)) >= 1.0 and float(e.get("sat", 0.0)) >= 75.0: cool_glass += 1
		var p := str(e.get("pour", ""))
		if p == "foamy": foamy += 1
		elif p == "flat": flat += 1
		if bool(e.get("undercarb", false)): undercarb += 1
		if float(e.get("keg_days", 0.0)) >= 21.0 or float(e.get("pour_age", 0.0)) >= 180.0: warm += 1
		if bool(e.get("style_mismatch", false)): mismatch += 1
		if float(e.get("sat", 0.0)) >= 85.0: loved += 1
	# Negatives (most actionable first)
	# Each tip: vague wording from a new bartender, specific advice from a good one
	# (key + "_sp"), in a fresh wording each time.
	var sp := "_sp" if specific else ""
	for t in [["tip_undercarb", undercarb, "bad"], ["tip_warm", warm, "bad"],
			["tip_foamy", foamy, "bad"], ["tip_flat", flat, "bad"],
			["tip_glass", wrong_glass, "bad"], ["tip_mismatch", mismatch, "bad"],
			["tip_loved", loved, "good"]]:   # negatives (most actionable first), then positives
		if int(t[1]) > 0:
			tips.append({"tone": t[2], "text": "👂 Overheard: \"%s\"" % CustLines.pick(str(t[0]) + sp)})
	if cool_glass > 0:
		tips.append({"tone": "good", "text": "👂 Overheard: \"%s\"" % CustLines.pick("tip_cool_glass")})
	return tips

# ─── Numeric end-of-day scores (feed BreweryReputation + the report) ──────────
# These read the day's serve log and MUST be called before reset_day() /
# generate_day_feedback() (which clears it). end_day_hud handles that ordering.

## Holistic average customer satisfaction today (0–100), or -1.0 if no serves.
## Already includes beer quality + style match + pour + glass + freshness (it's
## the ServeScore result recorded per pint).
func avg_satisfaction() -> float:
	if _serves.is_empty():
		return -1.0
	return _avg_sat()

## Environmental Taproom Rating (0–100), per the design's factor breakdown. Built
## from what the serve log tracks; seating/line-placement aren't modeled yet, so
## they contribute a neutral baseline.
func compute_daily_rating() -> float:
	if _serves.is_empty():
		return 50.0
	var n := float(_serves.size())
	# A. Pour quality (0–20)
	var pour_sum := 0.0
	for e in _serves:
		match str(e.get("pour", "perfect")):
			"perfect": pour_sum += 20.0
			"flat":    pour_sum += 0.0
			_:         pour_sum += 8.0   # foamy / over / under
	var pour_pts := pour_sum / n
	# B. Glassware (0–10): glass match 0..1 → 0..10 (wrong glass ≤0 → 0)
	var glass_sum := 0.0
	for e in _serves:
		glass_sum += clampf(float(e.get("glass", 0.5)), 0.0, 1.0) * 10.0
	var glass_pts := glass_sum / n
	# C. Wait time (0–20): driven by walkouts vs. served
	var walk_ratio := float(_walkouts) / float(maxi(_serves.size() + _walkouts, 1))
	var wait_pts := lerpf(20.0, 0.0, clampf(walk_ratio * 3.0, 0.0, 1.0))
	# D. Seating (0–10): not modeled yet → neutral
	# D. Seating / walkway (0–10): guests who had to squeeze past heavy gear
	var seat_pts := clampf(7.0 - 1.5 * float(_walkway_total()), 0.0, 10.0)
	# E. Cleanliness (0–10): glasses left out past grace + guests turned away by them
	var mess: float = float(_messy_turnaways) + float(_peak_neglected) * 0.5
	var clean_pts := clampf(lerpf(10.0, 0.0, mess / 6.0), 0.0, 10.0)
	# … and a turned-away guest is a lost visit, like a walkout
	walk_ratio = float(_walkouts + _messy_turnaways) / float(maxi(_serves.size() + _walkouts + _messy_turnaways, 1))
	wait_pts = lerpf(20.0, 0.0, clampf(walk_ratio * 3.0, 0.0, 1.0))
	# F. Line placement (0–10): not modeled yet → neutral
	var line_pts := 7.0
	# G. Pre-pour freshness (0–10): pour age + keg age, whichever is worse
	var fresh_sum := 0.0
	for e in _serves:
		var stale := maxf(
			clampf(float(e.get("pour_age", 0.0)) / 300.0, 0.0, 1.0),
			clampf(float(e.get("keg_days", 0.0)) / 45.0, 0.0, 1.0))
		fresh_sum += lerpf(10.0, 0.0, stale)
	var fresh_pts := fresh_sum / n
	# H. Staff skill (0–10): best bartender skill 0..10
	var staff_pts := clampf(float(_bartender_skill()), 0.0, 10.0)
	# I. Cave-stone / copper decor beauty (folded in, capped so service still leads)
	var beauty_pts := clampf(CaveTaproomDecor.taproom_beauty_score() * 0.15, 0.0, 8.0)

	return clampf(pour_pts + glass_pts + wait_pts + seat_pts + clean_pts + line_pts + fresh_pts + staff_pts + beauty_pts, 0.0, 100.0)

## Average satisfaction per beer FAMILY served today → { family: avg_sat }.
func compute_family_scores() -> Dictionary:
	var sums: Dictionary = {}
	var counts: Dictionary = {}
	for e in _serves:
		var fam := StyleSimilarity.family_of(str(e.get("served", "")))
		if fam == "other":
			continue
		sums[fam] = float(sums.get(fam, 0.0)) + float(e.get("sat", 0.0))
		counts[fam] = int(counts.get(fam, 0)) + 1
	var out: Dictionary = {}
	for fam in sums:
		out[fam] = sums[fam] / float(counts[fam])
	return out

## Per-serve recap: [{ style, beer_quality, sat, stars }], capped so the report
## stays compact (keeps the most recent rows).
func daily_serve_summary(max_rows: int = 12) -> Array:
	var out: Array = []
	for e in _serves:
		out.append({
			"style":        str(e.get("served", "")),
			"beer_quality": float(e.get("beer_quality", 0.0)),
			"sat":          float(e.get("sat", 0.0)),
			"stars":        stars_for(float(e.get("sat", 0.0))),
		})
	if out.size() > max_rows:
		out = out.slice(out.size() - max_rows)
	return out

## Satisfaction (0–100) → star rating 0.5–5.0 (half-star granularity).
static func stars_for(sat: float) -> float:
	return clampf(round(sat / 10.0) / 2.0, 0.5, 5.0)

## Social-media chatter derived from reputation. `rep_report` is the dict returned
## by BreweryReputation.apply_day(); `today_scores` is compute_family_scores().
## Returns up to 2 feedback entries ({text, tone}) for the report.
func social_posts(rep_report: Dictionary, today_scores: Dictionary) -> Array:
	var out: Array = []
	var known: String = str(rep_report.get("known_for", ""))
	if known != "":
		var fams: Dictionary = rep_report.get("families", {})
		var ks: float = float(fams.get(known, {}).get("score", 0.0))
		if ks >= 70.0:
			out.append({"tone": "good", "text": "🐦 @CityHopHead: \"If you haven't been, this is THE spot for %s right now. 🔥\"" % BreweryReputation.family_display(known).to_lower()})
	# A standout or a stumble from today's serving.
	var best_fam := ""; var best := -1.0
	var worst_fam := ""; var worst := 101.0
	for f in today_scores:
		var s: float = float(today_scores[f])
		if s > best: best = s; best_fam = f
		if s < worst: worst = s; worst_fam = f
	if best_fam != "" and best >= 85.0 and out.size() < 2:
		out.append({"tone": "good", "text": "📱 Untapd buzz: your %s is getting rave check-ins today." % BreweryReputation.family_display(best_fam).to_lower()})
	elif worst_fam != "" and worst <= 40.0 and out.size() < 2:
		out.append({"tone": "bad", "text": "📱 Untapd buzz: a few rough reviews of your %s made the rounds." % BreweryReputation.family_display(worst_fam).to_lower()})
	return out

# ─── Helpers ─────────────────────────────────────────────────────────────────

func _avg_sat() -> float:
	if _serves.is_empty():
		return 0.0
	var s := 0.0
	for e in _serves:
		s += float(e.get("sat", 0.0))
	return s / float(_serves.size())

## The single biggest problem of the day, or "" if none stands out.
func _top_issue(dirty: int) -> String:
	var counts := {"warm": 0, "foam": 0, "flat": 0, "undercarb": 0, "glass": 0, "style": 0}
	for e in _serves:
		if float(e.get("keg_days", 0.0)) >= 21.0 or float(e.get("pour_age", 0.0)) >= 180.0: counts["warm"] += 1
		var p := str(e.get("pour", ""))
		if p == "foamy": counts["foam"] += 1
		elif p == "flat": counts["flat"] += 1
		if bool(e.get("undercarb", false)): counts["undercarb"] += 1
		if float(e.get("glass", 1.0)) <= 0.0: counts["glass"] += 1
		if bool(e.get("style_mismatch", false)): counts["style"] += 1
	if dirty >= 8:
		return "messy"
	if _messy_turnaways >= 1 or _peak_neglected >= 4:
		return "messy"
	if _walkouts >= 2:
		return "wait"
	var best := ""
	var best_n := 0
	for k in counts:
		if counts[k] > best_n:
			best_n = counts[k]; best = k
	return best if best_n > 0 else ""

func _issue_phrase(issue: String) -> String:
	if issue in ["warm", "foam", "flat", "undercarb", "glass", "style", "messy", "wait"]:
		return CustLines.pick("issue_" + issue)
	return CustLines.pick("issue_service")

## Messiness = used glasses still OUT on the bar/tables past their grace time.
## (Glasses in the sink are tidied away and wait to be washed — they don't count.)
func _dirty_glasses() -> int:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi and fi.has_method("neglected_glass_count"):
		return int(fi.neglected_glass_count())
	return 0

## Highest BARTENDER draft-service skill on staff, or 0 if there's no bartender.
## Migrated off the deprecated `skill_level` shim onto the real skill store.
func _bartender_skill() -> int:
	var mgr = _employee_manager()
	if mgr == null or not mgr.has_method("get_by_role"):
		return 0
	var best := 0
	for emp in mgr.get_by_role(Employee.Role.BARTENDER):
		if emp and emp.has_method("skill_in"):
			best = maxi(best, int(emp.skill_in("draft_service")))
	return best

func _employee_manager() -> Node:
	# Staff moved from a scene-local EmployeeManager to the StaffRoster autoload.
	return get_node_or_null("/root/StaffRoster")

func _pretty(style: String) -> String:
	return style.replace("_", " ").capitalize()
