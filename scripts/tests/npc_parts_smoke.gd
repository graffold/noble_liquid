# Headless smoke test for the NPC character parts port.
# Run: Godot --headless -s res://scripts/tests/npc_parts_smoke.gd
extends SceneTree

func _init() -> void:
	var d := CharacterBuilder.data()
	assert(not d.is_empty(), "character_sprites.json failed to parse")
	var fail := 0

	# 1) every part id in each category must build without error
	for kind in ["hair", "hats", "facial_hair", "outfits", "accessories"]:
		var opts: Array = CharacterBuilder.options(kind)
		print("%s: %d options" % [kind, opts.size()])
		for o in opts:
			var app := CharacterAppearance.new()
			match kind:
				"hair": app.hairstyle = o["id"]
				"hats": app.hat = o["id"]
				"facial_hair": app.facial_hair = o["id"]
				"outfits": app.outfit = o["id"]
				"accessories": app.accessory = o["id"]
			var fr := CharacterBuilder.build_frames(app)
			if fr == null or fr.get_animation_names().is_empty():
				push_error("build failed for %s=%s" % [kind, o["id"]]); fail += 1

	# 2) the 10 NPC looks from the design roster
	var npcs := [
		{"body":"masc","hair":"ponytail","hat":"none","beard":"full","acc":"pendant","outfit":"flannel"},
		{"body":"slim","hair":"bob","hat":"none","beard":"none","acc":"none","outfit":"blouse"},
		{"body":"broad","hair":"buzz","hat":"seedcap","beard":"mustache","acc":"none","outfit":"workjacket"},
		{"body":"slim","hair":"messy","hat":"none","beard":"stubble","acc":"goggles","outfit":"apron"},
		{"body":"masc","hair":"fade","hat":"none","beard":"goatee","acc":"earring","outfit":"bibapron"},
		{"body":"masc","hair":"undercut","hat":"none","beard":"goatee","acc":"shades","outfit":"printshirt"},
		{"body":"fem","hair":"curls","hat":"none","beard":"none","acc":"freckles","outfit":"vest"},
		{"body":"masc","hair":"receding","hat":"none","beard":"none","acc":"glasses","outfit":"henley"},
		{"body":"slim","hair":"looseknot","hat":"none","beard":"none","acc":"freckles","outfit":"barncoat"},
		{"body":"broad","hair":"locs","hat":"none","beard":"goatee","acc":"towel","outfit":"chefapron"},
	]
	for n in npcs:
		var app := CharacterAppearance.new()
		app.body = n["body"]; app.hairstyle = n["hair"]; app.hat = n["hat"]
		app.facial_hair = n["beard"]; app.accessory = n["acc"]; app.outfit = n["outfit"]
		var fr := CharacterBuilder.build_frames(app)
		if fr == null or fr.get_animation_names().is_empty():
			push_error("NPC build failed: %s" % str(n)); fail += 1

	# 3) round-trip the new field through save data
	var a := CharacterAppearance.new(); a.accessory = "shades"
	var b := CharacterAppearance.new(); b.from_dict(a.to_dict())
	if b.accessory != "shades":
		push_error("accessory did not survive to_dict/from_dict"); fail += 1

	print("NPC PARTS SMOKE: %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(fail)
