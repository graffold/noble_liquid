# _tasting_shot.gd — renders the tasting card and saves a PNG.
#   godot --path . -s tools/_tasting_shot.gd -- <out_dir> [palate]
extends SceneTree

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://"
	var palate: float = float(args[1]) if args.size() > 1 else 45.0
	var ls = root.get_node_or_null("LearningSystem")
	if ls:
		ls.raise_ceiling("palate", "mentor")
		ls.grant("palate", palate)
	root.get_node("IngredientInventory").set("citra_oz", 176.0)
	var p := FlavorProfile.new()
	for k in {"citrus": 1.0, "tropical": 0.55, "dank": 0.5, "pine": 0.3, "biscuit": 0.25, "stonefruit": 0.2}.keys():
		pass
	p.add("citrus", 1.0); p.add("tropical", 0.55); p.add("dank", 0.5); p.add("pine", 0.3)
	p.add("biscuit", 0.25); p.add("stonefruit", 0.2)
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var card = load("res://scripts/ui/tasting_card.gd").new()
	card.setup("FMT #2 — West Coast IPA", p,
			{"ibu": 65.0, "body_score": 0.25, "faults": {"diacetyl": 0.28}, "seed_key": "shot"}, "shot_%d" % int(palate))
	scene.add_child(card)
	for i in range(12):
		await process_frame
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join("tasting_card_%d.png" % int(palate)))
	quit(0)
