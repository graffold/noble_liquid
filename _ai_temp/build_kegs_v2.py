import bpy, os, math

# ─────────────────────────────────────────────────────────────────────────
# Liquid Bliss kegs v2 — adds the indented (dished) top + coupler + handle
# ─────────────────────────────────────────────────────────────────────────

SIXTEL_D = 0.235
HALF_D   = SIXTEL_D * 2.0
KEG_H    = 0.595
BOTTOM_CHIME_H = 0.028
TOP_RIM_H   = 0.017
DISH_DEPTH  = 0.045
BODY_SHRINK = 0.93
BAND_FRAC = 0.42

BRAND_HEX = "335757"
LOGO_PATH = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/_ai_temp/liquidbliss_logo.png"
OUT_DIR   = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/assets/props/kegs"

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

def add_cylinder(radius, depth, z_center, verts=48):
    bpy.ops.mesh.primitive_cylinder_add(
        radius=radius, depth=depth, vertices=verts, location=(0, 0, z_center))
    return bpy.context.active_object

def add_frustum_shell(r_bottom, r_top, depth, z_center, verts=48):
    bpy.ops.mesh.primitive_cone_add(
        radius1=r_bottom, radius2=r_top, depth=depth, vertices=verts,
        end_fill_type='NOTHING', location=(0, 0, z_center))
    return bpy.context.active_object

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
    body_h = height - BOTTOM_CHIME_H - TOP_RIM_H - DISH_DEPTH

    metal_parts = []

    # Bottom chime
    bottom = add_cylinder(r, BOTTOM_CHIME_H, BOTTOM_CHIME_H / 2.0)
    bottom.name = f"{name}_ChimeBottom"
    bevel_edges(bottom, BOTTOM_CHIME_H * 0.35)
    metal_parts.append(bottom)

    # Body
    body_z = BOTTOM_CHIME_H + body_h / 2.0
    body = add_cylinder(body_r, body_h, body_z)
    body.name = f"{name}_Body"
    bevel_edges(body, min(0.006, body_h * 0.01))
    metal_parts.append(body)

    dish_bottom_z = BOTTOM_CHIME_H + body_h
    dish_top_z    = dish_bottom_z + DISH_DEPTH
    rim_top_z     = dish_top_z + TOP_RIM_H

    # Dished (indented) top — sloped shell from the hub up to the rim
    hub_r = r * 0.24
    dish = add_frustum_shell(hub_r * 1.05, r * 0.92, DISH_DEPTH,
                              dish_bottom_z + DISH_DEPTH / 2.0)
    dish.name = f"{name}_Dish"
    metal_parts.append(dish)

    # Outer rolled rim, sitting on top of the dish's outer edge
    rim = add_cylinder(r, TOP_RIM_H, dish_top_z + TOP_RIM_H / 2.0)
    rim.name = f"{name}_TopRim"
    bevel_edges(rim, TOP_RIM_H * 0.4)
    metal_parts.append(rim)

    # ── Keg coupler / spear boss, centered in the dish ──────────────────
    collar = add_cylinder(hub_r * 1.1, DISH_DEPTH * 0.22,
                           dish_bottom_z + DISH_DEPTH * 0.11, verts=32)
    collar.name = f"{name}_CouplerCollar"
    metal_parts.append(collar)

    neck_h = DISH_DEPTH * 0.95
    neck_z = dish_bottom_z + neck_h / 2.0
    neck = add_cylinder(hub_r * 0.58, neck_h, neck_z, verts=32)
    neck.name = f"{name}_CouplerNeck"
    bevel_edges(neck, hub_r * 0.06)
    metal_parts.append(neck)

    cap_z = dish_bottom_z + neck_h + 0.004
    cap = add_cylinder(hub_r * 0.66, 0.008, cap_z, verts=32)
    cap.name = f"{name}_CouplerCap"
    bevel_edges(cap, 0.0025)
    metal_parts.append(cap)

    # Dark rubber gasket ring at the base of the neck (separate material)
    bpy.ops.mesh.primitive_torus_add(
        major_radius=hub_r * 0.62, minor_radius=hub_r * 0.10,
        location=(0, 0, dish_bottom_z + DISH_DEPTH * 0.22), major_segments=32, minor_segments=12)
    gasket = bpy.context.active_object
    gasket.name = f"{name}_Gasket"
    gasket.data.materials.append(dark_mat)

    # Dark recessed "keyhole" on the coupler cap face
    hole = add_cylinder(hub_r * 0.30, 0.006, cap_z + 0.006, verts=24)
    hole.name = f"{name}_CouplerHole"
    hole.data.materials.append(dark_mat)

    # ── Carry handle — a loop bridging the top rim ──────────────────────
    handle_offset = r * 0.55
    bpy.ops.mesh.primitive_torus_add(
        major_radius=r * 0.30, minor_radius=r * 0.045,
        location=(handle_offset, 0, rim_top_z - TOP_RIM_H * 0.3),
        major_segments=32, minor_segments=12)
    handle = bpy.context.active_object
    handle.name = f"{name}_Handle"
    handle.rotation_euler = (0, math.radians(90), 0)
    metal_parts.append(handle)

    # Join chrome parts into one mesh
    bpy.ops.object.select_all(action='DESELECT')
    for o in metal_parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = metal_parts[1]  # body
    bpy.ops.object.join()
    metal = bpy.context.active_object
    metal.name = f"{name}_Metal"
    metal.data.materials.append(chrome_mat)

    # Brand label band, wrapped around the body
    band_h = body_h * BAND_FRAC
    band_r = body_r * 1.006
    band = add_cylinder(band_r, band_h, body_z, verts=48)
    band.name = f"{name}_Band"
    band.data.materials.append(brand_mat)

    # Logo decal
    logo_size = band_h * 0.62
    bpy.ops.mesh.primitive_plane_add(size=logo_size,
        location=(0, -(band_r * 1.01), body_z))
    logo = bpy.context.active_object
    logo.name = f"{name}_Logo"
    logo.rotation_euler = (math.radians(90), 0, 0)
    logo.data.materials.append(logo_mat)

    bpy.ops.object.empty_add(type='PLAIN_AXES', radius=0.05, location=(x_offset, 0, 0))
    empty = bpy.context.active_object
    empty.name = name
    for o in (metal, band, logo, gasket, hole):
        o.location.x += x_offset
        o.parent = empty
        o.matrix_parent_inverse = empty.matrix_world.inverted()

    return empty

# ── Build ───────────────────────────────────────────────────────────────
clear_scene()

img = bpy.data.images.load(LOGO_PATH)
chrome_mat = get_or_make_material("Keg_Chrome", (0.82, 0.83, 0.85, 1.0), 1.0, 0.12)
dark_mat   = get_or_make_material("Keg_DarkRubber", (0.02, 0.02, 0.02, 1.0), 0.0, 0.55)
brand_mat  = get_or_make_material("Keg_BrandBand", hex_to_linear_rgba(BRAND_HEX), 0.35, 0.32)
logo_mat   = make_logo_material(img)

sixtel = build_keg("Keg_1_6bbl_Sixtel", SIXTEL_D, KEG_H, chrome_mat, dark_mat, brand_mat, logo_mat, x_offset=-0.5)
half   = build_keg("Keg_1_2bbl_Half",   HALF_D,   KEG_H, chrome_mat, dark_mat, brand_mat, logo_mat, x_offset=0.5)

bpy.ops.object.camera_add(location=(1.6, -2.0, 0.9), rotation=(math.radians(80), 0, math.radians(35)))
bpy.ops.object.light_add(type='AREA', location=(1.0, -1.5, 2.2), radius=1.5)
bpy.context.object.data.energy = 500
bpy.context.object.data.size = 2.0
bpy.ops.object.light_add(type='AREA', location=(-1.4, -1.0, 1.6))
bpy.context.object.data.energy = 250
bpy.context.object.data.size = 2.0
bpy.context.object.rotation_euler = (math.radians(60), 0, math.radians(-40))
bpy.ops.object.light_add(type='AREA', location=(0.3, 1.6, 1.3))
bpy.context.object.data.energy = 350
bpy.context.object.data.size = 1.5
bpy.context.object.rotation_euler = (math.radians(-70), 0, 0)

world = bpy.data.worlds[0] if bpy.data.worlds else bpy.data.worlds.new("World")
bpy.context.scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.55, 0.57, 0.6, 1.0)
bg.inputs["Strength"].default_value = 1.1

os.makedirs(OUT_DIR, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=OUT_DIR + "/liquidbliss_kegs.blend")

bpy.context.scene.render.resolution_x = 1400
bpy.context.scene.render.resolution_y = 1000
bpy.context.scene.render.filepath = OUT_DIR.replace("assets/props/kegs", "_ai_temp") + "/kegs_render_v2.png"
bpy.ops.render.render(write_still=True)

bpy.ops.object.select_all(action='DESELECT')
for o in (sixtel, half):
    o.select_set(True)
    for c in o.children:
        c.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT_DIR + "/liquidbliss_kegs.glb",
                           export_format='GLB', use_selection=True)

print("KEGS V2 BUILD COMPLETE")
