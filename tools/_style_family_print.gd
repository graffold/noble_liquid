# tools/_style_family_print.gd — family of keg style names vs customer wish ids. headless -s.
extends SceneTree
func _init() -> void:
	for s in ["Pilsner (German)", "New England IPA", "Oatmeal Stout", "Hefeweizen", "Saison", "American Pale Ale", "Blonde Ale"]:
		print("TAP  %-20s -> %s" % [s, StyleSimilarity.family_of(s)])
	var seen := {}
	for b in CustomerBase.BOROUGH_STYLES:
		for s in CustomerBase.BOROUGH_STYLES[b]:
			seen[s] = StyleSimilarity.family_of(s)
	print("WISH ", seen)
	quit()
