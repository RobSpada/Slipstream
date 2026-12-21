"""Generates the rally stages and ovals for D.TRACKS (point lists every ~6 m, closed loops).
Rally: a closed polar base shape with random harmonics plus wiggles along it, rejected until the stage is
long and twisty enough, never pinches tighter than MIN_R and never comes back near itself.
Oval: integrated curvature (straights, eased constant-radius turns, an optional tri-oval dogleg)."""
import numpy as np, json, sys

def resample(P, step=6.0):
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(np.vstack([P, P[:1]]), axis=0), axis=1))]
    L = d[-1]; n = int(round(L / step)); s = np.linspace(0, L, n, endpoint=False)
    Q = np.vstack([P, P[:1]])
    return np.c_[np.interp(s, d, Q[:, 0]), np.interp(s, d, Q[:, 1])], L

def curv(P):
    a = np.roll(P, 2, 0); c = np.roll(P, -2, 0); b = P
    cr = (b[:, 0]-a[:, 0])*(c[:, 1]-a[:, 1]) - (b[:, 1]-a[:, 1])*(c[:, 0]-a[:, 0])
    den = np.linalg.norm(b-a, axis=1)*np.linalg.norm(c-b, axis=1)*np.linalg.norm(c-a, axis=1)
    return 2*cr/np.maximum(den, 1e-9)

def self_gap(P, skip_m=90.0, step=2.0):
    n = len(P); k = int(skip_m/step); best = 1e9
    for i in range(0, n, 2):
        d = np.linalg.norm(P - P[i], axis=1)
        idx = np.arange(n); di = np.minimum(abs(idx-i), n-abs(idx-i))
        d[di <= k] = 1e9; best = min(best, d.min())
    return best

def rally(seed, target_len, R0, harm, wig, min_r=15.0, min_gap=30.0):
    rng = np.random.default_rng(seed)
    for attempt in range(4000):
        th = np.linspace(0, 2*np.pi, 1400, endpoint=False)
        r = np.full_like(th, R0)
        for h in range(2, 2+harm):
            r += R0*rng.uniform(0.02, 0.22)/h**0.6*np.sin(h*th + rng.uniform(0, 6.3))
        P = np.c_[r*np.cos(th), r*np.sin(th)]
        P, L = resample(P, 2.0)
        # wiggles along the normal: several bands of different wavelength
        t = np.gradient(P, axis=0); t /= np.linalg.norm(t, axis=1)[:, None]; nrm = np.c_[-t[:, 1], t[:, 0]]
        s = np.arange(len(P))*2.0; off = np.zeros(len(P))
        for _ in range(wig):
            wl = rng.uniform(70, 260); amp = rng.uniform(6, 26)*(wl/160)
            ph = rng.uniform(0, 6.3); env = 0.5+0.5*np.sin(2*np.pi*s/L*rng.integers(1, 4)+rng.uniform(0, 6.3))
            off += amp*env*np.sin(2*np.pi*s/(L/round(L/wl))+ph)
        P = P + nrm*off[:, None]
        P, L = resample(P, 2.0)
        k = curv(P)
        if L < target_len*0.85 or L > target_len*1.2: continue
        if 1/np.abs(k).max() < min_r: continue
        if self_gap(P) < min_gap: continue
        twist = np.abs(k).mean()*L/(2*np.pi)
        if twist < 4.0: continue
        return P, L, 1/np.abs(k).max(), twist
    raise SystemExit("no stage")

def oval(segs, ease=60.0):
    # segs: list of (length, curvature); turns get eased in/out over `ease` metres
    ks = []
    for L, k in segs: ks += [k]*int(round(L/0.5))
    ks = np.array(ks, float)
    w = int(ease/0.5); ker = np.ones(w)/w
    ks = np.convolve(np.r_[ks[-w:], ks, ks[:w]], ker, 'same')[w:-w]
    ks *= 2*np.pi/(ks.sum()*0.5)       # exactly one full turn
    hd = np.cumsum(ks)*0.5
    P = np.cumsum(np.c_[np.cos(hd), np.sin(hd)]*0.5, axis=0)
    e = P[-1]-P[0]+np.r_[np.cos(hd[-1]), np.sin(hd[-1])]*0.5
    P -= np.outer(np.linspace(0, 1, len(P)), e)   # close it
    return resample(P, 2.0)

def out(name, P, start_top=False, start_i=None):
    P6, L = resample(P, 6.0)
    P6 -= P6[0]
    # start on a straight-ish bit: rotate the list to the point of least curvature
    k = np.abs(curv(P6)); i0 = int(np.argmin(np.convolve(np.r_[k, k[:8]], np.ones(8), 'valid')[:len(k)]))
    if start_top: i0 = int(np.argmin(P6[:, 1]))   # tri-oval: the line is on the dogleg
    if start_i is not None: i0 = start_i
    P6 = np.roll(P6, -i0, 0); P6 -= P6[0]
    # first direction along +x like the others
    a = np.arctan2(P6[1, 1]-P6[0, 1], P6[1, 0]-P6[0, 0]); c, s = np.cos(-a), np.sin(-a)
    P6 = P6 @ np.array([[c, s], [-s, c]])
    return [[round(float(x), 1), round(float(y), 1)] for x, y in P6], L

res = {}
for name, seed, L, R0, harm, wig in [("rally_forest", 11, 3000, 330, 5, 7), ("rally_snow", 23, 2600, 290, 6, 6), ("rally_canyon", 37, 3200, 360, 4, 8)]:
    P, Ln, mr, tw = rally(seed, L, R0, harm, wig)
    pts, L6 = out(name, P); res[name] = pts
    print(name, "len %.0f minR %.1f turns %.1f n %d" % (L6, mr, tw, len(pts)), file=sys.stderr)
# ovals: short track, tri-oval speedway, superspeedway
for name, segs, ease in [
    ("oval_bowl", [(150, 0), (230, 1/73), (150, 0), (230, 1/73)], 45),
    # a three-cornered "tricky triangle" (Pocono-like): long front straight, a tight, steep turn 1, the long
    # back straight, the flatter tunnel turn, a short straight and a wide, sweeping, flattest turn 3
    ("oval_speedway", [(700, 0), (262, 1/120), (580, 0), (240, 1/145), (255, 0), (464, 1/190)], 80),
    ("oval_super", [(620, 0), (820, 1/262), (620, 0), (820, 1/262)], 140)]:
    P, Ln = oval(segs, ease)
    P = P * np.array([1.0, -1.0])   # mirrored: on screen the field turns left, as on a real oval
    pts, L6 = out(name, P, False, 55 if name == "oval_speedway" else None); res[name] = pts
    print(name, "len %.0f n %d minR %.0f" % (L6, len(pts), 1/np.abs(curv(resample(P,2.0)[0])).max()), file=sys.stderr)
json.dump(res, open("/tmp/newtracks.json", "w"))
