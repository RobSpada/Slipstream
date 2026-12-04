# Compose App Store screenshots (iPhone Dynamic Island large 2868x1320 + medium 2622x1206, landscape, no alpha) from raw in-game renders.
# usage: python3 tools/store_shots.py   (raw renders in /tmp/g_*.png, output in store/screenshots/)
from PIL import Image, ImageDraw, ImageFont
import os
W, H = 2868, 1320
FONT = os.path.join(os.path.dirname(__file__), '..', 'native', 'fonts', 'Saira-Italic.ttf')
SHOTS = [
    ('g_race_docklands_night_clear', 'Door-to-door racing, day or night'),
    ('g_race_harbour_day_clear', 'Catch the tow. Slingshot past.'),
    ('g_crash_top', 'Real crash damage. Every dent counts.'),
    ('g_race_alpine_dusk_rain', 'Rivals that learn your pace'),
    ('g_store_style', 'Unlock paints, liveries and wheels'),
    ('g_store_career', 'Climb four championship tiers'),
    ('g_store_title', 'Level up. Come back for daily challenges.'),
]
def bg():
    im = Image.new('RGB', (W, H)); d = ImageDraw.Draw(im)
    a, b = (200, 10, 220), (60, 0, 90)
    for y in range(H):
        t = y / H; d.line([(0, y), (W, y)], fill=tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)))
    return im
def font(sz):
    f = ImageFont.truetype(FONT, sz)
    try: f.set_variation_by_axes([800, 100])
    except Exception: pass
    return f
out = os.path.join(os.path.dirname(__file__), '..', 'store', 'screenshots'); os.makedirs(out, exist_ok=True)
for i, (src, cap) in enumerate(SHOTS, 1):
    im = bg(); d = ImageDraw.Draw(im)
    f = font(118); tw = d.textlength(cap, font=f)
    d.text(((W - tw) / 2, 52), cap, font=f, fill='white')
    shot = Image.open(f'/tmp/{src}.png').convert('RGB')
    sh = H - 260; sw = int(shot.width * sh / shot.height)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    mask = Image.new('L', (sw, sh), 0); ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw, sh], 56, fill=255)
    x = (W - sw) // 2; y = 220
    shadow = Image.new('L', (sw + 40, sh + 40), 0); ImageDraw.Draw(shadow).rounded_rectangle([20, 26, sw + 20, sh + 26], 56, fill=90)
    im.paste((30, 0, 50), (x - 20, y - 20), shadow)
    im.paste(shot, (x, y), mask)
    # two sets: "large display" (required slot is "medium display"; both have the same aspect ratio)
    for sub, size in (('large_2868x1320', (W, H)), ('medium_2622x1206', (2622, 1206))):
        d2 = os.path.join(out, sub); os.makedirs(d2, exist_ok=True)
        p = os.path.join(d2, f'{i:02d}_{src.replace("g_", "")}.png')
        (im if size == (W, H) else im.resize(size, Image.LANCZOS)).save(p); print(p, size)
# the raw, uncaptioned renders too (Apple also accepts plain in-app screenshots)
