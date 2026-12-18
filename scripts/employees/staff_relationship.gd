# staff_relationship.gd
# One pairwise relationship between two employees. Keyed "a|b" with sorted ids,
# mirroring the FlavorKnowledge.pair_attempts convention already in the project.
#
# `authored` matters: hand-seeded backstory pairs (two who trained under the
# same brewer, an ex-couple, someone who used to be another's boss) must
# survive the daily formula recompute instead of being averaged away.
class_name StaffRelationship

## Below this magnitude a pair reads as neutral and no edge is drawn — that is
## what stops the chemistry web becoming N² spaghetti at eight people.
const NOTABLE: float = 20.0
## Open conflict. StaffLens will NEVER hide or flip an edge past this — failing
## to notice a screaming match would just be unfair.
const OPEN_CONFLICT: float = -60.0

var value: float = 0.0            # -100 (conflict) .. +100 (works well)
var shifts_together: int = 0
var discovered: bool = false      # gates the edge in StaffLens
var authored: bool = false        # backstory; never recomputed
var note: String = ""             # authored flavour text, if any


static func key_for(a: String, b: String) -> String:
	return "%s|%s" % ([a, b] if a <= b else [b, a])


func is_notable() -> bool:
	return absf(value) >= NOTABLE


func is_open_conflict() -> bool:
	return value <= OPEN_CONFLICT


func to_dict() -> Dictionary:
	return {
		"value": value, "shifts_together": shifts_together,
		"discovered": discovered, "authored": authored, "note": note,
	}


static func from_dict(d: Dictionary) -> StaffRelationship:
	var r := StaffRelationship.new()
	r.value           = float(d.get("value", 0.0))
	r.shifts_together = int(d.get("shifts_together", 0))
	r.discovered      = bool(d.get("discovered", false))
	r.authored        = bool(d.get("authored", false))
	r.note            = str(d.get("note", ""))
	return r
