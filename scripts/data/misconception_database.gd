# misconception_database.gd
# The TRAP LIBRARY for the Research tab.
#
# Every free-web research article carries one plausible-sounding LIE. The third
# question of a quiz tests whether the player absorbed it. That question is
# SILENT — it doesn't count toward the 0/1/2 score and the player is never told
# they got it wrong. They walk away with "2/2 — good work" and a false belief.
#
# ── Why there are 25 of these and not 171 ────────────────────────────────────
# A trap only works when there's a real procedure with a plausible wrong
# variant. There aren't 171 of those in brewing — there are about 25. Each one
# ATTACHES to however many research topics it's relevant to (the vanilla trap
# serves the Vanilla topic, the Adjuncts family topic, and the Pastry Stout
# style topic), so coverage comes from attachment, not from authoring.
#
# ── The fairness rule ────────────────────────────────────────────────────────
# `protected_by` is a condition the player can satisfy through PLAY. If you've
# actually added vanilla cold after fermentation, you know the article is wrong
# and you dodge the trap automatically. Practice inoculates you against bad
# information — which makes the free-vs-paid choice situational rather than
# "paid is strictly better": research something you've done and free is safe,
# research something you've never touched and you're gambling.
#
# The INSTITUTE version of any article has no trap slot at all — its third
# question is a straight one, so a paid course can never plant a misconception.
class_name MisconceptionDatabase

## Whether this trap's consequence can be wired to existing code.
enum Status {
	LIVE,            # the mechanic exists — wire it now
	NEEDS_SMALL,     # needs a small addition (adjunct timing step)
	NEEDS_MECHANIC,  # the underlying simulation doesn't exist yet
}

class Misconception:
	var id: String = ""
	## The lie, phrased the way a confident blog would phrase it. This text
	## appears verbatim in the free article body — the trap question is
	## answerable from it, which is the point.
	var claim: String = ""
	var truth: String = ""
	## Research topic ids this trap can attach to.
	var topics: Array = []
	## What the player now does wrong, believing the claim.
	var wrong_action: String = ""
	## The mechanical effect, and the code symbol it hangs off.
	var consequence: String = ""
	var hook: String = ""
	## Play experience that makes the player immune to this trap.
	var protected_by: String = ""
	var status: int = Status.LIVE
	## How the player might eventually catch on, short of re-studying.
	var tell: String = ""

static var _all: Array = []


static func _make(p_id: String, claim: String, truth: String, topics: Array,
		wrong_action: String, consequence: String, hook: String,
		protected_by: String, status: int, tell: String) -> Misconception:
	var m = Misconception.new()
	m.id           = p_id
	m.claim        = claim
	m.truth        = truth
	m.topics       = topics
	m.wrong_action = wrong_action
	m.consequence  = consequence
	m.hook         = hook
	m.protected_by = protected_by
	m.status       = status
	m.tell         = tell
	return m


static func _build() -> void:
	_all = [

	# ═══ FERMENTATION & YEAST ════════════════════════════════════════════════

	_make("dry_hop_early_always",
		"Get your dry hops in as early as you can — the longer they're in contact, the more aroma you pull.",
		"A heavy dry-hop load during active fermentation stresses the yeast. Big biotransformation charges cost you viability, and a Gen 7 yeast under a heavy load may not be worth harvesting at all.",
		["process_dry_hopping", "process_fermentation", "style_hazy"],
		"Dumps the full dry-hop charge in during active fermentation, then tries to harvest the yeast.",
		"Yeast viability craters; the harvested cone is barely repitchable.",
		"fermentor_tank.gd biotrans viability loss",
		"Has harvested yeast after a heavy biotransformation dry hop and seen the viability number.",
		Status.LIVE,
		"Harvested yeast keeps coming back unusable and you blame the strain."),

	_make("crash_at_terminal",
		"The moment you hit terminal gravity, crash it. Dropping the yeast early gives you a cleaner, brighter beer.",
		"Yeast reabsorbs diacetyl AFTER it finishes fermenting. Crash before the cleanup phase completes and the butter stays in the beer permanently.",
		["process_fermentation", "process_cellar", "yeast_all"],
		"Crashes the fermentor as soon as gravity flatlines, skipping the diacetyl rest.",
		"diacetyl_at_transfer stays high; the quality calculator marks it as a process fault.",
		"beer_quality_calculator.gd → missed_d_rest / diacetyl_at_transfer",
		"Has completed a D-rest and taken tank reads across the cleanup phase.",
		Status.LIVE,
		"Butterscotch in a beer you were sure fermented perfectly."),

	_make("overpitch_is_safe",
		"When in doubt, pitch more yeast. You can't really overpitch — extra cells just finish faster.",
		"Overpitching gives you a fast, thin, underdeveloped fermentation with flat character. The yeast never has to work, so it never expresses.",
		["process_yeast_handling", "yeast_all", "process_fermentation"],
		"Doubles the pitch on every batch 'for insurance'.",
		"pitch_rate_status reads 'Over'; the beer scores worse than a correctly pitched one.",
		"beer_quality_calculator.gd → pitch_rate_status",
		"Has pitched at an accurate rate using a real cell count and compared the result.",
		Status.LIVE,
		"Beers that finish fast and taste like nothing in particular."),

	_make("yeast_is_immortal",
		"Healthy yeast can be repitched indefinitely. If the cone looks good, it is good.",
		"Each generation accumulates mutation and stress damage. Past roughly Gen 8–10 the strain drifts off its own profile no matter how healthy the cone looks.",
		["process_yeast_handling", "yeast_all"],
		"Repitches the same strain twenty generations deep.",
		"yeast_generation penalty grows in the ingredient-grade score.",
		"beer_quality_calculator.gd → yeast_generation",
		"Has brewed the same recipe at a low and a high generation and compared scores.",
		Status.LIVE,
		"Your house strain slowly stops tasting like itself."),

	_make("lager_yeast_warm_is_fine",
		"Lager yeast ferments fine at ale temperatures — you just get there quicker.",
		"Lager strains throw esters and sulphur when pushed warm. The whole point of the strain is what it does NOT produce, and that only holds cold.",
		["yeast_old_country_lager", "process_fermentation", "style_lagers"],
		"Ferments a pilsner at 68°F to free the tank up sooner.",
		"Ester/phenol expression scales up via the strain's temp_sensitivity; style match drops.",
		"yeast_database.gd → temp_sensitivity + FlavorAssignments.yeast_notes()",
		"Has fermented the same lager strain cold and warm and tasted both.",
		Status.LIVE,
		"Your 'clean' lagers keep coming out fruity."),

	_make("any_clean_yeast_works",
		"A clean neutral yeast works for any style. Yeast choice is mostly marketing.",
		"Yeast is a primary flavour ingredient. A hefeweizen without its phenolic strain isn't a subdued hefeweizen — it isn't one at all.",
		["process_yeast_handling", "yeast_all", "style_all"],
		"Brews everything on one house strain.",
		"yeast_substitution_penalty applied against the target style.",
		"beer_quality_calculator.gd → yeast_substitution_penalty",
		"Has brewed a style with its correct strain and scored it.",
		Status.LIVE,
		"Every beer you make tastes vaguely like the same beer."),

	_make("longer_on_yeast_is_better",
		"Leave it on the yeast as long as you can — extra conditioning time only helps.",
		"Past the cleanup phase the yeast begins to autolyse, giving meaty, rubbery off-flavours. There's a window and then there's damage.",
		["process_fermentation", "process_cellar"],
		"Lets batches sit in the fermentor for weeks after they're finished.",
		"overhold_days accumulates and deducts from the process score.",
		"beer_quality_calculator.gd → overhold_days",
		"Has transferred a batch on time and compared it to one left sitting.",
		Status.LIVE,
		"Older batches taste savoury in a way you can't place."),

	# ═══ MASH & LAUTER ═══════════════════════════════════════════════════════

	_make("mash_hot_for_dry",
		"Mash hotter if you want a drier beer — heat drives the sugars out more completely.",
		"Exactly backwards. Hotter mashing favours alpha-amylase and leaves more unfermentable dextrins, so a hot mash is SWEETER and fuller. Mash cooler for dry.",
		["process_mashing", "process_water_chemistry", "style_all"],
		"Mashes at 158°F chasing a dry finish and gets a sweet, heavy beer.",
		"mash_temp_f pushes body_score the opposite way to the player's intent; style sweetness match fails.",
		"beer_quality_calculator.gd → mash_temp_f / body_score",
		"Has brewed the same grain bill at 148°F and 158°F and compared the finish.",
		Status.LIVE,
		"Your 'dry' beers keep finishing sweet and you blame the yeast."),

	_make("thick_mash_always_better",
		"Always mash thick. Less water means a higher concentration of sugar and better efficiency.",
		"Thickness sets how forgiving your lauter is. A thick mash narrows the safe runoff window dramatically — the bed compacts and channels at flow rates a thin mash shrugs off.",
		["process_mashing", "process_lautering"],
		"Mashes thick on every batch and runs off at the same rate as always.",
		"thickness_drifted and had_stuck_mash fire far more often.",
		"beer_quality_calculator.gd → mash_thickness / thickness_drifted",
		"Has run a lauter at both thick and thin and watched the safe zone change.",
		Status.LIVE,
		"Stuck mashes you can't account for."),

	_make("runoff_fast_saves_time",
		"Open the runoff valve up. The faster you drain, the shorter your brew day — the grain bed doesn't care.",
		"Fast runoff compacts the grain bed and cuts channels through it. Once it's channelled, sparge water bypasses the grain entirely and you've lost both extraction and clarity.",
		["process_lautering"],
		"Runs off wide open to finish early.",
		"had_stuck_mash, lauter_stuck_count up; lauter_clarity down.",
		"lauter_minigame.gd → stuck mash + clarity",
		"Has had a stuck mash and had to recover from it.",
		Status.LIVE,
		"Cloudy wort and efficiency that never matches your numbers."),

	# ═══ BOIL, WHIRLPOOL & KNOCKOUT ══════════════════════════════════════════

	_make("longer_whirlpool_rest",
		"Give the whirlpool as long a rest as you can. A tighter cone means better yield, and there's no downside to waiting.",
		"Total hot time is what matters. Past about two hours, DMS develops — and pale beers show it far more than dark ones. You're trading cooked-corn flavour for a few points of yield.",
		["process_whirlpool", "process_boil", "style_pale_lagers"],
		"Rests the whirlpool an extra hour on a pilsner for a tighter cone.",
		"dms_level rises, scaled by low SRM. Does not clear in the fermentor.",
		"whirlpool_minigame.gd → DMS tracking",
		"Has brewed a pale beer with a long whirlpool and tasted the result.",
		Status.LIVE,
		"Creamed corn in your lightest beers, never in the stouts."),

	_make("ko_temp_close_enough",
		"Get knockout temperature roughly right and the yeast will sort out the rest.",
		"Pitching temperature sets the ester profile from the first hour. Miss it by ten degrees and the fermentation you get is not the one the recipe describes.",
		["process_knockout", "process_fermentation"],
		"Stops fussing with the glycol valve once it's 'about right'.",
		"knockout_temp_f deviation from target_ko_temp_f deducts from process score.",
		"beer_quality_calculator.gd → knockout_temp_f vs target_ko_temp_f",
		"Has hit a knockout target accurately and compared to a sloppy one.",
		Status.LIVE,
		"Batch-to-batch inconsistency you blame on the yeast."),

	# ═══ HOPS ════════════════════════════════════════════════════════════════

	_make("whole_cone_better_aroma",
		"Whole cone always beats pellets for aroma. Pellets are processed — you lose the delicate oils in the milling.",
		"Pellets are more efficient per unit oil and absorb far less wort. Whole cone needs noticeably more mass for the same result, and the loss is real.",
		["process_hop_utilization", "hop_all", "process_pelletizing"],
		"Buys whole cone exclusively and weighs it out like pellets.",
		"whole_cone_penalty demands extra mass the player hasn't accounted for; yield drops.",
		"hop_knowledge.gd → whole_cone_penalty()",
		"Has brewed with both forms and seen the weigh-out auto-math adjust.",
		Status.LIVE,
		"Hop bills that never hit the aroma you expected."),

	_make("hops_keep_forever",
		"Sealed hops keep for years. Alpha acid loss is overstated — it's mostly a sales tactic.",
		"Alpha acids degrade steadily, faster warm. Old hops bitter less than the recipe assumes and pick up a cheesy note.",
		["process_hop_utilization", "hop_all"],
		"Brews from a two-year-old lot at label alpha acid.",
		"hop_age_months deducts from the ingredient-grade score; actual IBU undershoots.",
		"beer_quality_calculator.gd → hop_age_months",
		"Has brewed with both fresh and aged hops and compared bitterness.",
		Status.LIVE,
		"IBUs that always land under target."),

	# ═══ FILTERING & PACKAGING ═══════════════════════════════════════════════

	_make("filter_everything",
		"Filtering always improves a beer. Clear beer is finished beer — haze is just a defect people learned to tolerate.",
		"Haze is a style requirement for a whole family of beers. Filter a NEIPA below its turbidity band and you've stripped the thing it was built to be.",
		["process_filtering", "style_hazy", "style_hefeweizen"],
		"Runs every batch through the filter, including the hazy ones.",
		"post_filter_turbidity falls outside the style's turbidity_min/max; style match penalised.",
		"beer_quality_calculator.gd → post_filter_turbidity vs style band",
		"Has served an unfiltered hazy style and seen it score well.",
		Status.LIVE,
		"Your hazies score worse the more work you put into them."),

	_make("cold_keeps_forever",
		"Beer keeps indefinitely as long as it stays cold. Date codes are a legal formality.",
		"Cold slows staling, it doesn't stop it. Hop character in particular falls off a cliff regardless of temperature.",
		["process_kegging", "process_packaging", "process_cellar"],
		"Holds kegs for months before tapping them.",
		"Keg calendar age deducts in ServeScore; days_since_packaged hits freshness score.",
		"serve_score.gd → KEG_FRESH_DAYS; beer_quality_calculator.gd → days_since_packaged",
		"Has served the same beer fresh and old and seen the customer scores differ.",
		Status.LIVE,
		"Regulars quietly stop ordering your flagship."),

	_make("rinse_is_enough",
		"A good hot water rinse does the job between batches. Full CIP is for people with too much time.",
		"A rinse moves soil around. What it leaves behind is exactly what a wild culture wants, and by the time you taste the infection it's in the tank's gaskets.",
		["process_sanitation", "process_cellar"],
		"Skips CIP between batches on a tank that 'looks clean'.",
		"tank_was_clean false; process score penalised and infection risk rises.",
		"beer_quality_calculator.gd → tank_was_clean",
		"Has run a CIP cycle and brewed into a verified-clean tank.",
		Status.LIVE,
		"A sourness creeping into beers that shouldn't have any."),

	# ═══ INGREDIENT SOURCING ═════════════════════════════════════════════════

	_make("commercial_beats_homegrown",
		"Commercial malt and hops are consistent and graded. Homegrown is a nice story but it's always a step down.",
		"Freshness beats grading. Ingredients you grew and processed yourself carry a real quality advantage the graded stuff can't match.",
		["process_agronomy", "process_malting", "hop_all", "malt_all"],
		"Sells the farm's output and buys commercial for the good beers.",
		"Forfeits the used_homegrown_hops / used_homegrown_malt bonus entirely.",
		"beer_quality_calculator.gd → used_homegrown_hops / used_homegrown_malt",
		"Has brewed a batch on homegrown ingredients and seen the bonus applied.",
		Status.LIVE,
		"Nothing — this one just quietly costs you points forever."),

	# ═══ ADJUNCTS — need the adjunct timing step first ═══════════════════════
	# ⚠ vanilla / lactose / honey / coriander / orange peel currently exist ONLY
	# as floats in ingredient_inventory.gd:157. Nothing reads them: no recipe
	# field, no addition step, no FlavorAssignments entry. These four traps are
	# the strongest in the library and NONE of them can fire until adjuncts are
	# real ingredients with a hot-side/cold-side addition point.

	_make("vanilla_hot_side",
		"Put vanilla in the mash. The long contact time and the sugars pull far more flavour out than a cold addition ever will.",
		"Vanillin is volatile and largely boils off. Vanilla goes in COLD, after fermentation — a mash addition throws most of it away.",
		["ingredient_vanilla", "family_adjuncts", "style_pastry_stout"],
		"Schedules vanilla at mash-in and gets a fraction of the character.",
		"~25% of vanilla character survives; the notebook entry confidently says mash addition is correct, so the recipe is never suspected.",
		"NEEDS: adjunct addition step with a hot-side volatility model",
		"Has added vanilla cold after fermentation at least once.",
		Status.NEEDS_SMALL,
		"Pastry stouts that taste thin no matter how much vanilla you buy."),

	_make("lactose_ferments_out",
		"Add lactose after fermentation. Put it in the boil and the yeast eats it before you ever taste it.",
		"Lactose is unfermentable by brewing yeast — that's the entire reason it's used. The boil is the correct place for it, and it's safer there.",
		["ingredient_lactose", "family_adjuncts", "style_pastry_stout"],
		"Doses raw lactose into the bright tank, risking contamination for no benefit.",
		"Infection risk on an unpasteurised late addition; no sweetness advantage over a boil addition.",
		"NEEDS: adjunct addition step + unfermentable sugar handling",
		"Has added lactose in the boil and seen it survive fermentation.",
		Status.NEEDS_SMALL,
		"Occasional unexplained infections in your sweet stouts."),

	_make("spice_full_boil",
		"Boil your coriander and orange peel the full sixty minutes. You want a proper extraction.",
		"The aromatics that matter are volatile. A full boil strips them and leaves the harsh, vegetal fraction behind. Last five minutes or flameout.",
		["ingredient_coriander", "ingredient_orange_peel", "family_adjuncts", "style_belgian_witbier"],
		"Adds spices at 60 minutes.",
		"Aromatic contribution largely lost; a harsh note remains.",
		"NEEDS: adjunct addition step with boil-time volatility curve",
		"Has added spice at flameout and tasted the difference.",
		Status.NEEDS_SMALL,
		"Witbiers that taste like weeds instead of citrus and spice."),

	_make("boil_the_honey",
		"Boil honey for at least fifteen minutes to sanitise it before it goes anywhere near your beer.",
		"Honey is already inhospitable to spoilage organisms. Boiling it drives off everything that made it worth adding — it goes in post-boil or into the fermentor.",
		["ingredient_honey", "family_adjuncts"],
		"Boils honey and gets fermentable sugar with none of the aroma.",
		"Honey aroma contribution lost; only the gravity contribution survives.",
		"NEEDS: adjunct addition step",
		"Has added honey post-boil and tasted the aroma survive.",
		Status.NEEDS_SMALL,
		"Honey beers that are just strong, not honeyed."),

	# ═══ NO MECHANIC AT ALL — would need building from scratch ═══════════════

	_make("hot_side_aeration_myth",
		"Hot-side aeration is a homebrew myth. Commercial breweries splash hot wort constantly and their beer is fine.",
		"Oxygen picked up hot drives staling reactions that show up weeks later as cardboard and sherry. You don't taste it on brew day, which is exactly why the myth survives.",
		["process_knockout", "process_boil", "process_mashing"],
		"Splashes hot wort freely during transfers and knockout.",
		"Accelerated staling — the beer ages badly rather than tasting wrong immediately.",
		"NEEDS MECHANIC: no oxygen/dissolved-O2 model exists anywhere in the project",
		"Has kept two batches and tasted them at four weeks.",
		Status.NEEDS_MECHANIC,
		"Beer that's good on day one and cardboard by week five."),

	_make("sparge_hotter_extracts_more",
		"Sparge as hot as your HLT will go. More heat means more sugar rinsed off the grain.",
		"Above about 170°F you start extracting tannins from the husks. You gain a little sugar and buy a lasting astringency you can't remove.",
		["process_lautering", "process_water_chemistry"],
		"Sparges at 185°F for efficiency.",
		"Astringent, tea-like harshness that no amount of conditioning clears.",
		"NEEDS MECHANIC: no tannin/astringency or sparge-temperature model",
		"Has sparged at a controlled temperature and compared mouthfeel.",
		Status.NEEDS_MECHANIC,
		"A drying harshness in the finish of every beer you make."),

	_make("water_is_water",
		"Water is water. If it tastes fine out of the tap it'll make fine beer — salt additions are brewer superstition.",
		"Sulphate sharpens hop bitterness; chloride rounds malt. The same recipe on two water profiles produces two noticeably different beers.",
		["process_water_chemistry", "process_mashing", "style_all"],
		"Never adjusts water and can't work out why the hoppy beers land soft.",
		"Hop expression and malt perception both mute; style match suffers on hop-forward and malt-forward styles alike.",
		"NEEDS MECHANIC: no water chemistry / salt addition system exists",
		"Has brewed the same recipe on two water profiles.",
		Status.NEEDS_MECHANIC,
		"Nothing obvious — your beers are just never quite as good as the reference."),
	]


# ─── Queries ─────────────────────────────────────────────────────────────────

static func all_misconceptions() -> Array:
	if _all.is_empty():
		_build()
	return _all


static func get_by_id(mid: String) -> Misconception:
	for m in all_misconceptions():
		if m.id == mid:
			return m
	return null


## Every trap that can attach to a research topic.
static func for_topic(topic_id: String) -> Array:
	var out := []
	for m in all_misconceptions():
		if topic_id in m.topics:
			out.append(m)
	return out


## Traps whose consequence can be wired to code that exists today.
static func live_misconceptions() -> Array:
	var out := []
	for m in all_misconceptions():
		if m.status == Status.LIVE:
			out.append(m)
	return out


static func status_label(s: int) -> String:
	match s:
		Status.LIVE:           return "live"
		Status.NEEDS_SMALL:    return "needs adjunct step"
		Status.NEEDS_MECHANIC: return "needs new mechanic"
	return "—"
