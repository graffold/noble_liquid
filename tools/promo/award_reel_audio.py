"""Original oompah tune + dings for award_reel.gd (100 beats a minute, one prize every 8 beats).
python award_reel_audio.py out.wav      (numpy only; every sound is made here, so nobody else owns any of it)"""
import sys, wave
import numpy as np
SR = 44100; B = .6; BARS = 12; N = int(SR * (BARS * 4 * B)); rng = np.random.default_rng(7)
mix = np.zeros((N + SR * 4, 2)); wet = np.zeros_like(mix)
hz = lambda m: 440 * 2 ** ((m - 69) / 12)
def put(x, t, vol=1., pan=0., rev=.15):
    i = int(t * SR)
    if i < 0: x = x[-i:]; i = 0
    x = x[:len(mix) - i]; st = np.stack([x * np.sqrt((1 - pan) / 2), x * np.sqrt((1 + pan) / 2)], 1) * vol * 1.4; mix[i:i + len(x)] += st; wet[i:i + len(x)] += st * rev
def tt(d): return np.arange(int(d * SR)) / SR
def lp(x, f):          # smooth low-pass
    X = np.fft.rfft(x); q = np.fft.rfftfreq(len(x), 1 / SR); return np.fft.irfft(X / (1 + (q / f) ** 4), len(x))
def hp(x, f): return x - lp(x, f)
def fade(x, a=.005, r=.03):
    n, m = int(a * SR), int(r * SR); x = x.copy(); x[:n] *= np.linspace(0, 1, n); x[-m:] *= np.linspace(1, 0, m); return x
def tuba(m, d):
    t = tt(d); f = hz(m); v = sum(np.sin(2 * np.pi * f * k * t) * a for k, a in ((1, .75), (2, .8), (3, .5), (4, .28), (5, .12))); return fade(v * np.exp(-t * 2.2), .018, .06)
def squeeze(ms, d):     # accordion chord: two slightly different reeds per note
    t = tt(d); v = 0
    for m in ms:
        for c in (-6, 7): f = hz(m + c / 100); v = v + sum(np.sin(2 * np.pi * f * k * t + k) / k ** 1.25 for k in range(1, 9))
    return fade(lp(v, 3800), .02, .07) / len(ms) * .5
def pluck(m, d=.9):     # warm mandolin-like string
    t = tt(d); f = hz(m); return fade(sum(np.sin(2 * np.pi * f * k * t) / k ** 1.3 * np.exp(-t * (3 + 1.5 * k)) for k in range(1, 10)), .002)
def bell(m, d=2.2, bright=1.):
    t = tt(d); f = hz(m); return fade(sum(a * np.sin(2 * np.pi * f * r * t) * np.exp(-t * q) for r, a, q in ((1, 1, 2.2), (2, .45, 3.2), (2.76, .35 * bright, 5), (5.4, .22 * bright, 8), (8.93, .1 * bright, 13))), .001, .2)
def kick(): t = tt(.28); return fade(np.sin(2 * np.pi * (52 * t + 5.5 * (1 - np.exp(-t * 32)))) * np.exp(-t * 14), .001)
def clap():
    t = tt(.22); x = np.zeros_like(t)
    for d in (0, .011, .023): x += (t >= d) * np.exp(-np.maximum(t - d, 0) * (90 if d < .02 else 26)) * rng.normal(size=len(t))
    return fade(lp(hp(x, 900), 6500), .001)
def shake(d=.06): t = tt(d); return fade(hp(rng.normal(size=len(t)), 6000) * np.exp(-t * 60), .002, .01)
def whoosh(d=.6):
    t = tt(d); x = rng.normal(size=len(t)); u = t / d; lo, hi = lp(x, 700), hp(lp(x, 5000), 600); return fade((lo * (1 - u) + hi * u * 1.1) * np.sin(np.pi * u ** 1.7) ** 2)
def clink():            # two beer glasses
    x = bell(96, 1.1, 2.2) * .8; i = int(.018 * SR); x[i:] += bell(99.4, 1.1, 2.4)[:-i] * .7; return x
def cheer(d):
    t = tt(d); x = np.zeros_like(t)
    for _ in range(int(260 * d)):         # lots of single hand claps
        i = rng.integers(0, len(t) - 2000); n = 1400; x[i:i + n] += rng.normal(size=n) * np.exp(-np.arange(n) / 160) * rng.uniform(.3, 1)
    x = lp(hp(x, 700), 5200); return x * np.minimum(1, t / .35) * np.minimum(1, (d - t) / 1.6)

C, F, G, Am, Dm = (48, 64, 67, 72), (41, 65, 69, 72), (43, 62, 67, 71), (45, 64, 69, 72), (50, 62, 65, 69)
prog = [C, G, Am, F, C, G, F, G, C, F, G, C]
# (beat in the bar, note, length in beats)
tune = [[(0, 76, 1), (1, 79, .5), (1.5, 76, .5), (2, 72, 1), (3, 74, .5), (3.5, 76, .5)], [(0, 74, 1.5), (1.5, 71, .5), (2, 67, 1), (3, 71, .5), (3.5, 74, .5)],
        [(0, 72, 1), (1, 76, .5), (1.5, 72, .5), (2, 69, 1), (3, 71, .5), (3.5, 72, .5)], [(0, 77, 1.5), (1.5, 76, .5), (2, 72, 1), (3, 74, .5), (3.5, 77, .5)],
        [(0, 76, 1), (1, 79, .5), (1.5, 76, .5), (2, 84, 1), (3, 83, .5), (3.5, 81, .5)], [(0, 79, 1.5), (1.5, 74, .5), (2, 71, 1), (3, 74, .5), (3.5, 79, .5)],
        [(0, 81, 1), (1, 77, .5), (1.5, 81, .5), (2, 84, 1), (3, 81, .5), (3.5, 77, .5)], [(0, 79, 1), (1, 74, .5), (1.5, 79, .5), (2, 83, 1), (3, 81, .5), (3.5, 83, .5)],
        [(0, 84, 1), (1, 88, .5), (1.5, 84, .5), (2, 79, 1), (3, 81, .5), (3.5, 83, .5)], [(0, 84, 1), (1, 81, .5), (1.5, 84, .5), (2, 89, 1), (3, 88, .5), (3.5, 84, .5)],
        [(0, 86, 1), (1, 83, .5), (1.5, 86, .5), (2, 91, 1), (3, 89, .5), (3.5, 86, .5)], [(0, 84, 1), (1, 79, .5), (1.5, 84, .5), (2, 88, 2)]]
for b, ch in enumerate(prog):
    T = b * 4 * B; last = b == BARS - 1
    for k in range(4):
        t = T + k * B
        if last and k == 3: continue
        if k % 2 == 0: put(tuba(ch[0] - (12 if ch[0] > 45 else 0) + (7 if k == 2 and not last else 0), B * (.95 if not last else 1.7)), t, .34, 0, .05); put(kick(), t, .5, 0, .02)
        else: put(squeeze(ch[1:], B * .42), t, .2, -.25, .2); put(clap(), t, .11, .15, .25)
        for h in (0, .5): put(shake(), t + (h + (.06 if h else 0)) * B, .05 if h else .03, .35, .05)
    for bt, m, d in tune[b]:
        put(pluck(m, max(.5, d * B * 1.6)), T + (bt + (.06 if bt % 1 else 0)) * B, .19, .12, .3)
        if b >= 4: put(squeeze((m - 12,), d * B * .9), T + bt * B, .075, -.1, .25)
put(squeeze((60, 64, 67, 72), 2.2), (BARS * 4 - 2) * B - .0, .12, 0, .4)
# ── what you see: whoosh in, DING facing you (beat 1), shimmer when the back lands (beat 4), whoosh out ──
for i in range(5):
    T = i * 8 * B; ch = prog[i * 2]; root = {C: 84, Am: 81, F: 77, G: 79}[ch]; put(whoosh(.62), T - .02, .2, 0, .2)
    put(bell(root + 12 if root < 80 else root), T + B, .36, 0, .5); put(bell((root if root < 80 else root - 12) + 7), T + B, .18, .2, .4)
    put(whoosh(.55), T + 3 * B + .02, .11, .2, .2); ch = prog[i * 2 + 1]
    for k, m in enumerate([ch[1] + 24, ch[2] + 24, ch[3] + 24, ch[1] + 36]): put(bell(m, 1.4), T + 4 * B + k * .075, .18, -.3 + .2 * k, .5)
    put(clink(), T + 5 * B, .075, .1, .4)
put(cheer(4.2), 4 * 8 * B + B * .8, .3, 0, .3); T = 40 * B
put(whoosh(.62), T, .18, 0, .2)
for k, m in enumerate((72, 76, 79, 84, 88, 91)): put(bell(m + 12, 2), T + B + k * .06, .1, -.4 + k * .16, .5)
put(clink(), T + 4 * B, .13, 0, .5); put(cheer(4.4), T + B, .26, 0, .3); put(bell(96, 2.6), T + 6 * B, .16, 0, .6)
# a small wooden taproom
for d, g in ((.023, .5), (.031, .42), (.047, .36), (.071, .28), (.097, .2), (.139, .14), (.19, .09)):
    n = int(d * SR); w = np.roll(wet[:, ::-1], n, 0); w[:n] = 0; mix += w * g
mix = mix[:int(SR * BARS * 4 * B)]; n = int(.5 * SR); mix[-n:] *= np.linspace(1, 0, n)[:, None] ** 1.5
mix = np.tanh(mix / np.abs(mix).max() * 1.5) * .8
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((mix * 32767).astype('<i2').tobytes()); w.close(); print('OK', len(mix) / SR, 's')
