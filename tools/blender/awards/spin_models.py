"""3D copies of the CHOSEN awards, so the win screen can spin them:  python spin_models.py [slug ...]
-> assets/awards/3d/<slug>.glb, rosette_gold|silver|bronze.glb and backs.json.
A trophy is saved in gold; the game recolours it for silver and bronze (Award3D).
backs.json says where the engraving goes on the back (x right, y up, seen from the FRONT):
  medal   {"z": back surface, "rows": [[y, x_min, x_max], ...]}  room between the edges at each height
  trophy  {"z": back of the plinth, "y": middle, "h": height, "w": width}  a plate is put there"""
import sys, os, json, subprocess
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
OUT = os.path.join(HERE, '..', '..', '..', 'assets', 'awards', '3d')
from picks import PICKS, CUPS, swaps, rosette

def export(name):
    import bpy, kit
    kit.join_by_material(name)
    bpy.ops.export_scene.gltf(filepath=f'{OUT}/{name}.glb', export_format='GLB', export_apply=True, export_yup=True, export_image_format='JPEG')

def tris():
    """Every triangle: (material, normal, 3 points)."""
    import bpy
    for o in bpy.context.scene.objects:
        if o.type != 'MESH': continue
        me = o.data; me.calc_loop_triangles(); m = o.matrix_world
        for t in me.loop_triangles: yield me.materials[0].name, t.normal, [m @ me.vertices[i].co for i in t.vertices]

def medal_back(slug):
    """The flat metal sheet at the back: its outline, a raised rim along it, and the room inside."""
    import kit
    from shapely.geometry import Polygon, LineString
    from shapely.ops import unary_union
    from collections import defaultdict
    by = defaultdict(list)
    for mat, n, p in tris():
        if n.y > .98 and not mat.startswith(('ribbon', 'tail', 'loop', 'knot')): by[round(sum(q.y for q in p) / 3, 2)].append(Polygon([(q.x, q.z) for q in p]))
    area = {k: sum(p.area for p in v) for k, v in by.items()}; y = max(k for k in by if area[k] > .4 * max(area.values()))
    g = unary_union([p.buffer(.002) for k in by if abs(k - y) < .025 for p in by[k]]); g = max(kit.polys(g), key=lambda p: p.area)
    metal = metal_of(g); full = Polygon(g.exterior).buffer(-.02).buffer(.02); full = max(kit.polys(full), key=lambda p: p.area)
    tails = unary_union([Polygon([(q.x, q.z) for q in p]).buffer(.03) for _, n, p in tris() if min(q.y for q in p) > y + .06])     # bow tails hang over the back
    holes = [h for h in (Polygon(i).buffer(.002) for i in g.interiors) if h.area > .008]; sheet = full.difference(unary_union(holes)) if holes else full      # real holes stay open
    if metal != 'gold' or slug == 'kolsch_fest': y += .01; kit.plate(sheet.buffer(-.06), -y, -y + .03, 'gold', .008)                       # winning a FEST is gold, whatever the rim is
    if slug != 'oktofest': kit.plate(sheet.buffer(-.03).difference(sheet.buffer(-.07)), -y - .025, -y + .02, metal, .012)
    if slug == 'oktofest': return {'z': round(-y, 3), 'paths': pretzel_paths()}
    inner = sheet.buffer(-.095).intersection(g.buffer(-.03)).difference(tails); inner = max(kit.polys(inner), key=lambda p: p.area); rows = []; x0, y0, x1, y1 = inner.bounds
    for i in range(61):
        yy = y0 + (y1 - y0) * i / 60; c = inner.intersection(LineString([(-3, yy), (3, yy)])); parts = [q.bounds for q in getattr(c, 'geoms', [c]) if not q.is_empty]
        if parts: b = max(parts, key=lambda b: b[2] - b[0]); rows.append([round(yy, 3), round(b[0], 3), round(b[2], 3)])
    return {'z': round(-y, 3), 'rows': rows}

def pretzel_paths():
    """Lines of writing that follow the dough, in reading order as seen from the BACK (so x goes from + to -)."""
    import fests
    half = [(x, y) for x, y, _ in fests.smooth_line([(0, -.72, 0), (-.45, -.74, 0), (-.95, -.3, 0), (-.98, .35, 0), (-.55, .78, 0), (-.1, .5, 0), (.12, .1, 0), (.3, -.25, 0), (.52, -.62, 0)])]      # as in the design
    n = next(i for i, p in enumerate(half) if p[1] > .1); side = half[:n]; ring = [(-x, y) for x, y in side[::-1]] + side[1:]
    lobe = [(-x, y) for x, y in half[n:] if y > .38]
    r = lambda pts: [[round(x, 3), round(y, 3)] for x, y in pts]
    return {'beer': r([p for p in ring if p[1] < .12]), 'event': r(lobe), 'year': r([(-x, y) for x, y in lobe[::-1]]), 'metal': [[.23, .22], [-.23, .22]]}

def metal_of(g):
    """The metal most of the back is made of, so the rim matches."""
    import kit
    area = {}
    for mat, n, p in tris():
        if n.y > .98 and mat in kit.METALS: area[mat] = area.get(mat, 0) + (p[1] - p[0]).cross(p[2] - p[0]).length
    return max(area, key=area.get)

def trophy_back():
    """The back of the plinth, 0.42 tall."""
    lo = min(q.z for _, _, p in tris() for q in p); pts = [q for _, _, p in tris() for q in p if lo + .06 < q.z < lo + .36]
    y = max(q.y for q in pts if abs(q.x) < .5)
    return {'z': round(-y, 3), 'y': round(lo + .215, 3), 'h': .32, 'w': 1.2}

if __name__ == '__main__':
    jobs = sys.argv[1:] or [*PICKS, 'rosette_gold', 'rosette_silver', 'rosette_bronze']
    os.makedirs(OUT, exist_ok=True)
    if 'PART' not in os.environ:
        J = int(os.environ.get('JOBS', 4)); ps = [subprocess.Popen([sys.executable, __file__, *jobs[i::J]], env={**os.environ, 'PART': str(i)}) for i in range(J) if jobs[i::J]]
        bad = max(p.wait() for p in ps); path = f'{OUT}/backs.json'; d = json.load(open(path)) if os.path.exists(path) else {}
        for i in range(J):
            f = f'{OUT}/part{i}.tmp'
            if os.path.exists(f): d.update(json.load(open(f))); os.remove(f)
        open(path, 'w').write('{\n' + ',\n'.join(f'"{k}": {json.dumps(d[k])}' for k in sorted(d)) + '\n}\n'); sys.exit(bad)
    import kit, build
    T = build.table(); backs = {}
    for j in jobs:
        kit.reset()
        if j.startswith('rosette_'): rosette(j[8:])
        else:
            kit.SWAP = swaps(j, 'gold') if j in CUPS else {}; T[f'{j}_{PICKS[j]}'][1](); kit.SWAP = {}
            import bpy; bpy.context.view_layer.update()
            backs[j] = trophy_back() if j in CUPS else medal_back(j)
        export(j); print('OK', j, os.path.getsize(f'{OUT}/{j}.glb') // 1024, 'KB', {k: v for k, v in backs.get(j, {}).items() if k != 'rows'}, flush=True)
    json.dump(backs, open(f'{OUT}/part{os.environ["PART"]}.tmp', 'w'))
