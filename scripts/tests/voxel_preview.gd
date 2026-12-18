# Software voxel renderer PROTOTYPE — proves a true-3D look built from the existing
# 2D character data (front image = colours + XY silhouette; side image = depth).
# Renders a 3/4 view with per-face lighting + a ground shadow to a PNG. Headless,
# no GPU (pure Image math). Run:
#   Godot --headless -s res://scripts/tests/voxel_preview.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/voxel_preview.png"

const S := 12          # voxel screen size (px)
const DX := 6          # depth → screen x shift per z (up-right)
const DY := 6          # depth → screen y shift per z (up)
const TOP_L := 0.34    # top face lighten
const SIDE_D := 0.42   # side face darken (×)
const FRONT_D := 0.14  # front face slight darken for contrast

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	CharacterBuilder.volume_shading = false   # we light in 3D instead
	var looks := [
		CharacterAppearance.new(),
		NpcAppearances.look_for("Farmer Otis"),
		NpcAppearances.look_for("Dashiell 'Dash' Okonkwo"),
	]
	var cells: Array = []
	for lk in looks:
		cells.append(_render_voxel(lk))
	CharacterBuilder.volume_shading = true

	# lay the cells out in a row
	var pad := 24
	var cw := 0
	var chh := 0
	for c in cells:
		cw = maxi(cw, c.get_width())
		chh = maxi(chh, c.get_height())
	var canvas := Image.create(pad + cells.size() * (cw + pad), pad * 2 + chh, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(0.13, 0.13, 0.15, 1.0))
	var x := pad
	for c in cells:
		canvas.blend_rect(c, Rect2i(0, 0, c.get_width(), c.get_height()), Vector2i(x, pad + chh - c.get_height()))
		x += cw + pad
	print("SAVE -> %s" % ["OK" if canvas.save_png(OUT) == OK else "ERR"])
	quit(0)


func _render_voxel(app: CharacterAppearance) -> Image:
	var front: Image = CharacterBuilder.preview_texture(app, "front").get_image()
	var side: Image = CharacterBuilder.preview_texture(app, "side").get_image()
	var w := front.get_width()
	var h := front.get_height()

	# depth(y) = width of the side silhouette at that row (rounded body).
	var depth: Array = []
	depth.resize(h)
	var max_d := 1
	for y in h:
		var d := 0
		for x in side.get_width():
			if side.get_pixel(x, y).a > 0.0:
				d += 1
		# Flatten + cap: raw side width makes wide things (hair) balloon into a loaf.
		depth[y] = clampi(int(round(d * 0.5)), 3, 9)
		max_d = maxi(max_d, int(depth[y]))

	# Build voxels: for each filled front pixel, a centred depth run. Also record
	# an occupancy set so we can tell which faces are exposed.
	var occ := {}
	var voxels: Array = []   # {x,y,z,col}
	for y in h:
		var dz: int = maxi(1, int(depth[y]))
		var z0 := -dz / 2
		for x in w:
			var c := front.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			for z in range(z0, z0 + dz):
				occ[Vector3i(x, y, z)] = c
	# painter's order: far (large z) first, then top→bottom, left→right.
	var keys: Array = occ.keys()
	keys.sort_custom(func(a, b):
		if a.z != b.z: return a.z > b.z
		if a.y != b.y: return a.y < b.y
		return a.x < b.x)

	# canvas sized to fit the projection + a shadow margin
	var cw := w * S + max_d * DX + S * 2
	var chh := h * S + max_d * DY + S * 3
	var img := Image.create(cw, chh, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var ox := S
	var oy := max_d * DY + S

	# ground contact shadow (soft ellipse under the feet)
	_ground_shadow(img, ox, oy, w, h, max_d)

	for k in keys:
		var vx: int = k.x
		var vy: int = k.y
		var vz: int = k.z
		var col: Color = occ[k]
		var sx := ox + vx * S + (vz - (-max_d / 2)) * DX
		var sy := oy + vy * S - (vz - (-max_d / 2)) * DY
		# front face
		_rect(img, sx, sy, S, S, CharacterAppearance.darken(col, 1.0 - FRONT_D))
		# top face if nothing above
		if not occ.has(Vector3i(vx, vy - 1, vz)):
			_para_top(img, sx, sy, S, DX, DY, CharacterAppearance.lighten(col, TOP_L))
		# right/side face if nothing to the right in depth (exposed side)
		if not occ.has(Vector3i(vx + 1, vy, vz)):
			_para_side(img, sx + S, sy, S, DX, DY, CharacterAppearance.darken(col, SIDE_D))
	return img


func _rect(img: Image, x: int, y: int, sw: int, sh: int, col: Color) -> void:
	for j in sh:
		for i in sw:
			var px := x + i
			var py := y + j
			if px >= 0 and px < img.get_width() and py >= 0 and py < img.get_height():
				img.set_pixel(px, py, col)


# Top face: parallelogram going up-right (skewed rect).
func _para_top(img: Image, x: int, y: int, sw: int, dx: int, dy: int, col: Color) -> void:
	for i in sw:
		for j in range(dy + 1):
			var t := float(j) / float(maxi(1, dy))
			var px := x + i + int(round(t * dx))
			var py := y - int(round(t * dy))
			_plot(img, px, py, col)


# Side face: parallelogram going up-right along the depth axis.
func _para_side(img: Image, x: int, y: int, sh: int, dx: int, dy: int, col: Color) -> void:
	for j in sh:
		for i in range(dx + 1):
			var t := float(i) / float(maxi(1, dx))
			var px := x + i
			var py := y + j - int(round(t * dy))
			_plot(img, px, py, col)


func _plot(img: Image, px: int, py: int, col: Color) -> void:
	if px >= 0 and px < img.get_width() and py >= 0 and py < img.get_height():
		img.set_pixel(px, py, col)


func _ground_shadow(img: Image, ox: int, oy: int, w: int, h: int, max_d: int) -> void:
	var cx := ox + w * S / 2 + max_d * DX / 2
	var cy := oy + h * S + 2
	var rx := w * S * 0.42
	var ry := max_d * DY * 0.7 + S
	for y in range(int(cy - ry), int(cy + ry)):
		for x in range(int(cx - rx), int(cx + rx)):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var nx := (x - cx) / rx
			var ny := (y - cy) / ry
			if nx * nx + ny * ny <= 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0.28))
