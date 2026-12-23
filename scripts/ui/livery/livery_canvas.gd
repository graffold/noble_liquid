# livery_canvas.gd
# The interactive preview surface for the livery editor.
#
# Draws the chosen container (12oz / 16oz can, or bottle) and renders the design
# elements WRAPPED around its front face, so the player edits "directly on the
# curved surface" (per the design brief). The wrap is a cheap-but-convincing
# cylindrical projection: an element's horizontal position is an angle θ around
# the front arc, its on-screen x is cx + R·sinθ, and it's squashed horizontally
# by cosθ — so shapes near the edges compress and slide away exactly like a real
# label curving out of view. Dragging happens in this same wrap space.
class_name LiveryCanvas
extends Control

signal selection_changed(index: int)
signal design_changed

# Fully-typed geometry for the current container + wrap band (in screen space).
# Using a typed class — instead of a Dictionary — keeps every field a real float
# so arithmetic stays statically typed.
class Geo:
	var kind: String = "can"
	var cx: float = 0.0
	var cy: float = 0.0
	var arc: float = 0.0
	# Can body.
	var cw: float = 0.0
	var ch: float = 0.0
	# Bottle body.
	var bw: float = 0.0
	var body_top: float = 0.0
	var bodyh: float = 0.0
	var neckh: float = 0.0
	var caph: float = 0.0
	# Shared.
	var top: float = 0.0
	# Wrap band (the design surface).
	var band_top: float = 0.0
	var band_h: float = 0.0
	var band_cx: float = 0.0
	var band_R: float = 0.0      # half-width of the band (cylinder radius, or flat half-width)
	# Blender-rendered container (LiveryContainerArt): where the image sits, and
	# how far the front of a horizontal ring sags below its edges (camera tilt).
	var rendered: bool = false
	var img: Rect2 = Rect2()
	var sag: float = 0.0

# Draws the vinyl layer into the ink SubViewport (see _setup_ink_layer).
class InkDrawer:
	extends Control
	var canvas: LiveryCanvas
	func _draw() -> void:
		if canvas != null:
			canvas._draw_ink_into(self)

# Draws the additive clear-coat glare over body + vinyls.
class GlareDrawer:
	extends Control
	var canvas: LiveryCanvas
	func _draw() -> void:
		if canvas != null:
			canvas._draw_glare_into(self)

# Draws the selection box above everything (unclipped, normal blend).
class BoxDrawer:
	extends Control
	var canvas: LiveryCanvas
	func _draw() -> void:
		if canvas != null:
			canvas._draw_box_into(self)

var design: LiveryDesign

# Every draw call goes through _ci so the same element code can paint onto this
# control, or onto the ink SubViewport (where it gets the rendered ink shading).
var _ci: CanvasItem
var _sag_geo: Geo   # layout used by _fill_unit_polygon for per-vertex ring sag
var _in_ink_pass := false
var _pending_box: Array = []   # [center, size, rot] of the selection, from the ink pass
var _pending_rings: Array = [] # the selection as the piece's own outline (screen polylines), from the ink pass
static var _logo_rings_cache: Dictionary = {}   # logo key -> outline polygons in texture px

## (user 12-13) On a can or bottle a vinyl may slide past the label band and hang off the
## can's top, bottom or sides — the ink layer is clipped to the container, so whatever
## is off the can just doesn't show. Its CENTRE may go this many band-heights past the band.
const OFF_EDGE_V := 1.0

var _ink_vp: SubViewport
var _ink_drawer: InkDrawer
var _ink_rect: TextureRect
var _ink_mat: ShaderMaterial
var _glare: GlareDrawer
var _box_layer: BoxDrawer
const INK_SHADER := preload("res://scripts/ui/livery/livery_ink.gdshader")

# When true the surface is a flat square (brewery-logo mode) instead of a wrapped
# container — no foreshortening, optional transparent background.
var flat_mode: bool = false

# Flat mode on a piece of cloth (FestLook: tents, banners …): the drawing area is exactly
# this many px, so text comes out the same size on the real thing. ZERO = the logo square.
# Artwork may hang off the edge; it is cut where the cloth ends.
var flat_size: Vector2 = Vector2.ZERO

# When true, draw ONLY the elements (no container/backdrop/frame) — used when
# rasterizing a logo to a flat transparent texture.
var render_bare: bool = false

# When true a CONTAINER design is drawn as its label printed flat (label colour +
# artwork, no can/bottle) — the taproom's label POSTERS (TaproomWallDecor).
var flat_label: bool = false

# Cache of rasterized logo decals, keyed by a hash of the logo's design dict.
var _logo_tex: Dictionary = {}
var _logo_pending: Dictionary = {}

var selected_index: int = -1
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO   # wrap-space (u,v) offset grab point

const ARC_DEG := 70.0   # half-angle of the visible front face

func set_design(d: LiveryDesign) -> void:
	design = d
	selected_index = -1
	queue_redraw()

func _init() -> void:
	_ci = self

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP

# Lazily builds the ink SubViewport (vinyls drawn flat, transparent) + the
# full-canvas TextureRect that shows it through the ink-shading shader, and the
# glare layer on top. Only used for rendered containers (not flat logos).
func _setup_ink_layer() -> void:
	if _ink_vp != null:
		return
	_ink_vp = SubViewport.new()
	_ink_vp.transparent_bg = true
	_ink_vp.disable_3d = true
	_ink_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_ink_vp)
	_ink_drawer = InkDrawer.new()
	_ink_drawer.canvas = self
	_ink_drawer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # award pictures, drawn small
	_ink_drawer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ink_vp.add_child(_ink_drawer)
	_ink_rect = TextureRect.new()
	_ink_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ink_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ink_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_ink_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ink_rect.texture = _ink_vp.get_texture()
	_ink_mat = ShaderMaterial.new()
	_ink_mat.shader = INK_SHADER
	_ink_rect.material = _ink_mat
	add_child(_ink_rect)
	_glare = GlareDrawer.new()
	_glare.canvas = self
	_glare.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glare.set_anchors_preset(Control.PRESET_FULL_RECT)
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glare.material = add_mat
	add_child(_glare)
	_box_layer = BoxDrawer.new()
	_box_layer.canvas = self
	_box_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_box_layer)

func _set_ink_layer_visible(on: bool) -> void:
	if _ink_vp == null:
		return
	_ink_rect.visible = on
	_glare.visible = on
	_box_layer.visible = on
	_ink_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED

# ─── Geometry ────────────────────────────────────────────────────────────────
func _layout() -> Geo:
	var L := _layout_raw()
	if flat_label and L.kind != "flat":
		# Unroll the label: the front arc laid out flat at its real arc length, same
		# band height (text px + element sizes stay exactly as designed).
		L.kind = "flat"
		L.rendered = false
		L.band_R *= L.arc
		L.sag = 0.0
	return L

func _layout_raw() -> Geo:
	var s := size
	var L := Geo.new()
	L.cx = s.x * 0.5
	L.cy = s.y * 0.5
	L.arc = deg_to_rad(ARC_DEG)

	if flat_mode:
		# A centered square design surface.
		L.kind = "flat"
		if flat_size != Vector2.ZERO:
			L.band_R = flat_size.x * 0.5
			L.band_cx = L.cx
			L.band_top = L.cy - flat_size.y * 0.5
			L.band_h = flat_size.y
			return L
		var side := minf(s.x, s.y) * 0.8
		L.band_R = side * 0.5
		L.band_cx = L.cx
		L.band_top = L.cy - side * 0.5
		L.band_h = side
		return L

	# Blender-rendered container: fit the image, map the band from its metadata.
	if not render_bare and LiveryContainerArt.available(design.container):
		var m := LiveryContainerArt.meta(design.container)
		var iw := float(m.get("w", 1.0))
		var ih := float(m.get("h", 1.0))
		# Each container fills the canvas height so the label stays big to edit on.
		var k := minf(s.y * 0.92 / ih, s.x * 0.80 / iw)
		L.kind = "bottle" if LiveryContainerArt.is_bottle(design.container) else "can"
		L.rendered = true
		L.img = Rect2(L.cx - iw * k * 0.5, L.cy - ih * k * 0.5, iw * k, ih * k)
		L.band_cx = L.img.position.x + float(m.get("cx", iw * 0.5)) * k
		L.band_R = float(m.get("radius", iw * 0.45)) * k
		L.band_top = L.img.position.y + float(m.get("band_top", 0.0)) * k
		L.band_h = (float(m.get("band_bottom", ih)) - float(m.get("band_top", 0.0))) * k
		L.sag = float(m.get("sag", 0.0)) * k
		return L

	match design.container:
		LiveryDesign.ContainerType.BOTTLE, LiveryDesign.ContainerType.BOTTLE_22:
			L.kind = "bottle"
			L.bw = min(s.x * 0.40, s.y * 0.26)
			L.bodyh = L.bw * 1.65
			L.neckh = L.bw * 1.05
			L.caph = L.bw * 0.22
			var total := L.bodyh + L.neckh + L.caph
			L.top = L.cy - total * 0.5
			L.body_top = L.top + L.caph + L.neckh
			# Label band lives on the lower-middle of the body.
			L.band_top = L.body_top + L.bodyh * 0.30
			L.band_h = L.bodyh * 0.52
			L.band_cx = L.cx
			L.band_R = L.bw * 0.5
		_:
			# Cans. 16oz is taller than 12oz.
			L.kind = "can"
			var ratio := 2.0 if design.container == LiveryDesign.ContainerType.CAN_16 else 1.55
			L.cw = min(s.x * 0.46, s.y * 0.46 / ratio)
			L.ch = L.cw * ratio
			L.top = L.cy - L.ch * 0.5
			# The design band is the straight body between the lid and the base
			# rim — kept well clear of the lid/pull-tab so artwork never lands on
			# them. The lid ellipse reaches to top + 0.21·cw, so start below that
			# with a comfortable gap; leave a matching margin above the base rim.
			L.band_top = L.top + L.cw * 0.31
			L.band_h = L.ch - L.cw * 0.48
			L.band_cx = L.cx
			L.band_R = L.cw * 0.5
	return L

# u (0..1) → screen x along the front arc (or linearly across a flat square).
func _u_to_x(u: float, L: Geo) -> float:
	if L.kind == "flat":
		return L.band_cx + (clampf(u, 0.0, 1.0) - 0.5) * L.band_R * 2.0
	var theta := lerpf(-L.arc, L.arc, clampf(u, 0.0, 1.0))
	return L.band_cx + L.band_R * sin(theta)

# u (0..1) → horizontal foreshorten factor (1 at center, →0 at the edges; always
# 1 on a flat surface).
func _u_to_foreshorten(u: float, L: Geo) -> float:
	if L.kind == "flat":
		return 1.0
	var theta := lerpf(-L.arc, L.arc, clampf(u, 0.0, 1.0))
	return cos(theta)

func _v_to_y(v: float, L: Geo) -> float:
	var r := _v_range(L)
	return L.band_top + clampf(v, r.x, r.y) * L.band_h

## Allowed range of a vinyl centre's v: inside the square on a flat logo, past the band
## (off the top / bottom of the container) on a can or bottle.
func _v_range(L: Geo) -> Vector2:
	return Vector2(0.0, 1.0) if L.kind == "flat" else Vector2(-OFF_EDGE_V, 1.0 + OFF_EDGE_V)

# Inverse: screen point → wrap-space (u, v).
func _screen_to_uv(p: Vector2, L: Geo) -> Vector2:
	var v := (p.y - _sag_at_x(p.x, L) - L.band_top) / L.band_h
	if L.kind == "flat":
		var uf := (p.x - L.band_cx) / (L.band_R * 2.0) + 0.5
		return Vector2(clampf(uf, 0.0, 1.0), clampf(v, 0.0, 1.0))
	var sin_max := sin(L.arc)
	var sin_t := clampf((p.x - L.band_cx) / L.band_R, -sin_max, sin_max)
	var theta := asin(sin_t)
	var u: float = inverse_lerp(-L.arc, L.arc, theta)
	var vr := _v_range(L)
	return Vector2(clampf(u, 0.0, 1.0), clampf(v, vr.x, vr.y))

# The camera looks slightly down on the rendered container, so a horizontal ring
# around it bows downward toward the front: sag·cosθ below its silhouette row.
func _sag_at_x(x: float, L: Geo) -> float:
	if L.sag == 0.0 or L.band_R <= 0.0:
		return 0.0
	var d := clampf((x - L.band_cx) / L.band_R, -1.0, 1.0)
	return L.sag * sqrt(1.0 - d * d)

# ─── Drawing ─────────────────────────────────────────────────────────────────
func _draw() -> void:
	if design == null:
		return
	_ci = self
	var L := _layout()
	var shaded := L.rendered
	if shaded:
		_setup_ink_layer()
	_set_ink_layer_visible(shaded)
	if L.kind == "flat":
		_draw_flat(L)
	elif shaded:
		_draw_rendered_body(L)
	elif L.kind == "bottle":
		_draw_bottle(L)
		_draw_band_shading(L)
	else:
		_draw_can(L)
		_draw_band_shading(L)

	if shaded:
		# Vinyls are painted into the ink viewport (re-shaded by the print layer).
		_clamp_all(L)
		var k := maxf(get_viewport().get_final_transform().get_scale().x, 1.0)
		_ink_vp.size = Vector2i(maxi(int(size.x * k), 1), maxi(int(size.y * k), 1))
		_ink_vp.canvas_transform = Transform2D().scaled(Vector2(k, k))
		_ink_drawer.size = size
		var shade := LiveryContainerArt.ink_shade(design.container)
		_ink_mat.set_shader_parameter("shade_tex", shade)
		_ink_mat.set_shader_parameter("img_rect", Vector4(L.img.position.x, L.img.position.y, L.img.size.x, L.img.size.y))
		_ink_mat.set_shader_parameter("canvas_size", size)
		_ink_mat.set_shader_parameter("gain", LiveryContainerArt.ink_gain(design.container))
		_ink_drawer.queue_redraw()
		_glare.queue_redraw()
		return
	_clamp_all(L)
	_draw_elements(L)

func _clamp_all(L: Geo) -> void:
	if L.kind != "flat" or flat_size != Vector2.ZERO:
		# can / bottle: the centre stays on the visible front (u 0..1) and within
		# OFF_EDGE_V of the band — the rest of the piece may hang off the container.
		var vr := _v_range(L)
		for el: Dictionary in design.elements:
			el["u"] = clampf(float(el.get("u", 0.5)), 0.0, 1.0)
			el["v"] = clampf(float(el.get("v", 0.5)), vr.x, vr.y)
		return
	# Keep every element fully inside the design band (so nothing spills off the
	# container or onto the lid/crown), no matter how it was moved/scaled/rotated.
	for el: Dictionary in design.elements:
		var uv := _clamp_uv(el, L)
		el["u"] = uv.x
		el["v"] = uv.y

func _draw_elements(L: Geo) -> void:
	_sag_geo = L
	# Draw back-to-front, but keep the selected element last so it always reads
	# on top while you're working on it.
	for i in range(design.elements.size()):
		if i == selected_index:
			continue
		var el: Dictionary = design.elements[i]
		_draw_element(el, L, false)
	if selected_index >= 0 and selected_index < design.elements.size():
		_draw_element(design.elements[selected_index], L, true)

# Rendered container body. Cans: the finish layer × body colour. Bottles: the
# finished see-through glass, then the paper label × label colour. Then the
# bare-metal lid / crown × its colour.
func _draw_rendered_body(L: Geo) -> void:
	var c := design.container
	var body := LiveryContainerArt.body(c, design.finish, design.glass, design.beer_srm)
	if LiveryContainerArt.is_bottle(c):
		if body != null:
			draw_texture_rect(body, L.img, false)
		var lab := LiveryContainerArt.label(c)
		if lab != null:
			draw_texture_rect(lab, L.img, false, design.base_color)
		var crown := LiveryContainerArt.metal(c) if not design.has_wax() else null
		if design.has_wax():
			draw_texture_rect(LiveryContainerArt.wax(c), L.img, false, design.wax_color)
		if crown != null:
			draw_texture_rect(crown, L.img, false, design.crown_color)
	else:
		if body != null:
			draw_texture_rect(body, L.img, false, design.base_color)
		var lid := LiveryContainerArt.metal(c)
		if lid != null:
			draw_texture_rect(lid, L.img, false, design.lid_color)

# Called by the ink SubViewport's drawer: paints all elements flat (unshaded)
# — the ink shader multiplies them by the rendered print shading afterwards.
func _draw_ink_into(target: CanvasItem) -> void:
	if design == null:
		return
	var L := _layout()
	_ci = target
	_pending_box = []
	_pending_rings = []
	_in_ink_pass = true
	_draw_elements(L)
	_in_ink_pass = false
	_ci = self
	if _box_layer != null:
		_box_layer.queue_redraw()

func _draw_box_into(target: CanvasItem) -> void:
	if selected_index < 0:
		return
	_ci = target
	if not _pending_rings.is_empty():
		_draw_select_rings(_pending_rings)
	elif _pending_box.size() == 3:
		_draw_select_box(_pending_box[0], _pending_box[1], _pending_box[2])
	_ci = self

# Additive clear-coat shine, so glossy finishes gleam over the vinyls too.
func _draw_glare_into(target: CanvasItem) -> void:
	if design == null:
		return
	var L := _layout()
	if not L.rendered:
		return
	var g := LiveryContainerArt.glare(design.container, design.finish) if not design.has_wax() \
			else LiveryContainerArt.wax_glare(design.container)
	if g != null:
		target.draw_texture_rect(g, L.img, false)

# The element's half-extent (half-width, half-height) in pixels, accounting for
# its size/font, curve, and rotation — used to clamp it inside the band.
func _element_half_extent(el: Dictionary, L: Geo) -> Vector2:
	var t := str(el.get("type", "shape"))
	var rot := float(el.get("rotation", 0.0))
	var hw := 0.0
	var hh := 0.0
	if t == "text":
		var fsz := float(el.get("font_size", 28))
		var font := LiveryFontLibrary.get_font(str(el.get("font", "sans")))
		var w := font.get_string_size(str(el.get("text", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, int(fsz)).x
		var curve := float(el.get("curve", 0.0))
		if absf(curve) < 0.0001:
			hw = w * 0.5
			hh = fsz * 0.5
		else:
			var r := w / maxf(absf(curve), 0.0001)
			var pm := absf(curve) * 0.5
			var maxx := r if pm >= PI * 0.5 else r * sin(pm)
			var maxy := r * (1.0 - cos(minf(pm, PI)))
			hw = maxx + fsz * 0.5
			hh = (maxy + fsz) * 0.5
	elif t == "logo":
		# Height is `size`; width follows the trimmed decal's aspect × stretch_x
		# (square until the texture rasterizes, so the clamp is conservative).
		var lh := float(el.get("size", 0.6)) * L.band_h
		var lw := lh
		var key := _decal_key(el)
		if _logo_tex.has(key):
			var ts: Vector2 = (_logo_tex[key] as Texture2D).get_size()
			if ts.y > 0.0:
				lw = lh * (ts.x / ts.y)
		lw *= float(el.get("stretch_x", 1.0))
		hw = lw * 0.5
		hh = lh * 0.5
	else:
		var legacy := float(el.get("size", 0.28))
		hw = float(el.get("size_x", legacy)) * L.band_h * 0.5
		hh = float(el.get("size_y", legacy)) * L.band_h * 0.5
	# Rotation expands the axis-aligned bounding box.
	var cr := absf(cos(rot))
	var sr := absf(sin(rot))
	return Vector2(hw * cr + hh * sr, hw * sr + hh * cr)

# Clamps (u, v) so the element's whole box stays within the visible band.
func _clamp_uv(el: Dictionary, L: Geo) -> Vector2:
	var ext := _element_half_extent(el, L)
	var u := float(el.get("u", 0.5))
	var v := float(el.get("v", 0.5))
	# Vertical: keep the box inside the band height (center if it's taller).
	if L.band_h > 0.0:
		var vm := ext.y / L.band_h
		v = 0.5 if vm >= 0.5 else clampf(v, vm, 1.0 - vm)
	# Horizontal: keep the box within the visible front-face width.
	var xmin: float
	var xmax: float
	if L.kind == "flat":
		xmin = L.band_cx - L.band_R
		xmax = L.band_cx + L.band_R
	else:
		var sa := sin(L.arc)
		xmin = L.band_cx - L.band_R * sa
		xmax = L.band_cx + L.band_R * sa
	var x := _u_to_x(u, L)
	var lo := xmin + ext.x
	var hi := xmax - ext.x
	x = L.band_cx if lo > hi else clampf(x, lo, hi)
	# Invert x → u.
	if L.kind == "flat":
		u = clampf((x - L.band_cx) / (L.band_R * 2.0) + 0.5, 0.0, 1.0)
	else:
		var sa2 := sin(L.arc)
		var st := clampf((x - L.band_cx) / L.band_R, -sa2, sa2)
		u = clampf(inverse_lerp(-L.arc, L.arc, asin(st)), 0.0, 1.0)
	return Vector2(u, v)

# Flat brewery-logo surface: either a transparent checkerboard or a solid fill.
func _draw_flat(L: Geo) -> void:
	if render_bare:
		return   # elements only (rasterization) — no backdrop or frame
	var rect := Rect2(L.band_cx - L.band_R, L.band_top, L.band_R * 2.0, L.band_h)
	if design.transparent_bg:
		# Classic transparency checkerboard (light grey / white), so "transparent"
		# clearly reads as transparent.
		var cs := 22.0
		var cols := int(ceil(rect.size.x / cs))
		var rows := int(ceil(rect.size.y / cs))
		for gy in range(rows):
			for gx in range(cols):
				var light := (gx + gy) % 2 == 0
				var c := Color(0.92, 0.92, 0.93) if light else Color(0.72, 0.72, 0.75)
				var cell := Rect2(rect.position + Vector2(gx * cs, gy * cs), Vector2(cs, cs)).intersection(rect)
				_ci.draw_rect(cell, c)
	else:
		_ci.draw_rect(rect, design.base_color)
	if flat_label:
		return   # a printed poster: no editor frame
	# Frame so the editable area is obvious.
	_ci.draw_rect(rect, Color(0.9, 0.88, 0.8, 0.5), false, 2.0)

func _finish_sheen(base: Color) -> Color:
	match design.finish:
		LiveryDesign.Finish.MATTE:           return base.lightened(0.06)
		LiveryDesign.Finish.METALLIC:        return base.lightened(0.35)
		LiveryDesign.Finish.PEARLESCENT:     return base.lightened(0.22).lerp(Color(0.85, 0.8, 1.0), 0.18)
		LiveryDesign.Finish.CHROME:          return base.lightened(0.65)
		LiveryDesign.Finish.POLISHED_STEEL:  return base.lightened(0.45).lerp(Color(0.8, 0.85, 0.95), 0.25)
		_:                                   return base.lightened(0.18)   # GLOSS

# Half-width of the can body at vertical fraction t (0 = top, 1 = bottom).
# A real beer can necks in at the top, bulges widest through the middle, and
# tapers slightly into the base — this profile gives that silhouette.
func _can_halfw(t: float, cw: float) -> float:
	var w := cw * 0.5
	# Subtle barrel: widest at the middle, narrowest at the ends.
	w -= cw * 0.5 * 0.06 * pow(2.0 * t - 1.0, 2.0)
	# Pronounced neck-in over the top ~16%.
	if t < 0.16:
		w *= lerpf(0.80, 1.0, t / 0.16)
	# Gentle taper into the base over the bottom ~10%.
	elif t > 0.90:
		w *= lerpf(1.0, 0.88, (t - 0.90) / 0.10)
	return w

func _draw_can(L: Geo) -> void:
	var cw := L.cw
	var ch := L.ch
	var top := L.top
	var cx := L.cx
	var y0 := top + cw * 0.07
	var span := ch - cw * 0.14
	var n := 26

	# Build the curved silhouette (left edge down, right edge up).
	var left_pts := PackedVector2Array()
	var right_pts := PackedVector2Array()
	for i in range(n):
		var t := float(i) / float(n - 1)
		var y := y0 + t * span
		var hw := _can_halfw(t, cw)
		left_pts.append(Vector2(cx - hw, y))
		right_pts.append(Vector2(cx + hw, y))
	var body := PackedVector2Array()
	for p in left_pts:
		body.append(p)
	for i in range(n - 1, -1, -1):
		body.append(right_pts[i])
	_ci.draw_colored_polygon(body, design.base_color)

	# Centered specular highlight.
	var hi := _finish_sheen(design.base_color)
	_ci.draw_rect(Rect2(cx - cw * 0.17, y0 + span * 0.04, cw * 0.15, span * 0.92), Color(hi.r, hi.g, hi.b, 0.5))
	# Edge shading along the curved sides for roundness.
	_draw_edge_strip(left_pts, Vector2(cw * 0.12, 0), Color(0, 0, 0, 0.18))
	_draw_edge_strip(right_pts, Vector2(-cw * 0.12, 0), Color(0, 0, 0, 0.22))

	# Rolled-ring indents near the neck and base.
	for it: float in [0.135, 0.165, 0.90, 0.95]:
		var iy := y0 + it * span
		var ihw := _can_halfw(it, cw)
		_ci.draw_rect(Rect2(cx - ihw, iy, ihw * 2.0, maxf(span * 0.006, 1.5)), Color(0, 0, 0, 0.22))

	# Bottom dome/rim.
	_draw_ellipse(Vector2(cx, y0 + span), _can_halfw(1.0, cw), cw * 0.12, design.base_color.darkened(0.35))
	# Lid with pull-tab opening.
	_draw_can_lid(cx, y0, cw)

# Builds a thin strip polygon hugging one silhouette edge, for soft shading.
func _draw_edge_strip(edge_pts: PackedVector2Array, inset: Vector2, col: Color) -> void:
	var poly := PackedVector2Array()
	for p in edge_pts:
		poly.append(p)
	for i in range(edge_pts.size() - 1, -1, -1):
		poly.append(edge_pts[i] + inset)
	_ci.draw_colored_polygon(poly, col)

func _draw_can_lid(cx: float, lid_y: float, cw: float) -> void:
	var lid_c := design.lid_color
	var rx := _can_halfw(0.0, cw)
	# Outer rim + recessed lid surface.
	_draw_ellipse(Vector2(cx, lid_y), rx, cw * 0.14, lid_c.darkened(0.15))
	_draw_ellipse(Vector2(cx, lid_y - cw * 0.015), rx * 0.9, cw * 0.115, lid_c)
	# The opening — a dark teardrop "mouth" toward the back edge.
	_draw_ellipse(Vector2(cx + rx * 0.05, lid_y - cw * 0.05), rx * 0.34, cw * 0.045, lid_c.darkened(0.6))
	# Pull tab: a bright oval ring with a central rivet.
	_draw_ellipse(Vector2(cx, lid_y - cw * 0.005), rx * 0.42, cw * 0.05, lid_c.lightened(0.25))
	_draw_ellipse(Vector2(cx, lid_y - cw * 0.005), rx * 0.26, cw * 0.03, lid_c.darkened(0.1))
	_draw_ellipse(Vector2(cx, lid_y - cw * 0.005), cw * 0.02, cw * 0.02, lid_c.darkened(0.4))

func _draw_bottle(L: Geo) -> void:
	var bw := L.bw
	var cx := L.cx
	var body_top := L.body_top
	var bodyh := L.bodyh
	var neckh := L.neckh
	var caph := L.caph
	var top := L.top
	var glass := design.base_color
	var left := cx - bw * 0.5
	# Body.
	_ci.draw_rect(Rect2(left, body_top, bw, bodyh), glass)
	# Shoulder (trapezoid) up into the neck.
	var neck_w := bw * 0.34
	var shoulder := PackedVector2Array([
		Vector2(left, body_top),
		Vector2(left + bw, body_top),
		Vector2(cx + neck_w * 0.5, body_top - neckh * 0.55),
		Vector2(cx - neck_w * 0.5, body_top - neckh * 0.55),
	])
	_ci.draw_colored_polygon(shoulder, glass)
	# Neck.
	_ci.draw_rect(Rect2(cx - neck_w * 0.5, body_top - neckh, neck_w, neckh * 0.55), glass)
	# Specular highlight + edge shade for roundness.
	var hi := _finish_sheen(glass)
	_ci.draw_rect(Rect2(cx - bw * 0.20, body_top, bw * 0.14, bodyh), Color(hi.r, hi.g, hi.b, 0.45))
	_ci.draw_rect(Rect2(left, body_top, bw * 0.11, bodyh), Color(0, 0, 0, 0.20))
	_ci.draw_rect(Rect2(left + bw * 0.89, body_top, bw * 0.11, bodyh), Color(0, 0, 0, 0.24))
	# Crown cap.
	_ci.draw_rect(Rect2(cx - neck_w * 0.5, top + caph * 0.3, neck_w, caph * 0.7), design.crown_color)
	_draw_ellipse(Vector2(cx, top + caph * 0.3), neck_w * 0.5, caph * 0.35, design.crown_color.lightened(0.15))

# Translucent vertical strips that darken toward the edges, selling the curve.
func _draw_band_shading(L: Geo) -> void:
	var n := 22
	for i in range(n):
		var u0 := float(i) / float(n)
		var u1 := float(i + 1) / float(n)
		var x0 := _u_to_x(u0, L)
		var x1 := _u_to_x(u1, L)
		var fmid := _u_to_foreshorten((u0 + u1) * 0.5, L)
		var shade := (1.0 - fmid) * 0.30
		if shade > 0.001:
			_ci.draw_rect(Rect2(x0, L.band_top, maxf(x1 - x0, 1.0), L.band_h), Color(0, 0, 0, shade))

func _draw_ellipse(center: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(28):
		var a := TAU * float(i) / 28.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	_ci.draw_colored_polygon(pts, col)

# ─── Element rendering ───────────────────────────────────────────────────────
func _draw_element(el: Dictionary, L: Geo, selected: bool) -> void:
	var etype := str(el.get("type", "shape"))
	if etype == "text":
		_draw_text_element(el, L, selected)
		return
	if etype == "logo":
		_draw_logo_element(el, L, selected)
		return

	var u := float(el.get("u", 0.5))
	var v := float(el.get("v", 0.5))
	var rot := float(el.get("rotation", 0.0))
	var fs := _u_to_foreshorten(u, L)
	var cxs := _u_to_x(u, L)
	var ys := _v_to_y(v, L)
	var col := Color.from_string(str(el.get("color", "ffffffff")), Color.WHITE)

	# Shape — width and height scale independently (a square can become a rectangle).
	var legacy := float(el.get("size", 0.28))
	var sx_px := float(el.get("size_x", legacy)) * L.band_h
	var sy_px := float(el.get("size_y", legacy)) * L.band_h
	var gradient := bool(el.get("gradient", false))
	var col2 := Color.from_string(str(el.get("color2", "000000ff")), Color.BLACK)
	var skew_x := float(el.get("skew_x", 0.0))
	var skew_y := float(el.get("skew_y", 0.0))
	var outline := bool(el.get("outline", false))
	var outline_w := float(el.get("outline_width", 4.0))
	# Outline mode strokes the unioned outer silhouette so composite shapes
	# (pine, cloud, beehive, trophies…) never show interior part seams.
	for poly: PackedVector2Array in LiveryShapeLibrary.draw_polygons(str(el.get("shape", "circle")), outline):
		_fill_unit_polygon(poly, Vector2(cxs, ys), sx_px, sy_px, fs, rot, skew_x, skew_y, col, col2, gradient, outline, outline_w, str(el.get("finish", "standard")))
	if selected:
		_draw_select_rings(_shape_rings(el, L))      # the vinyl's own outline, not a box

# u (0..1) → absolute angle around the cylinder front.
func _u_to_theta(u: float, L: Geo) -> float:
	return lerpf(-L.arc, L.arc, clampf(u, 0.0, 1.0))

# Builds a draw transform combining scale, shear (kx/ky), and rotation about pos.
# Shear: x' = x + kx·y, y' = y + ky·x.
func _shear_transform(pos: Vector2, rot: float, sx: float, sy: float, kx: float, ky: float) -> Transform2D:
	var x_axis := Vector2(sx, ky * sx).rotated(rot)
	var y_axis := Vector2(kx * sy, sy).rotated(rot)
	return Transform2D(x_axis, y_axis, pos)

# Text. Two curvatures compose:
#   • "curve" bends the baseline into an arc in the label plane, so text can ring
#     around a circle/badge (0 = straight, ±TAU ≈ a full loop).
#   • on a curved container each glyph is ALSO placed at its own angle so the word
#     wraps around the can/bottle (arc length → angle = s / R) and is squashed by
#     cosθ. On a flat logo there's no wrap, just the baseline curve.
func _draw_text_element(el: Dictionary, L: Geo, selected: bool) -> void:
	var txt := str(el.get("text", ""))
	var fsz := int(el.get("font_size", 28))
	var rot := float(el.get("rotation", 0.0))
	var u := float(el.get("u", 0.5))
	var v := float(el.get("v", 0.5))
	var curve := float(el.get("curve", 0.0))
	var col := Color.from_string(str(el.get("color", "ffffffff")), Color.WHITE)
	var skew_x := float(el.get("skew_x", 0.0))
	var skew_y := float(el.get("skew_y", 0.0))
	var font := LiveryFontLibrary.get_font_weighted(str(el.get("font", "sans")), float(el.get("bold", 0.0)))
	# letter outline (its own colour), drawn in a first pass under every letter
	var t_out: bool = bool(el.get("text_outline", false))
	var t_out_col := Color.from_string(str(el.get("text_outline_color", "000000ff")), Color.BLACK)
	var t_out_w: int = maxi(1, int(round(float(el.get("text_outline_width", 4.0)))))
	var tfinish := str(el.get("finish", "standard"))
	var plain_fin := LiveryDesign.is_plain_finish(tfinish)
	var ys := _v_to_y(v, L)
	var total_w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
	var flat := L.kind == "flat"
	var cx0 := _u_to_x(u, L)
	var theta_c := _u_to_theta(u, L)

	# Fast path: straight text on a flat surface — one crisp draw_string.
	if flat and absf(curve) < 0.0001:
		_ci.draw_set_transform_matrix(_shear_transform(Vector2(cx0, ys), rot, 1.0, 1.0, skew_x, skew_y))
		if t_out:
			_ci.draw_string_outline(font, Vector2(-total_w * 0.5, fsz * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, t_out_w, t_out_col)
		_ci.draw_string(font, Vector2(-total_w * 0.5, fsz * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, col if plain_fin else _vinyl_at(col, Vector2(cx0, ys), tfinish, L))
		_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if selected:
			_draw_select_box(Vector2(cx0, ys), Vector2(total_w, float(fsz)), rot)
		return

	# Baseline-arc radius: the whole string of width W spans `curve` radians.
	var arc_r := 0.0
	if absf(curve) > 0.0001:
		arc_r = total_w / curve

	for pass_i in ([0, 1] if t_out else [1]):      # 0 = outlines, 1 = the letters
		_draw_text_glyphs(txt, font, fsz, total_w, arc_r, rot, flat, cx0, ys, theta_c, L, skew_x, skew_y, col, plain_fin, tfinish, pass_i == 0, t_out_w, t_out_col)
	if selected:
		var fsc := 1.0 if flat else _u_to_foreshorten(u, L)
		var box_w := (total_w if flat else minf(total_w, L.band_R * 2.0)) * fsc
		var box_h := float(fsz) + absf(arc_r) - absf(arc_r) * cos(minf(absf(curve) * 0.5, PI))
		_draw_select_box(Vector2(cx0, ys + _sag_at_x(cx0, L)), Vector2(box_w, box_h), rot)


## One pass over the letters of a text element along its arc / around the can.
func _draw_text_glyphs(txt: String, font: Font, fsz: int, total_w: float, arc_r: float, rot: float, flat: bool,
		cx0: float, ys: float, theta_c: float, L: Geo, skew_x: float, skew_y: float, col: Color, plain_fin: bool,
		tfinish: String, outline_pass: bool, out_w: int, out_col: Color) -> void:
	var cursor := -total_w * 0.5
	for ci in range(txt.length()):
		var ch := txt[ci]
		var cwid := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
		var s := cursor + cwid * 0.5          # signed arc-length from string center
		var x_local := s
		var y_local := 0.0
		var phi := 0.0
		if arc_r != 0.0:
			phi = s / arc_r
			x_local = arc_r * sin(phi)
			y_local = arc_r * (1.0 - cos(phi))
		# Rotate the glyph's offset around the text's center so the whole word
		# turns as one block (not each letter spinning in place).
		var local := Vector2(x_local, y_local).rotated(rot)
		var pos: Vector2
		var fore := 1.0
		if flat:
			pos = Vector2(cx0, ys) + local
		else:
			var theta := theta_c + local.x / L.band_R
			if absf(theta) > L.arc:
				cursor += cwid
				continue
			fore = cos(theta)
			pos = Vector2(L.band_cx + L.band_R * sin(theta), ys + local.y + L.sag * cos(theta))
		_ci.draw_set_transform_matrix(_shear_transform(pos, rot + phi, fore, 1.0, skew_x, skew_y))
		if outline_pass:
			_ci.draw_char_outline(font, Vector2(-cwid * 0.5, fsz * 0.35), ch, fsz, out_w, out_col)
		else:
			_ci.draw_char(font, Vector2(-cwid * 0.5, fsz * 0.35), ch, fsz, col if plain_fin else _vinyl_at(col, pos, tfinish, L))
		_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		cursor += cwid

# A flattened logo decal: a pre-rasterized transparent image placed on the wrap
# surface (foreshortened + skewable like a real sticker curving on the can).
func _draw_logo_element(el: Dictionary, L: Geo, selected: bool) -> void:
	var u := float(el.get("u", 0.5))
	var v := float(el.get("v", 0.5))
	var rot := float(el.get("rotation", 0.0))
	var skew_x := float(el.get("skew_x", 0.0))
	var skew_y := float(el.get("skew_y", 0.0))
	var fs := _u_to_foreshorten(u, L)
	var cxs := _u_to_x(u, L)
	var ys := _v_to_y(v, L) + _sag_at_x(_u_to_x(u, L), L)
	# `size` sets the decal HEIGHT; width follows the trimmed logo's aspect so a
	# narrow logo is actually narrow (and can slide left/right freely).
	var h := float(el.get("size", 0.6)) * L.band_h
	var tex: Texture2D = _logo_tex.get(_decal_key(el))
	if tex == null and not el.has("award"):
		tex = _get_logo_texture(el.get("design", {}))
	if tex == null:
		# Still rasterizing — show a square placeholder so it's visible & pickable.
		var half := h * 0.5
		_ci.draw_set_transform_matrix(_shear_transform(Vector2(cxs, ys), rot, fs, 1.0, skew_x, skew_y))
		_ci.draw_rect(Rect2(-half, -half, h, h), Color(0.5, 0.5, 0.55, 0.35))
		_ci.draw_rect(Rect2(-half, -half, h, h), Color(0.85, 0.85, 0.9, 0.6), false, 2.0)
		_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if selected:
			_draw_select_box(Vector2(cxs, ys), Vector2(h * fs, h), rot)
		return
	var ts := tex.get_size()
	var stretch_x := float(el.get("stretch_x", 1.0))
	var w := (h * (ts.x / ts.y) if ts.y > 0.0 else h) * stretch_x
	_ci.draw_set_transform_matrix(_shear_transform(Vector2(cxs, ys), rot, fs, 1.0, skew_x, skew_y))
	_ci.draw_texture_rect(tex, Rect2(-w * 0.5, -h * 0.5, w, h), false)
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if selected:
		var lr := _logo_rings(el, L)
		if lr.is_empty():
			_draw_select_box(Vector2(cxs, ys), Vector2(w * fs, h), rot)
		else:
			_draw_select_rings(lr)

## Cache key of a decal's picture. Awards are ready-made pictures, loaded right here.
func _decal_key(el: Dictionary) -> String:
	if not el.has("award"):
		return _logo_key(el.get("design", {}))
	var id := str(el["award"])
	var key := "award:" + id
	if not _logo_tex.has(key):
		var tex := AwardArt.texture(id)
		if tex != null:
			_logo_tex[key] = tex
	return key

func _logo_key(design_dict: Dictionary) -> String:
	return str(JSON.stringify(design_dict).hash())

# Returns the cached decal texture, kicking off an async rasterize on first use.
func _get_logo_texture(design_dict: Dictionary) -> Texture2D:
	var key := _logo_key(design_dict)
	if _logo_tex.has(key):
		return _logo_tex[key]
	if not _logo_pending.has(key):
		_logo_pending[key] = true
		_render_logo_texture(key, design_dict)
	return null

func _render_logo_texture(key: String, design_dict: Dictionary) -> void:
	var tex: ImageTexture = await LiveryLogoLibrary.rasterize(design_dict)
	_logo_pending.erase(key)
	if tex != null:
		_logo_tex[key] = tex
		queue_redraw()

# Transforms a unit-space polygon onto the wrap surface and fills (or outlines)
# it. Robust to concave shapes via triangulation.
func _fill_unit_polygon(unit_poly: PackedVector2Array, center: Vector2, size_x_px: float, size_y_px: float, foreshorten: float, rot: float, skew_x: float, skew_y: float, c1: Color, c2: Color, gradient: bool, outline: bool, outline_w: float, finish: String = "standard") -> void:
	var world := PackedVector2Array()
	for p in unit_poly:
		# Shear in unit space, scale width/height independently, then rotate + foreshorten.
		var sp := Vector2(p.x + skew_x * p.y, p.y + skew_y * p.x)
		var local := Vector2(sp.x * size_x_px, sp.y * size_y_px).rotated(rot)
		local.x *= foreshorten
		var wp := center + local
		wp.y += _sag_at_x(wp.x, _sag_geo) if _sag_geo != null else 0.0
		world.append(wp)
	if outline:
		var ring := world.duplicate()
		ring.append(world[0])
		if not LiveryDesign.is_plain_finish(finish) and _sag_geo != null:
			var rcols := PackedColorArray()
			for rp in ring:
				rcols.append(_vinyl_at(c1, rp, finish))
			_ci.draw_polyline_colors(ring, rcols, maxf(outline_w, 1.0))
			return
		_ci.draw_polyline(ring, c1, maxf(outline_w, 1.0))
		return
	var idx := Geometry2D.triangulate_polygon(world)
	if idx.is_empty():
		# Convex fallback.
		if gradient:
			_ci.draw_polygon(world, _gradient_colors(unit_poly, c1, c2))
		else:
			_ci.draw_colored_polygon(world, c1)
		return
	for t in range(0, idx.size(), 3):
		var tri := PackedVector2Array([world[idx[t]], world[idx[t + 1]], world[idx[t + 2]]])
		# Skip sliver triangles (traced vinyls have collinear points; at small
		# scale they collapse and Godot refuses to draw a zero-area polygon).
		if absf((tri[1] - tri[0]).cross(tri[2] - tri[0])) < 0.2:   # 0.1 px² — Godot still fails on near-slivers above 0.01
			continue
		if not LiveryDesign.is_plain_finish(finish) and _sag_geo != null:
			var bc: Array = [c1, c1, c1]
			if gradient:
				bc = [_grad_color(unit_poly[idx[t]], c1, c2), _grad_color(unit_poly[idx[t + 1]], c1, c2), _grad_color(unit_poly[idx[t + 2]], c1, c2)]
			var area2: float = absf((tri[1] - tri[0]).cross(tri[2] - tri[0]))
			_draw_finished_tri(tri, bc, finish, 2 if area2 > 800.0 else (1 if area2 > 120.0 else 0))
			continue
		if gradient:
			var cols := PackedColorArray([
				_grad_color(unit_poly[idx[t]], c1, c2),
				_grad_color(unit_poly[idx[t + 1]], c1, c2),
				_grad_color(unit_poly[idx[t + 2]], c1, c2),
			])
			_ci.draw_polygon(tri, cols)
		else:
			_ci.draw_colored_polygon(tri, c1)

func _grad_color(unit_pt: Vector2, c1: Color, c2: Color) -> Color:
	return c1.lerp(c2, clampf(unit_pt.y + 0.5, 0.0, 1.0))

func _gradient_colors(unit_poly: PackedVector2Array, c1: Color, c2: Color) -> PackedColorArray:
	var cols := PackedColorArray()
	for p in unit_poly:
		cols.append(_grad_color(p, c1, c2))
	return cols

# ─── Vinyl finishes (per element, LiveryDesign.vinyl_color) ──────────────────
# Where a point sits across the label band, 0..1 each way.
func _band_uv(p: Vector2, L: Geo) -> Vector2:
	if L == null or L.band_R <= 0.0 or L.band_h <= 0.0:
		return Vector2(0.5, 0.5)
	return Vector2((p.x - (L.band_cx - L.band_R)) / (2.0 * L.band_R), (p.y - L.band_top) / L.band_h)

func _vinyl_at(base: Color, p: Vector2, finish: String, L: Geo = null) -> Color:
	var n := _band_uv(p, L if L != null else _sag_geo)
	return LiveryDesign.vinyl_color(base, n.x, n.y, finish)

# A triangle with a finish: split it (depth levels, 4 each) so highlights and
# metal bands read smoothly even across a big flat shape, shading every vertex.
func _draw_finished_tri(tri: PackedVector2Array, bc: Array, finish: String, depth: int) -> void:
	if depth > 0:
		var m01 := (tri[0] + tri[1]) * 0.5
		var m12 := (tri[1] + tri[2]) * 0.5
		var m20 := (tri[2] + tri[0]) * 0.5
		var c01: Color = (bc[0] as Color).lerp(bc[1], 0.5)
		var c12: Color = (bc[1] as Color).lerp(bc[2], 0.5)
		var c20: Color = (bc[2] as Color).lerp(bc[0], 0.5)
		_draw_finished_tri(PackedVector2Array([tri[0], m01, m20]), [bc[0], c01, c20], finish, depth - 1)
		_draw_finished_tri(PackedVector2Array([m01, tri[1], m12]), [c01, bc[1], c12], finish, depth - 1)
		_draw_finished_tri(PackedVector2Array([m20, m12, tri[2]]), [c20, c12, bc[2]], finish, depth - 1)
		_draw_finished_tri(PackedVector2Array([m01, m12, m20]), [c01, c12, c20], finish, depth - 1)
		return
	if absf((tri[1] - tri[0]).cross(tri[2] - tri[0])) < 0.05:
		return
	_ci.draw_polygon(tri, PackedColorArray([_vinyl_at(bc[0], tri[0], finish), _vinyl_at(bc[1], tri[1], finish),
		_vinyl_at(bc[2], tri[2], finish)]))
func _draw_select_box(center: Vector2, sz: Vector2, rot: float) -> void:
	if _in_ink_pass:
		# The ink layer is clipped to the container, so the box is drawn later
		# on the (unclipped) glare layer instead.
		_pending_box = [center, sz, rot]
		return
	var hw := sz.x * 0.5 + 6.0
	var hh := sz.y * 0.5 + 6.0
	var corners := [Vector2(-hw, -hh), Vector2(hw, -hh), Vector2(hw, hh), Vector2(-hw, hh)]
	var pts := PackedVector2Array()
	for c in corners:
		pts.append(center + c.rotated(rot))
	pts.append(pts[0])
	_ci.draw_polyline(pts, Color(0.3, 0.8, 1.0, 0.95), 2.0)

# ─── Selection by the piece's own outline (user 12-13) ───────────────────────
# Most vinyls have open space around them, so the old selection BOX blocked the
# pieces behind it and made a piece look bigger than it is. A selected piece now
# shows its own outline, and a click only grabs a piece where it actually is.

## The shape's polygons on screen, exactly as _fill_unit_polygon places them.
func _shape_rings(el: Dictionary, L: Geo) -> Array:
	var u := float(el.get("u", 0.5))
	var fs := _u_to_foreshorten(u, L)
	var center := Vector2(_u_to_x(u, L), _v_to_y(float(el.get("v", 0.5)), L))
	var legacy := float(el.get("size", 0.28))
	var sx_px := float(el.get("size_x", legacy)) * L.band_h
	var sy_px := float(el.get("size_y", legacy)) * L.band_h
	var rot := float(el.get("rotation", 0.0))
	var kx := float(el.get("skew_x", 0.0))
	var ky := float(el.get("skew_y", 0.0))
	var out: Array = []
	var outline := bool(el.get("outline", false))
	var shape := str(el.get("shape", "circle"))
	for poly: PackedVector2Array in LiveryShapeLibrary.draw_polygons(shape, outline or LiveryAwardStamps.has_silhouette(shape)):
		var ring := PackedVector2Array()
		for p in poly:
			var sp := Vector2(p.x + kx * p.y, p.y + ky * p.x)
			var local := Vector2(sp.x * sx_px, sp.y * sy_px).rotated(rot)
			local.x *= fs
			var wp := center + local
			wp.y += _sag_at_x(wp.x, L)
			ring.append(wp)
		out.append(ring)
	return out

## A logo decal's outline on screen, traced once from its picture's transparency.
func _logo_rings(el: Dictionary, L: Geo) -> Array:
	var key := _decal_key(el)
	if not _logo_tex.has(key):
		return []
	var tex: Texture2D = _logo_tex[key]
	var ts := tex.get_size()
	if ts.y <= 0.0:
		return []
	if not _logo_rings_cache.has(key):
		var polys: Array = []
		var img := tex.get_image()
		if img != null and not img.is_empty():
			var small := img.duplicate() as Image
			var k: float = minf(1.0, 160.0 / maxf(ts.x, ts.y))       # trace a small copy — fast, plenty for an outline
			small.resize(maxi(1, int(ts.x * k)), maxi(1, int(ts.y * k)), Image.INTERPOLATE_BILINEAR)
			var bm := BitMap.new()
			bm.create_from_image_alpha(small, 0.15)
			for poly in bm.opaque_to_polygons(Rect2i(Vector2i.ZERO, small.get_size()), 1.0):
				var scaled := PackedVector2Array()
				for p in poly:
					scaled.append(Vector2(p) / k)
				polys.append(scaled)
		_logo_rings_cache[key] = polys
	var u := float(el.get("u", 0.5))
	var fs := _u_to_foreshorten(u, L)
	var cxs := _u_to_x(u, L)
	var ys := _v_to_y(float(el.get("v", 0.5)), L) + _sag_at_x(cxs, L)
	var h := float(el.get("size", 0.6)) * L.band_h
	var w := h * (ts.x / ts.y) * float(el.get("stretch_x", 1.0))
	var xf := _shear_transform(Vector2(cxs, ys), float(el.get("rotation", 0.0)), fs, 1.0,
		float(el.get("skew_x", 0.0)), float(el.get("skew_y", 0.0)))
	var out: Array = []
	for poly in _logo_rings_cache[key]:
		var ring := PackedVector2Array()
		for p in poly:
			ring.append(xf * Vector2((p.x / ts.x - 0.5) * w, (p.y / ts.y - 0.5) * h))
		out.append(ring)
	return out

## Draw a selection as outlines: a dark edge with a bright cyan line on it, so it
## reads on light and dark vinyls alike. Deferred out of the (clipped) ink pass, so
## the part of a piece hanging off the can still shows where it is.
func _draw_select_rings(rings: Array) -> void:
	if _in_ink_pass:
		_pending_rings = rings
		return
	for r: PackedVector2Array in rings:
		if r.size() < 2:
			continue
		var closed := r.duplicate()
		closed.append(r[0])
		_ci.draw_polyline(closed, Color(0.0, 0.0, 0.0, 0.7), 4.5)
		_ci.draw_polyline(closed, Color(0.3, 0.85, 1.0, 0.95), 2.0)

## Is p on this piece? Shapes/logos: inside their outline (or near it — 6 px of
## slack, and outline-only shapes count along their stroke). Text: its box.
func _hits_element(el: Dictionary, p: Vector2, L: Geo) -> bool:
	var t := str(el.get("type", "shape"))
	var rings: Array = []
	if t == "shape":
		rings = _shape_rings(el, L)
	elif t == "logo":
		rings = _logo_rings(el, L)
	if rings.is_empty():
		var u := float(el.get("u", 0.5))
		var cxs := _u_to_x(u, L)
		var ys := _v_to_y(float(el.get("v", 0.5)), L) + _sag_at_x(cxs, L)
		var ext := _element_half_extent(el, L)
		var half := Vector2(ext.x * _u_to_foreshorten(u, L), ext.y) + Vector2(6, 6)
		return absf(p.x - cxs) <= half.x and absf(p.y - ys) <= half.y
	var slack: float = 6.0 + (float(el.get("outline_width", 4.0)) * 0.5 if bool(el.get("outline", false)) else 0.0)
	for r: PackedVector2Array in rings:
		if r.size() < 3:
			continue
		if not bool(el.get("outline", false)) and Geometry2D.is_point_in_polygon(p, r):
			return true
		for i in r.size():
			var a: Vector2 = r[i]
			var b: Vector2 = r[(i + 1) % r.size()]
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) <= slack:
				return true
	return false

# ─── Input ───────────────────────────────────────────────────────────────────
func _gui_input(event: InputEvent) -> void:
	if design == null:
		return
	var L := _layout()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var hit := _pick(event.position, L)
			if hit != selected_index:
				selected_index = hit
				selection_changed.emit(hit)
			if hit >= 0:
				_dragging = true
				var uv := _screen_to_uv(event.position, L)
				var el: Dictionary = design.elements[hit]
				_drag_offset = Vector2(float(el["u"]) - uv.x, float(el["v"]) - uv.y)
			queue_redraw()
		else:
			_dragging = false
	elif event is InputEventMouseMotion and _dragging and selected_index >= 0:
		var uv := _screen_to_uv(event.position, L)
		var el: Dictionary = design.elements[selected_index]
		var vr := _v_range(L)
		el["u"] = clampf(uv.x + _drag_offset.x, 0.0, 1.0)
		el["v"] = clampf(uv.y + _drag_offset.y, vr.x, vr.y)
		design_changed.emit()
		queue_redraw()

# Topmost element whose screen footprint contains p, else -1.
func _pick(p: Vector2, L: Geo) -> int:
	for i in range(design.elements.size() - 1, -1, -1):
		var el: Dictionary = design.elements[i]
		if _hits_element(el, p, L):
			return i
	return -1
