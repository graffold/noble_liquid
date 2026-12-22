# fest_look_preview.gd — in the livery editor: the tent / banner / gate / stage wearing the
# design while you draw it.
class_name FestLookPreview
extends SubViewportContainer

const H := 250.0
var piece := "tent"
var design: LiveryDesign
var _art_vp: SubViewport
var _cv: LiveryCanvas
var _mat: ShaderMaterial

func _ready() -> void:
	stretch = true
	custom_minimum_size = Vector2(0, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_vp = LiveryLogoLibrary.cloth_viewport(design, FestLook.PIECES[piece]["size"])
	var off := Node.new()          # (a viewport right under this container would be shown as well)
	add_child(off)
	off.add_child(_art_vp)         # its canvas shares the editor's design, so it's always up to date
	_cv = _art_vp.get_child(0)
	var vp := SubViewport.new()
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var v := BreweryVenue.new()
	vp.add_child(v)
	v._begin()
	var p := v._prop(FestLook.PIECES[piece]["prop"], Vector2.ZERO)
	var cloth: Sprite2D = p.get_node("Cloth")
	_mat = FestLook.cloth_material(piece, cloth.texture.get_size(), design.base_color, _art_vp.get_texture())
	cloth.material = _mat
	var tex := cloth.texture.get_size() * 0.5
	var k := minf((H - 6.0) / tex.y, 560.0 / tex.x)
	v.scale = Vector2(k, k)
	var place := func():
		v.position = Vector2(size.x * 0.5, H * 0.5) - (cloth.offset * 0.5 + tex * 0.5) * k
	resized.connect(place)
	place.call()

func _process(_d: float) -> void:
	_mat.set_shader_parameter("base", design.base_color)
	_cv.queue_redraw()
