# hop_genome.gd — diploid XX × XY hop breeding, taught by Dr. Aris Thorne.
# Humulus lupulus is dioecious: XX plants grow cones, XY plants shed pollen.
# Each flavor/aroma axis (plus AA% and Yield/Vigor) is a paired locus. Offspring
# take one allele from each parent; a dominant allele masks a recessive one.
# F1 landrace × landrace crosses pick up hybrid vigor on Yield/Vigor.
class_name HopGenome

const AXES: Array = [
	"citrus", "tropical", "berry_stonefruit", "floral",
	"herbal_spicy", "pine_resin", "dank",
]
const LOCI: Array = [
	"citrus", "tropical", "berry_stonefruit", "floral",
	"herbal_spicy", "pine_resin", "dank", "aa", "yield_vigor",
]
const AXIS_LABELS: Dictionary = {
	"citrus": "Citrus",
	"tropical": "Tropical",
	"berry_stonefruit": "Berry/Stonefruit",
	"floral": "Floral",
	"herbal_spicy": "Herbal/Spicy",
	"pine_resin": "Pine/Resin",
	"dank": "Dank",
	"aa": "AA%",
	"yield_vigor": "Yield/Vigor",
}
const F1_VIGOR: float = 1.12
const AXIS_MIN: float = 0.0
const AXIS_MAX: float = 10.0
const AA_MIN: float = 2.0
const AA_MAX: float = 20.0
const THORNE_NAME: String = "Dr. Aris Thorne"

## note key → spider axis. Unlisted notes fall through to berry/stonefruit fruit.
const NOTE_AXIS: Dictionary = {
	"citrus": "citrus", "orange": "citrus", "lemon": "citrus", "lime": "citrus",
	"tropical": "tropical", "mango": "tropical", "pineapple": "tropical",
	"coconut": "tropical", "melon": "tropical", "passion": "tropical",
	"berry": "berry_stonefruit", "strawberry": "berry_stonefruit",
	"stonefruit": "berry_stonefruit", "fruit": "berry_stonefruit",
	"floral": "floral", "honey": "floral", "white_wine": "floral",
	"herbal": "herbal_spicy", "spicy": "herbal_spicy", "earthy": "herbal_spicy",
	"mint": "herbal_spicy", "wood": "herbal_spicy",
	"pine": "pine_resin", "resin": "pine_resin",
	"dank": "dank",
}


static func allele(value: float, dominant: bool) -> Dictionary:
	return { "value": value, "dominant": dominant }


static func homozygous(value: float, dominant: bool) -> Array:
	return [allele(value, dominant), allele(value, dominant)]


static func phenotype(pair: Array) -> float:
	if pair.size() < 2:
		return 0.0
	var a: Dictionary = pair[0]
	var b: Dictionary = pair[1]
	var av: float = float(a.get("value", 0.0))
	var bv: float = float(b.get("value", 0.0))
	var ad: bool = bool(a.get("dominant", false))
	var bd: bool = bool(b.get("dominant", false))
	if ad and not bd:
		return av
	if bd and not ad:
		return bv
	return (av + bv) * 0.5


static func karyotype_sex(karyotype: String) -> String:
	if karyotype == "XX":
		return "female"
	if karyotype == "XY":
		return "male"
	return "female"


static func clamp_axis(value: float) -> float:
	return clampf(value, AXIS_MIN, AXIS_MAX)


static func clamp_aa(value: float) -> float:
	return clampf(value, AA_MIN, AA_MAX)


static func inherit_pair(mother: Array, father: Array, rng: RandomNumberGenerator) -> Array:
	var m: Dictionary = mother[rng.randi() % mother.size()]
	var f: Dictionary = father[rng.randi() % father.size()]
	return [allele(float(m.get("value", 0.0)), bool(m.get("dominant", false))),
			allele(float(f.get("value", 0.0)), bool(f.get("dominant", false)))]


## Mother XX always contributes X. Father XY contributes X or Y with equal odds.
static func inherit_sex(rng: RandomNumberGenerator) -> String:
	return "XX" if rng.randi() % 2 == 0 else "XY"


static func express(loci: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for locus in LOCI:
		out[locus] = phenotype(loci.get(locus, homozygous(0.0, false)))
	return out


static func axes_from_loci(loci: Dictionary) -> Dictionary:
	var expressed: Dictionary = express(loci)
	var axes: Dictionary = {}
	for axis in AXES:
		axes[axis] = clamp_axis(float(expressed.get(axis, 0.0)))
	return axes


static func _rng(seed_value: int = -1) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	return rng


## Build a diploid genome from a HopDatabase landrace. Commercial yard hops are
## XX cone plants; pass karyotype "XY" for a pollen-donor sibling of that line.
static func from_landrace(hop, karyotype: String = "XX") -> Dictionary:
	var loci: Dictionary = {}
	var axis_scores: Dictionary = {}
	for axis in AXES:
		axis_scores[axis] = 1.2
	if hop != null:
		var notes: Array = FlavorAssignments.hop_notes(hop.display_name)
		for entry in notes:
			var note: String = String(entry.get("note", ""))
			var axis: String = String(NOTE_AXIS.get(note, ""))
			if axis == "":
				continue
			var weight: float = float(entry.get("weight", 0.0))
			axis_scores[axis] = maxf(float(axis_scores[axis]), clampf(weight * 10.0, 0.0, 10.0))
		# Authored X-Flavor (−10 dank … +10 citrus) nudges the two poles.
		var xf: int = clampi(int(hop.x_flavor), -10, 10)
		if xf >= 0:
			axis_scores["citrus"] = maxf(float(axis_scores["citrus"]), float(xf))
		else:
			axis_scores["dank"] = maxf(float(axis_scores["dank"]), float(-xf))
		loci["aa"] = homozygous(clamp_aa(hop.alpha_acid_pct()), true)
	else:
		loci["aa"] = homozygous(6.0, true)
	for axis in AXES:
		var score: float = clamp_axis(float(axis_scores[axis]))
		# Signature notes are dominant; quiet background is recessive.
		loci[axis] = homozygous(score, score >= 5.0)
	loci["yield_vigor"] = homozygous(8.0, true)
	return {
		"karyotype": karyotype,
		"sex": karyotype_sex(karyotype),
		"loci": loci,
		"landrace": true,
		"name": hop.display_name if hop != null else "",
	}


static func copy_loci(loci: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in loci:
		var pair: Array = loci[k]
		var copied: Array = []
		for a in pair:
			copied.append(allele(float(a.get("value", 0.0)), bool(a.get("dominant", false))))
		out[k] = copied
	return out


## Bank pollen from an XY male so a later XX cone plant can be crossed without
## keeping the male on the bench.
static func bank_pollen(male: Dictionary) -> Dictionary:
	if String(male.get("karyotype", "")) != "XY":
		return {}
	return {
		"karyotype": "XY",
		"sex": "male",
		"loci": copy_loci(male.get("loci", {})),
		"landrace": bool(male.get("landrace", false)),
		"name": String(male.get("name", "")),
		"banked": true,
	}


## XX mother × XY father (live plant or banked pollen) → one diploid seedling.
static func cross(mother: Dictionary, father: Dictionary, seed_value: int = -1) -> Dictionary:
	if String(mother.get("karyotype", "")) != "XX":
		return {}
	if String(father.get("karyotype", "")) != "XY":
		return {}
	var rng := _rng(seed_value)
	var loci: Dictionary = {}
	var m_loci: Dictionary = mother.get("loci", {})
	var f_loci: Dictionary = father.get("loci", {})
	for locus in LOCI:
		var mp: Array = m_loci.get(locus, homozygous(5.0, true))
		var fp: Array = f_loci.get(locus, homozygous(5.0, true))
		loci[locus] = inherit_pair(mp, fp, rng)
	var karyotype: String = inherit_sex(rng)
	# F1 hybrid vigor: two different landrace parents lift Yield/Vigor.
	if bool(mother.get("landrace", false)) and bool(father.get("landrace", false)) \
			and String(mother.get("name", "")) != String(father.get("name", "")):
		var pair: Array = loci["yield_vigor"]
		loci["yield_vigor"] = [
			allele(clamp_axis(float(pair[0]["value"]) * F1_VIGOR), bool(pair[0]["dominant"])),
			allele(clamp_axis(float(pair[1]["value"]) * F1_VIGOR), bool(pair[1]["dominant"])),
		]
	return {
		"karyotype": karyotype,
		"sex": karyotype_sex(karyotype),
		"loci": loci,
		"landrace": false,
		"name": "",
	}


static func genome_to_dict(genome: Dictionary) -> Dictionary:
	return {
		"karyotype": String(genome.get("karyotype", "XX")),
		"sex": String(genome.get("sex", karyotype_sex(String(genome.get("karyotype", "XX"))))),
		"loci": copy_loci(genome.get("loci", {})),
		"landrace": bool(genome.get("landrace", false)),
		"name": String(genome.get("name", "")),
		"banked": bool(genome.get("banked", false)),
	}


static func genome_from_dict(d: Dictionary) -> Dictionary:
	var karyotype: String = String(d.get("karyotype", "XX"))
	if karyotype != "XX" and karyotype != "XY":
		karyotype = "XX"
	return {
		"karyotype": karyotype,
		"sex": karyotype_sex(karyotype),
		"loci": copy_loci(d.get("loci", {})),
		"landrace": bool(d.get("landrace", false)),
		"name": String(d.get("name", "")),
		"banked": bool(d.get("banked", false)),
	}
