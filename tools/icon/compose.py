import cairocffi as cairo, math
from PIL import Image, ImageFilter, ImageChops
S = 1024
def hexc(h, a=1.0): h = h.lstrip('#'); return (int(h[0:2],16)/255, int(h[2:4],16)/255, int(h[4:6],16)/255, a)
def surf(): s = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S); return s, cairo.Context(s)
def to_pil(s):
    s.flush(); im = Image.frombuffer('RGBA', (S, S), bytes(s.get_data()), 'raw', 'BGRA', 0, 1); return im.copy()
def car(path, width, cx, cy, crop=None):
    a = Image.open(path); a = a.crop(a.getbbox())
    w = int(width); h = int(a.height * w / a.width); a = a.resize((w, h), Image.LANCZOS)
    return a, (int(cx - w / 2), int(cy - h / 2))
def lamp_glow(lit_path, off_path, width, cx, cy, col, rad, k=1.0):
    a = Image.open(lit_path); b = Image.open(off_path); bb = a.getbbox(); a = a.crop(bb); b = b.crop(bb)
    w = int(width); h = int(a.height * w / a.width)
    d = ImageChops.subtract(a.convert('RGB'), b.convert('RGB')).convert('L').resize((w, h), Image.BILINEAR)
    full = Image.new('L', (S, S), 0); full.paste(d, (int(cx - w / 2), int(cy - h / 2)))
    sm = full.resize((S // 4, S // 4), Image.BILINEAR).filter(ImageFilter.GaussianBlur(rad / 4)).resize((S, S), Image.BILINEAR)
    sm = sm.point(lambda v: min(255, int(v * k)))
    lay = Image.new('RGBA', (S, S), col); lay.putalpha(sm); return lay
def glow_from(img, pos, region, col, rad, k=1.0):
    # bloom on the headlights: bright pixels inside region (fractions of the car image)
    x0, y0, x1, y1 = [int(v) for v in (region[0]*img.width, region[1]*img.height, region[2]*img.width, region[3]*img.height)]
    g = Image.new('L', img.size, 0); sub = img.crop((x0, y0, x1, y1)).convert('RGB')
    m = sub.point(lambda v: 255 if v > 225 else 0).convert('L')
    r, gg, b = sub.split(); m = ImageChops.multiply(ImageChops.multiply(r.point(lambda v: 255 if v > 225 else 0), gg.point(lambda v: 255 if v > 225 else 0)), b.point(lambda v: 255 if v > 215 else 0))
    g.paste(m, (x0, y0))
    full = Image.new('L', (S, S), 0); full.paste(g, pos)
    small = full.resize((S // 4, S // 4), Image.BILINEAR).filter(ImageFilter.GaussianBlur(rad / 4)).resize((S, S), Image.BILINEAR)
    small = small.point(lambda v: min(255, int(v * k)))
    lay = Image.new('RGBA', (S, S), col); lay.putalpha(small); return lay
def shadow(cx, cy, rx, ry, a=0.5, blur=30):
    m = Image.new('L', (S, S), 0); s, c = surf()
    c.save(); c.translate(cx, cy); c.scale(rx, ry); c.arc(0, 0, 1, 0, 2 * math.pi); c.restore(); c.set_source_rgba(0, 0, 0, 1); c.fill()
    al = to_pil(s).split()[3].filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * a))
    lay = Image.new('RGBA', (S, S), (20, 14, 40, 255)); lay.putalpha(al); return lay
def streaks(c, lines, col, w):
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    for (x0, y0, x1, y1, a, ww) in lines:
        g = cairo.LinearGradient(x0, y0, x1, y1); r, gg, b, _ = col
        g.add_color_stop_rgba(0, r, gg, b, 0); g.add_color_stop_rgba(0.35, r, gg, b, a); g.add_color_stop_rgba(1, r, gg, b, 0)
        c.set_source(g); c.set_line_width(ww or w); c.move_to(x0, y0); c.line_to(x1, y1); c.stroke()

# ---------- A: dusk hero ----------
def A():
    s, c = surf()
    g = cairo.LinearGradient(0, 0, 0, S); g.add_color_stop_rgba(0, *hexc('1c2040')); g.add_color_stop_rgba(0.55, *hexc('3a2d66')); g.add_color_stop_rgba(1, *hexc('6b3f8f'))
    c.set_source(g); c.paint()
    # big soft sun behind
    rg = cairo.RadialGradient(560, 430, 0, 560, 430, 420); rg.add_color_stop_rgba(0, *hexc('f6c39a', 0.85)); rg.add_color_stop_rgba(0.55, *hexc('e0786c', 0.35)); rg.add_color_stop_rgba(1, *hexc('e0786c', 0))
    c.set_source(rg); c.paint()
    c.arc(560, 430, 230, 0, 2 * math.pi); c.set_source_rgba(*hexc('f7d9a8', 0.95)); c.fill()
    # ground
    c.rectangle(0, 640, S, S); gg = cairo.LinearGradient(0, 640, 0, S); gg.add_color_stop_rgba(0, *hexc('2a2547')); gg.add_color_stop_rgba(1, *hexc('1a1830')); c.set_source(gg); c.fill()
    c.rectangle(0, 636, S, 8); c.set_source_rgba(*hexc('f6f0e4', 0.25)); c.fill()
    streaks(c, [(1024, 300, 520, 300, 0.5, 14), (1024, 380, 600, 380, 0.35, 10), (1024, 560, 700, 560, 0.4, 12), (980, 470, 760, 470, 0.3, 8), (1024, 690, 640, 690, 0.35, 10)], hexc('f6f0e4'), 10)
    im = to_pil(s)
    cr, pos = car('/tmp/icv_hero_lit.png', 880, 500, 640)
    im.alpha_composite(shadow(500, 820, 390, 55, 0.7, 24))
    im.alpha_composite(cr, pos)
    im.alpha_composite(lamp_glow('/tmp/icv_hero_lit.png', '/tmp/icv_hero_deep.png', 880, 500, 640, (255, 236, 190, 255), 40, 7.0))
    return im

# ---------- B: on the track (rendered in the game engine) ----------
def B():
    s, c = surf()
    g = cairo.LinearGradient(0, 0, 0, 420); g.add_color_stop_rgba(0, *hexc('7fb2d9')); g.add_color_stop_rgba(1, *hexc('d9ebf2')); c.set_source(g); c.paint()
    for (x, y, r) in [(150, 120, 46), (215, 105, 60), (285, 125, 42), (760, 175, 36), (815, 160, 50), (870, 178, 34)]:
        c.arc(x, y, r, 0, 2 * math.pi); c.set_source_rgba(*hexc('ffffff', 0.85)); c.fill()
    im = to_pil(s)
    a = Image.open('/tmp/icv_ground.png'); bb = a.getbbox()
    # square crop around the car, the horizon high in the frame
    cx, cy, half = 935, 990, 930
    a = a.crop((cx - half, cy - half, cx + half, cy + half)).resize((S, S), Image.LANCZOS)
    im.alpha_composite(a)
    return im

# ---------- C: orchid poster, cream car ----------
def C():
    s, c = surf()
    g = cairo.LinearGradient(0, 0, S, S); g.add_color_stop_rgba(0, *hexc('d27be3')); g.add_color_stop_rgba(1, *hexc('8d3bb0')); c.set_source(g); c.paint()
    streaks(c, [(1024, 250, 380, 250, 0.55, 22), (1024, 330, 560, 330, 0.4, 16), (1024, 420, 640, 420, 0.3, 12), (1024, 760, 600, 760, 0.45, 18), (1024, 830, 720, 830, 0.3, 12)], hexc('f6f0e4'), 12)
    im = to_pil(s)
    cr, pos = car('/tmp/icv_hero_cream.png', 880, 500, 560)
    im.alpha_composite(shadow(500, 735, 390, 50, 0.55, 22))
    im.alpha_composite(cr, pos)
    im.alpha_composite(lamp_glow('/tmp/icv_hero_cream.png', '/tmp/icv_hero_cream_off.png', 880, 500, 560, (255, 236, 190, 255), 40, 7.0))
    return im

import sys
out = {}
for k, f in (('A', A), ('B', B), ('C', C)):
    im = f(); im.convert('RGB').save(f'/home/claude/iconwork/icon_{k}.png'); out[k] = im
# preview with iOS-like rounded mask
prev = Image.new('RGB', (3 * 420 + 80, 500), (233, 228, 220))
for i, k in enumerate('ABC'):
    t = out[k].resize((400, 400), Image.LANCZOS)
    m = Image.new('L', (400, 400), 0); s2 = cairo.ImageSurface(cairo.FORMAT_A8, 400, 400)
    from PIL import ImageDraw; d = ImageDraw.Draw(m); d.rounded_rectangle((0, 0, 399, 399), 90, fill=255)
    prev.paste(t, (20 + i * 420, 40), m)
prev.save('/home/claude/iconwork/preview.png')
