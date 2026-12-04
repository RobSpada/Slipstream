"""Original music for Slipstream: synthesised, seamlessly looping menu and race tracks (no samples, no licences).
Usage: python3 music.py OUTDIR"""
import sys, numpy as np, subprocess, os

SR = 44100
rng = np.random.default_rng(11)

def midi(n): return 440.0 * 2 ** ((n - 69) / 12)

def lp(x, cut):
    """one-pole low-pass, cut in Hz (array or scalar), applied twice for 12 dB/oct"""
    cut = np.broadcast_to(np.asarray(cut, dtype=float), x.shape)
    a = 1 - np.exp(-2 * np.pi * cut / SR)
    for _ in range(2):
        y = np.empty_like(x); s = 0.0
        for i in range(len(x)):
            s += a[i] * (x[i] - s); y[i] = s
        x = y
    return x

def lp_fast(x, cut):
    from scipy.signal import butter, lfilter
    b, a = butter(2, min(cut / (SR / 2), 0.99)); return lfilter(b, a, x)

def hp_fast(x, cut):
    from scipy.signal import butter, lfilter
    b, a = butter(2, cut / (SR / 2), 'high'); return lfilter(b, a, x)

def bp_fast(x, lo, hi):
    from scipy.signal import butter, lfilter
    b, a = butter(2, [lo / (SR / 2), hi / (SR / 2)], 'band'); return lfilter(b, a, x)

def env_adsr(n, a, d, s, r, hold):
    t = np.arange(n) / SR
    e = np.where(t < a, t / max(a, 1e-4), 1.0)
    e = np.where((t >= a) & (t < a + d), 1 - (1 - s) * (t - a) / max(d, 1e-4), e)
    e = np.where((t >= a + d) & (t < hold), s, e)
    e = np.where(t >= hold, s * np.exp(-(t - hold) / max(r, 1e-4)), e)
    return e

def saw(f, n, ph=0.0):
    t = np.arange(n) / SR
    return 2 * ((f * t + ph) % 1.0) - 1

def sq(f, n, pw=0.5):
    t = np.arange(n) / SR
    return np.where((f * t) % 1.0 < pw, 1.0, -1.0)

def place(buf, x, at):
    at = int(at); end = min(len(buf), at + len(x))
    if at < len(buf): buf[at:end] += x[:end - at]

# ---------------- instruments ----------------
def kick(n=int(0.45 * SR)):
    t = np.arange(n) / SR
    f = 48 + 110 * np.exp(-t * 32)
    ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph) * np.exp(-t * 7.5) * 1.0 + 0.25 * np.sin(ph * 2) * np.exp(-t * 30)

def snare(n=int(0.3 * SR)):
    t = np.arange(n) / SR
    nz = bp_fast(rng.standard_normal(n), 1200, 7000) * np.exp(-t * 16)
    tone = np.sin(2 * np.pi * 190 * t) * np.exp(-t * 28)
    return 0.55 * nz + 0.45 * tone

def clap(n=int(0.25 * SR)):
    t = np.arange(n) / SR
    nz = bp_fast(rng.standard_normal(n), 900, 4000)
    e = sum(np.exp(-np.clip(t - d, 0, None) * 60) * (t >= d) for d in (0, 0.011, 0.022)) + np.exp(-t * 14) * 0.6
    return nz * e * 0.5

def hat(n=int(0.08 * SR), open_=False):
    if open_: n = int(0.28 * SR)
    t = np.arange(n) / SR
    return hp_fast(rng.standard_normal(n), 7000) * np.exp(-t * (14 if open_ else 55)) * 0.35

def bass_note(f, dur, cut=600, bright=1.0):
    n = int(dur * SR)
    x = 0.6 * saw(f, n) + 0.4 * sq(f * 0.5, n)
    e = env_adsr(n, 0.004, 0.12, 0.6, 0.05, dur * 0.85)
    fe = cut * (0.6 + 1.6 * bright * np.exp(-np.arange(n) / SR * 9))
    return lp(x, fe) * e

def pad_chord(fs, dur):
    n = int(dur * SR); x = np.zeros(n)
    for f in fs:
        for det in (-0.12, 0.0, 0.11):
            x += saw(f * 2 ** (det / 12), n, rng.random())
    x = lp_fast(x, 1500) / (len(fs) * 3)
    return x * env_adsr(n, 0.35, 0.4, 0.8, 0.6, dur * 0.9)

def pluck(f, dur, pw=0.3, cut=2600):
    n = int(dur * SR)
    x = 0.6 * sq(f, n, pw) + 0.4 * saw(f * 1.003, n)
    e = env_adsr(n, 0.003, 0.18, 0.15, 0.12, dur * 0.5)
    return lp_fast(x, cut) * e

def lead(f, dur):
    n = int(dur * SR); t = np.arange(n) / SR
    vib = 1 + 0.004 * np.sin(2 * np.pi * 5.5 * t) * np.clip(t / 0.25, 0, 1)
    ph = np.cumsum(f * vib) / SR
    x = 0.5 * (2 * (ph % 1) - 1) + 0.5 * np.where(ph % 1 < 0.5, 1, -1)
    return lp_fast(x, 3200) * env_adsr(n, 0.02, 0.2, 0.7, 0.15, dur * 0.85)

def delay(x, sec, fb, mix):
    d = int(sec * SR); y = x.copy()
    for k in range(1, 6):
        g = mix * fb ** (k - 1)
        if g < 0.01: break
        y[d * k:] += x[:-d * k] * g
    return y

def reverb(x, mix=0.18):
    y = np.zeros_like(x)
    for dsec, g in [(0.029, 0.5), (0.037, 0.45), (0.041, 0.42), (0.053, 0.38), (0.067, 0.33), (0.079, 0.3)]:
        d = int(dsec * SR); z = np.zeros_like(x)
        for k in range(1, 9):
            if d * k >= len(x): break
            z[d * k:] += x[:-d * k] * g ** k
        y += z
    return x + lp_fast(y, 5000) * mix / 3

def render(bpm, bars, chords, style):
    beat = 60.0 / bpm; bar = 4 * beat
    L = int(bars * bar * SR); tail = int(4 * SR)
    drums = np.zeros(L + tail); bass = np.zeros(L + tail); pads = np.zeros(L + tail); arp = np.zeros(L + tail); ld = np.zeros(L + tail)
    duck = np.ones(L + tail)
    K, Sn, Cl, H, HO = kick(), snare(), clap(), hat(), hat(open_=True)
    for b in range(bars):
        root, tri = chords[b % len(chords)]
        t0 = b * bar
        intro = style == "race" and b < 2
        # drums
        for q in range(4):
            if style == "race" or q in (0, 2):
                if not (style == "menu" and b % 8 == 7 and q == 2):
                    place(drums, K * (0.9 if style == "menu" else 1.0), (t0 + q * beat) * SR)
                    dk = int((t0 + q * beat) * SR); n = int(beat * 0.6 * SR)
                    duck[dk:dk + n] = np.minimum(duck[dk:dk + n], 0.45 + 0.55 * (np.arange(n) / n) ** 0.7)
            if q in (1, 3) and not intro:
                place(drums, Sn * 0.8 if style == "race" else Cl * 0.7, (t0 + q * beat) * SR)
                if style == "race": place(drums, Cl * 0.6, (t0 + q * beat) * SR)
        for e8 in range(8):
            if style == "race" or e8 % 2 == 1:
                place(drums, (HO if (e8 % 2 == 1 and style == "race") else H) * (0.8 if e8 % 2 else 0.5), (t0 + e8 * beat / 2) * SR)
        if style == "race" and b % 4 == 3:
            for s16 in (12, 13, 14, 15):
                place(drums, Sn * 0.35 * (s16 - 11) / 4, (t0 + s16 * beat / 4) * SR)
        # bass
        bf = midi(root - 24)
        if style == "race":
            for e8 in range(8):
                f = bf * (2 if e8 % 2 == 1 else 1)
                place(bass, bass_note(f, beat / 2 * 0.95, 520, 1.2) * 0.85, (t0 + e8 * beat / 2) * SR)
        else:
            for q, dur in ((0, 1.5), (1.5, 1.0), (2.5, 1.5)):
                place(bass, bass_note(bf, dur * beat * 0.95, 380, 0.7), (t0 + q * beat) * SR)
        # pads
        fs = [midi(root + iv) for iv in tri]
        place(pads, pad_chord(fs, bar * 1.02) * (0.5 if style == "race" else 0.75), t0 * SR)
        # arpeggio
        notes = [root + iv + 12 for iv in tri] + [root + tri[1] + 24]
        step = beat / (4 if style == "race" else 2)
        for k in range(int(bar / step)):
            n = notes[[0, 1, 2, 3, 2, 1][k % 6] if style == "menu" else [0, 2, 1, 3, 2, 1, 3, 2][k % 8]]
            place(arp, pluck(midi(n), step * 0.95, 0.3, 2400 if style == "menu" else 3000) * (0.22 if style == "race" else 0.25), (t0 + k * step) * SR)
    # a hook for the race track: a simple lead phrase over bars 9-16
    if style == "race":
        phrase = [(0, 2, 7), (2, 1, 10), (3, 1, 12), (4, 3, 14), (7, 1, 12), (8, 2, 10), (10, 2, 7), (12, 4, 5)]
        for rep in (8, 12):
            r0 = chords[rep % len(chords)][0]
            for st, ln, iv in phrase:
                place(ld, lead(midi(52 + iv + 12), ln * beat / 2 * 0.95) * 0.2, (rep * bar + st * beat / 2) * SR)
    # phone speakers barely reproduce < 120 Hz: keep the low end lean, carry the music in the mids
    drums = drums + 0.35 * bp_fast(drums, 1500, 6000)                       # snappier top on the drums
    mix = drums * (0.55 if style == "race" else 0.42) + hp_fast(bass, 70) * duck * 0.5 + pads * duck * 1.25 \
        + delay(arp, beat * 0.75, 0.4, 0.35) * duck * 1.6 + delay(ld, beat * 0.75, 0.35, 0.3) * 1.5
    mix = reverb(mix, 0.22 if style == "menu" else 0.15)
    # seamless loop: fold the tail back onto the start
    out = mix[:L].copy(); out[:tail] += mix[L:L + tail]
    # filter as a loop (three copies, keep the middle) so the wrap point stays seamless
    out = hp_fast(np.concatenate([out, out, out]), 45)[L:2 * L]
    out = np.tanh(out * 1.3) / np.tanh(1.3)
    out = out / (np.max(np.abs(out)) + 1e-9) * 0.89
    return out

def stereo(x):
    d = int(0.011 * SR)
    l = x; r = np.concatenate([x[-d:], x[:-d]]) * 0.97 + x * 0.03
    return np.stack([l, r], axis=1)

def save(x, path):
    raw = path.replace('.ogg', '.raw')
    (stereo(x) * 32767).astype('<i2').tofile(raw)
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-f', 's16le', '-ar', str(SR), '-ac', '2', '-i', raw, '-c:a', 'libvorbis', '-q:a', '4', path], check=True)
    os.remove(raw)

if __name__ == '__main__':
    out = sys.argv[1]
    # A minor: Am F C G | Am F G Em  (vi IV I V), mellow
    menu_ch = [(57, (0, 3, 7)), (53, (0, 4, 7)), (48, (0, 4, 7)), (55, (0, 4, 7)), (57, (0, 3, 7)), (53, (0, 4, 7)), (55, (0, 4, 7)), (52, (0, 3, 7))]
    # E minor drive: Em C G D
    race_ch = [(52, (0, 3, 7)), (48, (0, 4, 7)), (55, (0, 4, 7)), (50, (0, 4, 7))]
    save(render(96, 16, menu_ch, "menu"), os.path.join(out, 'music_menu.ogg'))
    save(render(128, 16, race_ch, "race"), os.path.join(out, 'music_race.ogg'))
    print("ok")
