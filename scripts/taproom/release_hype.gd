# release_hype.gd — how much people look forward to your next bottle release.
#
# One lasting number, 0–100 (TaproomEventsState.release_hype, saved). A good release
# raises it, a bad one lowers it, and between releases it drifts back to START. It sets
# how many people turn up next time. Every change is a [points, reason] pair, so the
# recap can show the player exactly why. Pure functions: no nodes, no saving.
extends RefCounted
class_name ReleaseHype

const START := 25.0               # an ordinary crowd (×1.0)
const DAILY_DRIFT := 0.5
const NO_SHOW := -15              # booked one, never opened the table
const WORST := -20               # one bad day never loses more than this
const CAN_GAIN := 0.65            # cans are harder to hype
const SOCIAL_BONUS := 0.3         # most that social media hype can add to the crowd
const FULL_CROWD := 12.0          # fewer buyers than this and good news travels less

## Crowd multiplier: 0 → ×0.75, 25 → ×1.0, 100 → ×1.75. `social` = average borough hype.
static func crowd_mult(hype: float, social: float = 0.0) -> float:
	return 0.75 + clampf(hype, 0.0, 100.0) / 100.0 + SOCIAL_BONUS * clampf(social, 0.0, 100.0) / 100.0

static func word(hype: float) -> String:
	if hype < 15.0: return "Nobody's talking about your releases"
	if hype < 35.0: return "A few regulars are curious"
	if hype < 60.0: return "Word's getting around"
	if hype < 80.0: return "People are marking their calendars"
	return "The whole town's talking"

static func drift(hype: float) -> float:
	return move_toward(hype, START, DAILY_DRIFT)

## What people will say about a finished release. `st` is the bottle_release record.
static func judge(st: Dictionary) -> Array:
	var out: Array = []
	var buyers := int(st.get("buyers", 0))
	var missed := int(st.get("missed", 0))
	var gave_up := int(st.get("gave_up", 0))
	var dear := int(st.get("too_dear", 0))
	var came := buyers + missed + gave_up + dear
	var reach: float = minf(1.0, buyers / FULL_CROWD) * (CAN_GAIN if bool(st.get("cans", false)) else 1.0)
	if buyers > 0:
		_good(out, 10.0 * buyers / came * reach, "%d of %d people got their beer" % [buyers, came])
		if bool(st.get("sold_out", false)):
			_good(out, 6.0 * reach, "Sold out")
		var liked := int(st.get("liked", 0))
		if liked > 0:
			_good(out, 4.0 * liked / buyers * reach, "The line was fun to stand in")
		if average_wait(st) <= 60.0 and int(st.get("gave_up", 0)) == 0:
			_good(out, 2.0 * reach, "The line moved quickly")
		var q := float(st.get("quality", 60.0))
		if q >= 75.0:
			_good(out, 4.0 * reach, "The beer was worth it")
		elif q < 45.0:
			out.append([-6, "The beer let people down"])
	if missed > 0:
		out.append([-mini(15, ceili(missed * 1.5)), "%d waited and got nothing" % missed])
	if gave_up > 0:
		out.append([-mini(12, gave_up), "%d gave up waiting" % gave_up])
	if dear > 0:
		out.append([-mini(5, ceili(dear * 0.5)), "%d thought it cost too much" % dear])
	if bool(st.get("wrong_style", false)):
		out.append([-8, "It wasn't the beer you promised"])
	if total(out) < WORST:
		out.append([WORST - total(out), "Your regulars stuck by you"])
	return out

static func _good(out: Array, pts: float, why: String) -> void:
	if roundi(pts) > 0:
		out.append([roundi(pts), why])

static func total(reasons: Array) -> int:
	var n := 0
	for r in reasons:
		n += int(r[0])
	return n

static func average_wait(st: Dictionary) -> float:
	return float(st.get("wait_sum", 0.0)) / maxf(1.0, float(st.get("buyers", 0)))

const PERK_NAMES := {"station": "the serving station", "tour": "the staff tour", "brewhouse": "walking past the brewhouse"}

## The bit of the line that cheered up the most buyers: [name, how many], or [] if none.
static func best_part(st: Dictionary) -> Array:
	var best := ""
	var most := 0
	for k in PERK_NAMES:                  # strongest first, so it wins a tie
		if int(st.get("liked_" + k, 0)) > most:
			most = int(st["liked_" + k])
			best = k
	return [PERK_NAMES[best], most] if best != "" else []

## One thing to try next time: whatever cost the most.
static func tip(st: Dictionary) -> String:
	var missed := int(st.get("missed", 0))
	var gave_up := int(st.get("gave_up", 0))
	if bool(st.get("wrong_style", false)):
		return "Sell the style you announced, or fewer people will trust the next one."
	if missed > 0 and missed >= gave_up:
		return "Put the \"line ends here\" sign up sooner, so nobody waits for nothing." if bool(st.get("sold_out", false)) \
				else "People were still in line when you stopped. Leave more time to serve everyone."
	if gave_up > 0:
		return "Give people more to enjoy in line: a serving station, a tour, or a route past the brewhouse." if best_part(st).is_empty() \
				else "The line was too slow for some. Never let the table run empty, and let the line pass more things to see."
	if int(st.get("too_dear", 0)) > 2:
		return "Try a slightly lower price."
	if int(st.get("sold", 0)) > 0 and not bool(st.get("sold_out", false)):
		return "You had beer left over. A smaller batch sells out, and people love a sell-out."
	return "Lovely release. Do it again!"

static func clock(secs: float) -> String:
	return "%d:%02d" % [int(secs) / 60, int(secs) % 60]
