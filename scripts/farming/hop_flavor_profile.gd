# hop_flavor_profile.gd — spider-graph axes, AA%, and X-Flavor for a hop genome.
# Flavor/aroma spokes stay on 0–10. X-Flavor is the authored dank↔citrus score
# on −10..+10, computed as citrus − dank and clamped.
class_name HopFlavorProfile

const AXES: Array = [
	"citrus", "tropical", "berry_stonefruit", "floral",
	"herbal_spicy", "pine_resin", "dank",
]
const X_FLAVOR_MIN: int = -10
const X_FLAVOR_MAX: int = 10


static func clamp_x_flavor(value: float) -> int:
	return clampi(int(round(value)), X_FLAVOR_MIN, X_FLAVOR_MAX)


static func x_flavor_from_axes(axes: Dictionary) -> int:
	return clamp_x_flavor(float(axes.get("citrus", 0.0)) - float(axes.get("dank", 0.0)))


static func clamp_axes(axes: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for axis in AXES:
		out[axis] = HopGenome.clamp_axis(float(axes.get(axis, 0.0)))
	return out


## Full readout for UI: axes (0–10), aa (%), x_flavor (−10..+10), yield_vigor.
static func from_genome(genome: Dictionary, axes_override: Dictionary = {}) -> Dictionary:
	var expressed: Dictionary = HopGenome.express(genome.get("loci", {}))
	var axes: Dictionary = HopGenome.axes_from_loci(genome.get("loci", {}))
	if not axes_override.is_empty():
		axes = clamp_axes(axes_override)
	var aa: float = HopGenome.clamp_aa(float(expressed.get("aa", 6.0)))
	return {
		"axes": axes,
		"aa": aa,
		"aa_pct": aa,
		"x_flavor": x_flavor_from_axes(axes),
		"yield_vigor": HopGenome.clamp_axis(float(expressed.get("yield_vigor", 0.0))),
		"karyotype": String(genome.get("karyotype", "XX")),
		"sex": HopGenome.karyotype_sex(String(genome.get("karyotype", "XX"))),
	}


static func from_cultivar(cv) -> Dictionary:
	if cv == null:
		return from_genome({})
	var genome: Dictionary = cv.genome if cv.genome is Dictionary else {}
	if genome.is_empty() and cv.has_method("ensure_genome"):
		cv.ensure_genome()
		genome = cv.genome
	var override: Dictionary = cv.spider_axes if cv.spider_axes is Dictionary else {}
	var profile: Dictionary = from_genome(genome, override)
	profile["boost_notes"] = cv.boost_notes.duplicate() if cv.boost_notes is Array else []
	profile["boost_axes"] = cv.boost_axes.duplicate() if "boost_axes" in cv and cv.boost_axes is Dictionary else {}
	profile["name"] = cv.display_name()
	return profile


static func axis_label(axis: String) -> String:
	return String(HopGenome.AXIS_LABELS.get(axis, axis.capitalize()))
