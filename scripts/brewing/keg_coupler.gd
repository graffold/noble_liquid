# keg_coupler.gd — Keg Coupler (end of line)
# Has 1 port (the line coming in) and connects to a keg for filling.
# This is always the LAST part in a pathway — beer flows in and fills the keg.
#
# The coupler can be attached to:
#   - A Yeast Keg (for yeast harvesting)
#   - A standard Sanke keg (for packaging beer)
#   - Any future keg type
#
# Visual: shows a Sanke D-style coupler head with the connection port.
extends ConnectablePart
class_name KegCoupler

## The keg this coupler is attached to (YeastKeg, or future standard keg)
var attached_keg: Node = null

const COUPLER_WIDTH: float = 12.0
const COUPLER_HEIGHT: float = 14.0
const HEAD_HEIGHT: float = 5.0

func _ready() -> void:
	part_key = "keg_coupler"
	super._ready()

func _raw_port_positions() -> Array:
	# Single port at the top (line in)
	return [
		Vector2(0, -(COUPLER_HEIGHT / 2.0 + PORT_RADIUS)),
	]

func _draw_part() -> void:
	var half_w = COUPLER_WIDTH / 2.0
	var half_h = COUPLER_HEIGHT / 2.0

	# Coupler body (upper section — where the line connects)
	var body_rect = Rect2(-half_w, -half_h, COUPLER_WIDTH, COUPLER_HEIGHT - HEAD_HEIGHT)
	draw_rect(body_rect, PART_COLOR, true)
	draw_rect(body_rect, PART_COLOR.darkened(0.3), false, 1.5)

	# Coupler head (bottom — the actual keg connection mechanism)
	var head_rect = Rect2(-half_w - 2, half_h - HEAD_HEIGHT, COUPLER_WIDTH + 4, HEAD_HEIGHT)
	var head_col = PART_COLOR.darkened(0.1) if attached_keg == null else Color(0.35, 0.60, 0.35)
	draw_rect(head_rect, head_col, true)
	draw_rect(head_rect, head_col.darkened(0.3), false, 1.5)

	# Center pin (Sanke D-style probe)
	draw_circle(Vector2(0, half_h - HEAD_HEIGHT / 2.0), 3.0, PART_COLOR.darkened(0.4))

	# Status indicator
	var status_text: String
	var status_col: Color
	if attached_keg != null:
		status_text = "KEG"
		status_col = Color(0.4, 0.75, 0.4, _current_alpha)
	else:
		status_text = "NO KEG"
		status_col = Color(0.7, 0.55, 0.35, _current_alpha)

	if not _ko_quiet(): draw_string(ThemeDB.fallback_font,
		Vector2(-12, half_h + 14), status_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, status_col)

## Attach this coupler to a keg.
func attach_to_keg(keg: Node) -> void:
	attached_keg = keg
	queue_redraw()
	print("[KegCoupler] Attached to keg: %s" % keg.name)

## Detach from the current keg.
func detach_from_keg() -> void:
	var old = attached_keg
	attached_keg = null
	queue_redraw()
	if old:
		print("[KegCoupler] Detached from keg: %s" % old.name)

## ── Fill hose to the real keg (user 12-18) ─────────────────────────────────
## The coupler used to draw a fake keg under itself, so it looked like kegs
## "came off the pallet" while the real coupled kegs filled ON the pallet. Now
## a sagging fill hose runs from the coupler to the keg it's clamped onto.
const HOSE_COL := Color(0.62, 0.14, 0.12)
var _hose: Line2D = null
var _hose_shine: Line2D = null

func _process(delta: float) -> void:
	super._process(delta)
	_update_keg_hose()

func _update_keg_hose() -> void:
	var keg: Node2D = attached_keg as Node2D
	if keg == null or not is_instance_valid(keg) or not keg.is_visible_in_tree():
		if _hose != null:
			_hose.visible = false
			_hose_shine.visible = false
		return
	if _hose == null:
		_hose = Line2D.new()
		_hose.name = "KegHose"
		_hose.width = 3.0
		_hose.default_color = HOSE_COL
		_hose.joint_mode = Line2D.LINE_JOINT_ROUND
		_hose.begin_cap_mode = Line2D.LINE_CAP_ROUND
		_hose.end_cap_mode = Line2D.LINE_CAP_ROUND
		_hose.z_index = 3
		add_child(_hose)
		_hose_shine = Line2D.new()
		_hose_shine.name = "KegHoseShine"
		_hose_shine.width = 1.0
		_hose_shine.default_color = Color(1.0, 0.7, 0.65, 0.55)
		_hose_shine.z_index = 3
		add_child(_hose_shine)
	# the keg's top (its node is the keg's BASE on a pallet, its centre elsewhere)
	var on_pal: bool = keg.has_meta("on_pallet") and bool(keg.get_meta("on_pallet"))
	var top_world: Vector2 = keg.global_position + Vector2(0, -27.0 if on_pal else -13.0)
	var a := Vector2(0, COUPLER_HEIGHT / 2.0)
	var b: Vector2 = to_local(top_world)
	var sag: float = 10.0 + a.distance_to(b) * 0.12
	var ctrl: Vector2 = (a + b) * 0.5 + Vector2(0, sag)
	var pts := PackedVector2Array()
	for i in 13:
		var t: float = float(i) / 12.0
		pts.append(a.lerp(ctrl, t).lerp(ctrl.lerp(b, t), t))
	_hose.points = pts
	var shine := PackedVector2Array()
	for p in pts:
		shine.append(p + Vector2(-0.6, -0.8))
	_hose_shine.points = shine
	_hose.visible = true
	_hose_shine.visible = true

## Check if a keg is attached and ready to receive.
func is_keg_ready() -> bool:
	if attached_keg == null:
		return false
	if attached_keg.has_method("can_receive"):
		return attached_keg.can_receive()
	return true
