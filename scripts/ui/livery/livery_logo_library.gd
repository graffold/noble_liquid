# livery_logo_library.gd
# Manages the player's saved "logos" — flattened groups of layers that can be
# dropped onto a can/bottle as a single decal.
#
# A saved logo is just { "name": String, "design": <LiveryDesign dict> }; the
# design carries the elements (shapes/text/etc.) that make up the mark. Storing
# the whole design keeps a logo editable and fully serializable in the save file
# (GameManager.saved_logos). rasterize() renders a design's elements to a flat
# transparent ImageTexture so it can be stamped and wrapped onto a container.
class_name LiveryLogoLibrary
extends RefCounted

const RES := 512   # rasterization resolution (square)

# GameManager is accessed dynamically (it has no class_name); Variant return so
# `.saved_logos` doesn't become a compile error.
static func _gm() -> Variant:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("GameManager")
	return null

static func get_logos() -> Array:
	var gm = _gm()
	if gm == null:
		return []
	var logos: Array = gm.saved_logos
	return logos

# Adds (or replaces, by name) a saved logo. Returns the stored entry.
static func add_logo(logo_name: String, design_dict: Dictionary) -> Dictionary:
	var gm = _gm()
	var entry := {"name": logo_name, "design": design_dict.duplicate(true)}
	if gm == null:
		return entry
	var logos: Array = gm.saved_logos
	# Replace an existing logo with the same name, else append.
	for i in range(logos.size()):
		var e: Dictionary = logos[i]
		if str(e.get("name", "")) == logo_name:
			logos[i] = entry
			gm.saved_logos = logos
			return entry
	logos.append(entry)
	gm.saved_logos = logos
	return entry

# Renders a design's elements to a flat transparent texture (async — awaits a
# couple of frames for the SubViewport to draw). Returns null if there's no tree.
static func rasterize(design_dict: Dictionary) -> ImageTexture:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return null
	var tree := ml as SceneTree

	var vp := SubViewport.new()
	vp.size = Vector2i(RES, RES)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS

	var cv := LiveryCanvas.new()
	cv.flat_mode = true
	cv.render_bare = true          # elements only: no backdrop, no frame
	cv.size = Vector2(RES, RES)
	cv.set_design(LiveryDesign.from_dict(design_dict))
	vp.add_child(cv)
	tree.root.add_child(vp)

	cv.queue_redraw()
	await tree.process_frame
	await RenderingServer.frame_post_draw

	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null:
		return null
	return _finish_texture(img)

# Renders the WHOLE labelled container (rendered can/bottle body + vinyls + glare)
# exactly as the label editor shows it, cropped to the container, with mipmaps so
# it can be drawn small (taproom display shelf). Async; null without a tree.
static func rasterize_container(design_dict: Dictionary, px_h: int = 220) -> ImageTexture:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return null
	var tree := ml as SceneTree
	var vp := SubViewport.new()
	vp.size = Vector2i(int(px_h * 0.7), px_h)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cv := LiveryCanvas.new()
	cv.size = Vector2(vp.size)
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cv.set_design(LiveryDesign.from_dict(design_dict))
	vp.add_child(cv)
	tree.root.add_child(vp)
	cv.queue_redraw()
	for _i in range(3):   # body, then the ink SubViewport, then the composite
		await tree.process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null or img.is_empty():
		return null
	var used := img.get_used_rect()
	if used.size.x > 0 and used.size.y > 0:
		img = img.get_region(used)
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# Renders a container design's LABEL printed flat (label colour + artwork, no can /
# bottle body), at the editor's scale so text sits exactly where it was designed —
# the taproom's label posters (TaproomWallDecor). Mipmapped (drawn small). Async.
static func rasterize_label(design_dict: Dictionary, canvas_h: int = 600) -> ImageTexture:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return null
	var tree := ml as SceneTree
	var d := LiveryDesign.from_dict(design_dict)
	var cv := LiveryCanvas.new()
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cv.flat_label = true
	if not LiveryContainerArt.available(d.container):
		cv.flat_mode = true
	var w := int(canvas_h * 1.6)
	cv.size = Vector2(w, canvas_h)
	cv.set_design(d)
	var L = cv._layout()
	var rect := Rect2i(int(L.band_cx - L.band_R), int(L.band_top), int(L.band_R * 2.0), int(L.band_h))
	var vp := SubViewport.new()
	vp.size = Vector2i(w, canvas_h)
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.add_child(cv)
	tree.root.add_child(vp)
	cv.queue_redraw()
	# logo decals inside the label rasterize on their own: wait for them
	for i in range(40):
		await tree.process_frame
		if i >= 2 and (cv.get("_logo_pending") as Dictionary).is_empty():
			break
	cv.queue_redraw()
	await tree.process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null or img.is_empty():
		return null
	rect = rect.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if rect.size.x <= 0 or rect.size.y <= 0:
		return null
	img = img.get_region(rect)
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# A bare drawing of a piece of cloth (FestLook) in its own viewport, twice its editor
# size. The canvas (child 0) draws `design` itself, not a copy.
static func cloth_viewport(design: LiveryDesign, sz: Vector2) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(sz * 2.0)
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.canvas_transform = Transform2D().scaled(Vector2(2, 2))
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cv := LiveryCanvas.new()
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cv.flat_mode = true
	cv.flat_size = sz
	cv.render_bare = true
	cv.size = sz
	cv.set_design(design)
	vp.add_child(cv)
	return vp

# The same as a finished, mipmapped picture. Async.
static func rasterize_cloth(design_dict: Dictionary, sz: Vector2) -> ImageTexture:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	var vp := cloth_viewport(LiveryDesign.from_dict(design_dict), sz)
	var cv: LiveryCanvas = vp.get_child(0)
	tree.root.add_child(vp)
	for i in range(40):                       # logos inside draw on their own: wait for them
		await tree.process_frame
		if i >= 2 and (cv.get("_logo_pending") as Dictionary).is_empty():
			break
	cv.queue_redraw()
	await tree.process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null or img.is_empty():
		return null
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# Rasterizes a design as line-art: every SHAPE is drawn as an outline (stroke) of
# `outline_px` width, so shapes nested inside other shapes keep their own edges
# (a merged silhouette would swallow them). Text is left filled. Used for the
# glass "etched outline" style.
static func rasterize_outline(design_dict: Dictionary, outline_px: float) -> ImageTexture:
	var d := design_dict.duplicate(true)
	var els: Array = d.get("elements", [])
	for el in els:
		if el is Dictionary and String(el.get("type", "shape")) == "shape":
			el["outline"] = true
			el["outline_width"] = outline_px
	d["elements"] = els
	return await rasterize(d)

static func _finish_texture(img: Image) -> ImageTexture:
	# Crop to the artwork's actual bounds so the decal is exactly the logo — no
	# transparent padding (which would otherwise make it read as much larger).
	var used := img.get_used_rect()
	if used.size.x > 0 and used.size.y > 0:
		img = img.get_region(used)
	return ImageTexture.create_from_image(img)
