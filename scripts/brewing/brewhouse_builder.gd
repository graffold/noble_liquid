# brewhouse_builder.gd
# Spawns a whole brewhouse — the right vessels (by role, sized per BBL) plus the
# access structure (gap stairs / catwalk / square platform) — from a
# BrewhouseLayout spec, as CHILDREN of a `site` container so a brewery can hold
# several independent, movable brewhouses. Everything it makes is tagged
# `brewhouse_built` so a rebuild clears just that site's pieces.
#
# Vessels are real `Vessel` nodes with the correct `vessel_key`, so Brewhouse
# Manager finds them exactly as it does the hand-placed ones. Positions are LOCAL
# to the site (origin defaults to 0,0) so moving the site moves the whole thing.
class_name BrewhouseBuilder

const GROUP := "brewhouse_built"
## Each vessel is its own Blender render (tools/blender/build_brewhouse.py → assets/tanks/bh_*):
## cone tops, vents, rake motors and doors, so a brewhouse never looks like a fermentor or a
## bright tank. false = the older look (one picture for 5 BBL, drawn shapes for the rest).
const USE_VESSEL_ART := true

## Build a `size_bbl` brewhouse as children of `site`, laid out around local `origin`.
static func build(site: Node, size_bbl: int, origin: Vector2 = Vector2.ZERO) -> void:
	clear(site)
	var spec := BrewhouseLayout.build_spec(size_bbl, origin)
	var vessels: Array = spec["vessels"]
	var last_role := _last_process_role(vessels)
	var idx := 0
	var paint: Dictionary = site.get("paint") if site.get("paint") is Dictionary else {}
	var per_vessel := false
	for vinfo in vessels:
		var v := _spawn_vessel(site, vinfo, idx, String(vinfo["role"]) == last_role)
		# Each vessel drawn as its own Blender render (12-14, the FVs' house style)
		var key := "bh_%d_%s" % [size_bbl, String(vinfo["role"])]
		if USE_VESSEL_ART and TankArtRig.has_art(key) and v.has_method("set_tank_art"):
			v.set_tank_art(key, paint)
			per_vessel = true
		idx += 1
	_spawn_access(site, spec, size_bbl)
	# small rigs: the skid (frame, pump, panel, joining pipes) over the vessels
	var skid_key := "bh_%d_skid" % size_bbl
	if per_vessel and TankArtRig.has_art(skid_key):
		var sk := BrewhouseSkid.new()
		sk.name = "BrewhouseSkid"
		sk.add_to_group(GROUP)
		site.add_child(sk)
		sk.position = Vector2(origin.x, origin.y + BrewhouseLayout._std_height(size_bbl) * BrewhouseLayout.PX_PER_FT * 0.5)
		sk.setup(skid_key, paint)
	if not per_vessel and BrewhouseArt.has_art(size_bbl):
		_spawn_art(site, size_bbl, origin)       # the old one-sprite rig (fallback)

## Rigs with a rendered model (BrewhouseArt.RIGS) draw as one sprite seated on the
## floor line; the vessels keep their collision/clicks but hide their silhouettes.
static func _spawn_art(site: Node, size_bbl: int, origin: Vector2) -> void:
	for n in site.get_children():
		if n.is_in_group(GROUP) and n.has_method("set_art_hidden"):
			n.set_art_hidden(true)
	var art := BrewhouseArt.new()
	art.name = "BrewhouseArt"
	art.setup(size_bbl)
	art.add_to_group(GROUP)
	site.add_child(art)
	var floor_y := origin.y + BrewhouseLayout._std_height(size_bbl) * BrewhouseLayout.PX_PER_FT * 0.5
	art.position = Vector2(origin.x, floor_y)

## Remove any brewhouse pieces this site previously spawned (scoped to the site).
static func clear(site: Node) -> void:
	for n in site.get_children():
		if n.is_in_group(GROUP):
			n.remove_from_group(GROUP)
			n.queue_free()

## Knockout happens from the whirlpool if there is one, else the boil kettle.
static func _last_process_role(vessels: Array) -> String:
	for role in ["whirlpool", "boil_kettle"]:
		for v in vessels:
			if String(v["role"]) == role:
				return role
	return "boil_kettle"

static func _spawn_vessel(parent: Node, vinfo: Dictionary, idx: int, is_last: bool) -> Node:
	var v := StaticBody2D.new()
	v.set_script(load("res://scripts/brewing/vessel.gd"))
	v.name = "BH_%s_%d" % [String(vinfo["role"]), idx]
	v.set("vessel_key", String(vinfo["role"]))
	if is_last:
		v.set("has_output_valve", true)

	var vis := ColorRect.new()
	vis.name = "Visual"
	v.add_child(vis)

	var col := CollisionShape2D.new()
	col.name = "Col"
	var rs := RectangleShape2D.new()
	rs.size = Vector2(60, 40)          # placeholder; VesselSilhouette resizes it
	col.shape = rs
	v.add_child(col)

	var lbl := Label.new()
	lbl.name = "Label"
	lbl.text = String(vinfo["label"])
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 12)
	v.add_child(lbl)

	var inter := Node.new()
	inter.name = "VesselInteraction"
	inter.set_script(load("res://scripts/brewing/vessel_interaction.gd"))
	v.add_child(inter)

	v.z_index = int(vinfo["z"])
	v.add_to_group(GROUP)
	parent.add_child(v)
	v.position = vinfo["pos"]           # LOCAL to the site container

	var d: Dictionary = vinfo["dims"]
	v.configure_brewhouse(float(d["footprint_tiles"]), float(d["height_ft"]),
		String(d["top_fitting"]), float(vinfo["manway_side"]), bool(d["grain_door"]),
		bool(d.get("simple", false)))
	return v

static func _spawn_access(parent: Node, spec: Dictionary, size_bbl: int) -> void:
	var access: Dictionary = spec["access"]
	var kind := String(access["kind"])
	if kind == "none":
		return                                 # 5 BBL nano rig — floor-level, no access
	if kind == "gap_stairs":
		var st := StaticBody2D.new()
		st.set_script(load("res://scripts/brewing/brewhouse_stairs.gd"))
		st.name = "BrewhouseStairs"
		st.z_index = 0
		st.add_to_group(GROUP)
		parent.add_child(st)
		st.position = access["pos"]
		return

	var ac := StaticBody2D.new()
	ac.set_script(load("res://scripts/brewing/brewhouse_access.gd"))
	ac.name = "BrewhouseAccess"
	ac.add_to_group(GROUP)
	parent.add_child(ac)
	ac.position = access["pos"]

	if kind == "catwalk":
		var std_h := BrewhouseLayout._std_height(size_bbl) * BrewhouseLayout.PX_PER_FT
		var hip := 3.0 * BrewhouseLayout.PX_PER_FT       # tank tops sit ~3 ft (hip) above the deck
		# Seat the access node at the FLOOR line (tank feet = +half below the row centre)
		# so the staircase reaches the ground; the deck then sits `lift` above the floor.
		ac.position = access["pos"] + Vector2(0.0, std_h * 0.5)
		ac.call("configure", {"mode": "catwalk", "span": float(access["span"]) + 40.0,
			"lift": maxf(std_h - hip, 24.0), "z": 0, "stair_dx": float(access.get("stair_dx", 0.0)),
			"stair_dxs": access.get("stair_dxs", []), "stair_w": float(access.get("stair_w", 60.0))})
	else:  # square_platform
		var d := float(access["front_y"]) - float(access["back_y"])
		ac.call("configure", {"mode": "square", "deck_hw": float(access["deck_hw"]),
			"depth": d, "z": 0})
