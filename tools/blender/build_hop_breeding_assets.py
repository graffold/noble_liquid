"""Generate hop-breeding 3D assets: benches, raised beds, and crop stages.

Run:
  blender -b --factory-startup -P tools/blender/build_hop_breeding_assets.py -- <outdir>
"""
from __future__ import annotations

import math
import os
import sys

import bpy
from mathutils import Vector


def _argv_outdir() -> str:
    if "--" in sys.argv:
        extra = sys.argv[sys.argv.index("--") + 1 :]
        if extra:
            return extra[0]
    return os.path.join(os.path.dirname(__file__), "..", "..", "assets", "hop_breeding")


OUT = os.path.abspath(_argv_outdir())
os.makedirs(OUT, exist_ok=True)


def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mat(name: str, color: tuple[float, float, float], rough: float = 0.55, metal: float = 0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    if "Metallic" in bsdf.inputs:
        bsdf.inputs["Metallic"].default_value = metal
    return m


WOOD = None
WOOD_DARK = None
COPPER = None
SOIL = None
LEAF = None
CONE = None
POLLEN = None
TWINE = None


def ensure_mats() -> None:
    global WOOD, WOOD_DARK, COPPER, SOIL, LEAF, CONE, POLLEN, TWINE
    WOOD = mat("HB_Wood", (0.46, 0.30, 0.16), 0.62)
    WOOD_DARK = mat("HB_WoodDark", (0.28, 0.18, 0.10), 0.7)
    COPPER = mat("HB_Copper", (0.72, 0.40, 0.20), 0.28, 0.85)
    SOIL = mat("HB_Soil", (0.20, 0.13, 0.08), 0.9)
    LEAF = mat("HB_Leaf", (0.28, 0.52, 0.20), 0.55)
    CONE = mat("HB_Cone", (0.70, 0.84, 0.40), 0.5)
    POLLEN = mat("HB_Pollen", (0.93, 0.88, 0.42), 0.4)
    TWINE = mat("HB_Twine", (0.72, 0.64, 0.46), 0.8)


def cube(name: str, loc, scale, material) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = scale
    bpy.ops.object.transform_apply(scale=True)
    ob.data.materials.append(material)
    return ob


def cyl(name: str, loc, radius: float, depth: float, material, verts: int = 16) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc)
    ob = bpy.context.active_object
    ob.name = name
    ob.data.materials.append(material)
    return ob


def uv_sphere(name: str, loc, radius: float, material) -> bpy.types.Object:
    bpy.ops.mesh.primitive_uv_sphere_add(radius=radius, location=loc, segments=12, ring_count=8)
    ob = bpy.context.active_object
    ob.name = name
    ob.data.materials.append(material)
    return ob


def export_glb(path: str) -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
    )


def build_breeding_bench() -> None:
    reset_scene()
    ensure_mats()
    cube("Top", (0, 0, 0.78), (1.6, 0.7, 0.06), WOOD)
    cube("Apron", (0, 0, 0.70), (1.52, 0.62, 0.08), WOOD_DARK)
    for x, y in ((-0.7, -0.28), (0.7, -0.28), (-0.7, 0.28), (0.7, 0.28)):
        cube("Leg", (x, y, 0.35), (0.08, 0.08, 0.70), WOOD_DARK)
    cyl("CopperPotA", (-0.45, 0.05, 0.90), 0.12, 0.18, COPPER)
    cyl("CopperPotB", (0.40, -0.08, 0.88), 0.10, 0.14, COPPER)
    cube("Tray", (0.0, 0.12, 0.84), (0.36, 0.22, 0.04), WOOD)
    cyl("Brush", (0.15, -0.18, 0.86), 0.015, 0.22, WOOD)
    export_glb(os.path.join(OUT, "breeding_bench.glb"))


def build_raised_bed() -> None:
    reset_scene()
    ensure_mats()
    cube("Soil", (0, 0, 0.16), (1.4, 0.7, 0.22), SOIL)
    cube("WallN", (0, 0.38, 0.18), (1.5, 0.06, 0.32), WOOD)
    cube("WallS", (0, -0.38, 0.18), (1.5, 0.06, 0.32), WOOD)
    cube("WallE", (0.72, 0, 0.18), (0.06, 0.70, 0.32), WOOD)
    cube("WallW", (-0.72, 0, 0.18), (0.06, 0.70, 0.32), WOOD)
    for x in (-0.62, 0.62):
        cube("Post", (x, 0.0, 0.95), (0.06, 0.06, 1.5), WOOD_DARK)
    cube("Wire", (0, 0, 1.68), (1.28, 0.02, 0.02), TWINE)
    for x in (-0.28, 0.0, 0.28):
        cyl("Twine", (x, 0, 0.95), 0.008, 1.45, TWINE, verts=8)
    export_glb(os.path.join(OUT, "raised_hop_bed.glb"))


def _bine(height: float, leaves: int, flowers: bool, cones: bool) -> None:
    cyl("Crown", (0, 0, 0.08), 0.05, 0.12, WOOD_DARK)
    cyl("Bine", (0, 0, height * 0.5), 0.018, height, LEAF, verts=8)
    for i in range(leaves):
        t = (i + 1) / float(leaves + 1)
        z = 0.12 + t * (height - 0.1)
        side = -1.0 if i % 2 == 0 else 1.0
        leaf = uv_sphere("Leaf", (side * 0.08, 0.02 * side, z), 0.055, LEAF)
        leaf.scale = (1.3, 0.45, 0.8)
        bpy.ops.object.transform_apply(scale=True)
        if flowers and i % 2 == 1:
            uv_sphere("Flower", (side * 0.11, 0.0, z + 0.03), 0.028, POLLEN)
        if cones and i % 2 == 0:
            cone = uv_sphere("Cone", (side * 0.10, -0.02, z - 0.02), 0.04, CONE)
            cone.scale = (0.7, 0.7, 1.25)
            bpy.ops.object.transform_apply(scale=True)


def build_stage(name: str, height: float, leaves: int, flowers: bool, cones: bool) -> None:
    reset_scene()
    ensure_mats()
    if name == "seedling":
        cyl("Stem", (0, 0, 0.08), 0.012, 0.14, LEAF, verts=8)
        uv_sphere("CotyledonL", (-0.04, 0, 0.15), 0.035, LEAF)
        uv_sphere("CotyledonR", (0.04, 0, 0.16), 0.035, LEAF)
    else:
        _bine(height, leaves, flowers, cones)
    export_glb(os.path.join(OUT, name))


def main() -> None:
    build_breeding_bench()
    build_raised_bed()
    build_stage("hop_stage_seedling.glb", 0.16, 2, False, False)
    build_stage("hop_stage_climbing_bine.glb", 1.15, 8, False, False)
    build_stage("hop_stage_flowering.glb", 1.35, 10, True, False)
    build_stage("hop_stage_mature_cones.glb", 1.45, 10, False, True)
    print("Wrote hop breeding assets to", OUT)


if __name__ == "__main__":
    main()
