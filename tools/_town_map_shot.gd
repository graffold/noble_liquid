# Stills of the Town Map screen (needs a window):  Godot --path . -s res://tools/_town_map_shot.gd -- <out dir>
extends SceneTree

const PICKS := {"valley": "", "maple_meadows": "Creek Jump", "the_heights": "The Tap List", "clonewood": "The Beer Can Tower",
	"vista_point": "The Co-op Gallery", "crystal_oasis": "Club Tunnel"}

func _initialize() -> void:
	var out: String = (Array(OS.get_cmdline_user_args()) + ["user://town_map"])[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1280, 720)
	await process_frame
	var screen = load("res://scripts/ui/town_map_screen.gd").new()
	root.add_child(screen)
	for id in PICKS:
		screen.show_borough(id)
		await process_frame
		for b in screen._list.get_children():
			if b is Button and b.text == PICKS[id]:
				b.grab_focus()
		for i in 4:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join(id + ".png"))
	quit()
