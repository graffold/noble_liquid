# npc_directory.gd
# Static list of every collaboration-eligible NPC from "2 worldbuilding".
# Used by the Computer → Email tab so the player can send collab invites.
class_name NpcDirectory

class Npc:
	var npc_name: String = ""
	var role: String = ""        # "Taproom", "Farmer", "Hipster", "Shopkeeper", etc.
	var borough: String = ""     # "Maple Meadows", "The Heights", ...
	var best_beers: String = ""
	var bio: String = ""
	var brewery: String = ""     # Name of the brewery this NPC owns/works at (brewers only)

static var _npcs: Array = []

static func _make(p_name: String, role: String, borough: String, beers: String, bio: String, brewery: String = "") -> Npc:
	var n = Npc.new()
	n.npc_name     = p_name
	n.role        = role
	n.borough     = borough
	n.best_beers  = beers
	n.bio         = bio
	n.brewery     = brewery
	return n

static func _build() -> void:
	_npcs = [
		_make("Taproom Ron",        "Taproom Owner",    "Vista Point",     "Pale Ale, Porter",
			  "Artistic brewer / small-business owner. Great for collabs.",
			  "Multiple of Sins"),
		_make("Taproom Liz",        "Taproom Owner",    "Crystal Oasis",   "Czech Lagers, Seasonals",
			  "Type-A overachiever. Knows release parties & social media.",
			  "Science Beyond Its Limit Brewery"),
		_make("Farmer Otis",        "Farmer",           "Maple Meadows",   "IPA, Barrel-Aged Dark",
			  "Stoic, self-reliant. Hops & malt advice.",
			  "Lonely Cloud Brewing Co"),
		_make("Brad",               "Brewer",           "Maple Meadows",   "Saisons, Honey Ales, Belgian",
			  "High energy. Wild fermentation & natural ingredients.",
			  "Odd Chirping Brewing"),
		_make("Hipster Warwick",    "Hipster Brewer",   "The Heights",     "Hazy, Pastry Stouts",
			  "Dry-hop master. Social media wild card.",
			  "Neon Bee Brewing"),
		_make("Hipster Thuban",     "Hipster Brewer",   "The Heights",     "Pastry Stouts, Fruited Sours, Seltzers",
			  "Flashy. Flavor shortcuts & marketing.",
			  "Single Cell Sharks"),
		_make("Leslie",             "Brewer",           "Clonewood",       "Light Lagers, German Lagers",
			  "Ball of energy. Knows equipment & efficiency.",
			  "Local Twist Brewing"),
		_make("Gus 'Keller' Marlow","Homebrewer",       "Clonewood",       "Light Lager, Pilsner, Kölsch",
			  "Self-taught garage brewer made good. Humble, endlessly passionate about clean, crushable lagers — a light lager has nowhere to hide.",
			  "Some Last Name Brewing"),
		_make("Wren",               "Wild Brewer",      "Vista Point",     "Wild Ales, Farmhouse Saisons, Fruited Gose",
			  "Quiet coolship obsessive. Nerdy-warm, shares everything with the genuinely curious, indifferent to hype. A stickler for style.",
			  "Dangerous and Irresponsible"),
		_make("Dashiell 'Dash' Okonkwo","Brewer",       "Crystal Oasis",   "Belgian Tripels, Saisons, Fruited Ales",
			  "Chef-turned-brewer in the fancy borough who loves feeding people. Warm, collaborative, a gracious dealmaker.",
			  "Moon Lit Path Brewery"),
		_make("Theo",                "Handyman",         "—",               "—",
			  "Foraging, crafting, great deals on used gear."),
		_make("Shopkeeper Clara",   "Shopkeeper",       "—",               "—",
			  "Quietly wise wildcrafter. Rare ingredients."),
		_make("Dr. Aris Thorne",    "Horticulturist",   "—",               "—",
			  "Plant scientist. Disease-resistant strains."),
		_make("Moss 'Misty' Rivers","Wildcrafter",      "—",               "—",
			  "Intuitive forager. Forest-wise."),
		_make("Silas 'Chip' Oakwell","Woodworker",      "—",               "—",
			  "Precision artisan. Custom wood gear."),
		_make("Ember 'Flare' Vane", "Glass Blower",     "—",               "—",
			  "Focused, heat-tolerant. Custom glassware."),
		_make("Jax 'Anvil' Sterling","Metalworker",     "—",               "—",
			  "Methodical. Custom brew metal fab."),
	]

static func all_npcs() -> Array:
	if _npcs.is_empty():
		_build()
	return _npcs

static func get_by_name(p_name: String) -> Npc:
	for n in all_npcs():
		if n.npc_name == p_name:
			return n
	return null

static func get_by_brewery(p_brewery: String) -> Npc:
	for n in all_npcs():
		if n.brewery == p_brewery:
			return n
	return null
