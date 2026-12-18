import bpy, math

# World background — soft light gray so the chrome has something to reflect
world = bpy.data.worlds[0] if bpy.data.worlds else bpy.data.worlds.new("World")
bpy.context.scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.55, 0.57, 0.6, 1.0)
bg.inputs["Strength"].default_value = 1.1

# Key light (existing Area) — brighten a touch
key = bpy.data.objects.get("Area")
if key:
    key.data.energy = 500
    key.data.size = 2.0

# Fill light — opposite side, softer
bpy.ops.object.light_add(type='AREA', location=(-1.4, -1.0, 1.6))
fill = bpy.context.active_object
fill.data.energy = 250
fill.data.size = 2.0
fill.rotation_euler = (math.radians(60), 0, math.radians(-40))

# Rim/back light for a bright edge on the chrome
bpy.ops.object.light_add(type='AREA', location=(0.3, 1.6, 1.3))
rim = bpy.context.active_object
rim.data.energy = 350
rim.data.size = 1.5
rim.rotation_euler = (math.radians(-70), 0, 0)

bpy.context.scene.render.resolution_x = 1400
bpy.context.scene.render.resolution_y = 1000
bpy.context.scene.render.filepath = "C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/_ai_temp/kegs_render.png"
bpy.ops.render.render(write_still=True)

bpy.ops.wm.save_as_mainfile(filepath="C:/Users/lsosb/Desktop/viben liquid bliss/LiquidBliss_Godot/LiquidBliss/assets/props/kegs/liquidbliss_kegs.blend")
print("LIGHTING FIX + RENDER COMPLETE")
