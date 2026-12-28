# brewers_notebook.gd — Autoload singleton ("BrewersNotebook")
#
# The player's in-game reference guide. Entries unlock as they perform
# brewing actions for the first time. Each entry teaches a concept
# (biotransformation, mash temps, yeast pitching, etc.).
#
# Also tracks first-time tutorial popup dismissals — a simple "don't
# show again" flag per topic so one-time popups stay dismissed across saves.
extends Node

signal entry_unlocked(entry_key: String)

## Where an entry's information came from. THE fairness lever for the research
## system: a player who bet a batch on an unverified blog post made a choice; a
## player who bet it on a Meridian course and got burned was cheated. Provenance
## has to be visible on the entry itself, before anything goes wrong.
## PRACTICE   — learned by doing (always true).
## VERIFIED   — read it, TRIED it, and it worked. Now trusted.
## UNVERIFIED — read it from the web; never put to the test.
## CONTESTED  — sources disagreed; you deferred, truth unknown.
## SUSPICIOUS — read it, TRIED it, and it did NOT work. Probably fake.
enum Provenance { PRACTICE, VERIFIED, UNVERIFIED, CONTESTED, SUSPICIOUS }

## A single notebook entry.
class NotebookEntry:
	var key: String = ""            # Unique ID (e.g. "biotrans_dry_hop")
	var title: String = ""          # Display title
	var category: String = ""       # Category grouping (e.g. "Dry Hopping", "Mashing")
	var body: String = ""           # Multi-line explanation text
	var is_unlocked: bool = false   # Player has discovered this topic
	var is_read: bool = false       # Player has opened and read this entry
	## Where it came from, and the name to show ("BrewNerd420's Brewing Blog").
	var provenance: int = Provenance.PRACTICE
	var source_name: String = ""
	## Set when doubt has been raised but the truth isn't known yet.
	var disputed: bool = false
	## How many times the player has put this advice to the test, and how many
	## of those it held up. The record the player earns for themselves.
	var times_tried: int = 0
	var times_worked: int = 0

	## The badge shown next to the entry title.
	func provenance_badge() -> String:
		match provenance:
			Provenance.PRACTICE:   return "✓ learned by doing"
			Provenance.VERIFIED:   return "✓ verified — you've done it"
			Provenance.SUSPICIOUS: return "✗ suspicious — didn't work"
			Provenance.CONTESTED:  return "⚠ contested"
			Provenance.UNVERIFIED:
				return "⚠ contested" if disputed else "? unverified"
		return ""

	## Unverified claims are rendered in a DIFFERENT VOICE — verified entries
	## assert, unverified ones hedge, and a claim you tried and watched fail
	## says so plainly. The player earns the truth through their own batches.
	func display_body() -> String:
		var tail := ""
		if times_tried > 0:
			tail = "\n\nYou've tried this %d time%s — it held up %d." % \
				[times_tried, "" if times_tried == 1 else "s", times_worked]
		match provenance:
			Provenance.SUSPICIOUS:
				return "%s\n\n✗ You tried this and it didn't work. Treat it as " % body \
					+ "wrong until something proves otherwise." + tail
			Provenance.VERIFIED:
				return body + tail
			Provenance.UNVERIFIED:
				if disputed:
					return "%s\n\n⚠ You have reason to think this is wrong. A course, " % body \
						+ "or someone who knows the work, could settle it." + tail
				return "%s\n\n(Unverified — one source: %s. Try it and see.)" % \
					[body, source_name] + tail
		return body + tail

# ─── All notebook entries ──────────────────────────────────────────────────
var entries: Dictionary = {}   # key → NotebookEntry

# ─── Tutorial popup dismissals ─────────────────────────────────────────────
# Tracks which first-time popups the player has dismissed with "Don't show again"
var dismissed_tutorials: Dictionary = {}   # key → bool

func _ready() -> void:
	_register_entries()
	# Snapshot the built-in keys so save/load can tell them apart from entries
	# the research system creates at runtime.
	for key in entries:
		_registered_keys[key] = true
	entry_unlocked.connect(_show_unlock_toast)


## Register all notebook entries. New entries go here.
func _register_entries() -> void:
	# ── Dry Hopping ──
	_add_entry("biotrans_dry_hop", "Biotransformation Dry Hopping", "Dry Hopping",
		"Biotransformation happens when you add dry hops during active " +
		"fermentation (Day 2-3 for ales, Day 3-4 for lagers). The yeast " +
		"is still working hard at this point, and its enzymes convert hop " +
		"glycosides into more potent aromatic compounds — giving you bigger, " +
		"juicier hop flavor from fewer hops.\n\n" +
		"THE TRADE-OFF:\n" +
		"The hop oils and acids stress the yeast while it's trying to ferment. " +
		"This reduces yeast viability, making it harder to reuse for future batches.\n\n" +
		"• Light biotrans load (~2 lb/bbl): ~5% viability loss — barely noticeable\n" +
		"• Medium load (~3.5 lb/bbl): ~20% viability loss — still repitchable\n" +
		"• Heavy load (~5.5 lb/bbl): ~40% viability loss — risky to repitch\n\n" +
		"Higher generation yeast is more vulnerable to hop stress. A Gen 7+ " +
		"yeast with a heavy biotrans load may not be worth harvesting at all.\n\n" +
		"WHEN TO USE IT:\n" +
		"NEIPAs and heavily dry-hopped IPAs benefit the most. If you're " +
		"planning to repitch the yeast, keep the biotrans load light and " +
		"save the bulk of your dry hops for after harvest.")

	_add_entry("post_harvest_dry_hop", "Post-Harvest Dry Hopping", "Dry Hopping",
		"After you've harvested the yeast, you can still add dry hops " +
		"to the fermentor. The yeast is out of the tank, so there's no " +
		"viability penalty — but without active yeast enzymes, you don't " +
		"get the biotransformation flavor boost.\n\n" +
		"You'll need more hops to achieve the same flavor intensity as a " +
		"biotrans addition. The standard dry hop multiplier is 2× (vs 2.5× " +
		"for biotrans).\n\n" +
		"REMEMBER: all hops absorb beer. The more you add, the more " +
		"volume you lose at transfer. Check your hop load (lb/bbl) in " +
		"Tank Reads to keep an eye on yield.")

	# ── Mashing (placeholder — content TBD) ──
	_add_entry("mash_temperature", "Mash Temperature & Body", "Mashing",
		"(Entry coming soon — will cover how mash temperature affects " +
		"fermentability, body, and sweetness.)")

	# ── Water ──
	_add_entry("brewing_salts", "Brewing Salts", "Water",
		"Salts change your water to suit the beer. Buy them on the computer " +
		"(Supplies) or dig them in the cave.\n\n" +
		"• GYPSUM: crisp, dry bitterness. West Coast IPAs, pale ales, bitters.\n" +
		"• CALCIUM CHLORIDE: soft and round. Hazy IPAs, wheat beers, ambers.\n" +
		"• SODIUM BICARBONATE (BAKING SODA): raises the mash pH. Dark malt makes a mash sour, so " +
		"stouts and porters on town water like it. Pale beers don't.\n\n" +
		"THE PERFECT DOSE: without salt the best a beer can score is 94. Each " +
		"style has a safe range in ppm, and the beer's color (SRM) decides where " +
		"in that range is perfect. Too much costs points. Taste each batch, and your " +
		"notes narrow it down.\n\n" +
		"WHAT'S IN YOUR WATER: spring and well water already holds some salt, and it " +
		"changes with the season and the week. Measure the hot liquor tank before a " +
		"brew and the number goes in your brew log. Skip it and the beer is just as " +
		"good, but your notes can only guess.\n\n" +
		"SOURS are different. Salts don't help them, so their last points come from " +
		"somewhere else:\n" +
		"• Quick sours: the right pH. Each style has its own, and a sweeter beer can be " +
		"more sour. With fruit in it, make the beer as sweet as the fruit.\n" +
		"• Barrel-aged sours: the right age, enough wood but not too much, a barrel spot " +
		"that isn't too hot and dry, and blending young beer with old.\n\n" +
		"BARREL-AGED STOUTS don't need salts either. Once one is done fermenting, " +
		"fill 53-gal barrels straight from the fermenter. Rack them in your cave or on a brewery " +
		"barrel rack, and leave them for months. Then pour them into a bright tank. In the cave, a lively spot near an opening gives wood fast, deep rock is slow, " +
		"and damp spots taste of the cave. In the brewery, a wall gives more wood than the " +
		"middle of the floor, and the door and the sunny south and west walls are too dry.")
	_add_entry("peak_freshness", "Peak Freshness", "Packaging",
		"Every beer has a best time to drink it, counted from the day it goes " +
		"into the bright tank. Only a beer at its peak gets all the points over 94.\n\n" +
		"• Hazy and wet-hopped IPAs: the first 14 days\n" +
		"• Other IPAs, pale ales and wheat beers: the first 21 days\n" +
		"• Lagers, ambers, stouts and porters: the first 42 days\n" +
		"• Barleywines, old ales and strong Belgians: day 28 to day 168\n" +
		"• Quick sours: the first 84 days. Barrel-aged sours: the first year\n\n" +
		"Cases in a cold box age at half speed. Count back from the FEST to pick " +
		"your brew day.")

	_add_entry("hard_seltzer", "Hard Seltzer", "Recipes",
		"Sugar water with yeast in it, made to taste of whatever you add. No malt, " +
		"no hops, no mash: boil it 10 minutes and knock it out.\n\n" +
		"SUGAR alone starves most yeast. TURBO yeast brings its own nutrient, so pitch that " +
		"at knockout. With any other yeast, buy yeast nutrient too. A soft, crisp water keeps it clean.\n\n" +
		"FLAVOR goes in cold, once the yeast is done, and it's most of the score:\n" +
		"• Real fruit adds color and calories.\n" +
		"• Flavoring adds neither. Better ones score higher, and take less.\n" +
		"• Bought flavoring makes a good seltzer. For a great one, make your own, get the amount " +
		"just right, and brew it until you know it by heart. Even then a seltzer is a simple drink: " +
		"a little over 90 is as good as they get.\n" +
		"• Every seltzer has a sweet spot. Bold flavors like mint and citrus need less, " +
		"soft ones like melon need more, and so does a stronger seltzer.\n\n" +
		"• The blending table (Computer, Flavors) mixes two to four into one you name. Its spider " +
		"chart shows the taste move as you change the percents.\n" +
		"• Your own, steeped from fruit, can be the best there is: four weeks in the jar, " +
		"fresh fruit picked ripe, and wild fruit in its own season. Greenhouse fruit is " +
		"never in season.\n\n" +
		"Add a little, brew it again, and read the first taste in the brew log.")

	# ── Recipes ──
	_add_entry("recipe_basics", "Building a Recipe", "Recipes",
		"Pick the STYLE first. Everything else hangs off it.\n\n" +
		"GRAIN is the body and the sugar. More grain, more sugar, more alcohol.\n\n" +
		"HOPS do different jobs depending on when they go in:\n" +
		"• Start of the boil: bitterness. The longer they boil, the more bitter.\n" +
		"• End of the boil + whirlpool: hop flavor.\n" +
		"• Dry hop (in the fermentor): hop aroma, barely any bitterness.\n\n" +
		"YEAST turns the sugar into alcohol and adds its own character. Pacific " +
		"Hoppy is a clean American ale yeast.\n\n" +
		"Late hops and dry hops are for pale ales and IPAs. Stouts and porters " +
		"are about malt and water: bitter them at the start of the boil and " +
		"leave it there.\n\n" +
		"If you're dry hopping, plan it in the recipe even if it goes in days later, so the " +
		"tank holds itself ready for it.")

	# ── Learning ──
	_add_entry("learning_paths", "How You Get Better", "Learning",
		"DOING it teaches you, but only so far. Practice alone stops improving " +
		"you after a while.\n\n" +
		"RESEARCH (computer → Research):\n" +
		"• Skim: free and fast, but articles can be wrong. Test what you read.\n" +
		"• Deep dive: most of a day, catches the bad advice, teaches you more.\n" +
		"• Institute: costs money and a full day, and it's right.\n\n" +
		"ASK A BREWER: the best teachers in town, but they only teach the deep " +
		"stuff once they like you.\n\n" +
		"Everything you learn lands in this notebook. The skill trees on the " +
		"computer show where you stand.")

	# ── Cellar ──
	_add_entry("tank_reads", "Reading the Tank", "Cellar",
		"Open Tank Reads on a fermentor every day.\n\n" +
		"GRAVITY going DOWN means the yeast is eating sugar and making " +
		"alcohol. When it stops dropping, fermentation is done. If it stops " +
		"too early, something's wrong.\n\n" +
		"TEMPERATURE should hold steady. The tank warms itself up for the " +
		"diacetyl rest near the end, then cools for the yeast to drop.\n\n" +
		"Every read also teaches you how that yeast strain behaves.")

	# ── Taproom ──
	_add_entry("taproom_service", "Running the Taproom", "Taproom",
		"Flip the sign by the door to open. While the taproom is open, the " +
		"brewhouse is off limits.\n\n" +
		"SERVICE: Table service (you walk to them) on slow nights, order at " +
		"the bar (they come to you) when it's packed. Saturday is always the " +
		"biggest night.\n\n" +
		"POURING: tilt the glass, pour down the side, straighten at the end " +
		"for about a finger of head. Too much foam, no foam, overpours and " +
		"short pours all cost you. The right glass helps.\n\n" +
		"CUSTOMERS each want a style. Serve the closest beer you have. Make " +
		"them wait too long and they walk out. Happy guests tip and rate you " +
		"well, and the reviews come in the next morning.")

	# ── Farming ──
	_add_entry("hop_yard_care", "Caring for the Hop Yard", "Farming",
		"Hops come back every year. Keep them alive and they pay you.\n\n" +
		"WATER: hops drink about half again what barley does. Rain waters " +
		"for you; hot, dry days dry them out twice as fast. Hold Q near the " +
		"plants to water. Missed days shrink the harvest.\n\n" +
		"FORECAST: check the 5-day forecast on the computer every morning.\n\n" +
		"RIPENESS: a cone keeps developing after it turns ripe. About 2 days " +
		"after ripe is the best pick. Too early is grassy; a week late it " +
		"goes papery and cheesy.\n\n" +
		"QUICK-GROW: $30 a plant, grows about a quarter faster. Put it on " +
		"while the plant is still growing.")

	# ── Packaging ──
	_add_entry("bright_tank_kegging", "Bright Tank & Kegging", "Packaging",
		"The fermentor makes beer; the BRIGHT TANK finishes it. Transfer the " +
		"beer over (clean tank!), where it clears.\n\n" +
		"CARBONATION: Force Carbonate pushes CO2 in. Every style has a range: " +
		"stouts low and soft, pales in the middle, Belgians high and lively. " +
		"Too low pours flat; too high pours all foam.\n\n" +
		"KEGS go on your taps and to bars, and come back to be refilled. " +
		"CASES go to shops and out the door with customers. You'll want both.")

	# ── Business ──
	_add_entry("hiring_staff", "Hiring & the Weekly Plan", "Business",
		"Hire for the hole in your week, not the fun part.\n\n" +
		"Computer → Staff Board: post a job. Applicants arrive in a day or " +
		"two; interview them before they lose interest. Every question costs " +
		"time, and you only learn what you ask about.\n\n" +
		"Unhappy staff don't announce it. They leave. Notice, and talk to them.\n\n" +
		"Computer → The Week Ahead: plan who does what each day. Plan on Sunday " +
		"so Saturday doesn't surprise you.")
	_add_entry("social_media_basics", "Social Media", "Business",
		"Computer → Marketing → Social Media. Pick a post and the part of town " +
		"that sees it. The Heights likes new and weird, Crystal Oasis likes " +
		"fancy, Clonewood likes a lager.\n\n" +
		"Post what's ON TAP. A post is a promise: people come for that beer, " +
		"and they remember if it isn't there.")

	# ── Outdoors ──
	_add_entry("cave_basics", "The Cave", "Cave",
		"BEAMS: rock near a beam holds; far from one it starts to give. Beam " +
		"as you go. A dig takes ~15 min, a beam ~20, clearing a collapse ~90.\n\n" +
		"GAS: deeper pockets can knock you out. You wake at the brewery the " +
		"next morning, a day lost. Stay shallow until you carry air kegs.\n\n" +
		"SWINGING: hold the dig button to keep going. Or tap in time: press " +
		"again just as the pick lands for a clean strike, 10 min instead of 15.\n\n" +
		"THE DARK: you only see where your lamp has been. It lights less in " +
		"the deep floors, and less again when the battery is low.\n\n" +
		"CAVERNS: sealed pockets of wild yeast, each with its own flavor. " +
		"Bright notes near the entrance, funkier deeper. Follow the smell: " +
		"the corner of the screen says which way it comes from. Close by, " +
		"pale bloom grows on the rock. The way in is where it's thickest.\n\n" +
		"ECHO FORK: made at the metal shop (4 copper + 1 plank). Strike it " +
		"and wild yeast rings back through the rock, or any metal you've " +
		"already dug a piece of. The fine one hears further, and through " +
		"one floor.\n\n" +
		"ORE: copper and quartz near the top; iron, nickel and limestone deeper.\n\n" +
		"Cave yeast NEVER comes into the brewhouse. It infects clean beer.\n\n" +
		"Be out by taproom time.")
	_add_entry("cave_yeast_vents", "The OG's Yeast Vents", "Cave",
		"The OG's dream: pipe the cave's yeasty air up into the Sour " +
		"Warehouse. The Cave Entrance Manifold and the warehouse's Air Intake " +
		"Manifold are his. The pipes between are yours to lay.\n\n" +
		"LAYING PIPE: walk into a Wild Yeast Cavern and it offers to pipe it " +
		"back to your network through tunnels you've dug. 1 pipe a square; " +
		"corners, T's and the cavern's own valve are free. Short on pipe? It " +
		"lays what it can and finishes next visit.\n\n" +
		"BLENDING: every piped cavern blows at once. Each cavern's valve sets " +
		"its share (0-100%), so 25% White Grape + 75% Citrus is a choice, not " +
		"an accident. A valve on the main line turns the whole air down.\n\n" +
		"WHO DRINKS IT: the coolship most (one night does most of it), " +
		"foeders slowly over a season, barrels a little, and packaging day a " +
		"last light touch.\n\n" +
		"THE COOLSHIP: a wide, shallow pan. Hot wort goes in at the end of " +
		"brew day and sits open overnight. It cools by itself while wild " +
		"yeast and bacteria fall in from the air. Rack it to a foeder the " +
		"next day. Three nights or more in the pan turns it to vinegar.\n\n" +
		"SIZES: one coolship batch fills one foeder, so both come in the " +
		"brewhouse sizes (5 to 250 BBL). Build bigger ones at the computer " +
		"(Equipment → Sour Warehouse). A batch too big for the coolship " +
		"waits at the transfer panel until it has room. The blending tank " +
		"starts at 15 BBL; build it bigger too, to blend a whole big foeder.\n\n" +
		"SUMMER COOLSHIPPING: the old rule is cold nights only (62°F or " +
		"below over the pan). Cave air is cold all year: 56°F on the Main " +
		"Entrance Floor, 1°F colder each floor down (33°F at the bottom) " +
		"and 3°F warmer each floor up. With " +
		"several caverns open, the air is a mix, weighted by each valve's " +
		"flow. While the vents blow, the warehouse stays cool at night even " +
		"in summer. Shallow air takes the edge off a heat wave; deep air " +
		"beats it. " +
		"The coolship menu tells you tonight's temperature over the pan.\n\n" +
		"THE ROOM: inside the Sour Warehouse it's as hot or cold as outside, " +
		"unless the vents are blowing: then it's pulled toward the cave " +
		"air. It never freezes in there, though. That sets how fast " +
		"barrels sour and bottles condition.\n\n" +
		"COLD AIR PULLS OAK: wood breathes. Each time the room warms, beer " +
		"soaks into the staves; each time it cools, it's pushed back out. " +
		"Every day you switch the vents on or off (or blend in warmer or " +
		"colder air) swings the room, and every foeder and barrel pulls more " +
		"wood. Deeper, colder air swings it harder. A steady line doesn't " +
		"swing it at all. Brewing a new coolship beer is a swing for " +
		"everything already aging, plus that day's wild yeast. No two beers " +
		"age quite alike.\n\n" +
		"Switch the vents on at either manifold (1 battery = 3 days).")
	_add_entry("forest_basics", "The Forest", "Forest",
		"OAK: time your swing; a clean hit beats wild ones. Trees regrow " +
		"slowly. Take a little, often; overcutting thins the canopy.\n\n" +
		"RUBBER TREES: tap them for raw rubber (gaskets, seals).\n\n" +
		"FORAGE wild herbs as you walk.\n\n" +
		"CHARRING PIT: a log overnight → charred wood + soda ash. Soda ash, " +
		"quartz and limestone make glass.\n\n" +
		"WATERSHED: water runs downhill to the creek. Low ground stays wetter.")

	# ── Yeast ──
	_add_entry("yeast_harvest", "Harvesting Yeast", "Yeast",
		"Harvest after the tank has cooled ~2 days so the yeast has dropped " +
		"into the cone.\n\n" +
		"The cone drains in layers: dark, chunky TRUB first (dead yeast, hop " +
		"debris, protein — dump it), then CREAMY yeast (live cells — keep it), " +
		"then it thins out into BEER.\n\n" +
		"Line: cone valve → sight glass → T-fitting → one valve to the drain " +
		"hose, one valve to a keg coupler on a CLEAN yeast keg. Open the drain " +
		"first. Switch to the keg when it turns creamy. Close the keg when it " +
		"goes watery. Never both valves open.\n\n" +
		"A perfect harvest pitches TWO more tanks the same size (normal-gravity " +
		"ale). Older generations, early dry hops, sloppy waste-outs and late " +
		"harvests all shrink that. Yeast in a keg is good for 2 days.")
	_add_entry("yeast_pitching", "Yeast Pitching & Cell Counts", "Yeast",
		"Count a sample at the QA lab microscope before brew day. Counted " +
		"yeast can be split across tanks; uncounted yeast goes in whole.\n\n" +
		"Bigger beers need more yeast: a harvest that pitches two normal pales " +
		"may only pitch ONE imperial stout. Lagers need about double.\n\n" +
		"Under-pitch: slow, stressed, off-flavors. Over-pitch: races through, " +
		"flat, no character. Aim for what the brew sheet says.")


func _add_entry(key: String, title: String, category: String, body: String) -> void:
	var entry = NotebookEntry.new()
	entry.key = key
	entry.title = title
	entry.category = category
	entry.body = body
	entries[key] = entry


## Unlock an entry and emit signal (for toast notifications).
func unlock_entry(key: String) -> void:
	if not entries.has(key):
		return
	if entries[key].is_unlocked:
		return
	entries[key].is_unlocked = true
	entry_unlocked.emit(key)
	print("[BrewersNotebook] Entry unlocked: %s" % key)


## Mark an entry as read (player opened it in the notebook UI).
func mark_read(key: String) -> void:
	if entries.has(key):
		entries[key].is_read = true


## Record an entry the player learned from a research article, carrying its
## source with it. Creates the entry if the topic had none.
func record_from_research(key: String, title: String, category: String,
		body: String, provenance: int, source_name: String) -> void:
	if not entries.has(key):
		_add_entry(key, title, category, body)
	var e: NotebookEntry = entries[key]
	e.body        = body
	e.provenance  = provenance
	e.source_name = source_name
	e.disputed    = false
	if not e.is_unlocked:
		e.is_unlocked = true
		entry_unlocked.emit(key)


## Flip an entry to contested — doubt raised, truth not yet known.
func dispute_entry(key: String) -> void:
	if entries.has(key):
		entries[key].disputed = true


## The player put this advice to the test and saw a result. This is the
## practice-verifies-belief loop: read it → unverified; try it and it works →
## verified; try it and it fails → suspicious. An already-verified entry can be
## knocked back to suspicious by a later failure, and vice versa — the label
## always reflects the player's most recent experience, so the truth surfaces
## through their own batches rather than being handed to them.
func record_try_result(key: String, worked: bool) -> void:
	if not entries.has(key):
		return
	var e: NotebookEntry = entries[key]
	e.times_tried += 1
	if worked:
		e.times_worked += 1
	# Practice-sourced knowledge is already true; don't relabel it.
	if e.provenance == Provenance.PRACTICE:
		return
	e.disputed = false
	e.provenance = Provenance.VERIFIED if worked else Provenance.SUSPICIOUS


## Doubt resolved: the entry now carries the truth from a trustworthy source.
func settle_entry(key: String, body: String, source_name: String) -> void:
	if not entries.has(key):
		return
	var e: NotebookEntry = entries[key]
	e.body        = body
	e.disputed    = false
	e.provenance  = Provenance.VERIFIED
	e.source_name = source_name


## Entries the player has reason to doubt — the standing to-do list.
func contested_entries() -> Array:
	var out: Array = []
	for key in entries:
		var e: NotebookEntry = entries[key]
		if e.is_unlocked and (e.disputed or e.provenance == Provenance.CONTESTED):
			out.append(e)
	return out


## Get all unlocked entries, grouped by category.
func get_unlocked_by_category() -> Dictionary:
	var result: Dictionary = {}  # category → Array of NotebookEntry
	for key in entries:
		var e: NotebookEntry = entries[key]
		if not e.is_unlocked:
			continue
		if not result.has(e.category):
			result[e.category] = []
		result[e.category].append(e)
	return result


## Get a specific entry (or null).
func get_entry(key: String) -> NotebookEntry:
	return entries.get(key, null)


## Check if a first-time tutorial popup has been dismissed.
func is_tutorial_dismissed(key: String) -> bool:
	return dismissed_tutorials.get(key, false)


## Dismiss a first-time tutorial popup (player checked "Don't show again").
func dismiss_tutorial(key: String) -> void:
	dismissed_tutorials[key] = true


const SALT_NOTES := 12           # per style
var salt_log: Dictionary = {}     # style → [{ ppm, srm, salt, say, pts }], oldest first
var salt_tips: Dictionary = {}    # style → { brewer: { salt, lo, hi, srm } }, what they told you (SaltTalk)
var _salt_page := ""              # the salts page without your doses

## What a dose did to a beer (`c` = BrewSalts.check). Brews without salt teach nothing, and
## one on water you didn't measure teaches less: all you know is { lo, hi }.
func note_salts(style: String, srm: float, c: Dictionary, water: String = "city", read: bool = true) -> void:
	if not str(c["say"]) in ["low", "high", "right"]:
		return
	var list: Array = salt_log.get(style, [])
	var note := {"ppm": c["ppm"], "srm": srm, "salt": c["salt"], "say": c["say"], "pts": c["pts"]}
	var has := BrewSalts.water_range(str(c["salt"]), water)
	if has[1] > 0.0 and not BrewSalts.is_known(water, read):
		note["lo"] = float(c["added"]) + has[0]
		note["hi"] = float(c["added"]) + has[1]
	list.append(note)
	salt_log[style] = list.slice(-SALT_NOTES)
	unlock_entry("brewing_salts")
	_write_salt_page()

## A brewer told you their numbers. The tightest thing each one said is kept.
func note_salt_tip(style: String, brewer: String, n: Dictionary) -> void:
	var told: Dictionary = salt_tips.get_or_add(style, {})
	var old: Dictionary = told.get(brewer, {})
	if old.is_empty() or float(n["hi"]) - float(n["lo"]) <= float(old["hi"]) - float(old["lo"]):
		told[brewer] = n
	unlock_entry("brewing_salts")
	_write_salt_page()

func _write_salt_page() -> void:
	var e: NotebookEntry = entries.get("brewing_salts")
	if e == null:
		return
	if _salt_page == "":
		_salt_page = e.body
	var t := _salt_page
	if not salt_log.is_empty():
		t += "\n\nYOUR DOSES"
	for style in salt_log:
		t += "\n\n%s" % style
		for n in salt_log[style]:
			var ppm := "%d to %d" % [int(n["lo"]), int(n["hi"])] if n.has("lo") else "%d" % int(n["ppm"])
			t += "\n• SRM %.0f, %s %s ppm: %s" % [float(n["srm"]), BrewSalts.short_name(str(n["salt"])), ppm, BrewSalts.clue(n)]
	if not salt_tips.is_empty():
		t += "\n\nWHAT BREWERS TOLD YOU"
	for style in salt_tips:
		t += "\n\n%s" % style
		for who in salt_tips[style]:
			var n: Dictionary = salt_tips[style][who]
			var said := "%d ppm at SRM %d" % [int(n["lo"]), roundi(n["srm"])] if n["lo"] == n["hi"] else "%d to %d ppm" % [int(n["lo"]), int(n["hi"])]
			if str(n["salt"]) == SaltTalk.DAYS:
				t += "\n• %s: %s days in the barrel" % [who, "%d" % int(n["lo"]) if n["lo"] == n["hi"] else "%d to %d" % [int(n["lo"]), int(n["hi"])]]
				continue
			if str(n["salt"]) == SaltTalk.PH:
				t += "\n• %s: pH %s" % [who, "%.2f" % float(n["lo"]) if n["lo"] == n["hi"] else "%.2f to %.2f" % [float(n["lo"]), float(n["hi"])]]
				continue
			t += "\n• %s: %s, %s" % [who, BrewSalts.short_name(str(n["salt"])).to_lower(), said]
	e.body = t

## Count unread unlocked entries (for badge/notification).
func unread_count() -> int:
	var count: int = 0
	for key in entries:
		var e: NotebookEntry = entries[key]
		if e.is_unlocked and not e.is_read:
			count += 1
	return count


# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	var unlocked: Array = []
	var read_list: Array = []
	for key in entries:
		if entries[key].is_unlocked:
			unlocked.append(key)
		if entries[key].is_read:
			read_list.append(key)
	# Entries created by research don't exist in _register_entries(), so they
	# have to be saved WHOLE — and every entry needs its provenance kept, or
	# a reload would silently launder an unverified claim into a trusted one.
	var provenance: Dictionary = {}
	var dynamic: Dictionary = {}
	for key in entries:
		var e: NotebookEntry = entries[key]
		provenance[key] = {
			"provenance": e.provenance,
			"source_name": e.source_name,
			"disputed": e.disputed,
			"times_tried": e.times_tried,
			"times_worked": e.times_worked,
		}
		if not _is_registered(key):
			dynamic[key] = {
				"title": e.title, "category": e.category, "body": e.body,
			}
	return {
		"unlocked": unlocked,
		"read": read_list,
		"dismissed_tutorials": dismissed_tutorials.duplicate(),
		"provenance": provenance,
		"dynamic": dynamic,
		"salt_log": salt_log.duplicate(true),
		"salt_tips": salt_tips.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	var unlocked: Array = data.get("unlocked", [])
	var read_list: Array = data.get("read", [])
	dismissed_tutorials = data.get("dismissed_tutorials", {})
	salt_log = data.get("salt_log", {})
	salt_tips = data.get("salt_tips", {})
	_write_salt_page()

	# Rebuild research-created entries before applying flags to them.
	for key in (data.get("dynamic", {}) as Dictionary):
		var d: Dictionary = data["dynamic"][key]
		if not entries.has(key):
			_add_entry(key, str(d.get("title", key)), str(d.get("category", "Research")),
				str(d.get("body", "")))

	for key in unlocked:
		if entries.has(key):
			entries[key].is_unlocked = true
	for key in read_list:
		if entries.has(key):
			entries[key].is_read = true

	for key in (data.get("provenance", {}) as Dictionary):
		if not entries.has(key):
			continue
		var p: Dictionary = data["provenance"][key]
		var e: NotebookEntry = entries[key]
		e.provenance   = int(p.get("provenance", Provenance.PRACTICE))
		e.source_name  = str(p.get("source_name", ""))
		e.disputed     = bool(p.get("disputed", false))
		e.times_tried  = int(p.get("times_tried", 0))
		e.times_worked = int(p.get("times_worked", 0))


## Keys defined in _register_entries() — everything else came from research.
var _registered_keys: Dictionary = {}

func _is_registered(key: String) -> bool:
	return _registered_keys.get(key, false)


## Show a brief toast notification when a notebook entry is unlocked.
## Appears at the top of the screen and fades out after 3 seconds.
func _show_unlock_toast(entry_key: String) -> void:
	var entry = entries.get(entry_key, null)
	if entry == null:
		return

	var layer := CanvasLayer.new()
	layer.name = "NotebookToast"
	layer.layer = 95  # Above most UI
	add_child(layer)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.offset_left = -180
	panel.offset_right = 180
	panel.offset_top = 16
	panel.offset_bottom = 70
	layer.add_child(panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(hbox)

	var icon_label := Label.new()
	icon_label.text = "New Notebook Entry!"
	icon_label.add_theme_font_size_override("font_size", 14)
	icon_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.4))
	hbox.add_child(icon_label)

	var title_label := Label.new()
	title_label.text = entry.title
	title_label.add_theme_font_size_override("font_size", 13)
	title_label.add_theme_color_override("font_color", Color(0.85, 0.82, 0.75))
	hbox.add_child(title_label)

	# Fade out after 3 seconds
	var tween := create_tween()
	tween.tween_interval(3.0)
	tween.tween_property(panel, "modulate:a", 0.0, 1.0)
	tween.tween_callback(func(): layer.queue_free())
