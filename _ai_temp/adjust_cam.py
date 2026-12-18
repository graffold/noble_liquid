import bpy, math

OUT_DIR = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/assets/props/kegs"

cam_obj = bpy.data.objects.get("Camera")
cam_obj.location = (1.15, -1.55, 1.35)
cam_obj.rotation_euler = (math.radians(58), 0, math.radians(35))

# tone down light energies to avoid blown highlights
for ob in bpy.data.objects:
    if ob.type == 'LIGHT':
        ob.data.energy *= 0.62

bpy.context.scene.render.filepath = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/_ai_temp/kegs_render_v3.png"
bpy.ops.render.render(write_still=True)
bpy.ops.wm.save_as_mainfile(filepath=OUT_DIR + "/liquidbliss_kegs.blend")
print("ADJUST CAM COMPLETE")
