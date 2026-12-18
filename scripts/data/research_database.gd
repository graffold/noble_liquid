# research_database.gd
# The TOPIC REGISTRY for the Research tab — ~170 topics the player can study.
#
# ── Generated vs authored ────────────────────────────────────────────────────
# Most topics are GENERATED from the databases that already exist: 55 hops,
# 36 grains, 49 styles, 8 yeasts. Their questions are built from the same
# fields the simulation reads, which means a quiz can never drift out of sync
# with the game — retune Citra's alpha acids and the question retunes itself.
#
# The ~25 AUTHORED topics are the conceptual ones (mashing, lautering,
# filtering, sanitation…) plus ingredient FAMILIES, where understanding isn't
# numeric. Those carry hand-written questions in ResearchArticle.
#
# Every topic names the skill it feeds and which traps can attach to it; the
# trap library (MisconceptionDatabase) is keyed to the topic ids declared here.
class_name ResearchDatabase

enum Category { PROCESS, STYLE, HOP, MALT, YEAST, ADJUNCT, FAMILY }

class Topic:
	var id: String = ""
	var title: String = ""
	var category: int = Category.PROCESS
	## Row in the source database this topic is about ("Citra", "American IPA").
	## Empty for authored process/family topics.
	var subject_key: String = ""
	## LearningSystem skill this topic feeds.
	var skill: String = ""
	## Topics that help you ADJUDICATE a contested claim here during a deep
	## dive — breadth pays off, not just depth.
	var adjacent: Array = []
	## True for hand-written question sets (see ResearchArticle._authored_*).
	var authored: bool = false
	var blurb: String = ""

static var _topics: Array = []
static var _by_id: Dictionary = {}


static func _t(p_id: String, title: String, cat: int, skill: String,
		subject_key: String = "", adjacent: Array = [], authored: bool = false,
		blurb: String = "") -> Topic:
	var t = Topic.new()
	t.id          = p_id
	t.title       = title
	t.category    = cat
	t.skill       = skill
	t.subject_key = subject_key
	t.adjacent    = adjacent
	t.authored    = authored
	t.blurb       = blurb
	return t


static func _build() -> void:
	_topics = []

	# ═══ AUTHORED — process ═══════════════════════════════════════════════════
	_topics.append_array([
	_t("process_mashing", "Mashing", Category.PROCESS, "mash_chemistry", "",
		["process_water_chemistry", "process_lautering"], true,
		"Temperature, thickness, and what they do to the finished beer."),
	_t("process_lautering", "Lautering", Category.PROCESS, "lautering", "",
		["process_mashing"], true,
		"Runoff, sparge, and the grain bed between them."),
	_t("process_boil", "The Boil", Category.PROCESS, "hop_utilization", "",
		["process_hop_utilization", "process_whirlpool"], true,
		"Isomerisation, volatiles, and what boiling costs you."),
	_t("process_whirlpool", "Whirlpool", Category.PROCESS, "hop_utilization", "",
		["process_boil", "process_knockout"], true,
		"Trub cones, yield, and the DMS clock."),
	_t("process_knockout", "Knockout", Category.PROCESS, "heat_exchange", "",
		["process_fermentation"], true,
		"Getting hot wort cold, and why the target matters."),
	_t("process_fermentation", "Fermentation Management", Category.PROCESS, "fermentation", "",
		["process_yeast_handling", "process_cellar"], true,
		"Temperature curves, the cleanup phase, and when to crash."),
	_t("process_yeast_handling", "Yeast Handling", Category.PROCESS, "yeast_handling", "",
		["process_fermentation"], true,
		"Pitch rate, viability, generations, and harvesting."),
	_t("process_dry_hopping", "Dry Hopping", Category.PROCESS, "hop_utilization", "",
		["process_fermentation", "process_hop_utilization"], true,
		"Biotransformation, timing, and what it costs the yeast."),
	_t("process_hop_utilization", "Hop Utilisation", Category.PROCESS, "hop_utilization", "",
		["process_boil", "process_dry_hopping"], true,
		"Alpha acids, oils, form, and age."),
	_t("process_filtering", "Filtration", Category.PROCESS, "filtration", "",
		["process_cellar"], true,
		"DE, cross-flow, centrifuge — and when not to."),
	_t("process_cellar", "Cellar Work", Category.PROCESS, "fermentation", "",
		["process_fermentation", "process_sanitation"], true,
		"Transfers, conditioning, and holding beer without hurting it."),
	_t("process_sanitation", "Sanitation & CIP", Category.PROCESS, "sanitation", "",
		["process_cellar"], true,
		"What a rinse doesn't do."),
	_t("process_packaging", "Packaging", Category.PROCESS, "packaging_do", "",
		["process_kegging"], true,
		"Cans, bottles, and staying fresh in them."),
	_t("process_kegging", "Kegging & Cold Chain", Category.PROCESS, "kegging", "",
		["process_packaging", "process_cellar"], true,
		"Keg age, storage, and the draft line."),
	_t("process_malting", "Malting & Kilning", Category.PROCESS, "malting", "",
		["process_agronomy", "family_base_malts"], true,
		"Steep, germinate, kiln — and what each step decides."),
	_t("process_agronomy", "Agronomy", Category.PROCESS, "agronomy", "",
		["process_malting", "process_hop_growing"], true,
		"Soil, season, and what growing your own actually buys you."),
	_t("process_hop_growing", "Hop Growing", Category.PROCESS, "hop_growing", "",
		["process_agronomy", "process_hop_utilization"], true,
		"Trellis, season, and harvest ripeness."),
	_t("process_water_chemistry", "Water Chemistry", Category.PROCESS, "mash_chemistry", "",
		["process_mashing"], true,
		"Sulphate, chloride, and the beer you didn't know you were choosing."),
	_t("process_pelletizing", "Drying & Pelletising", Category.PROCESS, "hop_growing", "",
		["process_hop_utilization"], true,
		"Wet cone to whole cone to T90."),
	_t("process_draft_service", "Draft Service", Category.PROCESS, "draft_service", "",
		["process_kegging"], true,
		"The pour, the glass, and the line."),
	])

	# ═══ AUTHORED — ingredient families ══════════════════════════════════════
	_topics.append_array([
	_t("family_base_malts", "Base Malts", Category.FAMILY, "mash_chemistry", "",
		["process_mashing", "process_malting"], true,
		"Where your gravity comes from."),
	_t("family_crystal_malts", "Crystal Malts", Category.FAMILY, "mash_chemistry", "",
		["family_base_malts"], true,
		"Caramelised sugars, colour, and body."),
	_t("family_roasted_malts", "Roasted Malts", Category.FAMILY, "mash_chemistry", "",
		["family_crystal_malts"], true,
		"Coffee, chocolate, and astringency."),
	_t("family_aroma_hops", "Aroma Hops", Category.FAMILY, "hop_utilization", "",
		["process_dry_hopping", "process_hop_utilization"], true,
		"Oil-driven hops and where to put them."),
	_t("family_bittering_hops", "Bittering Hops", Category.FAMILY, "hop_utilization", "",
		["process_boil", "process_hop_utilization"], true,
		"Alpha acids and the long boil."),
	_t("family_adjuncts", "Adjuncts", Category.FAMILY, "mash_chemistry", "",
		["process_boil", "process_fermentation"], true,
		"Everything that isn't malt, hops, water or yeast."),
	])

	# ═══ GENERATED — one topic per database row ══════════════════════════════
	for h in HopDatabase.all_hops():
		_topics.append(_t("hop_" + _slug(h.display_name), h.display_name,
			Category.HOP, "hop_utilization", h.display_name,
			["process_hop_utilization", "family_aroma_hops", "family_bittering_hops"],
			false, h.category))

	for g in GrainDatabase.all_grains():
		_topics.append(_t("malt_" + _slug(g.display_name), g.display_name,
			Category.MALT, "mash_chemistry", g.display_name,
			["process_mashing", "family_base_malts"], false, g.notes))

	for s in BeerStyleDatabase.all_styles():
		_topics.append(_t("style_" + _slug(s.style_name), s.style_name,
			Category.STYLE, "palate", s.style_name,
			["process_mashing", "process_fermentation"], false, s.flavor_notes))

	for y in YeastDatabase.all_yeasts():
		_topics.append(_t("yeast_" + _slug(y.display_name), y.display_name,
			Category.YEAST, "yeast_handling", y.display_name,
			["process_yeast_handling", "process_fermentation"], false, ""))

	# ═══ ADJUNCTS ════════════════════════════════════════════════════════════
	# ⚠ These five are the only adjuncts that exist, and they exist ONLY as
	# floats in ingredient_inventory.gd:157 — nothing reads them yet. Their
	# traps (vanilla_hot_side, lactose_ferments_out, spice_full_boil,
	# boil_the_honey) cannot fire until adjuncts get a real addition step.
	_topics.append_array([
	_t("ingredient_vanilla", "Vanilla", Category.ADJUNCT, "mash_chemistry", "vanilla_oz",
		["family_adjuncts", "process_fermentation"], true,
		"Volatile, expensive, and easy to waste."),
	_t("ingredient_lactose", "Lactose", Category.ADJUNCT, "mash_chemistry", "lactose_lbs",
		["family_adjuncts", "process_boil"], true,
		"Unfermentable sugar, and why that's the point."),
	_t("ingredient_honey", "Honey", Category.ADJUNCT, "mash_chemistry", "honey_lbs",
		["family_adjuncts", "process_boil"], true,
		"Ferments almost completely — the trick is keeping the aroma."),
	_t("ingredient_coriander", "Coriander", Category.ADJUNCT, "mash_chemistry", "coriander_oz",
		["family_adjuncts", "process_boil"], true,
		"Citrus and spice, if you don't boil it off."),
	_t("ingredient_orange_peel", "Orange Peel", Category.ADJUNCT, "mash_chemistry", "orange_peel_oz",
		["family_adjuncts", "process_boil"], true,
		"Bitter or sweet peel, and when to add it."),
	])

	_by_id.clear()
	for t in _topics:
		_by_id[t.id] = t


static func _slug(s: String) -> String:
	var out := s.to_lower()
	for ch in [" ", "-", "'", "(", ")", ".", "/", ","]:
		out = out.replace(ch, "_")
	while out.contains("__"):
		out = out.replace("__", "_")
	return out.strip_edges().trim_suffix("_")


# ─── Queries ─────────────────────────────────────────────────────────────────

static func all_topics() -> Array:
	if _topics.is_empty():
		_build()
	return _topics


static func get_topic(topic_id: String) -> Topic:
	if _topics.is_empty():
		_build()
	return _by_id.get(topic_id, null)


static func topics_in_category(cat: int) -> Array:
	var out := []
	for t in all_topics():
		if t.category == cat:
			out.append(t)
	return out


static func category_label(cat: int) -> String:
	match cat:
		Category.PROCESS: return "Process"
		Category.STYLE:   return "Beer Styles"
		Category.HOP:     return "Hops"
		Category.MALT:    return "Malts"
		Category.YEAST:   return "Yeast"
		Category.ADJUNCT: return "Adjuncts"
		Category.FAMILY:  return "Ingredient Families"
	return "—"


## Traps that can attach to this topic, from the trap library.
##
## A trap's `topics` array may name an exact topic id, a category wildcard
## ("style_all", "yeast_all"), or a GROUP token ("style_lagers", "style_hazy").
## Groups are resolved against the real database rows, so a trap written once
## against "all pale lagers" attaches itself to every style that qualifies —
## and keeps doing so when styles are added later.
static func traps_for(topic_id: String) -> Array:
	var topic := get_topic(topic_id)
	if topic == null:
		return []
	var out := []
	for m in MisconceptionDatabase.all_misconceptions():
		for token in m.topics:
			if _topic_matches(topic, str(token)):
				out.append(m)
				break
	return out


static func _topic_matches(topic: Topic, token: String) -> bool:
	if token == topic.id:
		return true

	# Category wildcards.
	match token:
		"style_all": return topic.category == Category.STYLE
		"hop_all":   return topic.category == Category.HOP
		"malt_all":  return topic.category == Category.MALT
		"yeast_all": return topic.category == Category.YEAST

	# Group tokens, resolved from the source databases.
	if topic.category == Category.STYLE:
		var s = BeerStyleDatabase.get_style(topic.subject_key)
		if s == null:
			return false
		match token:
			"style_lagers":
				return s.yeast == BeerStyleDatabase.YeastFamily.OLD_COUNTRY
			"style_pale_lagers":
				return s.yeast == BeerStyleDatabase.YeastFamily.OLD_COUNTRY \
					and s.srm_max <= 8
			"style_hazy":
				return s.turbidity_max >= 0.5
	return false


## Topics with at least one trap whose consequence is wired to live code.
static func topics_with_live_traps() -> Array:
	var out := []
	for t in all_topics():
		for m in MisconceptionDatabase.for_topic(t.id):
			if m.status == MisconceptionDatabase.Status.LIVE:
				out.append(t)
				break
	return out
