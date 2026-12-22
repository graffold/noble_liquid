"""Build award models:  python build.py <outdir> [name ...]   (needs: pip install bpy shapely scipy scikit-image fonttools pillow)
No names = build everything. Set SAMPLES / SIZE=640x800 to change the pictures."""
import sys, os, time, traceback
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit
def table():
    import fests; T = {k: ('fest', *v) for k, v in fests.D.items()}
    try: import cups; T.update({k: ('cup', *v) for k, v in cups.D.items()})
    except ModuleNotFoundError as e:
        if e.name != 'cups': raise
    return T
if __name__ == '__main__':
    T = table(); out = os.path.abspath(sys.argv[1]); names = sys.argv[2:] or list(T); size = tuple(map(int, os.environ.get('SIZE', '640x800').split('x')))
    J = int(os.environ.get('JOBS', 1))
    if J > 1:                                                 # share the work between J copies of this script
        import subprocess
        env = {**os.environ, 'JOBS': '1', 'THREADS': str(max(1, os.cpu_count() // J))}
        ps = [subprocess.Popen([sys.executable, __file__, out, *names[i::J]], env=env) for i in range(J) if names[i::J]]
        sys.exit(max(p.wait() for p in ps))
    for n in names:
        t = time.time(); kind, fn, title, _ = T[n]; kit.reset()
        try: fn(); f = kit.finish(n, kind, f'{out}/{kind}s', size, int(os.environ.get('SAMPLES', 48)), 'NOGLB' not in os.environ); print(f'OK {n} faces={f} {time.time() - t:.0f}s', flush=True)
        except Exception: print('FAIL', n); traceback.print_exc(limit=-3)
