# forest_find.gd — one walk-up thing of the living forest, step 3 (ForestLife): a wild
# hop vine, a bee tree, the OG's camp + trail marker, the collapsed mine, the hunting
# stand, a windfall or the beaver dam, and the four places (ForestLife.PLACES).
# Spawned by forest_life_layer.gd; art is baked in Blender (art work/forest finds 3d/).
class_name ForestFind
extends ForestMenuNode

const OUTSIDE_SCENE := "res://scenes/outside.tscn"
const BARK_TINT := Color(0.72, 0.64, 0.56)   # the baked bark is lighter than the game's tree trunks

var find_id: String = ""     # ForestLife.FINDS id, windfall id, or "dam"
var kind: String = ""        # hop / hive / camp / marker / mine / stand / windfall / dam / giant / tower / ruin / dock
var data: Dictionary = {}    # the windfall's dict
var _t: float = 0.0

func _fl():
	return get_node_or_null("/root/ForestLife")

func _ready() -> void:
	prompt = _prompt_for()
	match kind:
		"mine", "camp": zone_size = Vector2(150, 110)
		"windfall": zone_size = Vector2(120, 110)
		"dam": zone_size = Vector2(130, 130)
		"marker": zone_size = Vector2(60, 60)
		"giant": zone_size = Vector2(200, 170)
		"tower": zone_size = Vector2(170, 210)
		"ruin": zone_size = Vector2(250, 210)
		"dock": zone_size = Vector2(80, 300)
		_: zone_size = Vector2(90, 90)
	super._ready()
	var fl = _fl()
	if fl:
		fl.changed.connect(_sync)
	_sync()

func _prompt_for() -> String:
	match kind:
		"hop": return "Wild hop vine"
		"hive": return "Wild bees"
		"camp": return "Old camp"
		"marker": return "Carved post"
		"mine": return "Collapsed mine"
		"stand": return "Hunting stand"
		"windfall": return "Windfall — saw it up"
		"dam": return "Beaver dam"
		"giant": return "The Old Giant"
		"tower": return "Fire tower"
		"ruin": return "Ruined brewhouse"
		"dock": return "Pond dock"
	return "Look"

## Windfalls go once sawn up, the dam once torn out; everything else always.
func is_live() -> bool:
	var fl = _fl()
	if fl == null:
		return true
	match kind:
		"windfall": return not fl.windfall(find_id).is_empty()
		"dam": return fl.dam_start >= 0
	return true

func _sync() -> void:
	var live := is_live()
	visible = live
	set_deferred("monitoring", live)
	if not live:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("unregister"):
			vim.unregister(self)
		if kind == "windfall":
			queue_free()
	if kind == "windfall" and live:
		data = _fl().windfall(find_id)
	queue_redraw()

func _exit_tree() -> void:
	_close()   # freed with its menu open (a dam torn out, a windfall sawn up)

func _process(delta: float) -> void:
	if kind == "hive" and visible:
		_t += delta
		queue_redraw()   # the bees

# ── menu ─────────────────────────────────────────────────────────────────────
func _title() -> String:
	var fl = _fl()
	match kind:
		"hop": return str(fl.WILD_HOPS[find_id].name) if fl else "Wild hop vine"
		"windfall":
			return "Windfall — %s" % str(data.get("species", "tree"))
	if fl and fl.PLACES.has(find_id):
		return str(fl.PLACES[find_id].name)
	return str(fl.FINDS[find_id].name) if fl and fl.FINDS.has(find_id) else prompt

func _subtitle() -> String:
	var fl = _fl()
	if fl == null:
		return ""
	match kind:
		"hop":
			var w: Dictionary = fl.WILD_HOPS[find_id]
			var notes: Array = []
			for n in w.notes:
				notes.append(str(n[0]).replace("_", " "))
			return "%s\nNotes: %s · alpha ~%.1f%% · wild genetics (tough, light crop, offspring scatter)" % [str(w.blurb), ", ".join(notes), float(w.alpha)]
		"hive": return "A wild colony in a hollow. Honey goes to the still (honey shine)."
		"camp": return "A slumped tarp, a fire ring gone cold years ago, a crate of papers."
		"marker":
			return "Someone carved this a long time ago: two letters, a hop cone and an arrow %s." % _dir_word(fl.find_pos("og_camp") - global_position)
		"mine": return "A timbered adit in the rock — choked with rubble." if not fl.mine_cleared else "The old adit, dug out. A cold draught breathes from it."
		"stand": return "Somebody's old deer stand. Climb up and the forest opens out."
		"windfall":
			var age: int = fl.windfall_age(data)
			var s := "Blown down %s. Free wood — %d %s if you saw it up." % [("%d days ago" % age) if age > 1 else "in the last storm", int(data.n), str(data.wood).replace("_", " ")]
			if str(data.get("blocks", "")) != "":
				s += "\nIt's lying across the trail — hikers are turning back."
			return s
		"dam":
			if fl.dam_building():
				return "A beaver's busy here — sticks and mud piling up across the brook (%d of %d days)." % [fl.dam_days(), fl.DAM_BUILD_DAYS]
			return "A beaver dam across the brook: you can walk over it, and it's backed the water up into a pond. He's gnawing trees down nearby."
		"giant": return "The oldest oak in the forest, and wider than your brew kettle. Something in the furrows of the bark smells of bread and pears."
		"tower": return "An old fire lookout, still sound. Stand at the foot of the ladder and you see half the forest."
		"ruin": return "Settlers brewed here before there was a town. The chimney still stands, and there's a slate on the wall."
		"dock": return "A boardwalk out over Reed pond. Sweet gale grows along it: brewers bittered gruit with it before they had hops."
	return ""

func _dir_word(v: Vector2) -> String:
	var dirs := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	var i: int = int(round(fposmod(v.angle(), TAU) / (TAU / 8.0))) % 8
	return "pointing " + dirs[i]

func _fill(b: VBoxContainer) -> void:
	var fl = _fl()
	if fl == null:
		return
	match kind:
		"hop":
			var why: String = fl.cut_block_reason(find_id)
			b.add_child(_btn("Take a cutting for the nursery (30 min)", func(): _do(fl.take_cutting(find_id), "Bagged a cutting — it's in the hop nursery as a wild parent."), why != ""))
			if why != "":
				b.add_child(_lbl(why, 11, Color(0.7, 0.68, 0.6)))
		"hive":
			var why2: String = fl.hive_block_reason(find_id)
			b.add_child(_btn("Take some honey (%d lb — the hive stays)" % int(fl.HONEY_SOME), func(): _honey(false), why2 != ""))
			b.add_child(_btn("Take it all (%d lb — they'll swarm off)" % int(fl.HONEY_ALL), func(): _honey(true), why2 != ""))
			if why2 != "":
				b.add_child(_lbl(why2, 11, Color(0.7, 0.68, 0.6)))
		"camp":
			b.add_child(_btn("Read the logbook pages", _read_pages))
			b.add_child(_btn("Haul off the rusted keg (scrap: iron hoops + steel)", func(): _do(fl.haul_keg(), "Hauled it off — iron hoops and a sheet of steel."), bool(fl.camp.get("keg", false))))
		"marker":
			fl.note_seen("marker")
		"mine":
			if not fl.mine_cleared:
				b.add_child(_btn("Dig out the rubble (3 h)", func(): _do(fl.clear_mine(), "You dig it out. The adit runs back toward the farm — toward the cave.")))
			else:
				b.add_child(_btn("Go in (comes out at the cave's mouth)", _go_in))
		"windfall":
			b.add_child(_btn("Saw it up (%d min)" % int(fl.CLEAR_MINUTES), _saw))
		"dam":
			b.add_child(_btn("Tear out the dam (%d min — sticks for the wood pile)" % int(fl.DAM_TEAR_MINUTES), func():
				_do(fl.tear_dam(), "Torn out. The pond drains back into the brook — he'll be back.")))
		"giant":
			_gather_row(b, "Swab the bark for wild yeast (20 min)", "Two good swabs of wild yeast. They'll keep till you're ready for a wild ale.")
		"ruin":
			for w in Waters.TYPE_ORDER:   # the slate says what scoring says
				if str(w) == "city":
					continue   # no town tap in their day
				b.add_child(_lbl("%s: %s" % [Waters.water_name(str(w)), str(Waters.TYPES[w].blurb)], 12, Color(0.85, 0.8, 0.7)))
			_gather_row(b, "Haul the copper kettle home (scrap copper, 1 h)", "Heavy, but it's good copper: +%d." % int(fl.PLACES.ruin.n))
		"dock":
			_gather_row(b, "Cut some sweet gale (wild herbs, 30 min)", "An armful of sweet gale. It dries well.")

## One button for what a place has to give, with why not under it.
func _gather_row(b: VBoxContainer, what: String, done: String) -> void:
	var fl = _fl()
	var why: String = fl.place_block_reason(find_id)
	b.add_child(_btn(what, func(): _do(fl.gather_place(find_id), done), why != ""))
	if why != "":
		b.add_child(_lbl(why, 11, Color(0.7, 0.68, 0.6)))

func _honey(all: bool) -> void:
	var took: float = _fl().take_honey(find_id, all)
	_do("" if took > 0.0 else "Couldn't take any.", "Took %.0f lb of wild honey%s." % [took, " — the swarm lifts off and drifts away" if all else ""])

func _saw() -> void:
	var fl = _fl()
	var w: Dictionary = data
	var err: String = fl.clear_windfall(find_id)
	if err == "":
		_close()
		var gm = get_node_or_null("/root/GameManager")
		if gm:
			gm.show_toast("Sawed it up: +%d %s." % [int(w.n), str(w.wood).replace("_", " ")], 2.5)
	else:
		_do(err, "")

func _read_pages() -> void:
	var fl = _fl()
	fl.note_seen("read")
	if _msg:
		_msg.text = "\n\n".join(fl.LOG_PAGES)

func _go_in() -> void:
	_close()
	var pm = get_node_or_null("/root/PlayerMover")
	if pm and pm.has_method("go_to"):
		pm.go_to(OUTSIDE_SCENE, _fl().MINE_CAVE_SPAWN)

# ── art ──────────────────────────────────────────────────────────────────────
func _art_key() -> String:
	var fl = _fl()
	var winter: bool = fl != null and fl.season() == 0
	match kind:
		"hop": return "hop_vine_bare" if winter else "hop_vine"
		"hive": return "hive_oak" if find_id == "hive_old" else "hive_snag"
		"camp": return "og_camp_nokeg" if fl and bool(fl.camp.get("keg", false)) else "og_camp"
		"marker": return "marker_post"
		"mine": return "mine_open" if fl and fl.mine_cleared else "mine_blocked"
		"stand": return "stand"
		"tower": return "fire_tower"
		"ruin": return "ruin_nokettle" if fl and int(fl.places.get("ruin", 0)) < 0 else "ruin"
		"dock": return "dock"
	return ""

func _draw() -> void:
	ForestGround.art_load()
	var fl = _fl()
	match kind:
		"windfall":
			if data.is_empty():
				return
			var ang: float = float(data.ang)
			var deg: float = fposmod(rad_to_deg(ang), 360.0)
			var hd: int = (int(round(deg / 45.0)) % 8) * 45
			var resid: float = deg_to_rad(wrapf(deg - float(hd), -180.0, 180.0))
			var base: Vector2 = -Vector2.from_angle(ang) * fl.WINDFALL_LEN * 0.5   # node sits mid-trunk
			draw_set_transform(base, resid, Vector2.ONE)
			if not ForestGround._sprite(self, "windfall_%d" % hd, Vector2.ZERO, BARK_TINT):
				draw_line(Vector2.ZERO, Vector2.from_angle(ang - resid) * fl.WINDFALL_LEN, Color(0.3, 0.22, 0.14), 16.0)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		"dam":
			pass   # the dam itself is a crossing (ForestGround); the layer draws the pond + beaver
		"giant":
			pass   # a TreeArt child, so it fades and turns with the seasons like the rest
		_:
			var key2 := _art_key()
			if key2 == "" or not ForestGround._sprite(self, key2, Vector2.ZERO, BARK_TINT if key2 == "hive_oak" else Color.WHITE):
				draw_circle(Vector2.ZERO, 14.0, Color(0.5, 0.4, 0.25))
			var hv: Dictionary = fl.hives.get(find_id, {}) if fl else {}
			var swarmed: bool = bool(hv.get("gone", false)) and fl.today() < int(hv.get("ready", 0))
			if kind == "hive" and fl and fl.season() != 0 and not swarmed:
				var hole := Vector2(0, -38) if find_id == "hive_old" else Vector2(2, -54)
				for i in 7:
					var a := _t * (1.6 + i * 0.37) + i * 1.9
					var p2 := hole + Vector2(cos(a) * (10.0 + 6.0 * sin(_t * 2.0 + i)), sin(a * 1.3) * 8.0)
					draw_circle(p2, 1.6, Color(0.95, 0.75, 0.2))
