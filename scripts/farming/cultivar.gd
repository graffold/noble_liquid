# cultivar.gd — a hop variety: a built-in landrace (from HopDatabase) OR a
# player-bred cross. Serializable so bred cultivars persist. Genetics model:
# every heritable trait has a hidden GENOTYPE (breeding value, what passes to
# offspring) and an expressed PHENOTYPE (what this plant shows). A cross draws
# each offspring gene around the midparent value ± a spread set by instability,
# so most offspring regress to the mean and only rare ones inherit both parents'
# peaks — the "stack traits over seasons" challenge.
class_name Cultivar

# ── Identity (two-stage naming, see hop-breeding design) ─────────────────────
var id: String            = ""       # "cv_7" (bred) or landrace display name
var working_name: String  = ""       # editable while breeding
var final_name: String    = ""       # set at production release
var logo: Dictionary      = {}       # LiveryDesign.to_dict(), set at release
var released: bool         = false   # graduated to production
var parent_a: String      = ""
var parent_b: String      = ""
var generation: int       = 0        # 0 = landrace, 1 = F1, ...
var sex: String           = "female" # "female" (cones) | "male" (pollen only)
var karyotype: String     = "XX"     # XX cone plant · XY pollen donor
var is_landrace: bool     = false
var stabilized: bool      = false
var genome: Dictionary    = {}       # HopGenome loci + karyotype
var spider_axes: Dictionary = {}     # boosted 0–10 flavor/aroma spokes
var boost_notes: Array    = []       # fruit co-cultivation badges
var boost_axes: Dictionary = {}      # points fruit added per spoke (gold band on the spider)

# ── Heritable traits ─────────────────────────────────────────────────────────
# genes[name] = { "geno": float, "pheno": float }
var genes: Dictionary     = {}
var note_profile: Array   = []        # [{note, weight}] — flavor character
var ideal_season: int     = HopDatabase.SEASON_FALL
var hardiness: float      = 0.0       # 0.0–0.6, softens off-season penalty
var instability: float    = 0.0       # 0–1, offspring spread; high until bred down

# ── Nursery bookkeeping ──────────────────────────────────────────────────────
var day_planted: int      = 0         # TimeManager.total_day_count() at cross
# Per-gene estimate error while immature (phenotype fog). Empty = fully known.
var est_bias: Dictionary  = {}
# Set once we've told the player this seedling matured (so we only announce it once).
var matured_announced: bool = false

const GENE_KEYS: Array = ["alpha", "aroma", "yield", "hsi", "grow_speed"]
const GENE_RANGES: Dictionary = {
	"alpha":      [2.0, 20.0],
	"aroma":      [0.0, 100.0],
	"yield":      [0.0, 100.0],
	"hsi":        [0.0, 100.0],
	"grow_speed": [0.0, 100.0],
}
## Base gene spread of a fresh cross (std-dev), scaled up by instability.
const CROSS_SPREAD: float = 11.0
## Fresh crosses are noisy — start here (minus a little for breeding skill).
const FRESH_INSTABILITY: float = 0.55

# ── Maternal inheritance weights ─────────────────────────────────────────────
# The MOTHER (parent A) is the cone-bearer, so what ends up IN THE CONE leans
# maternal (aroma, flavor notes, alpha, season). The FATHER (parent B) drives
# HOW IT GROWS (yield, vigour, hardiness). Value = the mother's share; the
# father's share is (1 - value). 0.5 means both parents contribute equally.
const MATERNAL_WEIGHT: Dictionary = {
	"aroma":      0.75,     # 3/4 — cone character
	"alpha":      0.6667,   # 2/3 — cone chemistry
	"hsi":        0.5,      # 1/2 — neutral
	"yield":      0.3333,   # 1/3 — father drives cropping
	"grow_speed": 0.3333,   # 1/3 — father drives vigour
}
const MW_NOTES: float     = 0.75     # 3/4 — flavor notes are cone character

# ── Flavor note breeding ─────────────────────────────────────────────────────
# A note carried by only ONE parent gets diluted (averaged down). A note carried
# by BOTH parents CONCENTRATES — that's line-breeding, and it's how a player
# chases a signature note instead of watching character wash out. Bred hops can
# push a note past the 1.0 any landrace tops out at, up to NOTE_MAX_WEIGHT.
const NOTE_CAP: int = 4                  # max notes a cultivar carries
const NOTE_MAX_WEIGHT: float = 1.35      # bred ceiling (landraces cap at 1.0)
const NOTE_REINFORCE: float = 0.25       # bonus when BOTH parents carry the note
const NOTE_MUTATION_CHANCE: float = 0.12 # base odds a brand-new note appears
const NOTE_MUTATION_SKILL_BONUS: float = 0.10  # added at full breeding skill
const MW_SEASON: float    = 0.6667   # 2/3 — mother sets the growing rhythm
const MW_HARDINESS: float = 0.25     # 1/4 — father brings the toughness

# ── Phenotype fog ────────────────────────────────────────────────────────────
# A growing seedling hasn't shown its true self yet. Until it matures the player
# sees a BIASED estimate inside a band; both converge on the truth as it grows.
# est_bias is rolled once per seedling so an early read can genuinely mislead.
const FOG_BIAS: float = 9.0    # how wrong a day-0 estimate can be (on a 0–100 gene)
const FOG_BAND: float = 12.0   # displayed ± band at day 0 (on a 0–100 gene)

func display_name() -> String:
	if released and final_name != "":
		return final_name
	if working_name != "":
		return working_name
	return "Cross %s" % id

## Hop-compatible accessor: lets a Cultivar stand in for a HopDatabase.Hop in the
## seasonal / aroma helpers (ideal_season and hardiness already match Hop's names).
var aroma: float:
	get: return gene_pheno("aroma")

## Hop-compatible accessor (mirrors HopDatabase.Hop.alpha_acid_pct).
func alpha_acid_pct() -> float:
	return gene_pheno("alpha")

func gene_pheno(name: String) -> float:
	return float((genes.get(name, {}) as Dictionary).get("pheno", 0.0))

func gene_geno(name: String) -> float:
	return float((genes.get(name, {}) as Dictionary).get("geno", 0.0))

func days_growing(current_day: int) -> int:
	return maxi(0, current_day - day_planted)

# ── Build a Cultivar from a built-in landrace hop ────────────────────────────
# Landraces have near-perfect agronomics (the "commercial gap" the player closes)
# and zero instability. Agronomic values aren't in HopDatabase, so we assign
# strong defaults here.
static func from_landrace(hop) -> Cultivar:
	var cv := Cultivar.new()
	if hop == null:
		return cv
	cv.id           = hop.display_name
	cv.working_name = hop.display_name
	cv.final_name   = hop.display_name
	cv.released     = true
	cv.is_landrace  = true
	cv.stabilized   = true
	cv.generation   = 0
	cv.ideal_season = hop.ideal_season
	cv.hardiness    = hop.hardiness
	cv.instability  = 0.0
	cv.note_profile = FlavorAssignments.hop_notes(hop.display_name)
	cv.genes = {
		"alpha":      _gene(hop.alpha_acid_pct()),
		"aroma":      _gene(hop.aroma),
		"yield":      _gene(80.0),   # commercial hops yield well
		"hsi":        _gene(92.0),   # …and store well
		"grow_speed": _gene(70.0),
	}
	cv.karyotype = "XX"
	cv.sex = "female"
	cv.genome = HopGenome.from_landrace(hop, "XX")
	cv.spider_axes = HopGenome.axes_from_loci(cv.genome["loci"])
	return cv


## XY pollen-donor sibling of a landrace line (same loci, male karyotype).
static func male_from_landrace(hop) -> Cultivar:
	var cv := from_landrace(hop)
	cv.id = "%s_male" % hop.display_name
	cv.working_name = "%s ♂" % hop.display_name
	cv.final_name = cv.working_name
	cv.karyotype = "XY"
	cv.sex = "male"
	cv.genome = HopGenome.from_landrace(hop, "XY")
	cv.spider_axes = HopGenome.axes_from_loci(cv.genome["loci"])
	return cv


func ensure_genome() -> void:
	var loci_ok: bool = genome is Dictionary and genome.has("loci") and not (genome.get("loci", {}) as Dictionary).is_empty()
	if loci_ok:
		karyotype = String(genome.get("karyotype", karyotype))
		if karyotype != "XX" and karyotype != "XY":
			karyotype = "XY" if sex == "male" else "XX"
			genome["karyotype"] = karyotype
		sex = HopGenome.karyotype_sex(karyotype)
		if spider_axes.is_empty():
			spider_axes = HopGenome.axes_from_loci(genome["loci"])
		return
	var hop = HopDatabase.get_hop_by_display(id if is_landrace else working_name)
	if hop == null and is_landrace:
		hop = HopDatabase.get_hop_by_display(working_name)
	var kt: String = karyotype if karyotype in ["XX", "XY"] else ("XY" if sex == "male" else "XX")
	if hop != null:
		genome = HopGenome.from_landrace(hop, kt)
	else:
		genome = {
			"karyotype": kt,
			"sex": HopGenome.karyotype_sex(kt),
			"loci": {},
			"landrace": is_landrace,
			"name": display_name(),
		}
		for locus in HopGenome.LOCI:
			genome["loci"][locus] = HopGenome.homozygous(5.0, true)
		# Wild / unnamed plants: lift spokes from whatever notes they already carry.
		for entry in note_profile:
			var axis: String = String(HopGenome.NOTE_AXIS.get(String(entry.get("note", "")), ""))
			if axis == "":
				continue
			var score: float = HopGenome.clamp_axis(float(entry.get("weight", 0.0)) * 10.0)
			genome["loci"][axis] = HopGenome.homozygous(score, score >= 5.0)
		if genes.has("alpha"):
			genome["loci"]["aa"] = HopGenome.homozygous(HopGenome.clamp_aa(gene_geno("alpha")), true)
	karyotype = String(genome.get("karyotype", "XX"))
	sex = HopGenome.karyotype_sex(karyotype)
	if spider_axes.is_empty():
		spider_axes = HopGenome.axes_from_loci(genome["loci"])

static func _gene(v: float) -> Dictionary:
	return { "geno": v, "pheno": v }

# ── Cross two cultivars → one unique seedling ────────────────────────────────
# skill_luck (0–1, from HopKnowledge) tightens spread and nudges the rare-note
# roll. Offspring genotype = midparent ± gaussian(spread); most regress to the
# mean, some transgress beyond both parents.
static func cross(a: Cultivar, b: Cultivar, skill_luck: float = 0.0) -> Cultivar:
	var cv := Cultivar.new()
	if a == null or b == null:
		return cv
	cv.parent_a   = a.id
	cv.parent_b   = b.id
	cv.generation = maxi(a.generation, b.generation) + 1
	a.ensure_genome()
	b.ensure_genome()
	var father_genome: Dictionary = b.genome
	if b.karyotype != "XY" and a.karyotype == "XY":
		# Allow swapped picks: XX must be the cone parent.
		father_genome = a.genome
		a.ensure_genome()
	var mother_genome: Dictionary = HopGenome.genome_to_dict(a.genome if a.karyotype == "XX" else b.genome)
	if a.karyotype != "XX" and b.karyotype == "XX":
		mother_genome = HopGenome.genome_to_dict(b.genome)
		father_genome = HopGenome.genome_to_dict(a.genome)
	else:
		father_genome = HopGenome.genome_to_dict(father_genome)
	if String(mother_genome.get("karyotype", "")) != "XX":
		mother_genome["karyotype"] = "XX"
	if String(father_genome.get("karyotype", "")) != "XY":
		father_genome["karyotype"] = "XY"
		father_genome["sex"] = "male"
	var child_genome: Dictionary = HopGenome.cross(mother_genome, father_genome)
	cv.genome = child_genome
	cv.karyotype = String(child_genome.get("karyotype", "XX"))
	cv.sex = HopGenome.karyotype_sex(cv.karyotype)
	cv.spider_axes = HopGenome.axes_from_loci(child_genome.get("loci", {}))
	cv.is_landrace = false
	cv.released    = false
	cv.working_name = "%s × %s F%d" % [a.display_name(), b.display_name(), cv.generation]

	var avg_instab: float = (a.instability + b.instability) * 0.5
	var spread: float = CROSS_SPREAD * (1.0 + avg_instab) * (1.0 - clampf(skill_luck, 0.0, 1.0) * 0.3)

	for k in GENE_KEYS:
		# Weighted midparent: the mother's share is MATERNAL_WEIGHT[k].
		var w: float = float(MATERNAL_WEIGHT.get(k, 0.5))
		var mid: float = a.gene_geno(k) * w + b.gene_geno(k) * (1.0 - w)
		var rng: Array = GENE_RANGES[k]
		var span: float = float(rng[1]) - float(rng[0])
		var g: float = clampf(mid + randfn(0.0, spread), float(rng[0]), float(rng[1]))
		cv.genes[k] = { "geno": g, "pheno": g }
		# Roll this seedling's estimate error, scaled to the gene's own range.
		cv.est_bias[k] = randfn(0.0, FOG_BIAS * (span / 100.0))

	# Hardiness: father-leaning (1/4 mother) ± small noise.
	cv.hardiness = clampf(
		a.hardiness * MW_HARDINESS + b.hardiness * (1.0 - MW_HARDINESS) + randfn(0.0, 0.07),
		0.0, 0.6)
	# Ideal season: inherited whole from ONE parent — 2/3 odds it's the mother's.
	cv.ideal_season = a.ideal_season if randf() < MW_SEASON else b.ideal_season
	# Flavor notes: blended, mother-weighted (3/4), strongest few kept.
	cv.note_profile = _merge_notes(a.note_profile, b.note_profile, MW_NOTES, skill_luck)
	# Fresh cross is noisy; skill trims it a touch.
	cv.instability = clampf(FRESH_INSTABILITY - clampf(skill_luck, 0.0, 1.0) * 0.15 + randf_range(-0.05, 0.05), 0.15, 0.8)
	# Chromosome phenotype writes AA%, aroma, and yield after the midparent roll.
	var expressed: Dictionary = HopGenome.express(cv.genome.get("loci", {}))
	cv.genes["alpha"] = _gene(HopGenome.clamp_aa(float(expressed.get("aa", cv.gene_geno("alpha")))))
	var aroma_axes: float = 0.0
	for axis in HopGenome.AXES:
		aroma_axes += float(cv.spider_axes.get(axis, 0.0))
	cv.genes["aroma"] = _gene(clampf(aroma_axes / float(HopGenome.AXES.size()) * 10.0, 0.0, 100.0))
	cv.genes["yield"] = _gene(clampf(float(expressed.get("yield_vigor", 8.0)) * 10.0, 0.0, 100.0))
	return cv

## The pool of notes that can appear as a novel mutation — built from the notes
## the real hops actually carry, so a mutation is always a plausible hop note
## (never a malt note like caramel or roast).
static var _note_pool: Array = []
static func note_pool() -> Array:
	if _note_pool.is_empty():
		var seen: Dictionary = {}
		for h in HopDatabase.all_hops():
			for c in FlavorAssignments.hop_notes(h.display_name):
				seen[c["note"]] = true
		_note_pool = seen.keys()
	return _note_pool

## Blend two note profiles. mother_w is the mother's share (rest to the father).
## A note only ONE parent carries is diluted; a note BOTH carry is REINFORCED, so
## deliberately crossing two citrus hops concentrates citrus generation over
## generation. A rare roll can also introduce a brand-new note.
static func _merge_notes(a: Array, b: Array, mother_w: float = 0.5, skill_luck: float = 0.0) -> Array:
	var wa: Dictionary = {}
	for c in a:
		wa[c["note"]] = float(c["weight"])
	var wb: Dictionary = {}
	for c in b:
		wb[c["note"]] = float(c["weight"])

	var keys: Dictionary = {}
	for k in wa:
		keys[k] = true
	for k in wb:
		keys[k] = true

	var arr: Array = []
	for k in keys:
		var va: float = float(wa.get(k, 0.0))
		var vb: float = float(wb.get(k, 0.0))
		var w: float = va * mother_w + vb * (1.0 - mother_w)
		# Line-breeding: both parents carry it → it concentrates rather than fades.
		if va > 0.0 and vb > 0.0:
			w += NOTE_REINFORCE * minf(va, vb)
		arr.append({ "note": k, "weight": clampf(w, 0.0, NOTE_MAX_WEIGHT) })

	# Rare novel note — the "where did THAT come from" moment. Skill improves odds.
	var mut_chance: float = NOTE_MUTATION_CHANCE + clampf(skill_luck, 0.0, 1.0) * NOTE_MUTATION_SKILL_BONUS
	if randf() < mut_chance:
		var candidates: Array = []
		for n in note_pool():
			if not keys.has(n):
				candidates.append(n)
		if not candidates.is_empty():
			arr.append({
				"note": candidates[randi() % candidates.size()],
				"weight": randf_range(0.35, 0.70),
			})

	arr.sort_custom(func(x, y): return float(x["weight"]) > float(y["weight"]))
	return arr.slice(0, mini(NOTE_CAP, arr.size()))

# ── Phenotype fog: what the player can SEE while it's still growing ──────────
## 0.0 at planting → 1.0 at maturity.
func maturity_progress(current_day: int, mature_days: int) -> float:
	if mature_days <= 0:
		return 1.0
	return clampf(float(days_growing(current_day)) / float(mature_days), 0.0, 1.0)

## Displayed value for a gene at a given maturity progress. While growing it's a
## biased estimate inside a shrinking band ("~55–75"); at maturity it's exact.
func gene_display(k: String, progress: float) -> String:
	var truth: float = gene_geno(k)
	var is_alpha: bool = (k == "alpha")
	if progress >= 1.0 or est_bias.is_empty():
		return ("%.1f" % truth) if is_alpha else str(int(round(truth)))
	var rng: Array = GENE_RANGES.get(k, [0.0, 100.0])
	var span: float = float(rng[1]) - float(rng[0])
	var fade: float = 1.0 - progress
	var bias: float = float(est_bias.get(k, 0.0)) * fade
	var band: float = FOG_BAND * (span / 100.0) * fade
	var lo: float = clampf(truth + bias - band, float(rng[0]), float(rng[1]))
	var hi: float = clampf(truth + bias + band, float(rng[0]), float(rng[1]))
	if is_alpha:
		return "~%.1f–%.1f" % [lo, hi]
	return "~%d–%d" % [int(round(lo)), int(round(hi))]

# ── Save / load ──────────────────────────────────────────────────────────────
func to_dict() -> Dictionary:
	return {
		"id": id, "working_name": working_name, "final_name": final_name,
		"logo": logo, "released": released, "parent_a": parent_a, "parent_b": parent_b,
		"generation": generation, "sex": sex, "karyotype": karyotype,
		"is_landrace": is_landrace,
		"stabilized": stabilized, "genes": genes.duplicate(true),
		"note_profile": note_profile.duplicate(true), "ideal_season": ideal_season,
		"hardiness": hardiness, "instability": instability, "day_planted": day_planted,
		"est_bias": est_bias.duplicate(), "matured_announced": matured_announced,
		"genome": HopGenome.genome_to_dict(genome) if genome is Dictionary else {},
		"spider_axes": spider_axes.duplicate(), "boost_notes": boost_notes.duplicate(),
		"boost_axes": boost_axes.duplicate(),
	}

static func from_dict(d: Dictionary) -> Cultivar:
	var cv := Cultivar.new()
	cv.id           = String(d.get("id", ""))
	cv.working_name = String(d.get("working_name", ""))
	cv.final_name   = String(d.get("final_name", ""))
	cv.logo         = d.get("logo", {})
	cv.released     = bool(d.get("released", false))
	cv.parent_a     = String(d.get("parent_a", ""))
	cv.parent_b     = String(d.get("parent_b", ""))
	cv.generation   = int(d.get("generation", 0))
	cv.sex          = String(d.get("sex", "female"))
	cv.karyotype    = String(d.get("karyotype", "XY" if cv.sex == "male" else "XX"))
	cv.is_landrace  = bool(d.get("is_landrace", false))
	cv.stabilized   = bool(d.get("stabilized", false))
	cv.genes        = (d.get("genes", {}) as Dictionary).duplicate(true)
	cv.note_profile = (d.get("note_profile", []) as Array).duplicate(true)
	cv.ideal_season = int(d.get("ideal_season", HopDatabase.SEASON_FALL))
	cv.hardiness    = float(d.get("hardiness", 0.0))
	cv.instability  = float(d.get("instability", 0.0))
	cv.day_planted  = int(d.get("day_planted", 0))
	cv.est_bias     = (d.get("est_bias", {}) as Dictionary).duplicate()
	cv.matured_announced = bool(d.get("matured_announced", false))
	cv.genome = HopGenome.genome_from_dict(d.get("genome", {})) if d.get("genome", {}) is Dictionary else {}
	cv.spider_axes = (d.get("spider_axes", {}) as Dictionary).duplicate()
	cv.boost_notes = (d.get("boost_notes", []) as Array).duplicate()
	cv.boost_axes = (d.get("boost_axes", {}) as Dictionary).duplicate()
	cv.ensure_genome()
	return cv
