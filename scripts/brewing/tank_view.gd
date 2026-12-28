# tank_view.gd — how far overhead the tanks are seen from (user 12-28: a floor full of tall
# tanks is overwhelming, but a new brewery should show its tanks off).
#
# The floor is already drawn from straight above; only HEIGHT leans up the screen, 70 art
# px a metre. `lean` scales that: 1 = the render as it is, 0 = a circle. So the tanks can
# be tipped without moving a thing on the floor. shaders/tank_paint.gdshader redraws the
# render at any lean from the tank's real shape (its "cip3d" meta) — no extra pictures.
#
# The view steps up with the biggest upright tank the brewery has had, and stays there.
# Settings can pin a view instead. Lying tanks are low already and racks need every level
# seen, so they (and the brewhouse) keep the full view.
#
# Static; TankFloor.tick() drives it from whichever tank ticks first each frame.
class_name TankView

const LEANS := [1.0, 0.64, 0.32]
const NAMES := ["Full fronts", "Halfway", "Mostly overhead"]
## Tank size (BBL) that brings each view.
const STAGE_BBL := [0.0, 50.0, 100.0]
const AUTO := -1
const ART_UP := 70.0                    # art px per metre of height
const EASE_SEC := 1.4                   # full front → overhead
const SCAN_SEC := 0.5
const SECTION := "view"
const KEY := "tanks"

static var lean: float = 1.0
static var unlocked: int = 0            # the furthest view this brewery has reached (saved)
static var _choice: int = AUTO
static var _choice_loaded := false
static var _quiet := false              # an older save: take its view without a message
static var _frame: int = -1
static var _scan_in: float = 0.0

# ─── Which view ──────────────────────────────────────────────────────────────

static func stage_for(bbl: float) -> int:
	var s := 0
	for i in STAGE_BBL.size():
		if bbl >= float(STAGE_BBL[i]):
			s = i
	return s

static func stage() -> int:
	return unlocked if choice() == AUTO else choice()

## The player's setting: AUTO, or a view to stay on.
static func choice() -> int:
	if not _choice_loaded:
		_choice_loaded = true
		var cf := ConfigFile.new()
		if cf.load(UpdateSettings.DEFAULT_PATH) == OK:
			_choice = clampi(int(cf.get_value(SECTION, KEY, AUTO)), AUTO, LEANS.size() - 1)
	return _choice

static func set_choice(c: int, save := true) -> void:
	_choice_loaded = true
	_choice = clampi(c, AUTO, LEANS.size() - 1)
	if save:
		var cf := ConfigFile.new()
		cf.load(UpdateSettings.DEFAULT_PATH)
		cf.set_value(SECTION, KEY, _choice)
		cf.save(UpdateSettings.DEFAULT_PATH)

# ─── Every frame ─────────────────────────────────────────────────────────────

static func tick(tree: SceneTree, delta: float) -> void:
	if _frame == Engine.get_process_frames():
		return
	_frame = Engine.get_process_frames()
	_scan_in -= delta
	if _scan_in <= 0.0:
		_scan_in = SCAN_SEC
		_scan(tree)
	lean = move_toward(lean, float(LEANS[stage()]), delta * (1.0 - float(LEANS[-1])) / EASE_SEC)

static func _scan(tree: SceneTree) -> void:
	var best := 0
	for g in ["fermentor_tanks", "bright_tanks"]:
		for t in tree.get_nodes_in_group(g):
			if t.has_method("tank_leans") and bool(t.call("tank_leans")):
				best = maxi(best, stage_for(float(t.get("capacity_bbl"))))
	if best > unlocked:
		unlocked = best
		var gm := tree.root.get_node_or_null("GameManager")
		if gm != null and not _quiet and choice() == AUTO:
			gm.show_toast("Your brewery is growing! You now see the tanks more from above. Change it in Settings.", 5.0)
	_quiet = false

# ─── Save ────────────────────────────────────────────────────────────────────

static func get_save_data() -> Dictionary:
	return {"unlocked": unlocked}

static func load_save_data(d: Dictionary) -> void:
	unlocked = clampi(int(d.get("unlocked", 0)), 0, LEANS.size() - 1)
	_quiet = d.is_empty()
	_scan_in = SCAN_SEC
	lean = float(LEANS[stage()])

static func reset() -> void:
	load_save_data({"unlocked": 0})

# ─── Where things on a tank land ─────────────────────────────────────────────

static func leans(meta: Dictionary) -> bool:
	var g = meta.get("cip3d")
	return g is Dictionary and str(g.get("kind", "")) == "v"

## How far down (art px) something `z` metres up a tank has come.
static func drop_px(meta: Dictionary, z: float) -> float:
	return z * ART_UP * (1.0 - lean) if leans(meta) else 0.0

## An art px on the pipes beside the tank (its middle plane), as it is seen now.
static func side_px(meta: Dictionary, px: Vector2) -> Vector2:
	var ay := float(meta.anchor[1])
	if not leans(meta) or px.y >= ay:
		return px
	# as the shader: squeezed up to the shoulder, just lowered above it
	return Vector2(px.x, px.y + minf(ay - px.y, float(meta.cip3d.zt) * ART_UP) * (1.0 - lean))

## The body front [x0, y0, x1, y1] in art px, as it is seen now.
static func body_px(meta: Dictionary) -> Array:
	var r: Array = meta.rect
	if not leans(meta):
		return r
	var g: Dictionary = meta.cip3d
	return [r[0], float(r[1]) + drop_px(meta, float(g.zt)), r[2], float(r[3]) + drop_px(meta, float(g.zb))]

## The tank's inside shape with its projection tipped (for CipTankFx).
static func geo(meta: Dictionary) -> Dictionary:
	var g: Dictionary = meta.cip3d
	if leans(meta) and lean < 1.0:
		g = g.duplicate()
		g["ez"] = [float(g.ez[0]) * lean, float(g.ez[1]) * lean]
	return g

## Tell a tank picture about the lean. The top of a tipped picture is empty: "cut_top"
## (art px) says how much, for whoever asks how big the tank looks.
static func apply(art: Sprite2D, meta: Dictionary) -> void:
	var cut := drop_px(meta, float(meta.cip3d.zt)) if leans(meta) else 0.0
	for n in [art, art.get_node_or_null("TankFx"), art.get_parent().get_node_or_null("TankShadow")]:
		if n is Sprite2D:
			n.set_meta("cut_top", cut)
			if n.material is ShaderMaterial and (n.material as ShaderMaterial).shader == TankPaint.SHADER:
				(n.material as ShaderMaterial).set_shader_parameter("lean", lean if leans(meta) else 1.0)

## A sprite's rect (its own space) without the empty top.
static func seen_rect(s: Sprite2D) -> Rect2:
	var r := s.get_rect()
	return r.grow_side(SIDE_TOP, -float(s.get_meta("cut_top", 0.0)))
