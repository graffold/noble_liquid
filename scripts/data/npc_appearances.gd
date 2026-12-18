# npc_appearances.gd — canonical LOOK for each of the 10 rival brewers.
#
# Ported from the "Player Actions & Character" design canvas (const NPCS). Each
# record maps a brewer to concrete character-creator parts + colours, so the same
# CharacterBuilder that dresses the player also dresses every NPC. Keyed by the
# FULL name used in NpcDirectory / BrewerRelations; short names alias to it.
#
#   var look := NpcAppearances.look_for("Farmer Otis")   # -> CharacterAppearance
#   var meta := NpcAppearances.meta_for("Farmer Otis")   # -> {borough, role, prop, note}
class_name NpcAppearances

# Short design-name -> canonical game name (NpcDirectory).
const ALIASES := {
	"Ron": "Taproom Ron", "Liz": "Taproom Liz", "Otis": "Farmer Otis",
	"Warwick": "Hipster Warwick", "Thuban": "Hipster Thuban",
	"Gus": "Gus 'Keller' Marlow", "Dash": "Dashiell 'Dash' Okonkwo",
	"Misty": "Moss 'Misty' Rivers",
}

# One record per brewer. beard "match" => beard follows hair colour.
const ROSTER := {
	"Taproom Ron": {
		"borough": "Vista Point", "role": "the weary mentor", "prop": "pint",
		"body": "masc", "skin": "#e8b07f", "hair": "ponytail", "hair_color": "#8d8b86",
		"hat": "none", "beard": "full", "beard_color": "#8d8b86", "highlight": "sheen",
		"acc": "pendant", "outfit": "flannel", "shirt": "#8a4a55", "apron": "#7d5a3c",
		"pants": "#4c3b2c", "shoes": "#4a3526", "accent": "#2f3a46",
		"note": "Salt-and-pepper, loose tie-back. Decade-stained apron, ceramic pendant.",
	},
	"Taproom Liz": {
		"borough": "Crystal Oasis", "role": "the operator", "prop": "tablet",
		"body": "slim", "skin": "#f2d3b8", "hair": "bob", "hair_color": "#241d1b",
		"hat": "none", "beard": "none", "beard_color": "match", "highlight": "sheen",
		"acc": "none", "outfit": "blouse", "shirt": "#37414f", "apron": "#e2d3b0",
		"pants": "#22252b", "shoes": "#241b12", "accent": "#f5efe0",
		"note": "Sleek dark bob, sharp upright line. Half-apron she never dirties.",
	},
	"Farmer Otis": {
		"borough": "Maple Meadows", "role": "the immovable farmer", "prop": "barley",
		"body": "broad", "skin": "#b57c4a", "hair": "buzz", "hair_color": "#8d8b86",
		"hat": "seedcap", "beard": "mustache", "beard_color": "#8d8b86", "highlight": "none",
		"acc": "none", "outfit": "workjacket", "shirt": "#6b6252", "apron": "#c7b48c",
		"pants": "#4c3b2c", "shoes": "#4a3526", "accent": "#3a2d20",
		"note": "Built like a fence post. Faded seed cap, heavy grey moustache.",
	},
	"Brad": {
		"borough": "Maple Meadows", "role": "the ferment gremlin", "prop": "masonjar",
		"body": "slim", "skin": "#e8b07f", "hair": "messy", "hair_color": "#c9a464",
		"hat": "none", "beard": "stubble", "beard_color": "#c9a464", "highlight": "tips",
		"acc": "goggles", "outfit": "apron", "shirt": "#4e6b3c", "apron": "#c7b48c",
		"pants": "#6b6252", "shoes": "#6b5136", "accent": "#e8b04a",
		"note": "Sandy hair straight up, goggles shoved on the forehead, shorts always.",
	},
	"Hipster Warwick": {
		"borough": "The Heights", "role": "the buzz-chaser", "prop": "phone",
		"body": "masc", "skin": "#cf9a63", "hair": "fade", "hair_color": "#241d1b",
		"hat": "none", "beard": "goatee", "beard_color": "#241d1b", "highlight": "sheen",
		"acc": "earring", "outfit": "bibapron", "shirt": "#6d5a8a", "apron": "#2f2a24",
		"pants": "#2b323c", "shoes": "#f5efe0", "accent": "#e8b04a",
		"note": "Sharp fade, curated beard, gold earring. Always posed for a camera.",
	},
	"Hipster Thuban": {
		"borough": "The Heights", "role": "the shark", "prop": "seltzer",
		"body": "masc", "skin": "#e8b07f", "hair": "undercut", "hair_color": "#2aa39a",
		"hat": "none", "beard": "goatee", "beard_color": "#241d1b", "highlight": "streaks",
		"acc": "shades", "outfit": "printshirt", "shirt": "#a8433f", "apron": "#e2d3b0",
		"pants": "#22252b", "shoes": "#241b12", "accent": "#e8b04a",
		"note": "Electric-dyed over a slick undercut. Sunglasses indoors, gold chain.",
	},
	"Leslie": {
		"borough": "Clonewood", "role": "the sneaky-nice one", "prop": "clipboard",
		"body": "fem", "skin": "#f2d3b8", "hair": "curls", "hair_color": "#b5561f",
		"hat": "none", "beard": "none", "beard_color": "match", "highlight": "sheen",
		"acc": "freckles", "outfit": "vest", "shirt": "#3f6d7a", "apron": "#e2d3b0",
		"pants": "#3a5464", "shoes": "#d2478f", "accent": "#f5efe0",
		"note": "Bouncy curls, freckles, engineered-lovely smile. Everything tool-looped.",
	},
	"Gus 'Keller' Marlow": {
		"borough": "Clonewood", "role": "the humble underdog", "prop": "pint",
		"body": "masc", "skin": "#e8b07f", "hair": "receding", "hair_color": "#6b3f22",
		"hat": "none", "beard": "none", "beard_color": "match", "highlight": "none",
		"acc": "glasses", "outfit": "henley", "shirt": "#4e6b3c", "apron": "#e2d3b0",
		"pants": "#6b6252", "shoes": "#4a3526", "accent": "#c7b48c",
		"note": "Plain short cut, slightly receding. Simple glasses, bashful smile.",
	},
	"Wren": {
		"borough": "Vista Point", "role": "the quiet purist", "prop": "wildjar",
		"body": "slim", "skin": "#cf9a63", "hair": "looseknot", "hair_color": "#4a2a15",
		"hat": "none", "beard": "none", "beard_color": "match", "highlight": "none",
		"acc": "freckles", "outfit": "barncoat", "shirt": "#6b6252", "apron": "#c7b48c",
		"pants": "#4c3b2c", "shoes": "#6b5136", "accent": "#c7b48c",
		"note": "Slight and still. Handmade natural fibres, zero branding.",
	},
	"Dashiell 'Dash' Okonkwo": {
		"borough": "Crystal Oasis", "role": "the warm host", "prop": "spoon",
		"body": "broad", "skin": "#5c3520", "hair": "locs", "hair_color": "#241d1b",
		"hat": "none", "beard": "goatee", "beard_color": "#241d1b", "highlight": "none",
		"acc": "towel", "outfit": "chefapron", "shirt": "#3f6d7a", "apron": "#f5efe0",
		"pants": "#2b323c", "shoes": "#241b12", "accent": "#e8b04a",
		"note": "Short locs, neat beard, laugh lines. Towel slung over one shoulder.",
	},
	# ── Trades teachers (lessons) ──
	"Theo": {
		"borough": "—", "role": "the handyman", "prop": "none",
		"body": "broad", "skin": "#c68a5a", "hair": "buzz", "hair_color": "#3a2d20",
		"hat": "seedcap", "beard": "full", "beard_color": "match", "highlight": "none",
		"acc": "none", "outfit": "workjacket", "shirt": "#7a5a2c", "apron": "#c7b48c",
		"pants": "#3d4652", "shoes": "#4a3526", "accent": "#e8b04a",
		"note": "Hard hat energy without the hat. Knows what everything costs used.",
	},
	"Moss 'Misty' Rivers": {
		"borough": "—", "role": "the wildcrafter", "prop": "none",
		"body": "slim", "skin": "#d9a679", "hair": "messy", "hair_color": "#5a6b3c",
		"hat": "none", "beard": "none", "beard_color": "match", "highlight": "tips",
		"acc": "none", "outfit": "flannel", "shirt": "#4e6b3c", "apron": "#7d5a3c",
		"pants": "#4c3b2c", "shoes": "#4a3526", "accent": "#8fae6a",
		"note": "Moss-tinted hair, pockets full of things that grow.",
	},
}


const BREWER_SCENE_PATH := "res://scenes/npcs/npc_brewer.tscn"


static func canonical(name: String) -> String:
	return String(ALIASES.get(name, name))


## Instance a dressed brewer into `parent` at `pos`. Returns the NPCCharacter, or
## null if the name isn't a known brewer. The one-liner the visit / first-meeting
## system uses to put a brewer on screen.
static func spawn(name: String, parent: Node, pos: Vector2 = Vector2.ZERO):
	var canon := canonical(name)
	if not ROSTER.has(canon):
		push_warning("[NpcAppearances] unknown brewer: %s" % name)
		return null
	var scene: PackedScene = load(BREWER_SCENE_PATH)
	if scene == null:
		push_error("[NpcAppearances] missing %s" % BREWER_SCENE_PATH)
		return null
	var n = scene.instantiate()
	n.npc_name = canon
	n.appearance_id = canon
	parent.add_child(n)
	n.global_position = pos
	return n


static func has(name: String) -> bool:
	return ROSTER.has(canonical(name))


static func names() -> Array:
	return ROSTER.keys()


## The record dict (borough/role/prop/note + parts), or {} if unknown.
static func record_for(name: String) -> Dictionary:
	return ROSTER.get(canonical(name), {})


## Just the presentational metadata for dialogue / roster UI.
static func meta_for(name: String) -> Dictionary:
	var r := record_for(name)
	if r.is_empty():
		return {}
	return {"borough": r["borough"], "role": r["role"], "prop": r["prop"], "note": r["note"]}


## A ready-to-render CharacterAppearance for this brewer, or null if unknown.
static func look_for(name: String) -> CharacterAppearance:
	var r := record_for(name)
	if r.is_empty():
		return null
	var a := CharacterAppearance.new()
	a.body        = r["body"]
	a.skin_color  = Color(r["skin"])
	a.hairstyle   = r["hair"]
	a.hat         = r["hat"]
	a.facial_hair = r["beard"]
	a.accessory   = r["acc"]
	a.outfit      = r["outfit"]
	a.hair_color  = Color(r["hair_color"])
	var bc: String = r["beard_color"]
	if bc == "match" or bc == r["hair_color"]:
		a.beard_matches_hair = true
	else:
		a.beard_matches_hair = false
		a.beard_color = Color(bc)
	a.highlight_style = r["highlight"]
	a.highlight_auto  = true
	a.shirt_color = Color(r["shirt"])
	a.apron_color = Color(r["apron"])
	a.pants_color = Color(r["pants"])
	a.shoe_color  = Color(r["shoes"])
	a.accent_color = Color(r["accent"])
	return a
