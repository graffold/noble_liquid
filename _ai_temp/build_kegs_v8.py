import bpy, os, math, bmesh

SIXTEL_D = 0.235
HALF_D   = SIXTEL_D * 2.0
KEG_H    = 0.595
BOTTOM_CHIME_H = 0.028
DISH_DEPTH  = 0.052
BODY_SHRINK = 0.93
BAND_FRAC = 0.42

BRAND_HEX = "335757"
LOGO_PATH = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/_ai_temp/liquidbliss_logo.png"
OUT_DIR   = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/assets/props/kegs"

# ── Layer / collection names, exactly as requested ─────────────────────────
COLL_OUTSIDE = "Outside"
COLL_CONE    = "Cone Top"
COLL_COUPLER = "Keg Coupler"
COLL_HOLDER  = "Holder"

def srgb_to_linear(c):
    return ((c + 0.055) / 1.055) ** 2.4 if c > 0.04045 else c / 12.92

def hex_to_linear_rgba(hexstr):
    hexstr = hexstr.lstrip('#')
    r = int(hexstr[0:2], 16) / 255.0
    g = int(hexstr[2:4], 16) / 255.0
    b = int(hexstr[4:6], 16) / 255.0
    return (srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b), 1.0)

def clear_scene():
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for block in list(bpy.data.meshes):
        if block.users == 0:
            bpy.data.meshes.remove(block)
    for coll in list(bpy.data.collections):
        if coll.users == 0:
            bpy.data.collections.remove(coll)

def get_or_make_collection(name):
    coll = bpy.data.collections.get(name)
    if coll is None:
        coll = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(coll)
    return coll

def move_to_collection(obj, coll_name):
    target = get_or_make_collection(coll_name)
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    target.objects.link(obj)

def get_or_make_material(name, base_color, metallic, roughness):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = base_color
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    return mat

def make_logo_material(img):
    mat = bpy.data.materials.new("Keg_Logo")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.location = (-300, 300)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.4
    bsdf.inputs["Metallic"].default_value = 0.0
    return mat

def add_cylinder(radius, depth, z_center, verts=48, capped=True):
    fill = 'NGON' if capped else 'NOTHING'
    bpy.ops.mesh.primitive_cylinder_add(
        radius=radius, depth=depth, vertices=verts, end_fill_type=fill,
        location=(0, 0, z_center))
    return bpy.context.active_object

def add_domed_dish(hub_r, rim_r, depth, z_bottom, radial_segments=20, verts=64):
    mesh = bpy.data.meshes.new("DishMesh")
    bm = bmesh.new()
    rings = []
    for i in range(radial_segments + 1):
        frac = i / radial_segments
        t = hub_r + (rim_r - hub_r) * frac
        h = depth * (1.0 - math.sqrt(max(0.0, 1.0 - frac * frac)))
        ring = []
        for j in range(verts):
            ang = 2 * math.pi * j / verts
            v = bm.verts.new((t * math.cos(ang), t * math.sin(ang), z_bottom + h))
            ring.append(v)
        rings.append(ring)
    for i in range(radial_segments):
        r0, r1 = rings[i], rings[i + 1]
        for j in range(verts):
            j2 = (j + 1) % verts
            bm.faces.new((r0[j], r0[j2], r1[j2], r1[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("Dish", mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    for p in mesh.polygons:
        p.use_smooth = True
    return obj

def bevel_edges(obj, width, segments=3):
    mod = obj.modifiers.new("Bevel", type='BEVEL')
    mod.width = width
    mod.segments = segments
    mod.limit_method = 'ANGLE'
    mod.angle_limit = math.radians(35)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)

def build_keg(name, diameter, height, chrome_mat, dark_mat, brand_mat, logo_mat, x_offset):
    r = diameter / 2.0
    body_r = r * BODY_SHRINK
    body_h = height - BOTTOM_CHIME_H

    all_parts = []

    def place(obj, coll_name, mat=None):
        if mat is not None:
            obj.data.materials.append(mat)
        obj.location.x += x_offset
        move_to_collection(obj, coll_name)
        all_parts.append(obj)
        return obj

    # ── Outside: bottom chime, body wall, brand band, logo ─────────────────
    bottom = add_cylinder(r, BOTTOM_CHIME_H, BOTTOM_CHIME_H / 2.0)
    bottom.name = f"{name}_ChimeBottom"
    bevel_edges(bottom, BOTTOM_CHIME_H * 0.35)
    place(bottom, COLL_OUTSIDE, chrome_mat)

    body_z = BOTTOM_CHIME_H + body_h / 2.0
    body = add_cylinder(body_r, body_h, body_z, capped=False)
    body.name = f"{name}_Body"
    place(body, COLL_OUTSIDE, chrome_mat)

    dish_top_z    = BOTTOM_CHIME_H + body_h
    dish_bottom_z = dish_top_z - DISH_DEPTH

    band_h = (body_h - DISH_DEPTH) * BAND_FRAC
    band_r = body_r * 1.006
    band_z = BOTTOM_CHIME_H + (body_h - DISH_DEPTH) / 2.0
    band = add_cylinder(band_r, band_h, band_z, verts=48)
    band.name = f"{name}_Band"
    place(band, COLL_OUTSIDE, brand_mat)

    logo_size = band_h * 0.62
    bpy.ops.mesh.primitive_plane_add(size=logo_size, location=(0, -(band_r * 1.01), band_z))
    logo = bpy.context.active_object
    logo.name = f"{name}_Logo"
    logo.rotation_euler = (math.radians(90), 0, 0)
    place(logo, COLL_OUTSIDE, logo_mat)

    # ── Cone Top: the recessed dish + rim bead ──────────────────────────────
    hub_r = r * 0.30
    dish = add_domed_dish(hub_r * 1.05, body_r, DISH_DEPTH, dish_bottom_z)
    dish.name = f"{name}_Dish"
    place(dish, COLL_CONE, chrome_mat)

    bpy.ops.mesh.primitive_torus_add(
        major_radius=body_r, minor_radius=body_r * 0.018,
        location=(0, 0, dish_top_z), major_segments=48, minor_segments=10)
    rim_bead = bpy.context.active_object
    rim_bead.name = f"{name}_TopRim"
    place(rim_bead, COLL_CONE, chrome_mat)

    # ── Keg Coupler: collar, neck, cap, gasket ──────────────────────────────
    collar = add_cylinder(hub_r * 1.15, DISH_DEPTH * 0.20,
                           dish_bottom_z + DISH_DEPTH * 0.10, verts=32)
    collar.name = f"{name}_CouplerCollar"
    place(collar, COLL_COUPLER, chrome_mat)

    neck_h = DISH_DEPTH * 0.90
    neck_z = dish_bottom_z + neck_h / 2.0
    neck = add_cylinder(hub_r * 0.62, neck_h, neck_z, verts=32)
    neck.name = f"{name}_CouplerNeck"
    bevel_edges(neck, hub_r * 0.05)
    place(neck, COLL_COUPLER, chrome_mat)

    cap_z = dish_bottom_z + neck_h + 0.005
    cap = add_cylinder(hub_r * 0.70, 0.010, cap_z, verts=32)
    cap.name = f"{name}_CouplerCap"
    bevel_edges(cap, 0.003)
    place(cap, COLL_COUPLER, dark_mat)

    bpy.ops.mesh.primitive_torus_add(
        major_radius=hub_r * 0.66, minor_radius=hub_r * 0.11,
        location=(0, 0, dish_bottom_z + DISH_DEPTH * 0.16), major_segments=32, minor_segments=12)
    gasket = bpy.context.active_object
    gasket.name = f"{name}_Gasket"
    place(gasket, COLL_COUPLER, dark_mat)

    # ── Holder: carry handle ────────────────────────────────────────────────
    handle_offset = r * 0.55
    bpy.ops.mesh.primitive_torus_add(
        major_radius=r * 0.30, minor_radius=r * 0.045,
        location=(handle_offset, 0, dish_top_z), major_segments=32, minor_segments=12)
    handle = bpy.context.active_object
    handle.name = f"{name}_Handle"
    handle.rotation_euler = (0, math.radians(90), 0)
    place(handle, COLL_HOLDER, chrome_mat)

    # Parent everything to an empty so the two kegs stay positioned, without
    # merging any of the individual editable parts.
    bpy.ops.object.empty_add(type='PLAIN_AXES', radius=0.05, location=(x_offset, 0, 0))
    empty = bpy.context.active_object
    empty.name = name
    for o in all_parts:
        o.parent = empty
        o.matrix_parent_inverse = empty.matrix_world.inverted()

    return empty, all_parts

clear_scene()

img = bpy.data.images.load(LOGO_PATH)
chrome_mat = get_or_make_material("Keg_Chrome", (0.82, 0.83, 0.85, 1.0), 1.0, 0.22)
dark_mat   = get_or_make_material("Keg_DarkRubber", (0.015, 0.015, 0.016, 1.0), 0.15, 0.5)
brand_mat  = get_or_make_material("Keg_BrandBand", hex_to_linear_rgba(BRAND_HEX), 0.35, 0.32)
logo_mat   = make_logo_material(img)

sixtel, sixtel_parts = build_keg("Keg_1_6bbl_Sixtel", SIXTEL_D, KEG_H, chrome_mat, dark_mat, brand_mat, logo_mat, x_offset=-0.5)
half, half_parts     = build_keg("Keg_1_2bbl_Half",   HALF_D,   KEG_H, chrome_mat, dark_mat, brand_mat, logo_mat, x_offset=0.5)

bpy.ops.object.camera_add(location=(1.15, -1.55, 1.35), rotation=(math.radians(58), 0, math.radians(35)))
cam = bpy.context.active_object
bpy.context.scene.camera = cam

bpy.ops.object.light_add(type='AREA', location=(1.0, -1.5, 2.2), radius=1.5)
bpy.context.object.data.energy = 310
bpy.context.object.data.size = 2.0
bpy.ops.object.light_add(type='AREA', location=(-1.4, -1.0, 1.6))
bpy.context.object.data.energy = 155
bpy.context.object.data.size = 2.0
bpy.context.object.rotation_euler = (math.radians(60), 0, math.radians(-40))
bpy.ops.object.light_add(type='AREA', location=(0.3, 1.6, 1.3))
bpy.context.object.data.energy = 215
bpy.context.object.data.size = 1.5
bpy.context.object.rotation_euler = (math.radians(-70), 0, 0)

world = bpy.data.worlds[0] if bpy.data.worlds else bpy.data.worlds.new("World")
bpy.context.scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.5, 0.52, 0.55, 1.0)
bg.inputs["Strength"].default_value = 0.9

os.makedirs(OUT_DIR, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=OUT_DIR + "/liquidbliss_kegs.blend")

bpy.context.scene.render.resolution_x = 1400
bpy.context.scene.render.resolution_y = 1000
bpy.context.scene.render.filepath = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/_ai_temp/kegs_render_v8.png"
bpy.ops.render.render(write_still=True)

bpy.ops.object.select_all(action='DESELECT')
for o in (sixtel, half):
    o.select_set(True)
    for c in o.children:
        c.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT_DIR + "/liquidbliss_kegs.glb",
                           export_format='GLB', use_selection=True)

print("KEGS V8 BUILD COMPLETE - LAYERED")
