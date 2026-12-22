"""Render the CHOSEN award designs into the game:  python picks.py [slug ...]   (same needs as build.py)
FEST medals -> assets/awards/<slug>.png;  CUP trophies -> assets/awards/<slug>_gold|silver|bronze.png.
To choose another design, change its letter in PICKS and run this again."""
import sys, os, subprocess
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
OUT = os.path.join(HERE, '..', '..', '..', 'assets', 'awards'); HEIGHT = 512
PICKS = {
    'brew_town_usa': 'c', 'stars_and_steins_cup': 'b', 'continental_beer_cup': 'c', 'midnight_malt_cup': 'c', 'wood_and_barrel_aged_beer': 'a',
    'big_fest': 'a', 'sweetheart_sour_fest': 'a', 'irish_fest': 'b', 'pale_fest': 'c', 'lager_fest': 'b', 'kolsch_fest': 'b', 'hazy_fest': 'c',
    'harvest_fest': 'a', 'wet_hop_fest': 'b', 'oktofest': 'b', 'pumpkin_fest': 'a', 'czech_fest': 'b', 'xmas_fest': 'a'}
CUPS = list(PICKS)[:5]
def swaps(slug, metal):
    """Which metals of the trophy turn into gold / silver / bronze."""
    dark = {'gold': 'golddark', 'silver': 'silverdark', 'bronze': 'bronzedark'}[metal]
    s = {'gold': metal, 'whitegold': metal, 'golddark': dark}
    return {**s, 'copper': metal} if slug == 'midnight_malt_cup' else s
def rosette(metal):
    """A prize rosette pinned to the plinth, so 1st, 2nd and 3rd read even when tiny."""
    from kit import plate, circ, text, star, A, Polygon
    n, cloth = {'gold': ('1', '#1f5fc4'), 'silver': ('2', '#c8202f'), 'bronze': ('3', '#f4ecd8')}[metal]; x, y, z = .98, -.86, -.1
    def put(o): o.location = (x, y, z); o.scale = (.86,) * 3; return o
    for r in (-16, 16): put(plate(A.rotate(Polygon([(-.09, 0), (.09, 0), (.1, -.44), (0, -.37), (-.1, -.44)]), r, origin=(0, 0)), -.03, -.005, cloth + '/matte', .005))
    put(plate(star(18, .3, .86), 0, .05, cloth + '/matte', .015)); put(plate(circ(.205), .05, .1, metal, .025)); put(plate(text(n, 'alfa-slab-one', .23), .1, .125, '#2a1810', .006))
if __name__ == '__main__':
    jobs = [f'{s}:{m}' for s in PICKS if not sys.argv[1:] or s in sys.argv[1:] or any(a.startswith(s + ':') for a in sys.argv[1:]) for m in (('gold', 'silver', 'bronze') if s in CUPS else ('',))]
    if 'PART' not in os.environ:
        J = int(os.environ.get('JOBS', 4)); ps = [subprocess.Popen([sys.executable, __file__, *jobs[i::J]], env={**os.environ, 'PART': '1', 'THREADS': str(max(1, os.cpu_count() // J))}) for i in range(J) if jobs[i::J]]
        sys.exit(max(p.wait() for p in ps))
    import tempfile, kit, build
    from PIL import Image
    T = build.table(); os.makedirs(OUT, exist_ok=True); tmp = tempfile.mkdtemp()
    for j in sys.argv[1:]:
        slug, metal = j.split(':'); kind, fn = T[f'{slug}_{PICKS[slug]}'][:2]; kit.reset(); kit.SWAP = swaps(slug, metal) if metal else {}
        fn(); kit.SWAP = {}
        if metal: rosette(metal)
        name = f'{slug}_{metal}' if metal else slug; kit.finish(name, kind, tmp, (640, 800), int(os.environ.get('SAMPLES', 64)), False)
        im = Image.open(f'{tmp}/{name}.png').convert('RGBA'); im = im.crop(im.getchannel('A').point(lambda a: 255 if a > 8 else 0).getbbox())
        im = im.convert('RGBa').resize((max(1, round(im.width * HEIGHT / im.height)), HEIGHT), Image.LANCZOS).convert('RGBA'); im.save(f'{OUT}/{name}.png', optimize=True); print('OK', name, im.size, flush=True)
