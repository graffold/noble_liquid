import bpy

OUT_DIR = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/assets/props/kegs"

cam = bpy.data.objects.get("Camera")
if cam:
    bpy.context.scene.camera = cam

bpy.context.scene.render.resolution_x = 1400
bpy.context.scene.render.resolution_y = 1000
bpy.context.scene.render.filepath = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/_ai_temp/kegs_render_v2.png"
bpy.ops.render.render(write_still=True)

sixtel = bpy.data.objects.get("Keg_1_6bbl_Sixtel")
half = bpy.data.objects.get("Keg_1_2bbl_Half")
bpy.ops.object.select_all(action='DESELECT')
for o in (sixtel, half):
    if o is None:
        continue
    o.select_set(True)
    for c in o.children:
        c.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT_DIR + "/liquidbliss_kegs.glb",
                           export_format='GLB', use_selection=True)

bpy.ops.wm.save_as_mainfile(filepath=OUT_DIR + "/liquidbliss_kegs.blend")
print("FINISH V2 COMPLETE")
