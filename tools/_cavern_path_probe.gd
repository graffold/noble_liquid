extends SceneTree
# Probe: how many pipe cells reach the two nearest Wild Yeast Caverns, over several seeds.
func _initialize() -> void:
	await process_frame
	var cs = root.get_node("/root/CaveState")
	for s in [11, 222, 3333, 44444]:
		cs._seed = s
		cs._cavern_cache = []
		cs._cavern_lookup_cache = {}
		cs._cavern_sealed_boundary_cache = {}
		cs._cavern_sealed_boundary_built = false
		cs._cavern_entrances_cache = {}
		cs._cavern_entrances_built = false
		var lens: Array = []
		var defs: Array = cs._cavern_defs()
		for c in defs:
			var p: Array = cs.shortest_pathway_to_cavern(int(c["id"]))
			lens.append(p.size())
		lens.sort()
		print("seed ", s, " n=", defs.size(), " lens=", lens)
	quit()
