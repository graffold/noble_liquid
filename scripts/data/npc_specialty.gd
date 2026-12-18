# npc_specialty.gd
# What each brewer NPC is KNOWN FOR, and therefore what a collaboration with
# them can teach. Derived from NpcDirectory.best_beers so it stays true to the
# worldbuilding text rather than drifting into a hand-authored table.
#
# ── The two rules this encodes ───────────────────────────────────────────────
# 1. Style is constrained to who they are. You pick the beer, but a brewer only
#    offers the FAMILIES they're known for — you can't collab a saison with the
#    lager brewer. Each brewer is a doorway to specific knowledge, so befriending
#    many brewers is how you broaden your range.
# 2. The ceiling rule. A brewer can only teach up to their OWN mastery in a
#    family (60/80/100). Their SIGNATURE family caps at 100; secondary families
#    they dabble in cap lower. To pass a brewer's ceiling, collab with a better
#    one — or grind it solo.
class_name NpcSpecialty

## Loose marketing terms in best_beers → one of BreweryReputation's six family
## keys. Ordered so more specific terms match first.
const TERM_FAMILY := {
	"hazy": "hoppy", "neipa": "hoppy", "ipa": "hoppy", "pale ale": "hoppy",
	"pale": "hoppy", "hoppy": "hoppy",
	"pastry": "dark", "stout": "dark", "porter": "dark", "dark": "dark",
	"brown": "dark", "roast": "dark",
	"barrel": "strong", "imperial": "strong", "strong": "strong",
	"barleywine": "strong", "honey": "strong",
	"saison": "farmhouse", "belgian": "farmhouse", "farmhouse": "farmhouse",
	"wit": "farmhouse", "abbey": "farmhouse",
	"sour": "sour", "fruited": "sour", "gose": "sour", "lambic": "sour",
	"funk": "sour", "wild": "sour", "seltzer": "sour",
	"lager": "crisp", "pils": "crisp", "czech": "crisp", "helles": "crisp",
	"light": "crisp", "crisp": "crisp", "german lager": "crisp",
	"seasonal": "crisp",
}

## Skills a collaboration in each family exercises — what the brewer teaches.
## Reads through the LearningSystem, so the mentor ceiling-raise applies.
const FAMILY_SKILLS := {
	"hoppy":     ["hop_utilization", "fermentation", "palate"],
	"crisp":     ["heat_exchange", "mash_chemistry", "fermentation"],
	"dark":      ["mash_chemistry", "malting", "palate"],
	"strong":    ["fermentation", "yeast_handling", "mash_chemistry"],
	"farmhouse": ["wild_fermentation", "fermentation", "yeast_handling"],
	"sour":      ["wild_fermentation", "filtration", "palate"],
}


class Specialty:
	var families: Array = []            # ordered; [0] is signature
	var ceiling: Dictionary = {}        # family -> 60/80/100
	var signature: String = ""

	func teaches(family: String) -> bool:
		return family in families

	func ceiling_for(family: String) -> float:
		return float(ceiling.get(family, 0.0))


static var _cache: Dictionary = {}      # npc_name -> Specialty


## The specialty for a brewer, parsed once and cached. Non-brewer NPCs (the
## trades folk, whose best_beers is "—") come back with no families and are
## not collab-eligible for beer.
static func for_npc(npc_name: String) -> Specialty:
	if _cache.has(npc_name):
		return _cache[npc_name]
	var npc = NpcDirectory.get_by_name(npc_name)
	var spec := Specialty.new()
	if npc != null and npc.best_beers != "" and npc.best_beers != "—":
		_parse(npc.best_beers, spec)
	_cache[npc_name] = spec
	return spec


static func _parse(best_beers: String, spec: Specialty) -> void:
	var lower := best_beers.to_lower()
	# Order families by where they FIRST appear in the text — a brewer lists
	# their signature first ("Saisons, Honey Ales, Belgian" ⇒ farmhouse leads,
	# not strong, even though "honey" also reads as strong).
	var first_pos: Dictionary = {}   # family -> earliest char index
	for term in TERM_FAMILY:
		var at: int = lower.find(term)
		if at < 0:
			continue
		var fam: String = TERM_FAMILY[term]
		if not first_pos.has(fam) or at < int(first_pos[fam]):
			first_pos[fam] = at
	# Fall back to the family resolver for anything the keyword table missed.
	if first_pos.is_empty():
		var pos := 0
		for piece in best_beers.split(","):
			var fam := _resolve(piece.strip_edges())
			if fam != "" and not first_pos.has(fam):
				first_pos[fam] = pos
			pos += 1
	if first_pos.is_empty():
		return
	var ordered: Array = first_pos.keys()
	ordered.sort_custom(func(a, b): return int(first_pos[a]) < int(first_pos[b]))
	spec.families = ordered
	spec.signature = ordered[0]
	# Signature caps at mastery (100); everything else they dabble in caps at 80.
	for i in ordered.size():
		spec.ceiling[ordered[i]] = 100.0 if i == 0 else 80.0


static func _resolve(piece: String) -> String:
	if piece == "":
		return ""
	var ss = _style_similarity()
	if ss and ss.has_method("family_of"):
		var fam: String = ss.family_of(piece)
		if fam != "":
			return fam
	return ""


static func _style_similarity():
	# StyleSimilarity is a plain class with a static family_of(); load the script.
	return load("res://scripts/taproom/style_similarity.gd")


## Every brewer NPC that can collaborate (has at least one known family).
static func collab_brewers() -> Array:
	var out := []
	for npc in NpcDirectory.all_npcs():
		var spec := for_npc(npc.npc_name)
		if not spec.families.is_empty():
			out.append(npc.npc_name)
	return out


## The skills a collab in this family teaches.
static func skills_for_family(family: String) -> Array:
	return (FAMILY_SKILLS.get(family, []) as Array).duplicate()


static func family_display(family: String) -> String:
	match family:
		"hoppy":     return "Hoppy"
		"crisp":     return "Crisp & Light"
		"dark":      return "Dark & Malty"
		"strong":    return "Big & Strong"
		"farmhouse": return "Farmhouse"
		"sour":      return "Sour & Funky"
	return family.capitalize()
