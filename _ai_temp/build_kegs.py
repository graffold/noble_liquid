import bpy, os, math

# ─────────────────────────────────────────────────────────────────────────
# Liquid Bliss kegs — 1/6 BBL (Sixtel) and 1/2 BBL (Half)
# Dimensions derived from the game's own pallet/keg logic
# (scripts/brewing/beer_keg.gd + scripts/logistics/pallet.gd):
#   HALF_BBL is exactly 2x the footprint width of SIXTEL, same height.
# Real-world sixtel keg ≈ 9.25" (0.235m) diameter, 23.3" (0.595m) tall —
# used as the base unit so the 2x ratio lands on believable real scale.
# ─────────────────────────────────────────────────────────────────────────

SIXTEL_D = 0.235
HALF_D   = SIXTEL_D * 2.0   # game rule: half-bbl is exactly 2x as wide
KEG_H    = 0.595            # game rule: same height for both sizes
CHIME_H  = 0.028            # rolled top/bottom rim height
BODY_SHRINK = 0.93          # body radius vs. chime radius (chime is the widest point)
BAND_FRAC = 0.42            # label band height as a fraction of body height

BRAND_HEX = "335757"        # game_manager.gd default brand_color (0.20,0.34,0.34)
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

def make_chrome_material():
    mat = bpy.data.materials.new("Keg_Chrome")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.82, 0.83, 0.85, 1.0)
    bsdf.inputs["Metallic"].default_value = 1.0
    bsdf.inputs["Roughness"].default_value = 0.12
    return mat

def make_brand_material():
    mat = bpy.data.materials.new("Keg_BrandBand")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = hex_to_linear_rgba(BRAND_HEX)
    bsdf.inputs["Metallic"].default_value = 0.35
    bsdf.inputs["Roughness"].default_value = 0.32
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
        radius=radius, depth=depth, vertices=verts,
        location=(0, 0, z_center))
    return bpy.context.active_object

def bevel_edges(obj, width, segments=3):
    mod = obj.modifiers.new("Bevel", type='BEVEL')
    mod.width = width
    mod.segments = segments
    mod.limit_method = 'ANGLE'
    mod.angle_limit = math.radians(35)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)

def build_keg(name, diameter, height, chrome_mat, brand_mat, logo_mat, x_offset):
    r = diameter / 2.0
    body_r = r * BODY_SHRINK
    body_h = height - 2 * CHIME_H

    # Bottom chime
    bottom = add_cylinder(r, CHIME_H, CHIME_H / 2.0)
    bottom.name = f"{name}_ChimeBottom"
    bevel_edges(bottom, CHIME_H * 0.35)

    # Top chime
    top = add_cylinder(r, CHIME_H, height - CHIME_H / 2.0)
    top.name = f"{name}_ChimeTop"
    bevel_edges(top, CHIME_H * 0.35)

    # Body
    body = add_cylinder(body_r, body_h, CHIME_H + body_h / 2.0)
    body.name = f"{name}_Body"
    bevel_edges(body, min(0.006, body_h * 0.01))

    # Join chrome parts
    bpy.ops.object.select_all(action='DESELECT')
    for o in (bottom, top, body):
        o.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()
    metal = bpy.context.active_object
    metal.name = f"{name}_Metal"
    metal.data.materials.append(chrome_mat)

    # Brand label band, wrapped around the body, slightly proud of it
    band_h = body_h * BAND_FRAC
    band_r = body_r * 1.006
    band = add_cylinder(band_r, band_h, CHIME_H + body_h / 2.0, verts=48)
    band.name = f"{name}_Band"
    band.data.materials.append(brand_mat)

    # Logo decal — flat plane facing -Y, sitting just proud of the band
    logo_size = band_h * 0.62
    bpy.ops.mesh.primitive_plane_add(size=logo_size,
        location=(0, -(band_r * 1.01), CHIME_H + body_h / 2.0))
    logo = bpy.context.active_object
    logo.name = f"{name}_Logo"
    logo.rotation_euler = (math.radians(90), 0, 0)
    logo.data.materials.append(logo_mat)

    # Group under an empty
    bpy.ops.object.empty_add(type='PLAIN_AXES', radius=0.05, location=(x_offset, 0, 0))
    empty = bpy.context.active_object
    empty.name = name
    for o in (metal, band, logo):
        o.location.x += x_offset
        o.parent = empty
        o.matrix_parent_inverse = empty.matrix_world.inverted()

    return empty

# ── Build ───────────────────────────────────────────────────────────────
clear_scene()

img = bpy.data.images.load(LOGO_PATH)
chrome_mat = make_chrome_material()
brand_mat  = make_brand_material()
logo_mat   = make_logo_material(img)

sixtel = build_keg("Keg_1_6bbl_Sixtel", SIXTEL_D, KEG_H, chrome_mat, brand_mat, logo_mat, x_offset=-0.5)
half   = build_keg("Keg_1_2bbl_Half",   HALF_D,   KEG_H, chrome_mat, brand_mat, logo_mat, x_offset=0.5)

# Simple camera + light so a render preview looks reasonable
bpy.ops.object.camera_add(location=(1.6, -2.0, 0.9), rotation=(math.radians(80), 0, math.radians(35)))
bpy.ops.object.light_add(type='AREA', location=(1.0, -1.5, 2.2), radius=1.5)
bpy.context.object.data.energy = 800

# ── Save + export ──────────────────────────────────────────────────────
os.makedirs(OUT_DIR, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=OUT_DIR + "/liquidbliss_kegs.blend")

bpy.ops.object.select_all(action='DESELECT')
for o in (sixtel, half):
    o.select_set(True)
    for c in o.children:
        c.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT_DIR + "/liquidbliss_kegs.glb",
                           export_format='GLB', use_selection=True)

print("KEGS BUILD COMPLETE")
print("Sixtel diameter:", SIXTEL_D, "Half diameter:", HALF_D, "Height:", KEG_H)
