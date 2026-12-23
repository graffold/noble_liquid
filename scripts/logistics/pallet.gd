# pallet.gd — A pallet that sits on the brewery floor.
#
# Node type: AnimatableBody2D — specifically designed for bodies that are
# moved programmatically (by pallet jacks / forklifts) rather than by physics.
# Unlike StaticBody2D it properly pushes other bodies out of the way and
# correctly triggers Area2D overlap signals when repositioned.
#
# Cargo: one cargo type at a time, tracked by cargo_var + quantity.
# Stacking: forklifts can stack pallets up to MAX_STACK high.
extends AnimatableBody2D
class_name Pallet

# ── Pallet dimensions (pixels) ───────────────────────────────────────────────
# 64×90 gives ~8 px of visible wood border around a 4×5 sixtel-keg layout.
const PALLET_WIDTH  : float = 64.0
const PALLET_DEPTH  : float = 90.0

# Set these BEFORE add_child (before _ready runs) to override the default size.
# Used by keg_storage_manager for wider pallet types (e.g. half-BBL = 80×90).
var custom_pallet_width : float = 0.0
var custom_pallet_depth : float = 0.0

# ── Cargo state ──────────────────────────────────────────────────────────────
var cargo_var : String = ""
var cargo_qty : int    = 0

# ── Stacking ─────────────────────────────────────────────────────────────────
var stack_count : int  = 1
## Per-pallet stack cap. Normal pallets = 3; barrel pallets override to 8.
var max_stack : int    = 3

# ── Movement state (set by pallet_jack / forklift) ───────────────────────────
var is_being_moved : bool  = false
var carried_by     : Node  = null

# ── Cargo nodes riding this pallet (kegs, drums, etc.) ───────────────────────
# Populated by keg_storage_manager (and future spawners).
# The forklift disables collision on all of these on pickup so they don't push
# the forklift around, then re-enables on drop.
var cargo_nodes : Array = []

# ── Visual ───────────────────────────────────────────────────────────────────
var _label    : Label    = null
var _rect     : ColorRect = null
var _outline  : ColorRect = null


func _ready() -> void:
	add_to_group("pallets")   # lets PackagingLine scan without Area2D timing issues
	var tv := get_node_or_null("/root/TaproomView")   # turned taproom view: west face + upright cargo
	if tv and tv.has_signal("view_swapped"):
		tv.view_swapped.connect(_on_view_swapped)
	# Build collision shape so this pallet is a solid object in the world
	if not _has_collision():
		var shape   = RectangleShape2D.new()
		shape.size  = Vector2(_pw(), _pd())
		var col     = CollisionShape2D.new()
		col.shape   = shape
		col.name    = "PalletCollision"
		add_child(col)

	# Placeholder visual
	_draw_placeholder()

	# Age finished-case cargo each game day (kegs age themselves via BeerKeg).
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed") and not tm.day_changed.is_connected(_on_day_changed):
		tm.day_changed.connect(_on_day_changed)

## Each game day, a pallet of finished cases gets one day older — feeds the
## freshness penalty when those cases are sold.
func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	if not has_meta("packaged_beer_data"):
		return
	var bd = get_meta("packaged_beer_data")
	if bd is Dictionary:
		# Cases in a fully cooled cold box age at HALF speed (fractional carry).
		var step := 1.0
		var sg = get_node_or_null("/root/SiteGrid")
		if sg != null and sg.has_method("cold_box_rect") and sg.cold_box_rect().has_point(global_position) \
				and sg.cold_is_cooled():
			step = 0.5
		var carry: float = float(bd.get("age_carry", 0.0)) + step
		var whole: int = int(floor(carry))
		bd["days_since_packaged"] = int(bd.get("days_since_packaged", 0)) + whole
		bd["age_carry"] = carry - whole
		if bd.has("total_score"):
			bd["total_score"] = BeerQualityCalculator.aged(float(bd["total_score"]), bd, float(bd["days_since_packaged"]))
		set_meta("packaged_beer_data", bd)


## Returns the effective pallet width (custom override or default constant).
func _pw() -> float:
	return custom_pallet_width if custom_pallet_width > 0.0 else PALLET_WIDTH

## Returns the effective pallet depth (custom override or default constant).
func _pd() -> float:
	return custom_pallet_depth if custom_pallet_depth > 0.0 else PALLET_DEPTH


func _has_collision() -> bool:
	for c in get_children():
		if c is CollisionShape2D:
			return true
	return false


# ── Cargo helpers ────────────────────────────────────────────────────────────

func load_cargo(type_var: String, amount: int) -> int:
	var ct = PalletCargoDatabase.find(type_var)
	if ct == null:
		push_warning("Unknown cargo type: " + type_var)
		return 0
	if cargo_var != "" and cargo_var != type_var:
		return 0
	cargo_var = type_var
	var room  = ct.max_per_pallet - cargo_qty
	var added = mini(amount, room)
	cargo_qty += added
	_refresh_label()
	return added


func unload_cargo(amount: int) -> int:
	var removed = mini(amount, cargo_qty)
	cargo_qty -= removed
	if cargo_qty <= 0:
		cargo_qty = 0
		cargo_var = ""
	_refresh_label()
	return removed


## Lift one case of finished beer off (sold / carried away). An emptied pallet
## isn't that beer any more. False when there's no case to take.
func take_case() -> bool:
	if cargo_qty <= 0:
		return false
	unload_cargo(1)
	if cargo_qty <= 0:
		remove_meta("packaged_beer_data")
	elif has_meta("packaged_beer_data"):
		var left: Dictionary = get_meta("packaged_beer_data")
		left["cases_count"] = cargo_qty
		set_meta("packaged_beer_data", left)
	_refresh_label()
	return true


func is_empty() -> bool:
	return cargo_var == "" or cargo_qty <= 0


func is_full() -> bool:
	if is_empty():
		return false
	var ct = PalletCargoDatabase.find(cargo_var)
	if ct == null:
		return true
	return cargo_qty >= ct.max_per_pallet


func cargo_summary() -> String:
	if is_empty():
		return "Empty pallet"
	var ct = PalletCargoDatabase.find(cargo_var)
	if ct == null:
		return "%d x %s" % [cargo_qty, cargo_var]
	return "%d / %d %s  (%s)" % [cargo_qty, ct.max_per_pallet,
								  ct.unit_label, ct.display_name]


# ── Stacking ─────────────────────────────────────────────────────────────────

func can_stack_more() -> bool:
	return stack_count < max_stack


func add_to_stack() -> bool:
	if not can_stack_more():
		return false
	stack_count += 1
	_refresh_visual_stack()
	_refresh_label()
	return true


func remove_from_stack() -> bool:
	if stack_count <= 1:
		return false
	stack_count -= 1
	_refresh_visual_stack()
	_refresh_label()
	return true


# ── Beer pallet stacking (finished cases, 2 high — e.g. in the cooler) ──────
# Unlike stack_count (which MERGES empty pallets into one node), a pallet of
# cases stacked on another stays its own real pallet: both keep their cargo and
# beer data, both count as stock. The top one sits lifted on the bottom one with
# its collision off; a forklift always takes the TOP pallet first.
const BEER_STACK_MAX := 2
const BEER_STACK_LIFT := 30.0     # px the top pallet sits up-screen (oblique view)
var stacked_on: Pallet = null      # the pallet under this one
var stacked_above: Pallet = null   # the pallet on top of this one
var _stack_on_name: String = ""    # save/load link, resolved after restore

func is_case_pallet() -> bool:
	return _CASE_VIEW.CASE_VARS.has(cargo_var) and cargo_qty > 0

## Can `top` (a case pallet) be set down on this one?
func can_take_beer_stack(top) -> bool:
	if top == null or top == self or not is_instance_valid(top):
		return false
	if not is_case_pallet() or not top.is_case_pallet():
		return false
	if stack_count > 1 or top.stack_count > 1:
		return false
	if stacked_above != null and is_instance_valid(stacked_above):
		return false
	if stacked_on != null and is_instance_valid(stacked_on):
		return false   # already the top of a 2-high stack
	return not is_being_moved

## Set this pallet down on top of `bottom`.
func stack_on(bottom: Pallet) -> void:
	unstack_from_below()
	stacked_on = bottom
	bottom.stacked_above = self
	sync_to_physics = false
	global_position = bottom.global_position + Vector2(0, -BEER_STACK_LIFT)
	rotation = bottom.rotation
	z_index = bottom.z_index + 1
	for c in get_children():
		if c is CollisionShape2D:
			c.set_deferred("disabled", true)

## Lift this pallet off whatever it was stacked on.
func unstack_from_below() -> void:
	if stacked_on != null and is_instance_valid(stacked_on) and stacked_on.stacked_above == self:
		stacked_on.stacked_above = null
	if stacked_on != null:
		stacked_on = null
		z_index = 0
		for c in get_children():
			if c is CollisionShape2D:
				c.set_deferred("disabled", false)

## The pallet a forklift should actually lift here (the top of a stack).
func top_of_stack() -> Pallet:
	var p: Pallet = self
	while p.stacked_above != null and is_instance_valid(p.stacked_above):
		p = p.stacked_above
	return p

func _exit_tree() -> void:
	if stacked_above != null and is_instance_valid(stacked_above):
		stacked_above.unstack_from_below()
	unstack_from_below()

func _resolve_saved_stack() -> void:
	if _stack_on_name == "":
		return
	for p in get_tree().get_nodes_in_group("pallets"):
		if p != self and str(p.name) == _stack_on_name and p is Pallet and p.can_take_beer_stack(self):
			stack_on(p)
			break
	_stack_on_name = ""


# ── Placeholder drawing ─────────────────────────────────────────────────────

func _draw_placeholder() -> void:
	var pw := _pw()
	var pd := _pd()
	# Dark outline (slightly larger)
	_outline          = ColorRect.new()
	_outline.color    = Color(0.3, 0.2, 0.08, 1.0)
	_outline.size     = Vector2(pw + 4, pd + 4)
	_outline.position = Vector2(-(pw + 4) / 2.0, -(pd + 4) / 2.0)
	_outline.name     = "PalletOutline"
	add_child(_outline)

	# Main brown rectangle
	_rect             = ColorRect.new()
	_rect.color       = Color(0.55, 0.35, 0.15, 1.0)
	_rect.size        = Vector2(pw, pd)
	_rect.position    = Vector2(-pw / 2.0, -pd / 2.0)
	_rect.name        = "PalletRect"
	add_child(_rect)

	if ResourceLoader.exists(ART_TOP) and ResourceLoader.exists(ART_FRONT):
		# Blender pallet art; the rects stay as hidden fallbacks
		_outline.visible = false
		_rect.visible = false
		_art_root = Node2D.new()
		_art_root.name = "PalletArt"
		add_child(_art_root)
		_build_art()
	else:
		# Slat lines (3 horizontal lines to look like pallet boards)
		for i in range(3):
			var slat      = ColorRect.new()
			slat.color    = Color(0.45, 0.28, 0.10, 1.0)
			slat.size     = Vector2(pw - 4, 2)
			var y_off     = -pd / 2.0 + 8 + i * 14
			slat.position = Vector2(-pw / 2.0 + 2, y_off)
			slat.name     = "Slat%d" % i
			add_child(slat)

	# Label
	_label = Label.new()
	_label.name = "PalletLabel"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector2(-pw / 2.0 - 10, -pd / 2.0 - 18)
	_label.size     = Vector2(pw + 20, 16)
	_label.add_theme_font_size_override("font_size", 9)
	add_child(_label)
	_refresh_label()


## Realistic pallet (art work/pallets 3d/build_pallet.py, pallet.blend): a straight-down
## deck render stretched over the footprint + the notched front face under its edge.
const ART_TOP   := "res://assets/brewery/pallet/pallet_top.png"
const ART_FRONT := "res://assets/brewery/pallet/pallet_front.png"
const FRONT_FACE_H: float = 7.0     # 5.5" tall pallet at 64 px / 48"
var _art_root : Node2D = null

## (Re)builds the pallet art for the current stack height. Stacked pallets rise
## upward: one extra front face per pallet under the top deck.
func _build_art() -> void:
	if _art_root == null:
		return
	for c in _art_root.get_children():
		_art_root.remove_child(c)
		c.queue_free()
	# Laid out in SCREEN terms (u right, v down). Turned taproom view (TaproomView:
	# camera faces east) → screen right = world south, down = world west, so the
	# footprint reads pd wide × pw tall and the face we see is the pallet's WEST side
	# (pallet_side.png: notched stringer + deck board ends).
	var turned := _view_turned()
	_art_turned = turned
	var pw := _pd() if turned else _pw()
	var pd := _pw() if turned else _pd()
	var n: int = maxi(1, stack_count)
	var lift: float = (n - 1) * FRONT_FACE_H
	# soft contact shadow, offset down-right
	_art_rect(null, Vector2(-pw / 2.0 + 2.0, -pd / 2.0 - lift + 3.0),
		Vector2(pw, pd + lift + FRONT_FACE_H), Color(0, 0, 0, 0.35))
	# dark underside / bottom deck seen through the gaps between top boards
	_art_rect(null, Vector2(-pw / 2.0 + 1.0, -pd / 2.0 - lift + 1.0),
		Vector2(pw - 2.0, pd - 1.0), Color(0.17, 0.12, 0.08, 0.92))
	var face_tex: Texture2D = load(ART_SIDE) if turned and ResourceLoader.exists(ART_SIDE) else load(ART_FRONT)
	for i in range(n - 1, -1, -1):          # front faces, lowest pallet first
		_art_rect(face_tex, Vector2(-pw / 2.0, pd / 2.0 - i * FRONT_FACE_H),
			Vector2(pw, FRONT_FACE_H), Color.WHITE)
	if turned:   # the deck stays put in the world (boards keep their real direction)
		_art_rect(load(ART_TOP), Vector2(-_pw() / 2.0 + lift, -_pd() / 2.0), Vector2(_pw(), _pd()), Color.WHITE, false)
	else:
		_art_rect(load(ART_TOP), Vector2(-pw / 2.0, -pd / 2.0 - lift), Vector2(pw, pd), Color.WHITE)

const ART_SIDE := "res://assets/brewery/pallet/pallet_side.png"
const _CARGO_VIEWS := ["CaseLoadView", "CanStackView", "BottleStackView"]
var _art_turned := false

func _view_turned() -> bool:
	var tv := get_node_or_null("/root/TaproomView")
	return tv != null and bool(tv.get("turned"))

## The open taproom's turned view swapped: rebuild the deck art and keep the cargo
## stacks (cases, empty cans / bottles — drawn with their own front faces) upright.
func _on_view_swapped(_t: bool) -> void:
	if _art_root != null and _view_turned() != _art_turned:
		_build_art()
	_upright_cargo()

func _upright_cargo() -> void:
	var r: float = PI * 0.5 if _view_turned() else 0.0
	for nm in _CARGO_VIEWS:
		var v := get_node_or_null(nm) as Node2D
		if v:
			v.rotation = r

## pos/sz in screen terms; turned → a quarter-turned control (its axes = the screen's).
func _art_rect(tex: Texture2D, pos: Vector2, sz: Vector2, col: Color, screen_frame: bool = true) -> void:
	var c := _art_rect_node(tex, pos, sz, col)
	if screen_frame and _art_turned:
		c.rotation = PI * 0.5
		c.position = Vector2(-pos.y, pos.x)

func _art_rect_node(tex: Texture2D, pos: Vector2, sz: Vector2, col: Color) -> Control:
	var c: Control
	if tex == null:
		var r := ColorRect.new()
		r.color = col
		c = r
	else:
		var t := TextureRect.new()
		t.texture = tex
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_SCALE
		t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		c = t
	c.position = pos
	c.size = sz
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_root.add_child(c)
	return c


func _refresh_visual_stack() -> void:
	if _art_root != null:
		_build_art()
		return
	var pw := _pw()
	var pd := _pd()
	# Make the outline grow slightly to show stacking height
	if _outline:
		var extra = (stack_count - 1) * 4.0
		_outline.size = Vector2(pw + 4 + extra, pd + 4 + extra)
		_outline.position = Vector2(-(pw + 4 + extra) / 2.0,
									-(pd + 4 + extra) / 2.0)
	# Darken colour slightly per stack level
	if _rect:
		var shade = 0.55 - (stack_count - 1) * 0.06
		_rect.color = Color(shade, shade * 0.64, shade * 0.27, 1.0)


func _refresh_label() -> void:
	_sync_case_view()
	if _label == null:
		return
	if is_empty():
		_label.text = "Pallet"
	else:
		var ct    = PalletCargoDatabase.find(cargo_var)
		var short = cargo_var if ct == null else ct.unit_label
		_label.text = "%d %s" % [cargo_qty, short]
	if stack_count > 1:
		_label.text += " [x%d]" % stack_count
	# Gueuze-style blends condition in the bottle (BottleConditioning).
	if has_meta("packaged_beer_data"):
		var bd = get_meta("packaged_beer_data")
		if bd is Dictionary and (bd as Dictionary).has("conditioning"):
			var tm = get_node_or_null("/root/TimeManager")
			_label.text += "
" + BottleConditioning.short_line(bd, tm.total_day_count() if tm else 0)

## Gueuze-style bottles still conditioning — they can't leave or be sold yet.
func is_conditioning() -> bool:
	if not has_meta("packaged_beer_data"):
		return false
	var bd = get_meta("packaged_beer_data")
	if not (bd is Dictionary) or not BottleConditioning.needs(bd):
		return false
	var tm = get_node_or_null("/root/TimeManager")
	return not bool(BottleConditioning.state(bd, tm.total_day_count() if tm else 0).done)

## Conditioned: bake the result into the cases (fizz, Brett, gushers lost).
## Returns how many cases blew in the racks.
func finish_conditioning() -> int:
	if not has_meta("packaged_beer_data"):
		return 0
	var bd = get_meta("packaged_beer_data")
	if not (bd is Dictionary) or not BottleConditioning.needs(bd):
		return 0
	BottleConditioning.finish(bd, cargo_qty)
	var lost: int = mini(int(bd.get("cases_lost_gushing", 0)), cargo_qty)
	cargo_qty -= lost
	bd["cases_count"] = cargo_qty
	set_meta("packaged_beer_data", bd)
	_refresh_label()
	return lost

## Push a fully custom label string (used by KegPalletStation to show fill progress).
## Call _refresh_label() to go back to the default cargo display.
func set_label_text(text: String) -> void:
	if _label != null:
		_label.text = text


# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	var d: Dictionary = {
		"name":          name,            # lets the loader match home pallets by name
		"cargo_var":     cargo_var,
		"cargo_qty":     cargo_qty,
		"stack_count":   stack_count,
		"max_stack":     max_stack,
		"custom_width":  custom_pallet_width,
		"custom_depth":  custom_pallet_depth,
		"position_x":    global_position.x,
		"position_y":    global_position.y,
	}
	# Full-case pallets carry the beer's brew data (recipe, scores, brand color).
	if has_meta("packaged_beer_data"):
		d["packaged_beer_data"] = get_meta("packaged_beer_data")
	if stacked_on != null and is_instance_valid(stacked_on):
		d["stacked_on"] = str(stacked_on.name)
	return d

func load_save_data(data: Dictionary) -> void:
	custom_pallet_width = float(data.get("custom_width", 0.0))
	custom_pallet_depth = float(data.get("custom_depth", 0.0))
	cargo_var   = str(data.get("cargo_var", ""))
	cargo_qty   = int(data.get("cargo_qty", 0))
	stack_count = int(data.get("stack_count", 1))
	max_stack   = int(data.get("max_stack", max_stack))
	global_position = Vector2(
		float(data.get("position_x", global_position.x)),
		float(data.get("position_y", global_position.y))
	)
	if data.has("packaged_beer_data"):
		set_meta("packaged_beer_data", data["packaged_beer_data"])
	_refresh_label()
	_refresh_visual_stack()
	# Re-stack once every pallet has been restored (the bottom may load later).
	_stack_on_name = str(data.get("stacked_on", ""))
	if _stack_on_name != "" and is_inside_tree():
		_resolve_saved_stack.call_deferred()


# ── Finished cases look (the delivery van's cardboard cases, stacked) ────────
const _CASE_VIEW := preload("res://scripts/brewing/case_load_view.gd")
## Bulk empties use the storage room's existing pallet looks (user 2026-11-10), on ANY
## pallet that holds them — the storage pallets, AGV restocks, line START pads.
const _EMPTIES_VIEWS := {
	"empty_cans_bulk":    ["CanStackView",    preload("res://scripts/brewing/can_stack_view.gd")],
	"empty_bottles_bulk": ["BottleStackView", preload("res://scripts/brewing/bottle_stack_view.gd")],
}

## Attach the matching empties view (and drop any that no longer fits the cargo).
func _sync_empties_view() -> void:
	for cv in _EMPTIES_VIEWS:
		var nm: String = _EMPTIES_VIEWS[cv][0]
		var have := get_node_or_null(nm)
		var want: bool = cargo_var == cv and cargo_qty > 0
		if want and have == null:
			var v: Node2D = _EMPTIES_VIEWS[cv][1].new()
			v.name = nm
			add_child(v)
			v.rotation = PI * 0.5 if _view_turned() else 0.0
		elif not want and have != null:
			have.queue_free()

## Gives a pallet holding finished cases a CaseLoadView (and takes it away again
## when it no longer does). The stack rises above the deck's back edge, so the
## "N cases" label moves under the front edge while cases are on.
func _sync_case_view() -> void:
	_sync_empties_view()
	var has_cases: bool = _CASE_VIEW.CASE_VARS.has(cargo_var) and cargo_qty > 0
	var v := get_node_or_null("CaseLoadView")
	if has_cases and v == null:
		v = _CASE_VIEW.new()
		v.name = "CaseLoadView"
		add_child(v)
		v.rotation = PI * 0.5 if _view_turned() else 0.0
	elif not has_cases and v != null:
		v.queue_free()
		if _label != null:
			_label.position.y = -_pd() / 2.0 - 18.0   # back to the default spot
	if _label != null and has_cases:
		_label.position.y = _pd() / 2.0 + 3.0
