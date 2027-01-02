# build_cellar_gear.py - brewery floor gear (CellarGear) and the steel floor drains.
#
#   python tools/blender/build_cellar_gear.py [name ...]        (needs: pip install bpy pillow)
#
# Same view + scale as the tanks: 109.4 px per metre across and into the room, 70 px per
# metre up, so a picture drawn at half size fits the floor. The picture's centre is the
# spot on the floor. Writes assets/brewery/cellar_gear/<name>.png, and with "drains" the
# 16 floor-square pieces assets/brewery/floor/drain/drain_<mask>.png (mask: which
# neighbours the drain joins, 1 = east, 2 = west, 4 = south, 8 = north).
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent.parent
GEAR = ROOT / "assets/brewery/cellar_gear"
DRAIN = ROOT / "assets/brewery/floor/drain"
PXM,UPM=109.4,70.0; ELEV=math.atan2(PXM,UPM); STR=1/math.sin(ELEV); SS=1.6
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
M={}
def mat(n,col,metal=0.,rough=.5):
    m=bpy.data.materials.get(n)
    if m: return m
    m=bpy.data.materials.new(n); m.use_nodes=True; b=m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value=(*[c**2.2 for c in col],1); b.inputs["Metallic"].default_value=metal; b.inputs["Roughness"].default_value=rough
    return m
steel=lambda: mat("steel",(.84,.86,.88),1,.28)
dsteel=lambda: mat("dsteel",(.42,.45,.48),1,.4)
black=lambda: mat("black",(.09,.09,.10),0,.5)
rubber=lambda: mat("rubber",(.16,.17,.18),0,.6)
wine=lambda: mat("wine",(.62,.13,.14),0,.42)
white=lambda: mat("white",(.90,.91,.91),0,.45)
yellow=lambda: mat("yellow",(.95,.74,.12),0,.4)
blue=lambda: mat("blue",(.16,.42,.70),0,.4)
green=lambda: mat("green",(.22,.42,.28),0,.45)
copper=lambda: mat("copper",(.85,.50,.32),1,.3)
def fin(o,m,bev=0.):
    o.data.materials.clear(); o.data.materials.append(m)
    if bev:
        b=o.modifiers.new("b","BEVEL"); b.width=bev; b.segments=3
    for p in o.data.polygons: p.use_smooth=True
    if bev==0 and o.type=="MESH":
        e=o.modifiers.new("e","EDGE_SPLIT"); e.split_angle=.7
    return o
def box(c,s,m,bev=.01,rot=(0,0,0)):
    bpy.ops.mesh.primitive_cube_add(size=1,location=c,rotation=rot); o=bpy.context.object; o.scale=s
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True); o=fin(o,m,bev)
    for p in o.data.polygons: p.use_smooth=False
    return o
def cyl(a,b,r,m,r2=None,bev=0.):
    a,b=Vector(a),Vector(b); d=b-a
    bpy.ops.mesh.primitive_cone_add(vertices=48,radius1=r,radius2=r if r2 is None else r2,depth=d.length,location=(a+b)/2,rotation=d.to_track_quat("Z","Y").to_euler())
    return fin(bpy.context.object,m,bev)
def sph(c,r,m,s=(1,1,1)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=40,ring_count=20,radius=r,location=c); o=bpy.context.object; o.scale=s; return fin(o,m)
def tor(c,R,r,m,rot=(0,0,0)):
    bpy.ops.mesh.primitive_torus_add(major_radius=R,minor_radius=r,major_segments=56,minor_segments=14,location=c,rotation=rot); return fin(bpy.context.object,m)
def tube(pts,r,m,cyclic=False):
    cu=bpy.data.curves.new("t","CURVE"); cu.dimensions="3D"; cu.bevel_depth=r; cu.bevel_resolution=6; cu.resolution_u=20; cu.use_fill_caps=True
    sp=cu.splines.new("BEZIER"); sp.bezier_points.add(len(pts)-1)
    for p,q in zip(sp.bezier_points,pts): p.co=q; p.handle_left_type=p.handle_right_type="AUTO"
    o=bpy.data.objects.new("t",cu); bpy.context.collection.objects.link(o); cu.materials.append(m); return o
def ferrule(p,d,r=.045):
    p,d=Vector(p),Vector(d).normalized(); cyl(p-d*.10,p+d*.05,r,steel()); cyl(p+d*.03,p+d*.06,r*1.5,steel())
def coil(c,R,n,r,m,seed=1,tail=None):
    rnd=random.Random(seed); pts=[]; N=14
    for i in range(int(n*N)+1):
        a=i/N*2*math.pi; t=i/(n*N); rr=R*(1-.28*((i//N)%3)/2)+rnd.uniform(-.018,.018)
        pts.append((c[0]+math.cos(a)*rr,c[1]+math.sin(a)*rr,c[2]+r+(i/N)*r*1.05))
    if tail: pts=[tuple(x) for x in tail]+pts
    tube(pts,r,m); return pts
def keg(x,y,z=0,h=.59,r=.20,band=None):
    s=steel(); cyl((x,y,z+.04),(x,y,z+h-.04),r,s,bev=.03)
    for zz in (.2,.39): tor((x,y,z+zz*h/.59),r,.014,s)
    tor((x,y,z+.03),r*.86,.022,dsteel())
    bpy.ops.mesh.primitive_cylinder_add(vertices=48,radius=r*.92,depth=.10,end_fill_type="NOTHING",location=(x,y,z+h)); o=bpy.context.object; fin(o,s); so=o.modifiers.new("s","SOLIDIFY"); so.thickness=.014
    cyl((x,y,z+h-.05),(x,y,z+h+.02),.04,dsteel())
    if band: cyl((x,y,z+h*.44),(x,y,z+h*.56),r+.004,band)
def pallet(z=0):
    w=mat("wood",(.68,.50,.32),0,.7)
    for i in range(6): box((0,-.5+i*.2,z+.125),(1.2,.15,.022),w,.004)
    for x in(-.52,0,.52): box((x,0,z+.06),(.09,1.1,.10),w,.004)
# ── props: return (w_m, h_m) picture size; origin = on the floor, picture centre
CELL = 200 / PXM          # one 100 px floor square, metres
def drain(mask):
    s, d, e = steel(), dsteel(), CELL / 2 + .1
    h, r = .14, .15
    box((0, 0, -.02), (.28, .28, .01), black(), 0)
    for i in range(7): box((-.12 + i * .04, 0, -.004), (.018, .28, .012), d, .002)
    for y in (-.05, .05): box((0, y, -.006), (.28, .012, .010), d, 0)
    for bit, dx, dy in ((1, 1, 0), (2, -1, 0), (4, 0, -1), (8, 0, 1)):
        def put(along, across, z, la, lc, lz, m, bv):
            box((dx * along - dy * across, dy * along + dx * across, z), (la, lc, lz) if dx else (lc, la, lz), m, bv)
        if not mask & bit:
            put(r, 0, .004, .022, .322, .012, s, .002)
            continue
        mid, ln = (h + e) / 2, e - h
        put(mid, 0, -.02, ln, .28, .01, black(), 0)
        for c in (-r, r): put(mid, c, .004, ln, .022, .012, s, .002)
        for i in range(int(ln / .04)): put(h + .02 + i * .04, 0, -.004, .018, .28, .012, d, .002)
        for c in (-.05, .05): put(mid, c, -.006, ln, .012, .010, d, 0)
    return CELL, CELL
def coil_wine():
    p=coil((0,0,0),.42,4.3,.032,wine(),3,[(-1.0,-.42,.034),(-.75,-.30,.034),(-.52,-.22,.034)]); ferrule((-1.02,-.43,.045),(-1,-.4,0)); ferrule(p[-1],Vector(p[-1])-Vector(p[-2]))
    return 2.6,1.7
def coil_blue():
    p=coil((0,0,0),.34,3.4,.026,blue(),5,[(.95,-.40,.028),(.7,-.42,.028),(.5,-.2,.028),(.38,-.05,.028)]); ferrule((.97,-.4,.04),(1,.1,0),.036)
    return 2.4,1.5
def hose_run():
    pts=[(-2.6,.15,.04),(-1.9,.22,.034),(-1.1,-.20,.034),(-.2,-.12,.034),(.6,.24,.034),(1.5,.02,.034),(2.1,-.25,.034),(2.6,-.1,.04)]
    tube(pts,.034,wine()); ferrule(pts[0],(-1,-.1,0)); ferrule(pts[-1],(1,.3,0)); return 6.0,1.2
def pump():
    s=steel(); d=dsteel()
    box((0,0,.17),(.78,.40,.03),s,.01)
    for x in(-.30,.30):
        for y in(-.21,.21): cyl((x,y-.022,.085),(x,y+.022,.085),.085,rubber(),bev=.012); cyl((x,y-.026,.085),(x,y+.026,.085),.035,s)
    cyl((-.02,0,.36),(.34,0,.36),.125,blue(),bev=.02)
    for i in range(7): tor((.03+i*.045,0,.36),.127,.007,mat("bluedk",(.10,.30,.54),0,.45),(0,math.pi/2,0))
    box((.15,0,.51),(.15,.11,.07),d,.01); cyl((-.14,0,.36),(-.02,0,.36),.07,s); cyl((-.26,0,.36),(-.14,0,.36),.15,s,bev=.02)
    cyl((-.40,0,.36),(-.26,0,.36),.042,s); cyl((-.42,0,.36),(-.40,0,.36),.065,s); cyl((-.20,0,.48),(-.20,0,.66),.036,s); cyl((-.20,0,.65),(-.20,0,.675),.058,s)
    tube([(.36,-.17,.18),(.52,-.17,.55),(.56,-.17,.86),(.56,0,.90),(.56,.17,.86),(.52,.17,.55),(.36,.17,.18)],.017,s)
    box((.44,0,.70),(.05,.22,.28),s,.012); box((.41,-.04,.76),(.012,.09,.05),mat("lcd",(.45,.85,.70),0,.3),.003); sph((.41,.06,.76),.018,mat("red",(.85,.12,.10),0,.3)); sph((.41,.06,.68),.018,green())
    tube([(-.44,0,.36),(-.62,-.02,.34),(-.80,-.14,.12),(-.98,-.34,.036),(-1.25,-.42,.034),(-1.5,-.30,.034)],.034,wine()); ferrule((-1.52,-.29,.045),(-1,.5,0))
    return 3.4,2.2
def kegs():
    for i in range(3): keg(-.44+i*.44,.22,band=[wine(),blue(),wine()][i])
    for i in range(2): keg(-.22+i*.44,-.20,band=[green(),yellow()][i])
    return 2.4,2.1
def keg_pallet():
    pallet()
    for lv in range(2):
        for i in range(3):
            for j in range(2): keg(-.41+i*.41,.24-j*.45,.137+lv*.63,band=green() if lv else wine())
    return 3.0,3.4
def ladder():
    s=steel(); a=.30
    for x in(-.30,.30):
        cyl((x,-.62,0),(x,.10,1.20),.020,s); cyl((x,.62,0),(x,.10,1.20),.020,s); cyl((x,.62,0),(x,.62,2.05),.018,s); cyl((x,.10,1.2),(x,.10,2.05),.018,s); cyl((x,.10,2.05),(x,.62,2.05),.018,s); cyl((x,.10,1.65),(x,.62,1.65),.014,s); cyl((x,-.45,.75),(x,.10,2.05),.016,s)
        cyl((x,.62,1.2),(x,.10,1.2),.018,s)
    for i in range(4): t=(i+1)/5; box((0,-.62+.72*t,1.2*t),(.60,.19,.025),dsteel(),.004)
    box((0,.36,1.21),(.62,.56,.03),dsteel(),.004); cyl((-.3,.62,2.05),(.3,.62,2.05),.018,s); cyl((-.3,.62,1.65),(.3,.62,1.65),.014,s)
    return 3.2,3.7
def bucket():
    o=cyl((0,0,0),(0,0,.30),.13,steel(),.165); tor((0,0,.30),.165,.009,steel())
    for i,(x,y,r) in enumerate([(0,0,.10),(.07,.04,.07),(-.07,.05,.075),(.02,-.07,.07),(-.06,-.05,.06),(.09,-.04,.05)]): sph((x,y,.29),r,white())
    tube([(-.165,0,.30),(-.14,-.12,.20),(0,-.185,.15),(.14,-.12,.20),(.165,0,.30)],.006,dsteel())
    box((.42,-.10,.03),(.26,.075,.035),mat("wood",(.68,.50,.32),0,.7),.012,(0,0,.5)); box((.42,-.10,.0),(.24,.065,.04),white(),.004,(0,0,.5))
    return 1.4,1.1
def boots():
    m=green()
    for x,r in((-.10,.10),(.12,-.16)):
        cyl((x,.05,.05),(x,.05,.36),.062,m,.072); tor((x,.05,.36),.072,.010,mat("greendk",(.14,.28,.19),0,.5)); cyl((x,.05,.345),(x,.05,.362),.064,black())
        sph((x-.02*r*5,-.07,.05),.075,m,(.85,1.5,.75)); box((x-.01*r*5,-.02,.012),(.12,.30,.026),mat("sole",(.80,.70,.45),0,.6),.012)
    return .9,1.0
def station():        # hose post with a coil + spray gun
    s=steel(); cyl((0,0,0),(0,0,.02),.20,s); cyl((0,0,0),(0,0,1.35),.032,s,bev=.004); sph((0,0,1.36),.036,s)
    cyl((0,0,1.05),(0,-.20,1.05),.10,s,bev=.01); cyl((0,-.20,1.05),(0,-.215,1.05),.16,s)
    for i in range(5): tor((0,-.05-.032*(i%4),.88-(i%2)*.03),.27+.012*(i%3),.021,wine(),(math.pi/2,0,0))
    tube([(.26,-.10,.80),(.34,-.12,.45),(.42,-.14,.12),(.60,-.22,.024),(.85,-.20,.024)],.021,wine()); cyl((.85,-.20,.03),(1.02,-.18,.035),.020,black(),.032)
    cyl((-.0,0,.42),(-.16,0,.42),.018,copper()); box((-.17,0,.42),(.03,.03,.12),mat("red",(.85,.12,.10),0,.3),.006)
    return 2.5,2.2
def co2():
    for x,c in((-.15,green()),(.15,green())):
        cyl((x,0,.06),(x,0,1.16),.115,c,bev=.02); sph((x,0,1.15),.115,c,(1,1,.75)); cyl((x,0,1.2),(x,0,1.33),.026,copper()); cyl((x-.05,0,1.31),(x+.05,0,1.31),.016,dsteel()); cyl((x,0,.86),(x,0,.98),.117,white())
    box((0,0,.03),(.62,.32,.04),dsteel(),.01); tube([(-.31,.12,.05),(-.31,.16,1.0),(0,.18,1.08),(.31,.16,1.0),(.31,.12,.05)],.016,dsteel()); cyl((-.3,-.125,.7),(.3,-.125,.7),.010,dsteel())
    sph((.15,-.05,1.36),.05,white(),(1,.5,1)); return 2.4,2.2
def sign():
    y=yellow()
    for d in(1,-1): box((0,-.10*d,.31),(.30,.016,.64),y,.012,(d*-.31,0,0))
    box((0,-.112,.33),(.045,.012,.24),black(),.006,(-.31,0,0)); box((0,-.175,.14),(.045,.012,.045),black(),.006,(-.31,0,0)); return 1.1,1.2
def glycol():         # 4 m tile: supply + return, insulated, with valved drops
    s=dsteel(); w=mat("insul",(.66,.70,.73),0,.6)
    for y,z in((0,.0),(.0,.20)): cyl((-2.4,y,z),(2.4,y,z),.065,w)
    for i in range(-3,4):
        for z in(0,.20): cyl((i*.8-.012,0,z),(i*.8+.012,0,z),.069,s)
    return 4.0,.9
def trolley():        # stainless parts cart: clamps, gaskets, elbows, sample glass
    s=steel()
    for z in(.28,.82): box((0,0,z),(.80,.46,.02),s,.006); [cyl((-.40,yy,z+.05),(.40,yy,z+.05),.009,s) for yy in(-.23,.23)]
    for x in(-.38,.38):
        for y in(-.21,.21): cyl((x,y,.08),(x,y,.90),.014,s); sph((x,y,.05),.05,rubber(),(.5,1,1))
    for x,y in((-.28,.08),(-.16,-.06),(-.28,-.10)): tor((x,y,.845),.045,.012,s)
    tube([(.0,.10,.86),(.10,.10,.86),(.13,.02,.86),(.13,-.12,.86)],.028,s); box((.29,.0,.88),(.14,.26,.10),blue(),.012)
    cyl((-.02,-.10,.83),(-.02,-.10,.95),.030,mat("beer",(.93,.62,.14),0,.15),.036); cyl((-.02,-.10,.95),(-.02,-.10,.975),.036,white())
    box((-.15,0,.38),(.34,.30,.18),mat("crate",(.80,.32,.14),0,.5),.012); return 2.7,2.4
def control_panel():  # cabinet on a stand: a screen, two lamps, buttons, conduit to the floor
    s=steel(); d=dsteel()
    for x in(-.24,.24): cyl((x,0,0),(x,0,.62),.026,d); box((x,0,.012),(.13,.30,.024),d,.006)
    box((0,0,.98),(.66,.24,.78),mat("panelgrey",(.80,.83,.85),.0,.4),.022)
    box((0,-.126,.98),(.60,.012,.72),mat("doorgrey",(.88,.90,.91),0,.35),.012)
    box((-.02,-.136,1.10),(.44,.014,.30),black(),.010); box((-.02,-.145,1.10),(.39,.006,.25),mat("screen",(.16,.42,.46),0,.2),.004)
    for i,(w,c) in enumerate(((.26,(.55,.92,.72)),(.18,(.98,.80,.35)),(.22,(.55,.92,.72)))): box((-.19+w/2,-.150,1.17-i*.065),(w,.004,.022),mat(f"line{i}",c,0,.3),.002)
    for x,c in((-.20,(.20,.75,.30)),(-.08,(.90,.20,.16)),(.04,(.95,.74,.12))): cyl((x,-.13,.78),(x,-.165,.78),.032,mat(f"btn{x}",c,0,.3),bev=.006); tor((x,-.134,.78),.036,.007,s,(math.pi/2,0,0))
    cyl((.18,-.13,.78),(.18,-.15,.78),.040,black()); box((.18,-.158,.78),(.016,.018,.07),s,.004)
    cyl((-.20,0,1.37),(-.20,0,1.45),.036,mat("lampg",(.25,.85,.35),0,.2),bev=.01); cyl((-.20,0,1.36),(-.20,0,1.385),.042,d)
    tube([(.33,.02,.80),(.42,.02,.74),(.43,.02,.40),(.43,.02,.02)],.020,d); return 1.5,2.3
def render(n, out, make):
    reset(); w,h=make(); sc=bpy.context.scene
    if n not in ("glycol", "bottle") and not n.startswith(("drain", "spirit_")):
        bpy.ops.mesh.primitive_plane_add(size=30); bpy.context.object.is_shadow_catcher=True
    wd=bpy.data.worlds.new("w"); sc.world=wd; wd.use_nodes=True; bg=wd.node_tree.nodes.get("Background"); bg.inputs[0].default_value=(.62,.68,.76,1); bg.inputs[1].default_value=.75
    for e,c,rot,ang in((3.1,(1,.94,.84),(math.radians(38),0,math.radians(-38)),.12),(.9,(.75,.85,1),(math.radians(50),0,math.radians(60)),.6)):
        l=bpy.data.lights.new("s","SUN"); l.energy=e; l.color=c; l.angle=ang; o=bpy.data.objects.new("s",l); o.rotation_euler=rot; bpy.context.collection.objects.link(o)
        if ang>.3: l.use_shadow=False
    cam=bpy.data.cameras.new("c"); cam.type="ORTHO"; o=bpy.data.objects.new("c",cam); bpy.context.collection.objects.link(o); sc.camera=o
    d=Vector((0,-math.cos(ELEV),math.sin(ELEV))); o.location=d*20; o.rotation_euler=(math.pi/2-ELEV,0,0)
    px=round(w*PXM*SS); py=round(h*PXM*SS); ry=round(py/STR)
    cam.ortho_scale=max(w,h/STR); cam.sensor_fit="HORIZONTAL" if w>=h/STR else "VERTICAL"
    r=sc.render; r.engine="CYCLES"; sc.cycles.device="CPU"; sc.cycles.samples=72; sc.cycles.use_denoising=False; r.threads_mode="FIXED"; r.threads=1
    r.film_transparent=True; r.resolution_x=px; r.resolution_y=ry; r.resolution_percentage=100; sc.view_settings.view_transform="Standard"; r.image_settings.file_format="PNG"; r.image_settings.color_mode="RGBA"
    r.filepath=str(out / f"{n}.png"); bpy.ops.render.render(write_still=True)
    im=Image.open(r.filepath).convert("RGBa").resize((round(w*PXM),round(h*PXM)),Image.LANCZOS).convert("RGBA"); im.save(r.filepath); print("DONE",n,im.size,flush=True)

GEAR_NAMES = ["coil_wine", "coil_blue", "hose_run", "pump", "kegs", "keg_pallet", "ladder", "bucket", "boots",
              "station", "co2", "sign", "glycol", "trolley", "control_panel"]
if __name__ == "__main__":
    for name in sys.argv[1:] or GEAR_NAMES + ["drains"]:
        if name == "drains":
            for k in range(16): render(f"drain_{k:02d}", DRAIN, lambda: drain(k))
        else:
            render(name, GEAR, globals()[name])
