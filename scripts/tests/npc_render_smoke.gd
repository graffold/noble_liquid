# Headless smoke test: the 10 brewers dress from the roster and render frames.
# Run: Godot --headless -s res://scripts/tests/npc_render_smoke.gd
extends SceneTree

func _init() -> void:
	# Defer so autoloads (MenuStack, PortraitDialogue) are ready before we
	# instantiate an NPCCharacter scene that references them.
	_run.call_deferred()

func _run() -> void:
	var fail := 0

	# 1) look_for + build_frames for every roster brewer
	for name in NpcAppearances.names():
		var look := NpcAppearances.look_for(name)
		if look == null:
			push_error("no look for %s" % name); fail += 1; continue
		var fr := CharacterBuilder.build_frames(look)
		var ok := fr != null and fr.has_animation("idle_down") and fr.has_animation("walk_side")
		if not ok:
			push_error("frames missing for %s" % name); fail += 1
		var m := NpcAppearances.meta_for(name)
		print("%-26s %s / %s / prop=%s" % [name, m["borough"], m["role"], m["prop"]])

	# 2) alias resolves (short name -> full)
	if NpcAppearances.canonical("Otis") != "Farmer Otis":
		push_error("alias Otis failed"); fail += 1

	# 3) spawn a dressed brewer into the tree and confirm its Visual got frames
	var host := Node2D.new()
	root.add_child(host)
	var brewer = NpcAppearances.spawn("Dash", host, Vector2(120, 80))
	if brewer == null:
		push_error("spawn returned null"); fail += 1
	else:
		var vis = brewer.get_node_or_null("Visual")
		if vis == null or vis.sprite_frames == null or not vis.sprite_frames.has_animation("idle_down"):
			push_error("spawned brewer Visual has no frames"); fail += 1
		else:
			print("spawned %s -> Visual frames OK (%d anims)" % [
				brewer.npc_name, vis.sprite_frames.get_animation_names().size()])

	# 4) skin_color survives save round-trip
	var a := CharacterAppearance.new(); a.skin_color = Color("#5c3520")
	var b := CharacterAppearance.new(); b.from_dict(a.to_dict())
	if b.skin_color != Color("#5c3520"):
		push_error("skin_color lost in save round-trip"); fail += 1

	print("NPC RENDER SMOKE: %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(fail)
