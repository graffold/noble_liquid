# forage_node.gd — undergrowth pickup (wild herbs, yeast, potatoes) and WILD
# FRUIT PATCHES (trees / bushes / plants from FruitDB).
#
# Standing on a spot shows a prompt above it (PadUI turns [E] into [A] and [Q]
# into [X] on a controller) — user 11-26. A mouse click on the plant works too, from
# close by. What you can pick right now has a gold edge (PlantReadability).
#
# Herbs / yeast / potatoes: single pick, respawn on a short timer (not saved).
#
# Fruit patches (user 11-26) fruit only in their SEASON (FruitDB) and you pick
# a QUARTER of the crop at a time — ForestState remembers each patch:
#   • leave the last ¼ → full crop next season (and maybe a sprout nearby);
#   • take the last ¼ (press again to confirm) → stripped: half a crop next
#     season; beside a trail the hikers notice.
# Out of season the patch is just leaves ("fruits in summer"); the season before
# it fruits, it's in blossom.
# Fruit + potatoes go into what you're CARRYING (CarryState: basket / backpack /
# wheelbarrow) — put them away at the brewery or the OG's pantry. Fruit can be
# picked RIPE ([E]) or GREEN ([Q]) if FruitDB allows: green keeps far longer
# but has to ripen before the still can use it. If the carrier's nearly full
# you take what fits and the rest stays on the plant.
extends Area2D
class_name ForageNode

@export var yield_var: String = "wild_herbs"
@export var yield_amount: int = 1
@export var respawn_sec: float = 30.0
@export var display_name_label: String = "Wild Herbs"
## the patch's id in ForestState (defaults to the node name)
@export var patch_id: String = ""
## right beside a trail: stripping it bare gets noticed
@export var near_trail: bool = false
## a WILD VOLUNTEER of a greenhouse fruit (FruitDB.VOLUNTEERS): dig it up for the greenhouse
@export var volunteer: bool = false

const STRIP_CONFIRM_SEC := 4.0
const PLANT_WORD := {"tree": "tree", "bush": "bush", "plant": "patch", "flower": "patch"}

var _picked: bool = false
var _respawn_left: float = 0.0
var _remaining: float = -1.0      # (non-patch) lbs still on a part-picked spot (-1 = full)
var _player_here: bool = false
var _prompt: Label = null
var _strip_armed: float = 0.0     # seconds left to confirm stripping the last ¼

@onready var _visual: ColorRect = get_node_or_null("Visual")
@onready var _label: Label = get_node_or_null("Label")

func _carry():
	return get_node_or_null("/root/CarryState")

func _fs():
	return get_node_or_null("/root/ForestState")

func _ready() -> void:
	if patch_id == "":
		patch_id = str(name)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_prompt = Label.new()
	_prompt.name = "PickPrompt"
	_prompt.add_theme_font_size_override("font_size", 13)
	_prompt.add_theme_color_override("font_color", Color(1.0, 0.95, 0.75))
	_prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_prompt.add_theme_constant_override("outline_size", 4)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.size = Vector2(520, 20)
	_prompt.position = Vector2(-260, -60)
	_prompt.z_index = 50
	_prompt.visible = false
	add_child(_prompt)
	var c = _carry()
	if c:
		c.changed.connect(_refresh_prompt)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("season_changed"):
		tm.season_changed.connect(func(_s): _refresh_visual())
	if is_patch():
		_roll_sprout()
	_refresh_visual.call_deferred()

static func _is_player(body: Node) -> bool:
	return body is CharacterBody2D and (body.name == "Player" or body.is_in_group("player"))

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, display_name_label)
	if _is_player(body):
		_player_here = true
		if can_pick():
			PlantReadability.tell_once(self)
		_refresh_prompt()

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)
	if _is_player(body):
		_player_here = false
		_strip_armed = 0.0
		_refresh_prompt()

# ── what this spot is ──────────────────────────────────────────────────────
func fruit_key() -> String:
	return FruitDB.key_of(yield_var)

## A wild fruit patch (seasonal, quarter-picked, remembered).
func is_patch() -> bool:
	return str(FruitDB.def(fruit_key()).get("where", "")) == "forest"

func _is_carried() -> bool:
	return Carry.carries(yield_var)

func _is_fruit() -> bool:
	return yield_var in Carry.FRUIT_ITEMS

func _can_green() -> bool:
	return Carry.can_green(yield_var)

func _season() -> int:
	return FruitDB.now_season(get_tree())

func _skey() -> int:
	return FruitDB.now_key(get_tree())

func in_season() -> bool:
	return FruitDB.in_season(fruit_key(), _season())

## lbs on the plant right now
func patch_left() -> float:
	var fs = _fs()
	if fs == null:
		return 0.0
	return float(fs.patch_left(patch_id, fruit_key(), _skey(), _season()))

func patch_max() -> float:
	var fs = _fs()
	return float(fs.patch_max(patch_id, fruit_key(), _skey())) if fs else FruitDB.full_lbs(fruit_key())

## Fraction of a FULL crop still on it (for the art).
func fruit_frac() -> float:
	if volunteer:
		return clampf(_vol_fruit_left() / maxf(_vol_crop(), 1.0), 0.0, 1.0) if _vol_state() == "alive" and _vol_fruiting() else 0.0
	if not is_patch():
		return 0.0 if _picked else 1.0
	if not in_season():
		return 0.0
	return clampf(patch_left() / maxf(FruitDB.full_lbs(fruit_key()), 1.0), 0.0, 1.0)

## In blossom: the season right before it fruits.
func in_blossom() -> bool:
	if not is_patch() or in_season() or _season() == FruitDB.WINTER:   # nothing flowers in the snow
		return false
	return FruitDB.in_season(fruit_key(), (_season() + 1) % 4)

## Is there something to take here right now? (the gold edge)
func can_pick() -> bool:
	if volunteer:
		return _vol_state() == "alive"
	if is_patch():
		return in_season() and patch_left() >= 0.5
	return not _picked

func prompt_showing() -> bool:
	return _prompt != null and _prompt.visible

func _art() -> Node2D:
	if _visual:
		for a in _visual.get_children():
			if a.has_method("hit"):
				return a
	return null

func _roll_sprout() -> void:
	var fs = _fs()
	if fs == null or not in_season():
		return
	var roll := float(abs(hash([patch_id, _skey()])) % 1000) / 1000.0
	if fs.maybe_sprout(patch_id, fruit_key(), global_position, _skey(), roll):
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast("A young %s has come up near the old one." % display_name_label.to_lower(), 2.0)

func _plant_word() -> String:
	return str(PLANT_WORD.get(str(FruitDB.def(fruit_key()).get("plant", "bush")), "bush"))

func _amount_here() -> float:
	return float(yield_amount) if _remaining < 0.0 else _remaining

func _quarter() -> float:
	return FruitDB.full_lbs(fruit_key()) * 0.25 if is_patch() else _amount_here()

# ── prompt ──────────────────────────────────────────────────────────────────
func prompt_text() -> String:
	if volunteer:
		return _vol_prompt()
	if is_patch():
		return _patch_prompt()
	var amt := _amount_here()
	var amt_txt := ""
	if amt > 1.0:
		amt_txt = (" (%d lb)" if yield_amount >= 10 else " (×%d)") % int(round(amt))
	var c = _carry()
	if not _is_carried() or c == null:
		return "Press [E] to pick up %s%s" % [display_name_label, amt_txt]
	if c.space_left() < 0.5:
		return "%s full (%.0f/%.0f lb) — unload at the brewery or the OG's pantry" % [c.tier_name(), c.load_lbs(), c.capacity()]
	var green_txt := "  ·  [Q] pick green (keeps longer)" if _can_green() else ""
	return "Press [E] to pick up %s%s%s  ·  %s" % [display_name_label, amt_txt, green_txt, c.hud_text()]

func _patch_prompt() -> String:
	var k := fruit_key()
	var nm := display_name_label
	if not in_season():
		return "%s (%s) — %s in %s" % [nm, _plant_word(), "in blossom, fruit" if in_blossom() else "fruits", FruitDB.seasons_text(k)]
	var left := patch_left()
	if left < 0.5:
		return "%s (%s) — picked bare. Next %s's crop will be thin." % [nm, _plant_word(), FruitDB.SEASON_NAMES[_season()]]
	var c = _carry()
	if c and c.space_left() < 0.5:
		return "%s full (%.0f/%.0f lb) — unload at the brewery or the OG's pantry" % [c.tier_name(), c.load_lbs(), c.capacity()]
	var take: float = minf(_quarter(), left)
	var crop := "%.0f of %.0f lb on it" % [left, FruitDB.full_lbs(k)]
	if left <= _quarter() + 0.5:
		if _strip_armed > 0.0:
			return "Press [E] AGAIN to strip the last %.0f lb — it'll come back half next %s" % [take, FruitDB.SEASON_NAMES[_season()]]
		return "The last ¼ of the %s (%s) — leave it and it comes back full. [E] to take it anyway" % [nm.to_lower(), crop]
	var green_txt := "  ·  [Q] pick green" if _can_green() else ""
	var hud: String = ("  ·  " + c.hud_text()) if c else ""
	return "Press [E] to pick %s (%.0f lb · %s)%s%s" % [nm, take, crop, green_txt, hud]

func interact_from_manager() -> void:
	if volunteer:
		dig_volunteer()
		return
	_pick(false)

## Clicked on the plant: close by it's the same as [E]; from further off you're told why not.
func _click(at: Vector2) -> bool:
	var art := _art()
	if art == null or not _visual.visible or not art.hit(at):
		return false
	var dist := PlantReadability.dist_to_player(self)
	if dist > PlantReadability.MID_RANGE:
		return false
	if not can_pick():
		_toast(prompt_text(), 2.2)
	elif dist > PlantReadability.CLICK_RANGE:
		_toast("%s: walk closer to pick it." % display_name_label, 1.5)
	else:
		interact_from_manager()
	return true

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var stack = get_node_or_null("/root/MenuStack")
		if not (stack and stack.has_method("is_open") and stack.is_open()) and _click(get_global_mouse_position()):
			get_viewport().set_input_as_handled()
		return
	if not (_player_here and event.is_action_pressed("alt_action")):
		return
	if volunteer:
		if _vol_state() != "alive" or not _vol_fruiting():
			return
	elif _picked or not _can_green():
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("is_open") and ms.is_open():
		return
	get_viewport().set_input_as_handled()
	if volunteer:
		pick_volunteer_fruit()
	else:
		_pick(true)

# ── wild volunteer saplings (user 11-27) ────────────────────────────────────
# A greenhouse fruit (FruitDB.VOLUNTEERS) growing wild: alive spring → fall,
# a little fruit in summer ([Q]), and [E] digs it up as a sapling for a
# greenhouse bed. Winter frost kills it; another comes up next spring.
func _year() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.year) if tm else 1

## "alive" / "dug" (dug up this year) / "dead" (winter frost)
func _vol_state() -> String:
	var fs = _fs()
	if fs and fs.volunteer_dug(patch_id, _year()):
		return "dug"
	return "alive" if FruitDB.volunteer_alive(_season()) else "dead"

func _vol_fruiting() -> bool:
	return _season() == FruitDB.VOLUNTEER_FRUIT_SEASON

## A young wild plant only carries a small crop: ¼ of a full one.
func _vol_crop() -> float:
	return FruitDB.full_lbs(fruit_key()) * 0.25

func _vol_fruit_left() -> float:
	var fs = _fs()
	if fs == null:
		return 0.0
	var p: Dictionary = fs._patch_for(patch_id, fruit_key(), _skey())
	return minf(float(p.left), _vol_crop() - (float(p.max) - float(p.left)))

func _vol_prompt() -> String:
	var nm := FruitDB.sapling_name(fruit_key())
	match _vol_state():
		"dug":
			return "You dug up the young %s here. Another may come up next spring." % nm.to_lower()
		"dead":
			return "A young %s, killed by the frost. It couldn't survive the winter out here. Another may come up in spring." % nm.to_lower()
	var fruit := ""
	if _vol_fruiting() and _vol_fruit_left() >= 0.5:
		fruit = "  ·  [Q] pick its fruit (%.0f lb)" % _vol_fruit_left()
	return "A wild young %s — growing now, but it won't survive the winter. [E] dig it up for a greenhouse bed%s" % [nm.to_lower(), fruit]

## [E] on a volunteer: dig it up → a sapling item for the greenhouse.
func dig_volunteer() -> bool:
	var fs = _fs()
	if fs == null:
		return false
	match _vol_state():
		"dug":
			_toast("Already dug up — just a hole now.", 1.5)
			return false
		"dead":
			_toast("The frost got it. Nothing to save.", 1.8)
			return false
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		inv.add(FruitDB.sapling_item(fruit_key()), 1)
	fs.dig_volunteer(patch_id, _year())
	_toast("Dug up the young %s, roots and all. Plant it in a greenhouse bed (free, with a head start)." % FruitDB.sapling_name(fruit_key()).to_lower(), 3.0)
	_refresh_visual()
	return true

## [Q] on a volunteer in summer: its little crop into your carrier.
func pick_volunteer_fruit() -> float:
	var fs = _fs()
	var left := _vol_fruit_left()
	if fs == null or left < 0.5:
		return 0.0
	var took := left
	var c = _carry()
	if c:
		took = c.add(yield_var, left, false, true)
		if took < 0.5:
			_toast("Your %s is full — unload at the brewery or the OG's pantry." % c.tier_name().to_lower(), 2.5)
			return 0.0
	fs.take_from_patch(patch_id, fruit_key(), _skey(), took)
	_toast("Picked %.0f lb of %s off the wild %s." % [took, display_name_label.to_lower(), FruitDB.sapling_name(fruit_key()).to_lower()])
	_refresh_visual()
	return took

func _toast(t: String, sec: float = 1.8) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(t, sec)

## Pick the spot (green = unripe fruit). Returns the amount taken.
func _pick(green: bool) -> float:
	if is_patch():
		return _pick_patch(green)
	if _picked:
		return 0.0
	var amt := _amount_here()
	var took := amt
	if _is_carried() and _carry() != null:
		var c = _carry()
		took = c.add(yield_var, amt, green, true)
		if took < 0.5:
			_toast("Your %s is full — unload at the brewery or the OG's pantry." % c.tier_name().to_lower(), 2.5)
			return 0.0
	else:
		var inv = get_node_or_null("/root/CraftingInventory")
		if inv:
			inv.add(yield_var, yield_amount)
	if took + 0.5 < amt:
		_remaining = amt - took            # the rest waits on the spot
	else:
		_picked = true
		_remaining = -1.0
		_respawn_left = respawn_sec
	var what := ("%d lb" % int(round(took))) if yield_amount >= 10 else ("×%d" % int(round(took)))
	_toast("Picked %s%s %s%s" % ["green " if green else "", display_name_label, what,
			(" — %.0f lb left on it" % _remaining) if _remaining > 0.0 else ""])
	_refresh_visual()
	return took

func _pick_patch(green: bool) -> float:
	var fs = _fs()
	if fs == null:
		return 0.0
	if not in_season():
		_toast("Nothing on it yet — %s fruit in %s." % [display_name_label, FruitDB.seasons_text(fruit_key())], 2.2)
		return 0.0
	var left := patch_left()
	if left < 0.5:
		_toast("It's picked bare.", 1.5)
		return 0.0
	var amt: float = minf(_quarter(), left)
	var last := left - amt < 0.5
	if last and _strip_armed <= 0.0:
		_strip_armed = STRIP_CONFIRM_SEC
		_toast("That's the last ¼. Leave it and it comes back full next %s, maybe spreads. Press again to strip it." % FruitDB.SEASON_NAMES[_season()], 3.0)
		_refresh_prompt()
		return 0.0
	_strip_armed = 0.0
	var took := amt
	var c = _carry()
	if c != null:
		took = c.add(yield_var, amt, green, true)
		if took < 0.5:
			_toast("Your %s is full — unload at the brewery or the OG's pantry." % c.tier_name().to_lower(), 2.5)
			return 0.0
	var r: Dictionary = fs.take_from_patch(patch_id, fruit_key(), _skey(), took)
	var after: float = patch_left()
	var msg := "Picked %s%s %.0f lb" % ["green " if green else "", display_name_label, took]
	if bool(r.get("stripped", false)):
		msg += " — stripped bare. Next season's crop will be half."
		if near_trail:
			fs.note_trail_strip()
			msg += " A hiker on the trail eyes the bare %s. Word gets around." % _plant_word()
		_toast(msg, 3.2)
	else:
		_toast(msg + " — %.0f lb left on it" % after)
	_refresh_visual()
	return took

func _process(delta: float) -> void:
	if _strip_armed > 0.0:
		_strip_armed -= delta
		if _strip_armed <= 0.0:
			_refresh_prompt()
	if _picked:
		_respawn_left -= delta
		if _respawn_left <= 0.0:
			_picked = false
		_refresh_visual()

func _refresh_visual() -> void:
	# the forest adds Visual / Label AFTER add_child, so @onready missed them
	if _visual == null:
		_visual = get_node_or_null("Visual")
	if _label == null:
		_label = get_node_or_null("Label")
		for c in [_visual, _label, _prompt]:
			if c:
				(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE   # let clicks through to the plant
	var patch := is_patch()
	if _visual:
		_visual.visible = patch or volunteer or not _picked     # a patch always shows its leaves
		for a in _visual.get_children():
			if a.has_method("set_state"):
				a.set_state(fruit_frac(), in_blossom())
			if volunteer and a.has_method("set_volunteer"):
				a.set_volunteer(_vol_state())
	if _label:
		if volunteer:
			_label.text = "Wild %s sapling%s" % [FruitDB.sapling_name(fruit_key()), {"dug": " (dug up)", "dead": " (frost-killed)"}.get(_vol_state(), "")]
		elif patch:
			_label.text = display_name_label if in_season() else "%s (%s)" % [display_name_label, FruitDB.seasons_text(fruit_key())]
		else:
			_label.text = "(picked)" if _picked else display_name_label
		_label.add_theme_color_override("font_color", PlantReadability.READY_TEXT if can_pick() else PlantReadability.RESTING_TEXT)
	var art := _art()
	if art:                      # name, then the prompt, stacked above the plant
		var top: float = art.height()
		if _label:
			_label.position.y = -top - 18.0
			_label.z_index = 6
			_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))   # readable on snow
			_label.add_theme_constant_override("outline_size", 4)
		_prompt.position.y = -top - 40.0
	_refresh_prompt()

func _refresh_prompt() -> void:
	if _prompt == null:
		return
	_prompt.visible = _player_here and (is_patch() or volunteer or not _picked)
	if _prompt.visible:
		var t := prompt_text()
		if _prompt.get_meta("_kb_text", "") != t:
			_prompt.text = t
