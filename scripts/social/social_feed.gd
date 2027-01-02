extends Node
## SocialFeed (autoload) — the living social feed behind the Marketing tab.
## (Platform name TBD — user 12-17: "we will have a name for the social media platform later".)
##
##  • 100 NAMED accounts (fans, locals, tourists, nitpickers, snobs, whales, collectors,
##    industry workers, job seekers): real people with a personality, home borough and
##    a warmth (0-100) toward YOUR brewery. They post, comment, can be followed and messaged.
##  • A faceless CROWD: random-name check-ins made from what really happened in the
##    taproom tonight ("forklift in the way", "had to wait", "got an old poured beer").
##    Their pages are private — you can't open them.
##  • Every rival brewery posts on its own cadence (hype 5-7/wk … farm/sour 1-2/wk) and
##    shows what it's BREWING NEXT.
##  • Nitpickers (kept nitpicky, never mean) call out real data — ABV/IBU/SRM out of the
##    style's range, the wrong glass, a stale keg, a broken promise. Right ~70%, wrong ~30%.
##    You answer catty / mid / polite (or ignore) — each costs ~2 minutes.
##  • Likes + comments on rivals build BrewerRelations rapport (daily cap); catty ones
##    build rivalries. Warmth ≥ 60 → named visits → 3 good visits → a REGULAR. Happy
##    visitors TAG a snob/whale, who comes by and posts a verdict with big reach.
##  • Breweries see who you follow: unfollow one and it stings, and follow every brewery
##    but ONE and that one notices, posts about it and cools on you (_follow_gossip).
##  • Messages only with named accounts; a worker at another brewery can be POACHED
##    (lands on your Hiring "on file" list), a job seeker can be offered an interview.
## Runs nightly from end_day_hud.gd (capture_taproom() before the review rollup resets,
## then process_day()).

signal feed_changed

const L := preload("res://scripts/social/social_lines.gd")
const Cattiness := preload("res://scripts/social/cattiness.gd")

const FEED_CAP := 180
const REPLY_MINUTES := 2.0
const RAPPORT_DAILY_CAP := 4.0     # "reply guy" cap per brewer per day
const WARMTH_DAILY_CAP := 10.0     # per person per day from likes/comments
const UNFOLLOW_STING := 2.0        # rapport lost when a brewery sees you unfollowed it
const SNUB_STING := 6.0            # …when it's the only brewery in town you don't follow
const SNUB_WEEKLY := 2.0           # …and again each week it stays that way
const VISIT_WARMTH := 60.0
const REGULAR_VISITS := 3
const FAMILIES := ["hoppy", "crisp", "dark", "strong", "farmhouse", "sour"]
const BOROUGH_FAM := {"maple_meadows": "farmhouse", "the_heights": "hoppy", "clonewood": "crisp",
	"vista_point": "strong", "crystal_oasis": "sour"}

## Who's on the feed (100). kind → count.
const PEOPLE_PLAN := [["fan", 30], ["local", 18], ["tourist", 12], ["troll", 12], ["snob", 5],
	["whale", 5], ["collector", 8], ["industry", 7], ["seeker", 3]]
const KIND_LABEL := {"fan": "Fan", "local": "Local", "tourist": "Beer tourist", "troll": "Nitpicker",
	"snob": "Beer snob", "whale": "Whale", "collector": "Collector", "industry": "Industry", "seeker": "Looking for work"}
const ACTIVITY := {"fan": 0.16, "local": 0.14, "tourist": 0.2, "troll": 0.1, "snob": 0.15, "whale": 0.12,
	"collector": 0.1, "industry": 0.12, "seeker": 0.08}
const WARM_START := {"fan": [20, 40], "local": [25, 45], "tourist": [12, 30], "troll": [5, 20], "snob": [10, 25],
	"whale": [15, 30], "collector": [15, 30], "industry": [18, 38], "seeker": [20, 35]}

## Rival brewery posting type → posts per week.
const PER_WEEK := {"hype": 6.0, "neighborhood": 3.5, "production": 2.5, "farm": 1.5}
const BREW_DAYS := {"hype": 14, "neighborhood": 18, "production": 21, "farm": 40}
const OFF_SPEC := {"hype": 0.25, "neighborhood": 0.15, "production": 0.06, "farm": 0.15}
const BREWERY_TYPE := {
	"neon_bee": "hype", "small_batch_big_talk": "hype", "lonely_cloud": "hype", "multiple_of_sins": "hype",
	"velvet_rope": "hype",
	"moon_lit_path": "farm", "dangerous_irresponsible": "farm", "odd_chirping": "farm", "quiet_hours": "farm",
	"single_cell_sharks": "farm", "barn_again": "farm",
	"mostly_water": "production", "local_twist": "production", "somebody_elses": "production",
}
const TYPE_LABEL := {"hype": "Hype brewery", "neighborhood": "Neighborhood brewery",
	"production": "Production brewery", "farm": "Farm / sour brewery"}
const RIVAL_BACKDROPS := ["mountain", "river", "sunset"]

const ROLE_TRACKS := {"brewer": ["brewing"], "cellar_tech": ["cellar"], "packaging_op": ["packaging"],
	"bartender": ["front"], "maintenance": ["trades"], "cellar_lead": ["cellar"], "head_brewer": ["brewing", "cellar"]}
const ROLE_NAME := {"brewer": "Brewer", "cellar_tech": "Cellar Tech", "packaging_op": "Packaging Operator",
	"bartender": "Bartender", "maintenance": "Maintenance", "cellar_lead": "Cellar Lead", "head_brewer": "Head Brewer"}

const BEER_ADJ := ["Hazy", "Golden", "Velvet", "Midnight", "Electric", "Lazy", "Copper", "Wild", "Quiet",
	"Bright", "Foggy", "Rusty", "Lucky", "Silver", "Sunday", "Static", "Honey", "Broken", "Northern", "Tiny"]
const BEER_NOUN := ["Hour", "Lantern", "Orbit", "Porch", "Fox", "Signal", "Harbor", "Meadow", "Engine", "Ghost",
	"Ladder", "Comet", "Garden", "Rocket", "Anchor", "Tide", "Bridge", "Thistle", "Parade", "Postcard"]

var seed: int = 0
var people: Array = []        # [{id, name, handle, kind, bio, borough, fav, fav_brewery, activity, warmth,
                              #   followed, follows_you, visits, good_visits, regular, last_visit,
                              #   works_at, role, poached, dm_cool}]
var breweries: Dictionary = {}   # id → {next: beer, taps: [beer], next_posted: bool, followed: bool,
                              #   knew: they've seen you follow them, snub: nights as the only one left out}
var feed: Array = []          # newest LAST
var bird_voices: Dictionary = {}   # person id → how many times they've posted "gone birding" (the feed itself gets trimmed)
var bird_talk: Dictionary = {}   # brewer → {day, told, blab_day?, spot?}: who asked you about "gone birding" (BirdingTalk)
var threads: Dictionary = {}  # person id → [{from, text, day}]
var pending_visits: Array = []   # [{pid, day, tag_from, tries}]
var seq: int = 0
var catty_count: int = 0          # persistent cattiness meter (catty comments + replies)
var _mirrored_hids: Dictionary = {}
var _caps: Dictionary = {}
var _caps_day: int = -1
var _tonight: Dictionary = {}    # capture_taproom() snapshot
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	call_deferred("_hook_posted")


func _hook_posted() -> void:
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm and sm.has_signal("posted") and not sm.posted.is_connected(_on_you_posted):
		sm.posted.connect(_on_you_posted)


# ═════════════════════════════════════════════════════════════════════════════
#  Setup
# ═════════════════════════════════════════════════════════════════════════════

## Builds the cast + brewery pipelines once (new game or an older save), then backfills
## a few days so the feed is never empty on first open.
func ensure_ready() -> void:
	if not people.is_empty():
		return
	if seed == 0:
		seed = randi() % 900000 + 1000
	_gen_people()
	_gen_breweries()
	var today := _today()
	for back in range(4, 0, -1):
		_sim_breweries(today - back)
		_sim_people(today - back, false)
	for p: Dictionary in feed:
		_comment_round(p, true)
	feed_changed.emit()


func _gen_people() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var used := {}
	var all_b: Array = NpcBreweryCatalog.all()
	var boroughs: Array = ["maple_meadows", "the_heights", "clonewood", "vista_point", "crystal_oasis"]
	var n := 0
	for plan in PEOPLE_PLAN:
		var kind: String = plan[0]
		for i in int(plan[1]):
			var nm := ""
			for _t in 40:
				nm = "%s %s" % [L.FIRST[r.randi() % L.FIRST.size()], L.LAST[r.randi() % L.LAST.size()]]
				if not used.has(nm):
					break
			used[nm] = true
			var bits: Array = L.HANDLE_BITS.get(kind if kind != "seeker" else "industry", L.HANDLE_BITS["fan"])
			var first: String = nm.split(" ")[0].to_lower()
			var handle := "@%s_%s" % [first, bits[r.randi() % bits.size()]] if r.randf() < 0.6 \
				else "@%s%s%d" % [bits[r.randi() % bits.size()], first.substr(0, 3), r.randi_range(2, 99)]
			var b: String = boroughs[r.randi() % boroughs.size()]
			var fav: String = BOROUGH_FAM.get(b, "hoppy") if r.randf() < 0.5 else FAMILIES[r.randi() % FAMILIES.size()]
			var wr: Array = WARM_START.get(kind, [15, 30])
			var bios: Array = L.BIO.get(kind, L.BIO["fan"])
			var fb: Dictionary = all_b[r.randi() % all_b.size()] if not all_b.is_empty() else {}
			var pp := {
				"id": "p%d" % n, "name": nm, "handle": handle, "kind": kind,
				"bio": str(bios[r.randi() % bios.size()]), "borough": b, "fav": fav,
				"fav_brewery": str(fb.get("id", "")), "activity": float(ACTIVITY.get(kind, 0.12)) * r.randf_range(0.6, 1.4),
				"warmth": float(r.randi_range(int(wr[0]), int(wr[1]))),
				"followed": false, "follows_you": r.randf() < 0.2, "visits": 0, "good_visits": 0,
				"regular": false, "last_visit": -99, "works_at": "", "role": "", "poached": false, "dm_cool": {},
			}
			if kind == "industry":
				pp["works_at"] = str(fb.get("id", ""))
				var roles: Array = ROLE_TRACKS.keys()
				pp["role"] = str(roles[r.randi() % roles.size()])
			elif kind == "seeker":
				var roles2: Array = ROLE_TRACKS.keys()
				pp["role"] = str(roles2[r.randi() % roles2.size()])
			people.append(pp)
			n += 1


func _gen_breweries() -> void:
	var today := _today()
	for b: Dictionary in NpcBreweryCatalog.all():
		var id: String = str(b.get("id", ""))
		if breweries.has(id):
			continue
		var st := {"next": {}, "taps": [], "next_posted": false, "followed": false}
		for i in 3:
			st["taps"].append(_new_beer(b))
		var nb := _new_beer(b)
		nb["ready_day"] = today + _rng.randi_range(1, int(BREW_DAYS.get(btype(b), 18)))
		st["next"] = nb
		breweries[id] = st


# ═════════════════════════════════════════════════════════════════════════════
#  Breweries
# ═════════════════════════════════════════════════════════════════════════════

static func btype(b: Dictionary) -> String:
	var id: String = str(b.get("id", ""))
	if BREWERY_TYPE.has(id):
		return str(BREWERY_TYPE[id])
	return "production" if int(b.get("bh", 15)) >= 100 else "neighborhood"


func _new_beer(b: Dictionary) -> Dictionary:
	# Family weighted by the brewery's affinities, then a real style from that family.
	var aff: Dictionary = b.get("aff", {})
	var tot := 0.0
	var ws := {}
	for f in FAMILIES:
		var w: float = maxf(0.4, float(aff.get(f, 0)) + 5.0)
		ws[f] = w * w
		tot += w * w
	var roll := _rng.randf() * tot
	var fam := "hoppy"
	for f in FAMILIES:
		roll -= float(ws[f])
		if roll <= 0.0:
			fam = f
			break
	var styles: Array = []
	for s in BeerStyleDatabase.all_styles():
		if StyleSimilarity.family_of(s.style_name) == fam:
			styles.append(s)
	if styles.is_empty():
		styles = BeerStyleDatabase.all_styles()
	var st = styles[_rng.randi() % styles.size()]
	var abv: float = snappedf(_rng.randf_range(st.abv_min, st.abv_max), 0.1)
	var ibu: int = _rng.randi_range(st.ibu_min, st.ibu_max)
	var srm: int = _rng.randi_range(st.srm_min, st.srm_max)
	if _rng.randf() < float(OFF_SPEC.get(btype(b), 0.15)):
		match _rng.randi() % 3:
			0: abv = snappedf(st.abv_max + _rng.randf_range(0.6, 1.6), 0.1)
			1: ibu = st.ibu_max + _rng.randi_range(10, 22)
			_: srm = st.srm_max + _rng.randi_range(5, 10)
	var nm := "%s %s" % [BEER_ADJ[_rng.randi() % BEER_ADJ.size()], BEER_NOUN[_rng.randi() % BEER_NOUN.size()]]
	return {"name": nm, "style": st.style_name, "abv": abv, "ibu": ibu, "srm": srm, "fam": fam,
		"glass_id": PostPhoto.best_glass(st.style_name)}


func _open_breweries() -> Array:
	var out: Array = []
	for b: Dictionary in NpcBreweryCatalog.all():
		if NpcBreweryCatalog.is_open(b):
			out.append(b)
	return out


func _sim_breweries(day: int) -> void:
	for b: Dictionary in _open_breweries():
		var id: String = str(b.get("id", ""))
		if not breweries.has(id):
			continue
		var st: Dictionary = breweries[id]
		var t := btype(b)
		var nb: Dictionary = st.get("next", {})
		# Release day — always posts (farm breweries spike on releases).
		if not nb.is_empty() and int(nb.get("ready_day", 0)) <= day:
			_brewery_post(b, day, "release", nb)
			var taps: Array = st["taps"]
			taps.push_front(nb)
			while taps.size() > 5:
				taps.pop_back()
			var nn := _new_beer(b)
			nn["ready_day"] = day + int(BREW_DAYS.get(t, 18)) + _rng.randi_range(-3, 4)
			st["next"] = nn
			st["next_posted"] = false
			continue
		# Brewing-next announcement a couple days into the batch.
		if not bool(st.get("next_posted", false)) and _rng.randf() < 0.45:
			st["next_posted"] = true
			_brewery_post(b, day, "next", nb)
			continue
		if _rng.randf() < float(PER_WEEK.get(t, 3.0)) / 7.0:
			var r := _rng.randf()
			var taps2: Array = st["taps"]
			if r < 0.45 and not taps2.is_empty():
				_brewery_post(b, day, "beer", taps2[_rng.randi() % taps2.size()])
			elif r < 0.7:
				_brewery_post(b, day, "taplist", {})
			elif r < 0.95:
				_brewery_post(b, day, "event", {})
			else:
				_brewery_post(b, day, "hiring", {})


func _brewery_post(b: Dictionary, day: int, kind: String, beer: Dictionary) -> Dictionary:
	var id: String = str(b.get("id", ""))
	var t := btype(b)
	var tok := _beer_tokens(beer)
	var text := ""
	match kind:
		"release": text = L.fill(L.pick(_rng, L.BREW_RELEASE), tok)
		"beer": text = L.fill(L.pick(_rng, L.BREW_RELEASE), tok).replace("NEW ON TAP", "STILL POURING")
		"next":
			tok["days"] = maxi(1, int(beer.get("ready_day", day)) - day)
			text = L.fill(L.pick(_rng, L.BREW_NEXT), tok)
		"taplist":
			var names: Array = []
			for tb: Dictionary in breweries[id]["taps"]:
				names.append(str(tb.get("name", "")))
			text = L.fill(L.pick(_rng, L.BREW_TAPLIST), {"list": ", ".join(names)})
		"event": text = L.pick(_rng, L.BREW_EVENT.get(t, L.BREW_EVENT["neighborhood"]))
		"hiring":
			var roles: Array = ROLE_NAME.values()
			text = L.fill(L.pick(_rng, L.BREW_HIRING), {"role": str(roles[_rng.randi() % roles.size()]).to_lower()})
	var likes := int((10.0 + float(b.get("bh", 15)) * 0.4 + (25.0 if t == "hype" else 0.0)) * _rng.randf_range(0.5, 1.5))
	var p := _add_post({"day": day, "author_kind": "brewery", "author_id": id, "name": str(b.get("name", "")),
		"handle": "@" + id, "text": text, "kind": kind, "beer": beer.duplicate(true) if kind != "next" else beer.duplicate(true),
		"likes": likes, "brewery_id": id, "photo": kind in ["release", "beer"]})
	return p


func brewery_info(id: String) -> Dictionary:
	ensure_ready()
	var b: Dictionary = NpcBreweryCatalog.by_id(id)
	var st: Dictionary = breweries.get(id, {})
	var nb: Dictionary = st.get("next", {})
	var workers: Array = []
	for p: Dictionary in people:
		if str(p.get("works_at", "")) == id:
			workers.append(p)
	return {"id": id, "name": str(b.get("name", id)), "type": btype(b), "type_label": TYPE_LABEL.get(btype(b), ""),
		"brewer": str(b.get("brewer", "")), "borough": str(b.get("borough", "")), "blurb": str(b.get("blurb", "")),
		"next": nb, "next_days": maxi(0, int(nb.get("ready_day", 0)) - _today()) if not nb.is_empty() else 0,
		"taps": st.get("taps", []), "followed": bool(st.get("followed", false)), "snubbed": is_snubbed(id), "workers": workers,
		"open": NpcBreweryCatalog.is_open(b), "per_week": float(PER_WEEK.get(btype(b), 3.0))}


# ═════════════════════════════════════════════════════════════════════════════
#  People
# ═════════════════════════════════════════════════════════════════════════════

func person(id: String) -> Dictionary:
	for p: Dictionary in people:
		if str(p.get("id", "")) == id:
			return p
	return {}


func _people_of(kinds: Array) -> Array:
	var out: Array = []
	for p: Dictionary in people:
		if str(p.get("kind", "")) in kinds:
			out.append(p)
	return out


func _sim_people(day: int, served_today: bool) -> void:
	for p: Dictionary in people:
		if _rng.randf() > float(p.get("activity", 0.1)):
			continue
		var kind: String = str(p.get("kind", "fan"))
		match kind:
			"industry":
				if _rng.randf() < 0.6:
					_person_post(p, day, "life", L.pick(_rng, L.INDUSTRY_LIFE), {})
				else:
					_person_checkin(p, day)
			"seeker":
				if str(p.get("role", "")) != "":
					_person_post(p, day, "seeker", L.fill(L.pick(_rng, L.SEEKER), {"days": _rng.randi_range(2, 9)}), {})
			_:
				if _rng.randf() < 0.75:
					_person_checkin(p, day)
				else:
					_person_post(p, day, "life", L.fill(L.pick(_rng, L.FAN_GENERIC),
						{"fam": BreweryReputation.family_display(str(p.get("fav", "hoppy"))).to_lower()}), {})


func _person_checkin(p: Dictionary, day: int) -> void:
	# A check-in at a rival they like (their own visits to YOU come from the visit system).
	var bid: String = str(p.get("fav_brewery", ""))
	if _rng.randf() < 0.5 or not breweries.has(bid):
		var ob: Array = _open_breweries()
		if ob.is_empty():
			return
		bid = str(ob[_rng.randi() % ob.size()].get("id", ""))
	if not breweries.has(bid):
		return
	var taps: Array = breweries[bid]["taps"]
	if taps.is_empty():
		return
	var beer: Dictionary = taps[_rng.randi() % taps.size()]
	var stars := snappedf(clampf(_rng.randfn(3.8, 0.6), 1.5, 5.0), 0.25)
	if str(p.get("kind", "")) == "troll":
		stars = snappedf(clampf(stars - 0.8, 1.0, 4.0), 0.25)
	var note := L.pick(_rng, L.CHECKIN_NOTE_GOOD if stars >= 3.75 else (L.CHECKIN_NOTE_MID if stars >= 2.75 else L.CHECKIN_NOTE_BAD))
	var tok := _beer_tokens(beer)
	tok["brewery"] = str(NpcBreweryCatalog.by_id(bid).get("name", bid))
	tok["stars"] = stars
	tok["note"] = note
	var post := _person_post(p, day, "checkin", L.fill(L.pick(_rng, L.CHECKIN), tok), beer)
	post["brewery_id"] = bid
	post["stars"] = stars


## Guests of the secret taprooms post in code (SocialLines.CODE_WORD). The same people keep
## coming back to it, and the feeder they talk about is really your fridge.
func _birding_posts(day: int) -> Array:
	var ts = get_node_or_null("/root/TrailState")
	if ts == null:
		return []
	var first := _people_with("birder").is_empty()
	var quiet := not birding_buzz()
	var n := 0
	for spot in ts.stops:
		var s: Dictionary = ts.stops[spot]
		var guests := int(s.get("last_served", 0)) + int(s.get("last_missed", 0))
		if not Trails.is_taproom(str(spot)) or LegalTaproom.is_legal(ts, str(spot)) or guests <= 0 or n >= 2 or (not first and _rng.randf() < 0.4):
			continue
		var lines: Array = L.BIRD_FULL
		if int(s.get("litter", 0)) > Trails.LITTER_OK:
			lines = L.BIRD_MESS
		if int(s.get("last_missed", 0)) > 0:
			lines = L.BIRD_EMPTY
		var known := _people_with("birder")
		var pool := known if known.size() >= 8 or (not known.is_empty() and _rng.randf() < 0.5) else _people_of(["fan", "local", "tourist"])
		if pool.is_empty():
			return []
		var last := feed.filter(func(q): return str((q as Dictionary).get("kind", "")) == "birding").slice(-2)
		var fresh: Array = pool.filter(func(q): return last.all(func(o): return str(o.author_id) != str(q.id)))   # not the same voice again
		if fresh.is_empty():
			fresh = _people_of(["fan", "local", "tourist"]).filter(func(q): return last.all(func(o): return str(o.author_id) != str(q.id)))
		lines = lines.filter(func(l): return last.all(func(o): return str(o.get("line", "")) != l))   # …or the same words
		if lines.is_empty():
			continue
		var line := L.pick(_rng, lines)
		var p: Dictionary = fresh[_rng.randi() % fresh.size()]
		p["birder"] = true
		bird_voices[str(p["id"])] = int(bird_voices.get(str(p["id"]), 0)) + 1
		_warm(str(p["id"]), 3.0, false)
		var names: Array = (s.get("beers", {}) as Dictionary).keys()
		var beer := str(names[_rng.randi() % names.size()]).trim_suffix(" (bottles)") if not names.is_empty() else "rare one"
		var post := _person_post(p, day, "birding", L.fill(line, {"beer": beer}), {})
		post["line"] = line
		post["commented"] = true   # only people who know answer
		var other: Dictionary = pool[_rng.randi() % pool.size()]
		if str(other["id"]) != str(p["id"]):
			_add_comment(post, {"who_kind": "person", "who": str(other["id"]), "name": str(other["name"]), "text": L.pick(_rng, L.BIRD_COMMENT), "tone": "fan"})
		n += 1
	if first and n > 0:
		return [{"tone": "good", "text": "📱 Someone posted \"%s\". They saw the bird stickers on the OG's fridge: that's the code for your secret taproom." % L.CODE_WORD}]
	if quiet and birding_buzz():
		return [{"tone": "neutral", "text": "📱 \"%s\" is all over Lauter now. The hype brewers are starting to wonder, so one of them may ask you about it." % L.CODE_WORD}]
	return []


## The secret taproom people are talking about: the busiest one that's open ("" = none).
func birding_spot() -> String:
	var ts = get_node_or_null("/root/TrailState")
	var best := ""
	if ts:
		for spot in ts.stops:
			if Trails.is_taproom(str(spot)) and not LegalTaproom.is_legal(ts, str(spot)) and (best == "" or int(ts.stops[spot].get("served_total", 0)) > int(ts.stops[best].get("served_total", 0))):
				best = str(spot)
	return best


## Have enough different people posted the code word for the hype brewers to notice?
const BUZZ_POSTS := 6
const BUZZ_PEOPLE := 4

func birding_buzz() -> bool:
	return birding_spot() != "" and bird_voices.size() >= BUZZ_PEOPLE and bird_voices.values().reduce(func(a, n): return a + int(n), 0) >= BUZZ_POSTS


## Brewers who couldn't keep it (BirdingTalk) post it for everyone a day or two later.
func _birding_blabs(day: int) -> Array:
	var ts = get_node_or_null("/root/TrailState")
	var out: Array = []
	for who in bird_talk:
		var t: Dictionary = bird_talk[who]
		if not t.has("blab_day") or day < int(t.blab_day):
			continue
		t.erase("blab_day")
		var spot := str(t.get("spot", ""))
		if ts == null or not ts.stops.has(spot) or LegalTaproom.is_legal(ts, spot):
			continue
		var home: Dictionary = {}
		for b: Dictionary in NpcBreweryCatalog.all():
			if str(b.get("brewer", "")) == str(who):
				home = b
		_add_post({"day": day, "author_kind": "brewery", "author_id": str(home.get("id", "")), "name": str(home.get("name", who)),
			"handle": str(who), "text": L.fill(L.pick(_rng, L.BIRD_BLAB), {"trail": Trails.trail_name(str(Trails.spot_def(spot).trail))}),
			"kind": "life", "beer": {}, "likes": _rng.randi_range(40, 120), "photo": false, "commented": true})
		var r: Dictionary = ts.word_got_out(spot)
		var what := "The ranger found it full of litter and hauled the fridge away." if bool(r.hauled) \
				else "A crowd took %d beers and left a mess, and the ranger knows the spot. Clean it up before he comes back." % int(r.taken)
		out.append({"tone": "bad", "text": "📱 %s told everyone about %s. %s" % [who, Trails.spot_name(spot), what]})
	return out


func _people_with(flag: String) -> Array:
	return people.filter(func(p): return bool((p as Dictionary).get(flag, false)))


func _person_post(p: Dictionary, day: int, kind: String, text: String, beer: Dictionary) -> Dictionary:
	return _add_post({"day": day, "author_kind": "person", "author_id": str(p.get("id", "")),
		"name": str(p.get("name", "")), "handle": str(p.get("handle", "")), "text": text, "kind": kind,
		"beer": beer.duplicate(true), "likes": _rng.randi_range(1, 30), "photo": not beer.is_empty() and _rng.randf() < 0.7})


# ═════════════════════════════════════════════════════════════════════════════
#  Your posts + the crowd
# ═════════════════════════════════════════════════════════════════════════════

func _on_you_posted(_report: Dictionary) -> void:
	if people.is_empty():
		return
	var made := _sync_your_posts()
	for p: Dictionary in made:
		# A few fans react right away; nitpickers sleep on it (they hit overnight).
		for i in _rng.randi_range(1, 3):
			_fan_comment(p)
	if not made.is_empty():
		feed_changed.emit()


func _sync_your_posts() -> Array:
	var sm = get_node_or_null("/root/SocialMediaState")
	var made: Array = []
	if sm == null:
		return made
	for e: Dictionary in sm.post_history:
		var hid := int(e.get("hid", 0))
		if hid <= 0 or _mirrored_hids.has(str(hid)):
			continue
		if int(e.get("fire_day", 0)) > _today():
			continue   # scheduled for later — shows up the day it goes out
		_mirrored_hids[str(hid)] = true
		var photo: Dictionary = e.get("photo", {})
		var beer: Dictionary = (photo.get("beer", {}) as Dictionary).duplicate(true) if photo.get("beer") is Dictionary else {}
		if not beer.is_empty():
			_fill_your_numbers(beer)
			beer["glass_shown"] = _shown_glass(photo)
		var you := _you_name()
		var text := str(e.get("label", "Post"))
		if str(beer.get("name", "")) != "":
			text = "%s — %s" % [text, str(beer.get("name", ""))]
			if str(beer.get("style", "")) != "":
				text += " (%s%s)" % [str(beer.get("style", "")),
					", %.1f%%" % float(beer.get("abv", 0.0)) if float(beer.get("abv", 0.0)) > 0.0 else ""]
		var likes := int(float(e.get("reach", 20.0)) * _rng.randf_range(0.15, 0.3))
		made.append(_add_post({"day": int(e.get("fire_day", _today())), "author_kind": "you", "author_id": "you",
			"name": you, "handle": "@you", "text": text, "kind": "you", "beer": beer, "likes": likes,
			"hid": hid, "borough": str(e.get("borough", "the_heights")), "photo": not photo.is_empty(),
			"photo_data": photo.duplicate(true)}))
	return made


func _fill_your_numbers(beer: Dictionary) -> void:
	var rec: Dictionary = TaproomBackdrop._recipe(str(beer.get("name", "")))
	if str(beer.get("style", "")) == "":
		beer["style"] = str(rec.get("style", ""))
	beer["abv"] = snappedf(TaproomBackdrop._num([rec], ["actual_abv", "abv", "est_abv", "target_abv"]), 0.1)
	beer["ibu"] = int(round(TaproomBackdrop._num([rec], ["actual_ibu", "ibu", "est_ibu", "target_ibu"])))
	if not beer.has("srm") or float(beer.get("srm", 0)) <= 0.0:
		beer["srm"] = TaproomBackdrop._num([rec], ["srm", "est_srm", "color_srm"])


func _shown_glass(photo: Dictionary) -> String:
	for it in PostPhoto.items(photo):
		if it is Dictionary and str(it.get("kind", "")) == "glass":
			return PostPhoto.base_glass(str(it.get("glass_id", "")))
	return ""


func _you_name() -> String:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.get("brewery_name") != null and str(gm.get("brewery_name")) != "":
		return str(gm.get("brewery_name"))
	return "Your brewery"


## Called from end_day_hud BEFORE TaproomReputation.generate_day_feedback() resets.
func capture_taproom(rep: Node) -> void:
	_tonight = {}
	if rep == null:
		return
	var serves = rep.get("_serves")
	_tonight["serves"] = (serves as Array).duplicate(true) if serves is Array else []
	_tonight["walkouts"] = int(rep.get("_walkouts")) if rep.get("_walkouts") != null else 0
	_tonight["walkway"] = int(rep.call("_walkway_total")) if rep.has_method("_walkway_total") else 0
	_tonight["walkway_what"] = str(rep.call("_walkway_worst")) if rep.has_method("_walkway_worst") else ""
	_tonight["messy"] = int(rep.get("_messy_turnaways")) if rep.get("_messy_turnaways") != null else 0


const CROWD_GOOD := ["Was at {you} last night, had a great time.", "I love the {beer} at {you}.",
	"{you} never misses.", "Great vibe at {you} tonight 🍻", "The {beer} at {you} hit the spot.",
	"Date night at {you}. 10/10."]
const CROWD_MEH := ["{you} was fine. Busy.", "Decent night at {you}.", "{beer} at {you} was ok."]
const CROWD_BAD := {
	"walkway": ["Had to squeeze past a {what} to get to my seat at {you}.", "{what} in the way at {you} lol"],
	"wait": ["Had to wait forever at {you} tonight.", "Long wait at {you}. Gave up and left."],
	"old_pour": ["Got an old poured beer at {you}. Kinda flat.", "My pint at {you} sat on the bar a while before I got it."],
	"stale": ["Pretty sure the {beer} at {you} has been on a while.", "{beer} tasted a little tired tonight."],
	"messy": ["No clean seats at {you}, tables full of empties.", "{you} was a mess tonight, glasses everywhere."],
	"foamy": ["Half my pint at {you} was foam 😅", "Foamy pour at {you} tonight."],
	"glass": ["Got a {beer} in a weird glass at {you}.", ],
}
const CROWD_RIVAL := ["Fun night at {brewery}.", "{brewery} was packed tonight.", "Tried {brewery} for the first time. Nice spot.",
	"{brewery} has the best patio in town.", "Waited a bit at {brewery} but worth it."]


func _crowd_posts(day: int) -> void:
	var serves: Array = _tonight.get("serves", [])
	var you := _you_name()
	var lines: Array = []
	if not serves.is_empty():
		var n := clampi(int(ceil(serves.size() / 8.0)), 2, 5)
		for i in n:
			var e: Dictionary = serves[_rng.randi() % serves.size()]
			var beer := str(e.get("served", "beer"))
			var sat := float(e.get("sat", 60.0))
			var tok := {"you": you, "beer": beer}
			if float(e.get("keg_days", 0.0)) >= 30.0:
				lines.append(["bad", L.fill(L.pick(_rng, CROWD_BAD["stale"]), tok)])
			elif float(e.get("pour_age", 0.0)) >= 180.0:
				lines.append(["bad", L.fill(L.pick(_rng, CROWD_BAD["old_pour"]), tok)])
			elif str(e.get("pour", "")) == "foamy" and _rng.randf() < 0.6:
				lines.append(["bad", L.fill(L.pick(_rng, CROWD_BAD["foamy"]), tok)])
			elif float(e.get("glass", 1.0)) <= 0.0 and _rng.randf() < 0.4:
				lines.append(["bad", L.fill(L.pick(_rng, CROWD_BAD["glass"]), tok)])
			elif sat >= 70.0:
				lines.append(["good", L.fill(L.pick(_rng, CROWD_GOOD), tok)])
			else:
				lines.append(["meh", L.fill(L.pick(_rng, CROWD_MEH), tok)])
		if int(_tonight.get("walkway", 0)) >= 1:
			var what := str(_tonight.get("walkway_what", "forklift"))
			lines.append(["bad", L.fill(L.pick(_rng, CROWD_BAD["walkway"]), {"you": you, "what": what if what != "" else "forklift"})])
		if int(_tonight.get("walkouts", 0)) >= 2:
			lines.append(["bad", L.fill(L.pick(_rng, CROWD_BAD["wait"]), {"you": you})])
		if int(_tonight.get("messy", 0)) >= 1:
			lines.append(["bad", L.fill(L.pick(_rng, CROWD_BAD["messy"]), {"you": you})])
	for ln in lines:
		_add_post({"day": day, "author_kind": "crowd", "author_id": "", "name": _crowd_name(), "handle": "",
			"text": str(ln[1]), "kind": "crowd", "tone": str(ln[0]), "about_you": true, "likes": _rng.randi_range(0, 6)})
	# A little chatter about the rivals too.
	var ob: Array = _open_breweries()
	for i in _rng.randi_range(1, 3):
		if ob.is_empty():
			break
		var b: Dictionary = ob[_rng.randi() % ob.size()]
		_add_post({"day": day, "author_kind": "crowd", "author_id": "", "name": _crowd_name(), "handle": "",
			"text": L.fill(L.pick(_rng, CROWD_RIVAL), {"brewery": str(b.get("name", ""))}), "kind": "crowd",
			"brewery_id": str(b.get("id", "")), "likes": _rng.randi_range(0, 6)})


func _crowd_name() -> String:
	return "%s %s." % [L.FIRST[_rng.randi() % L.FIRST.size()], L.LAST[_rng.randi() % L.LAST.size()].substr(0, 1)]


# ═════════════════════════════════════════════════════════════════════════════
#  Comments + nitpicks
# ═════════════════════════════════════════════════════════════════════════════

## What's really wrong with this beer, as nitpick keys + tokens ({} = nothing).
func beer_issues(beer: Dictionary) -> Array:
	var out: Array = []
	var style := str(beer.get("style", ""))
	var st = BeerStyleDatabase.get_style(style) if style != "" else null
	if st == null:
		return out
	var abv := float(beer.get("abv", 0.0))
	var ibu := float(beer.get("ibu", 0.0))
	var srm := float(beer.get("srm", 0.0))
	if abv > 0.0 and abv > st.abv_max + 0.3:
		out.append({"key": "abv_high", "reply": "abv_high", "lo": st.abv_min, "hi": st.abv_max})
	elif abv > 0.0 and abv < st.abv_min - 0.3:
		out.append({"key": "abv_low", "reply": "abv", "lo": st.abv_min, "hi": st.abv_max})
	if ibu > 0.0 and ibu > st.ibu_max + 5:
		out.append({"key": "ibu_high", "reply": "ibu", "lo": st.ibu_min, "hi": st.ibu_max})
	elif ibu > 0.0 and ibu < st.ibu_min - 5:
		out.append({"key": "ibu_low", "reply": "ibu", "lo": st.ibu_min, "hi": st.ibu_max})
	if srm > 0.0 and srm > st.srm_max + 3:
		out.append({"key": "srm_dark", "reply": "srm"})
	elif srm > 0.0 and srm < st.srm_min - 2:
		out.append({"key": "srm_light", "reply": "srm"})
	var shown := str(beer.get("glass_shown", ""))
	if shown != "" and shown != "shaker_pint" and shown != "nonic_pint":
		var fam := StyleSimilarity.family_of(style)
		var ideal: Array = GlassMatch.IDEAL.get(fam, [])
		if not ideal.is_empty() and not (shown in ideal):
			out.append({"key": "glass", "reply": "glass", "ideal": PostPhoto.glass_label(PostPhoto.best_glass(style)),
				"glass": PostPhoto.glass_label(shown)})
	return out


func _beer_tokens(beer: Dictionary) -> Dictionary:
	var style := str(beer.get("style", "beer"))
	var art := "an" if style.length() > 0 and style.substr(0, 1).to_lower() in ["a", "e", "i", "o", "u"] else "a"
	return {"beer": str(beer.get("name", "it")), "style": style, "a_style": "%s %s" % [art, style],
		"A_style": "%s %s" % [art.capitalize(), style],
		"abv": "%.1f" % float(beer.get("abv", 0.0)), "ibu": int(beer.get("ibu", 0)),
		"fam": BreweryReputation.family_display(StyleSimilarity.family_of(str(beer.get("style", "")))).to_lower()}


## Keeps the feed at FEED_CAP: the oldest posts by others go first; your own last
## YOUR_KEEP posts stay (so your nitpicks and replies don't scroll away).
const YOUR_KEEP := 20
func _trim_feed() -> void:
	var yours := 0
	for p: Dictionary in feed:
		if str(p.get("author_kind", "")) == "you":
			yours += 1
	var i := 0
	while feed.size() > FEED_CAP and i < feed.size():
		var mine := str(feed[i].get("author_kind", "")) == "you"
		if not mine or yours > YOUR_KEEP:
			if mine:
				yours -= 1
			feed.remove_at(i)
		else:
			i += 1


func _add_comment(post: Dictionary, c: Dictionary) -> Dictionary:
	seq += 1
	c["cid"] = seq
	c["day"] = _today()
	if not post.has("comments"):
		post["comments"] = []
	post["comments"].append(c)
	return c


func _fan_comment(post: Dictionary) -> void:
	var fans := _people_of(["fan", "local", "tourist", "collector"])
	if fans.is_empty():
		return
	var p: Dictionary = fans[_rng.randi() % fans.size()]
	var beer: Dictionary = post.get("beer", {})
	var said := {}
	for c: Dictionary in post.get("comments", []):
		said[str(c.get("text", ""))] = true
	var text := ""
	for _t in 6:   # no two fans saying the exact same thing on one post
		text = L.pick(_rng, L.FAN_COMMENT)
		if str(beer.get("style", "")) != "" and _rng.randf() < 0.35:
			text = L.fill(L.pick(_rng, L.FAN_COMMENT_STYLE), _beer_tokens(beer))
		if not said.has(text):
			break
	if said.has(text):
		return
	_add_comment(post, {"who_kind": "person", "who": str(p.get("id", "")), "name": str(p.get("name", "")), "text": text, "tone": "fan"})


## The town enjoying the drama under a left-out brewery's post.
func _snub_comments(post: Dictionary) -> void:
	var lines: Array = L.SNUB_COMMENT.duplicate()
	var fans := _people_of(["fan", "local", "tourist", "collector"])
	for i in mini(3, fans.size()):
		var p: Dictionary = fans.pop_at(_rng.randi() % fans.size())
		_add_comment(post, {"who_kind": "person", "who": str(p.get("id", "")), "name": str(p.get("name", "")),
			"text": lines.pop_at(_rng.randi() % lines.size()), "tone": "fan"})


## One round of comments on a fresh post. `backfill` = quieter (start-up history).
func _comment_round(post: Dictionary, backfill: bool = false) -> void:
	var ak := str(post.get("author_kind", ""))
	if ak == "crowd" or bool(post.get("commented", false)):
		return
	post["commented"] = true
	if str(post.get("kind", "")) == "snub":
		_snub_comments(post)
		return
	var mine := ak == "you"
	var n := _rng.randi_range(0, 2) + (2 if mine else 0) + (1 if ak == "brewery" else 0)
	if backfill:
		n = mini(n, 1)
	for i in n:
		_fan_comment(post)
	var beer: Dictionary = post.get("beer", {})
	if beer.is_empty():
		return
	# Snobs / whales chime in on beer posts.
	if _rng.randf() < (0.35 if mine else 0.15):
		var sw := _people_of(["snob", "whale"])
		if not sw.is_empty():
			var p: Dictionary = sw[_rng.randi() % sw.size()]
			var lines: Array = L.SNOB_COMMENT if str(p.get("kind", "")) == "snob" else L.WHALE_COMMENT
			_add_comment(post, {"who_kind": "person", "who": str(p.get("id", "")), "name": str(p.get("name", "")),
				"text": L.pick(_rng, lines), "tone": "fan"})
	# Nitpickers — only on beer posts, only about real numbers (or a misread, ~30%).
	if not (ak in ["you", "brewery"]) or str(post.get("kind", "")) == "next":
		return
	var trolls := _people_of(["troll"])
	if trolls.is_empty():
		return
	var issues := beer_issues(beer)
	var nit := {}
	var right := false
	if not issues.is_empty() and _rng.randf() < (0.8 if mine else 0.55):
		nit = issues[_rng.randi() % issues.size()]
		right = true
	elif issues.is_empty() and str(beer.get("style", "")) != "" and _rng.randf() < (0.22 if mine else 0.08):
		nit = {"key": "wrong_abv" if _rng.randf() < 0.7 else "wrong_srm", "reply": "wrong"}
	if nit.is_empty():
		return
	var t: Dictionary = trolls[_rng.randi() % trolls.size()]
	var tok := _beer_tokens(beer)
	for k in ["lo", "hi", "ideal", "glass"]:
		if nit.has(k):
			tok[k] = nit[k]
	var text := L.fill(L.pick(_rng, L.NIT.get(str(nit["key"]), L.NIT["wrong_abv"])), tok)
	var c := _add_comment(post, {"who_kind": "person", "who": str(t.get("id", "")), "name": str(t.get("name", "")),
		"text": text, "tone": "nit", "nit": str(nit["key"]), "reply_key": str(nit["reply"]), "right": right,
		"replied": "", "ignored": false})
	# Rivals sometimes answer their own nitpickers.
	if ak == "brewery" and _rng.randf() < 0.4:
		var pol := _rng.randf() < 0.6
		var keys: Array = L.REPLY.get(str(nit["reply"]), L.REPLY["wrong"])
		_add_comment(post, {"who_kind": "brewery", "who": str(post.get("author_id", "")), "name": str(post.get("name", "")),
			"text": L.fill(str(keys[2] if pol else keys[_rng.randi() % 2]), _reply_tokens(beer, c)), "tone": "reply"})


func _shout_from_troll(post: Dictionary, troll_id: String, lines: Array) -> void:
	var t := person(troll_id)
	if t.is_empty():
		return
	_add_comment(post, {"who_kind": "person", "who": troll_id, "name": str(t.get("name", "")),
		"text": L.pick(_rng, lines), "tone": "nit_follow"})


func _reply_tokens(beer: Dictionary, nit: Dictionary) -> Dictionary:
	var tok := _beer_tokens(beer)
	var srm := float(beer.get("srm", 6.0))
	tok["colorword"] = "pale" if srm <= 6.0 else ("golden" if srm <= 10.0 else ("amber" if srm <= 18.0 else "dark"))
	tok["ideal"] = PostPhoto.glass_label(PostPhoto.best_glass(str(beer.get("style", ""))))
	return tok


## The three ready-made answers for a nitpick on YOUR post: [{tone, text}] (catty / mid / polite).
func reply_options(post: Dictionary, c: Dictionary) -> Array:
	var keys: Array = L.REPLY.get(str(c.get("reply_key", "wrong")), L.REPLY["wrong"])
	var tok := _reply_tokens(post.get("beer", {}), c)
	var out: Array = []
	for i in 3:
		var line := str(keys[i])
		if i == 0:
			line = Cattiness.reply_line(catty_count, str(c.get("reply_key", "wrong")))
		out.append({"tone": L.REPLY_TONES[i], "text": L.fill(line, tok)})
	return out


## Answer a nitpick on your post. tone = catty | mid | polite. ~2 minutes.
func reply(pid: int, cid: int, tone: String) -> Dictionary:
	var post := post_by_id(pid)
	if post.is_empty() or str(post.get("author_kind", "")) != "you":
		return {"ok": false, "text": "That's not your post."}
	var c := _comment(post, cid)
	if c.is_empty() or str(c.get("tone", "")) != "nit" or str(c.get("replied", "")) != "":
		return {"ok": false, "text": "Already answered."}
	var opt: Dictionary = {}
	for o: Dictionary in reply_options(post, c):
		if str(o["tone"]) == tone:
			opt = o
	if opt.is_empty():
		return {"ok": false, "text": "?"}
	_spend(REPLY_MINUTES)
	c["replied"] = tone
	_add_comment(post, {"who_kind": "you", "who": "you", "name": _you_name(), "text": str(opt["text"]), "tone": "you_" + tone})
	var right := bool(c.get("right", false))
	var b := str(post.get("borough", "the_heights"))
	var troll_id := str(c.get("who", ""))
	var msg := ""
	match tone:
		"polite":
			_sm_add("cred", b, 2.5 if right else 1.5)
			_warm(troll_id, 6.0, false)
			_shout_from_troll(post, troll_id, L.NIT_BACKS_OFF)
			_warm_kind(["snob", "whale"], 2.0)
			msg = "Polite reply — the snobs noticed. Cred up%s." % (" (they had a point, and you owned it)" if right else "")
		"catty":
			_note_catty()
			_sm_add("hype", b, 3.0 if not right else 2.0)
			if right:
				_sm_add("cred", b, -3.0)
				_warm(troll_id, -8.0, false)
				if _rng.randf() < 0.55:
					_shout_from_troll(post, troll_id, L.NIT_ROUND2)
					c["round2"] = true
				msg = "Catty reply — fans loved it (hype up), but they were right. Cred down."
			else:
				_sm_add("hype", b, 2.0)
				_sm_add("cred", b, 1.0)
				_shout_from_troll(post, troll_id, L.NIT_THREAD_LOSS)
				msg = "Catty reply — and they were wrong. Big win: hype up, the thread's on your side."
			for i in 2:
				_fan_comment(post)
		_:
			_sm_add("cred", b, 0.6)
			_sm_add("hype", b, 0.6)
			msg = "Shrugged it off. A little goodwill both ways."
	post["likes"] = int(post.get("likes", 0)) + _rng.randi_range(2, 8)
	feed_changed.emit()
	return {"ok": true, "text": msg}


## Nitpicks on your posts still waiting for an answer.
func open_nits() -> Array:
	var out: Array = []
	for p: Dictionary in feed:
		if str(p.get("author_kind", "")) != "you":
			continue
		for c: Dictionary in p.get("comments", []):
			if str(c.get("tone", "")) == "nit" and str(c.get("replied", "")) == "" and not bool(c.get("ignored", false)):
				out.append({"post": p, "comment": c})
	return out


func _ignore_old_nits(today: int) -> Array:
	var fb: Array = []
	for e: Dictionary in open_nits():
		var c: Dictionary = e["comment"]
		if today - int(c.get("day", today)) >= 2:
			c["ignored"] = true
			if bool(c.get("right", false)):
				_sm_add("cred", str(e["post"].get("borough", "the_heights")), -1.0)
				fb.append({"tone": "bad", "text": "📱 You let a fair nitpick sit unanswered — a little cred slipped."})
	return fb


# ═════════════════════════════════════════════════════════════════════════════
#  Likes / comments / follows (player actions)
# ═════════════════════════════════════════════════════════════════════════════

func like(pid: int) -> Dictionary:
	var post := post_by_id(pid)
	if post.is_empty() or str(post.get("author_kind", "")) in ["you"]:
		return {"ok": false, "text": ""}
	if bool(post.get("liked", false)):
		post["liked"] = false
		post["likes"] = maxi(0, int(post.get("likes", 0)) - 1)
		feed_changed.emit()
		return {"ok": true, "text": "Unliked."}
	post["liked"] = true
	post["likes"] = int(post.get("likes", 0)) + 1
	var msg := "Liked."
	match str(post.get("author_kind", "")):
		"brewery":
			var g := _rapport(str(post.get("author_id", "")), 1.0)
			msg = "Liked — %s noticed." % _brewer_name(str(post.get("author_id", ""))) if g > 0.0 else "Liked."
		"person":
			_warm(str(post.get("author_id", "")), 2.0)
	feed_changed.emit()
	return {"ok": true, "text": msg}


## Comment on someone else's post. tone = friendly | catty. ~2 minutes.
func comment(pid: int, tone: String) -> Dictionary:
	var post := post_by_id(pid)
	if post.is_empty() or str(post.get("author_kind", "")) in ["you", "crowd"]:
		return {"ok": false, "text": "Can't comment there."}
	_spend(REPLY_MINUTES)
	var text := L.pick(_rng, L.YOU_COMMENT.get(tone, L.YOU_COMMENT["friendly"]))
	if tone == "catty":
		text = Cattiness.pick_comment(_rng, catty_count)
		_note_catty()
	_add_comment(post, {"who_kind": "you", "who": "you", "name": _you_name(), "text": text, "tone": "you_" + tone})
	var msg := ""
	if str(post.get("author_kind", "")) == "brewery":
		var bid := str(post.get("author_id", ""))
		var bn := _brewer_name(bid)
		if tone == "catty":
			_rapport(bid, -3.0, false)
			_sm_add("hype", _your_home_borough(), 1.0)
			msg = "Catty comment — %s won't forget that. (Rivalry.)" % bn
			if _rng.randf() < 0.6:
				_add_comment(post, {"who_kind": "brewery", "who": bid, "name": str(post.get("name", "")),
					"text": L.pick(_rng, L.BREW_REPLY_CATTY), "tone": "reply"})
		else:
			var g := _rapport(bid, 2.0)
			msg = "Nice comment — %s appreciated it." % bn if g > 0.0 else "Nice comment. (You've chatted with %s a lot today.)" % bn
			if _rng.randf() < 0.5:
				_add_comment(post, {"who_kind": "brewery", "who": bid, "name": str(post.get("name", "")),
					"text": L.pick(_rng, L.BREW_REPLY_FRIENDLY), "tone": "reply"})
	else:
		var p := person(str(post.get("author_id", "")))
		if tone == "catty":
			_warm(str(p.get("id", "")), -8.0, false)
			msg = "Catty comment — %s cooled on you." % str(p.get("name", ""))
		else:
			_warm(str(p.get("id", "")), 5.0)
			msg = "%s liked your comment." % str(p.get("name", ""))
			if _rng.randf() < 0.3:
				p["follows_you"] = true
	feed_changed.emit()
	return {"ok": true, "text": msg}


func toggle_follow_person(id: String) -> bool:
	var p := person(id)
	if p.is_empty():
		return false
	p["followed"] = not bool(p.get("followed", false))
	if bool(p["followed"]):
		if not bool(p.get("follow_bonus", false)):
			p["follow_bonus"] = true
			_warm(id, 4.0, false)
		var back := {"fan": 0.6, "local": 0.7, "tourist": 0.4, "troll": 0.15, "snob": 0.3, "whale": 0.4,
			"collector": 0.5, "industry": 0.5, "seeker": 0.8}
		if _rng.randf() < float(back.get(str(p.get("kind", "")), 0.4)):
			p["follows_you"] = true
	feed_changed.emit()
	return bool(p["followed"])


func toggle_follow_brewery(id: String) -> bool:
	if not breweries.has(id):
		return false
	var st: Dictionary = breweries[id]
	st["followed"] = not bool(st.get("followed", false))
	if bool(st["followed"]) and not bool(st.get("follow_bonus", false)):
		st["follow_bonus"] = true
		_rapport(id, 1.5)
	feed_changed.emit()
	return bool(st["followed"])


## The one open brewery you don't follow when you follow all the rest ("" = nobody's singled out).
func left_out() -> String:
	var out := ""
	for b: Dictionary in _open_breweries():
		var id := str(b.get("id", ""))
		if bool((breweries.get(id, {}) as Dictionary).get("followed", false)):
			continue
		if out != "":
			return ""
		out = id
	return out


## Has this brewery worked out it's the only one you don't follow?
func is_snubbed(id: String) -> bool:
	return int((breweries.get(id, {}) as Dictionary).get("snub", 0)) >= 2


## What to tell the player right after they press Follow / Unfollow on a brewery.
func follow_news(id: String) -> String:
	var nm := str(NpcBreweryCatalog.by_id(id).get("name", ""))
	var on := bool((breweries.get(id, {}) as Dictionary).get("followed", false))
	var out := left_out()
	if out != "":
		return "You follow every brewery but %s. They're going to notice." % str(NpcBreweryCatalog.by_id(out).get("name", ""))
	if on and is_snubbed(id):
		return "%s: \"%s\"" % [_brewer_name(id), L.pick(_rng, L.BREW_MADE_UP)]
	return ("Following %s." if on else "Unfollowed %s. They'll see that.") % nm


## Every night the breweries look at who follows them. Changing your mind the same day costs
## nothing. The one left out gets a night to wonder about it, then takes it personally.
func _follow_gossip(day: int) -> Array:
	var fb: Array = []
	var out := left_out()
	for b: Dictionary in _open_breweries():
		var id := str(b.get("id", ""))
		if not breweries.has(id):
			continue
		var st: Dictionary = breweries[id]
		var nm := str(b.get("name", ""))
		if bool(st.get("followed", false)):
			if is_snubbed(id):
				_rapport(id, 2.0, false)
				fb.append({"tone": "good", "text": "📱 %s saw you finally followed them. It helps a little." % nm})
			st["knew"] = true
			st["snub"] = 0
			continue
		if bool(st.get("knew", false)):
			st["knew"] = false
			_rapport(id, -UNFOLLOW_STING, false)
			fb.append({"tone": "bad", "text": "📱 %s saw that you unfollowed them." % nm})
		if id != out:
			st["snub"] = 0
			continue
		var nights := int(st.get("snub", 0)) + 1
		st["snub"] = nights
		if nights == 1:
			fb.append({"tone": "neutral", "text": "📱 %s is counting who you follow on Lauter. It's every brewery but them." % nm})
		elif (nights - 2) % 7 == 0:
			_rapport(id, -(SNUB_STING if nights == 2 else SNUB_WEEKLY), false)
			_add_post({"day": day, "author_kind": "brewery", "author_id": id, "name": nm, "handle": "@" + id,
				"text": L.fill(L.pick(_rng, L.BREW_SNUBBED), {"you": _you_name()}), "kind": "snub", "beer": {},
				"likes": _rng.randi_range(25, 70), "brewery_id": id, "photo": false, "about_you": true})
			fb.append({"tone": "bad", "text": "📱 %s posted about being the only brewery you don't follow. %s likes you less." % [nm, _brewer_name(id)]})
	return fb


# ═════════════════════════════════════════════════════════════════════════════
#  Messages (named accounts only) + poaching
# ═════════════════════════════════════════════════════════════════════════════

## The DM actions open to you with this person: [{id, label, hint, ready}].
func dm_options(pid: String) -> Array:
	var p := person(pid)
	var out: Array = []
	if p.is_empty():
		return out
	var cool: Dictionary = p.get("dm_cool", {})
	var today := _today()
	out.append({"id": "thanks", "label": "Say thanks for the support", "hint": "+ warmth", "ready": today >= int(cool.get("thanks", -1))})
	out.append({"id": "invite", "label": "Invite them in — first pint's on us", "hint": "they may visit soon",
		"ready": today >= int(cool.get("invite", -1))})
	if str(p.get("works_at", "")) != "":
		var bn := str(NpcBreweryCatalog.by_id(str(p["works_at"])).get("name", "their brewery"))
		out.append({"id": "poach", "label": "Try to poach them from %s" % bn,
			"hint": "%s · %s — the warmer they are, the better your odds" % [ROLE_NAME.get(str(p.get("role", "")), "Worker"), poach_odds_label(pid)],
			"ready": today >= int(cool.get("poach", -1))})
	elif str(p.get("kind", "")) == "seeker" or bool(p.get("poached", false)):
		if not bool(p.get("on_file", false)):
			out.append({"id": "interview", "label": "Offer an interview", "hint": "%s — lands on your Hiring list" % ROLE_NAME.get(str(p.get("role", "")), "Worker"),
				"ready": today >= int(cool.get("interview", -1))})
	return out


func poach_chance(pid: String) -> float:
	var p := person(pid)
	if p.is_empty() or str(p.get("works_at", "")) == "":
		return 0.0
	var b: Dictionary = NpcBreweryCatalog.by_id(str(p["works_at"]))
	var ch := 0.08 + float(p.get("warmth", 0.0)) / 160.0
	var br = get_node_or_null("/root/BrewerRelations")
	if br and br.has_method("get_rapport"):
		var rp: float = float(br.get_rapport(str(b.get("brewer", ""))))
		if rp < -20.0:
			ch += 0.08   # unhappy shop
	if int(b.get("bh", 15)) >= 100:
		ch -= 0.06       # big shops pay better
	return clampf(ch, 0.03, 0.85)


func poach_odds_label(pid: String) -> String:
	var c := poach_chance(pid)
	return "long shot" if c < 0.25 else ("fair odds" if c < 0.5 else "good odds")


func thread(pid: String) -> Array:
	return threads.get(pid, [])


func _say(pid: String, from: String, text: String) -> void:
	if not threads.has(pid):
		threads[pid] = []
	threads[pid].append({"from": from, "text": text, "day": _today()})
	while threads[pid].size() > 30:
		threads[pid].pop_front()


## Send a DM. action = thanks | invite | poach | interview. ~2 minutes.
func message(pid: String, action: String) -> Dictionary:
	var p := person(pid)
	if p.is_empty():
		return {"ok": false, "text": "You can only message real accounts."}
	var opt: Dictionary = {}
	for o: Dictionary in dm_options(pid):
		if str(o["id"]) == action:
			opt = o
	if opt.is_empty() or not bool(opt.get("ready", false)):
		return {"ok": false, "text": "Give it a few days before asking again."}
	_spend(REPLY_MINUTES)
	var today := _today()
	var cool: Dictionary = p.get("dm_cool", {})
	p["dm_cool"] = cool
	var warmth := float(p.get("warmth", 0.0))
	var fam := BreweryReputation.family_display(str(p.get("fav", "hoppy"))).to_lower()
	match action:
		"thanks":
			_say(pid, "you", "Hey, thanks for the support — means a lot!")
			_say(pid, "them", L.pick(_rng, L.DM_THANKS_BACK))
			_warm(pid, 4.0, false)
			cool["thanks"] = today + 5
			return {"ok": true, "text": "%s warmed up to you." % str(p["name"])}
		"invite":
			_say(pid, "you", "Come by the taproom this week — your first pint's on us.")
			cool["invite"] = today + 7
			var yes := _rng.randf() < clampf(0.2 + warmth / 100.0, 0.1, 0.95)
			if yes:
				var snob := str(p.get("kind", "")) in ["snob", "whale"]
				_say(pid, "them", L.fill(L.pick(_rng, L.DM_SNOB_YES if snob else L.DM_INVITE_YES), {"fam": fam}))
				_schedule_visit(pid, today + _rng.randi_range(1, 2), "")
				_warm(pid, 3.0, false)
				return {"ok": true, "text": "%s is coming by in the next couple of days." % str(p["name"])}
			_say(pid, "them", L.pick(_rng, L.DM_INVITE_MAYBE))
			return {"ok": true, "text": "%s didn't commit. Warm them up a bit more." % str(p["name"])}
		"poach":
			return _poach(p, cool, today)
		"interview":
			_say(pid, "you", "We'd love to have you in for an interview.")
			_say(pid, "them", L.pick(_rng, L.DM_SEEKER_YES))
			cool["interview"] = today + 30
			var ok := _file_candidate(p)
			if ok:
				p["on_file"] = true
				return {"ok": true, "text": "%s is on your Hiring list (on file) — hire them from the Staff screen." % str(p["name"])}
			return {"ok": false, "text": "Couldn't add them to the Hiring list."}
	return {"ok": false, "text": "?"}


func _poach(p: Dictionary, cool: Dictionary, today: int) -> Dictionary:
	var pid := str(p["id"])
	var bid := str(p.get("works_at", ""))
	var b: Dictionary = NpcBreweryCatalog.by_id(bid)
	var bname := str(b.get("name", "their brewery"))
	_say(pid, "you", "Ever think about a change? We'd love to have you on our team.")
	cool["poach"] = today + 14
	if _rng.randf() < poach_chance(pid):
		_say(pid, "them", L.pick(_rng, L.DM_POACH_YES))
		p["works_at"] = ""
		p["poached"] = true
		p["bio"] = "Between gigs. Ex-%s." % bname
		_rapport(bid, -8.0, false)
		var ok := _file_candidate(p)
		p["on_file"] = ok
		return {"ok": true, "text": "%s is leaving %s! They're on your Hiring list (on file). %s won't be thrilled." % [
			str(p["name"]), bname, str(b.get("brewer", "Their brewer"))]}
	_say(pid, "them", L.fill(L.pick(_rng, L.DM_POACH_NO), {"brewery": bname}))
	_warm(pid, -5.0, false)
	if _rng.randf() < 0.2:
		_say(pid, "them", L.pick(_rng, L.DM_POACH_TOLD))
		_rapport(bid, -4.0, false)
		return {"ok": true, "text": "%s said no — and %s heard about it." % [str(p["name"]), str(b.get("brewer", "their boss"))]}
	return {"ok": true, "text": "%s said no. Maybe if they knew you better." % str(p["name"])}


## Puts a person on HiringState's "on file" list as a real Candidate.
func _file_candidate(p: Dictionary) -> bool:
	var roster = get_node_or_null("/root/StaffRoster")
	var hs = get_node_or_null("/root/HiringState")
	if roster == null or hs == null or not roster.has_method("generate_candidate"):
		return false
	var tracks: Array = ROLE_TRACKS.get(str(p.get("role", "")), [])
	var emp = roster.generate_candidate(-1, hash(str(p.get("name", ""))) & 0x7fffffff, tracks)
	if emp == null:
		return false
	emp.employee_name = str(p.get("name", emp.employee_name))
	var c = Candidate.create(emp, "social", "", _today(), false)
	c.on_file_until = _today() + int(hs.FILE_DAYS)
	hs.on_file.append(c)
	if hs.has_signal("candidate_filed"):
		hs.candidate_filed.emit(emp.employee_name)
	return true


# ═════════════════════════════════════════════════════════════════════════════
#  Warmth → visits → regulars, and tags
# ═════════════════════════════════════════════════════════════════════════════

func _schedule_visit(pid: String, day: int, tag_from: String) -> void:
	for v: Dictionary in pending_visits:
		if str(v.get("pid", "")) == pid:
			return
	pending_visits.append({"pid": pid, "day": day, "tag_from": tag_from, "tries": 0})


## Named guests expected tonight (CustomerSpawner adds them to the night's crowd).
func extra_guests_today() -> int:
	var n := 0
	for v: Dictionary in pending_visits:
		if int(v.get("day", 0)) == _today():
			n += 1
	return n


## +regularity for the taproom crowd: each Regular you've won online adds a little.
func regular_bonus() -> float:
	var n := 0
	for p: Dictionary in people:
		if bool(p.get("regular", false)):
			n += 1
	return minf(0.3, n * 0.03)


func regulars() -> Array:
	var out: Array = []
	for p: Dictionary in people:
		if bool(p.get("regular", false)):
			out.append(p)
	return out


func _resolve_visits(day: int, fb: Array) -> void:
	var serves: Array = _tonight.get("serves", [])
	var keep: Array = []
	var you := _you_name()
	for v: Dictionary in pending_visits:
		if int(v.get("day", 0)) > day:
			keep.append(v)
			continue
		var p := person(str(v.get("pid", "")))
		if p.is_empty():
			continue
		if serves.is_empty():
			v["tries"] = int(v.get("tries", 0)) + 1
			v["day"] = day + 1
			if int(v["tries"]) < 3:
				keep.append(v)
			continue
		var e: Dictionary = serves[_rng.randi() % serves.size()]
		var sat := float(e.get("sat", 60.0))
		var beer := {"name": str(e.get("served", "beer")), "style": str(e.get("served", ""))}
		var bname := str(e.get("served", "beer"))
		var good := sat >= 65.0
		p["visits"] = int(p.get("visits", 0)) + 1
		p["last_visit"] = day
		var stars := snappedf(clampf(sat / 20.0, 0.5, 5.0), 0.25)
		var kind := str(p.get("kind", ""))
		if str(v.get("tag_from", "")) != "" or kind in ["snob", "whale"]:
			# A verdict post — the tagged snob/whale has big reach.
			var lines: Array = L.SNOB_VERDICT_GOOD if good else L.SNOB_VERDICT_BAD
			_person_post(p, day, "verdict", L.fill(L.pick(_rng, lines), {"you": you, "beer": bname}), {}).merge(
				{"about_you": true, "stars": stars, "likes": _rng.randi_range(40, 120)}, true)
			var b := str(p.get("borough", "the_heights"))
			if good:
				_sm_add("cred", b, 4.0); _sm_add("hype", b, 4.0); _sm_add("followers", b, 15.0)
				fb.append({"tone": "good", "text": "📱 %s (%s) visited and gave you a great write-up — big reach." % [p["name"], KIND_LABEL.get(kind, "")]})
			else:
				_sm_add("cred", b, -3.0)
				fb.append({"tone": "bad", "text": "📱 %s (%s) visited and wasn't impressed. Ouch." % [p["name"], KIND_LABEL.get(kind, "")]})
		else:
			var tok := {"you": you, "beer": bname, "brewery": you, "style": "", "stars": stars,
				"note": L.pick(_rng, L.CHECKIN_NOTE_GOOD if good else L.CHECKIN_NOTE_BAD)}
			var post := _person_post(p, day, "checkin", L.fill(L.pick(_rng, L.CHECKIN), tok), {})
			post["about_you"] = true
			post["stars"] = stars
		if good:
			_warm(str(p["id"]), 4.0, false)
			p["good_visits"] = int(p.get("good_visits", 0)) + 1
			if not bool(p.get("regular", false)) and int(p["good_visits"]) >= REGULAR_VISITS:
				p["regular"] = true
				_person_post(p, day, "regular", L.fill(L.pick(_rng, L.NEW_LOCAL), {"you": you}), {})["about_you"] = true
				fb.append({"tone": "good", "text": "📱 %s is now a REGULAR at your taproom." % p["name"]})
			# Tag a snob / whale.
			if kind in ["fan", "local", "tourist", "collector"] and _rng.randf() < 0.35:
				var sw := _people_of(["snob", "whale"])
				if not sw.is_empty():
					var tgt: Dictionary = sw[_rng.randi() % sw.size()]
					_person_post(p, day, "tag", L.fill(L.pick(_rng, L.VISIT_TAG), {"you": you, "beer": bname,
						"praise": L.pick(_rng, L.PRAISE), "tag": str(tgt.get("handle", ""))}), {})["about_you"] = true
					_schedule_visit(str(tgt["id"]), day + _rng.randi_range(1, 3), str(p["id"]))
					fb.append({"tone": "good", "text": "📱 %s tagged %s (%s) — expect a visit." % [p["name"], tgt["handle"], KIND_LABEL.get(str(tgt.get("kind", "")), "")]})
		else:
			_warm(str(p["id"]), -6.0, false)
	pending_visits = keep


func _plan_visits(day: int) -> void:
	for p: Dictionary in people:
		var pid := str(p.get("id", ""))
		var w := float(p.get("warmth", 0.0))
		if w < VISIT_WARMTH or str(p.get("kind", "")) in ["troll"]:
			continue
		var gap := day - int(p.get("last_visit", -99))
		var reg := bool(p.get("regular", false))
		if gap < (3 if reg else 5):
			continue
		if _rng.randf() < (0.5 if reg else 0.25 + (w - VISIT_WARMTH) / 100.0):
			_schedule_visit(pid, day + _rng.randi_range(1, 3), "")


# ═════════════════════════════════════════════════════════════════════════════
#  Nightly
# ═════════════════════════════════════════════════════════════════════════════

## Called by end_day_hud each night (after SocialMediaState.process_day). Returns
## {"feedback": [...]} lines for the "Word on the street" section.
func process_day(sres: Dictionary = {}) -> Dictionary:
	ensure_ready()
	var today := _today()
	var fb: Array = []
	_sync_your_posts()
	var before := seq
	_sim_breweries(today)
	_sim_people(today, not (_tonight.get("serves", []) as Array).is_empty())
	_crowd_posts(today)
	_resolve_visits(today, fb)
	_plan_visits(today)
	fb.append_array(_follow_gossip(today))
	fb.append_array(_birding_blabs(today))
	fb.append_array(_birding_posts(today))
	# Broken promises draw a nitpicker onto the post that made them.
	for pr in sres.get("broken", []):
		var mine := _latest_your_post()
		var trolls := _people_of(["troll"])
		if not mine.is_empty() and not trolls.is_empty():
			var t: Dictionary = trolls[_rng.randi() % trolls.size()]
			_add_comment(mine, {"who_kind": "person", "who": str(t["id"]), "name": str(t["name"]),
				"text": L.fill(L.pick(_rng, L.NIT["promise"]), {"beer": str((pr as Dictionary).get("beer", "it"))}),
				"tone": "nit", "nit": "promise", "reply_key": "promise", "right": true, "replied": "", "ignored": false})
	# Stale kegs tonight → a nitpick on your newest post.
	var stale := false
	for e: Dictionary in _tonight.get("serves", []):
		if float(e.get("keg_days", 0.0)) >= 35.0:
			stale = true
	if stale and _rng.randf() < 0.5:
		var mine2 := _latest_your_post()
		var tr := _people_of(["troll"])
		if not mine2.is_empty() and not tr.is_empty():
			var t2: Dictionary = tr[_rng.randi() % tr.size()]
			_add_comment(mine2, {"who_kind": "person", "who": str(t2["id"]), "name": str(t2["name"]),
				"text": L.pick(_rng, L.NIT["stale"]), "tone": "nit", "nit": "stale", "reply_key": "stale", "right": true,
				"replied": "", "ignored": false})
	# Comments on everything new (incl. your posts from today).
	for p: Dictionary in feed:
		if int(p.get("pid", 0)) > before or (str(p.get("author_kind", "")) == "you" and not bool(p.get("commented", false))):
			_comment_round(p)
	for p: Dictionary in feed:
		if today - int(p.get("day", today)) <= 3:
			p["likes"] = int(p.get("likes", 0)) + _rng.randi_range(0, 4)
	fb.append_array(_ignore_old_nits(today))
	var nits := open_nits().size()
	if nits > 0:
		fb.append({"tone": "neutral", "text": "📱 %d nitpick%s waiting on your posts (Marketing → Feed)." % [nits, "" if nits == 1 else "s"]})
	_trim_feed()
	_tonight = {}
	feed_changed.emit()
	return {"feedback": fb}


func _latest_your_post() -> Dictionary:
	for i in range(feed.size() - 1, -1, -1):
		if str(feed[i].get("author_kind", "")) == "you":
			return feed[i]
	return {}


# ═════════════════════════════════════════════════════════════════════════════
#  Queries for the screen
# ═════════════════════════════════════════════════════════════════════════════

## filter: all | following | you | about_you
func posts(filter: String = "all", limit: int = 60) -> Array:
	ensure_ready()
	var out: Array = []
	for i in range(feed.size() - 1, -1, -1):
		var p: Dictionary = feed[i]
		var ak := str(p.get("author_kind", ""))
		var ok := true
		match filter:
			"following":
				ok = (ak == "brewery" and bool(breweries.get(str(p.get("author_id", "")), {}).get("followed", false))) \
					or (ak == "person" and bool(person(str(p.get("author_id", ""))).get("followed", false)))
			"you": ok = ak == "you"
			"about_you": ok = bool(p.get("about_you", false))
		if ok:
			out.append(p)
		if out.size() >= limit:
			break
	return out


func posts_by(author_kind: String, author_id: String, limit: int = 20) -> Array:
	var out: Array = []
	for i in range(feed.size() - 1, -1, -1):
		var p: Dictionary = feed[i]
		if str(p.get("author_kind", "")) == author_kind and str(p.get("author_id", "")) == author_id:
			out.append(p)
			if out.size() >= limit:
				break
	return out


func post_by_id(pid: int) -> Dictionary:
	for p: Dictionary in feed:
		if int(p.get("pid", 0)) == pid:
			return p
	return {}


func _comment(post: Dictionary, cid: int) -> Dictionary:
	for c: Dictionary in post.get("comments", []):
		if int(c.get("cid", 0)) == cid:
			return c
	return {}


## A picture for beer posts by rivals / people (an outdoor backdrop + a pour of the beer).
func photo_for(post: Dictionary) -> Dictionary:
	if post.get("photo_data") is Dictionary and not (post["photo_data"] as Dictionary).is_empty():
		return post["photo_data"]
	var beer: Dictionary = post.get("beer", {})
	if beer.is_empty() or not bool(post.get("photo", false)):
		return {}
	var r := RandomNumberGenerator.new()
	r.seed = int(post.get("pid", 1)) * 7919
	var bd: String = RIVAL_BACKDROPS[r.randi() % RIVAL_BACKDROPS.size()]
	var ph := PostPhoto.new_photo({"name": str(beer.get("name", "")), "style": str(beer.get("style", "")),
		"srm": float(beer.get("srm", 6)), "glass_id": str(beer.get("glass_id", "shaker_pint")), "packaged": false},
		bd, r.randi_range(10, 18))
	ph["caption"]["text"] = ""
	return ph


# ═════════════════════════════════════════════════════════════════════════════
#  Helpers
# ═════════════════════════════════════════════════════════════════════════════

func _add_post(p: Dictionary) -> Dictionary:
	seq += 1
	p["pid"] = seq
	if not p.has("comments"):
		p["comments"] = []
	feed.append(p)
	return p


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("total_day_count"):
		return int(tm.total_day_count())
	return 0


func _spend(mins: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(mins)


func _sm_add(which: String, borough: String, amt: float) -> void:
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm == null:
		return
	var d = sm.get(which)
	if d is Dictionary:
		var cap := -1.0 if which == "followers" else 100.0
		sm._add(d, borough if borough != "" else "the_heights", amt, cap)


func _your_home_borough() -> String:
	return "the_heights"


func _brewer_name(bid: String) -> String:
	return str(NpcBreweryCatalog.by_id(bid).get("brewer", "They"))


func _roll_caps() -> void:
	var t := _today()
	if _caps_day != t:
		_caps_day = t
		_caps.clear()


## Rapport with a rival brewery's brewer. Positive gains are capped per day. Returns the gain.
func _rapport(bid: String, amt: float, capped: bool = true) -> float:
	var br = get_node_or_null("/root/BrewerRelations")
	var bn := _brewer_name(bid)
	if br == null or bn == "" or bn == "They":
		return 0.0
	var g := amt
	if capped and amt > 0.0:
		_roll_caps()
		var used := float(_caps.get("rap:" + bn, 0.0))
		g = minf(amt, maxf(0.0, RAPPORT_DAILY_CAP - used))
		_caps["rap:" + bn] = used + g
	if g != 0.0:
		br.adjust_standing(bn, g)
	return g


func _warm(pid: String, amt: float, capped: bool = true) -> void:
	var p := person(pid)
	if p.is_empty():
		return
	var g := amt
	if capped and amt > 0.0:
		_roll_caps()
		var used := float(_caps.get("warm:" + pid, 0.0))
		g = minf(amt, maxf(0.0, WARMTH_DAILY_CAP - used))
		_caps["warm:" + pid] = used + g
	p["warmth"] = clampf(float(p.get("warmth", 0.0)) + g, 0.0, 100.0)


func _warm_kind(kinds: Array, amt: float) -> void:
	for p: Dictionary in _people_of(kinds):
		p["warmth"] = clampf(float(p.get("warmth", 0.0)) + amt, 0.0, 100.0)


# ═════════════════════════════════════════════════════════════════════════════
#  Save
# ═════════════════════════════════════════════════════════════════════════════

func cattiness_tier() -> int:
	return Cattiness.tier_for_count(catty_count)

func _note_catty() -> void:
	catty_count += 1

func get_save_data() -> Dictionary:
	return {"seed": seed, "people": people.duplicate(true), "breweries": breweries.duplicate(true),
		"feed": feed.duplicate(true), "threads": threads.duplicate(true), "visits": pending_visits.duplicate(true),
		"seq": seq, "mirrored": _mirrored_hids.duplicate(), "catty_count": catty_count, "bird_talk": bird_talk.duplicate(true), "bird_voices": bird_voices.duplicate()}


func load_save_data(d: Dictionary) -> void:
	seed = int(d.get("seed", 0))
	people = (d.get("people", []) as Array).duplicate(true)
	breweries = (d.get("breweries", {}) as Dictionary).duplicate(true)
	feed = (d.get("feed", []) as Array).duplicate(true)
	threads = (d.get("threads", {}) as Dictionary).duplicate(true)
	pending_visits = (d.get("visits", []) as Array).duplicate(true)
	seq = int(d.get("seq", 0))
	catty_count = int(d.get("catty_count", 0))
	bird_talk = (d.get("bird_talk", {}) as Dictionary).duplicate(true)
	bird_voices = (d.get("bird_voices", {}) as Dictionary).duplicate()
	_mirrored_hids = (d.get("mirrored", {}) as Dictionary).duplicate()
	# JSON turns ints into floats — fine for our int() reads everywhere.
	_gen_breweries()   # adds any brewery that's new since the save


func reset() -> void:
	seed = 0
	people.clear(); breweries.clear(); feed.clear(); threads.clear(); pending_visits.clear()
	seq = 0; catty_count = 0; _mirrored_hids.clear(); bird_talk.clear(); bird_voices.clear()
