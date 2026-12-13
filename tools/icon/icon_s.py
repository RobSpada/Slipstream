import importlib.util, math
spec = importlib.util.spec_from_file_location('c', 'compose.py')
# reuse helpers without running the bottom: exec only the defs
src = open('compose.py').read(); src = src[:src.index('import sys')]
g = {}; exec(src, g)
from PIL import Image, ImageDraw, ImageFont, ImageFilter
S = 1024; cairo = g['cairo']; hexc = g['hexc']
def font(sz, ital=True, w=860, wd=112):
    f = ImageFont.truetype('/home/claude/slipstream/native/fonts/' + ('Saira-Italic.ttf' if ital else 'Saira.ttf'), sz); f.set_variation_by_axes([w, wd]); return f
def bg(sun_y=430, sun_r=230):
    s, c = g['surf']()
    gr = cairo.LinearGradient(0, 0, 0, S); gr.add_color_stop_rgba(0, *hexc('1c2040')); gr.add_color_stop_rgba(0.55, *hexc('3a2d66')); gr.add_color_stop_rgba(1, *hexc('6b3f8f'))
    c.set_source(gr); c.paint()
    rg = cairo.RadialGradient(560, sun_y, 0, 560, sun_y, sun_r * 1.85); rg.add_color_stop_rgba(0, *hexc('f6c39a', 0.85)); rg.add_color_stop_rgba(0.55, *hexc('e0786c', 0.35)); rg.add_color_stop_rgba(1, *hexc('e0786c', 0))
    c.set_source(rg); c.paint()
    c.arc(560, sun_y, sun_r, 0, 2 * math.pi); c.set_source_rgba(*hexc('f7d9a8', 0.95)); c.fill()
    g['streaks'](c, [(1024, 300, 520, 300, 0.5, 14), (1024, 380, 600, 380, 0.35, 10), (1024, 560, 700, 560, 0.4, 12), (980, 470, 760, 470, 0.3, 8), (1024, 690, 640, 690, 0.35, 10)], hexc('f6f0e4'), 10)
    return g['to_pil'](s)
def put_car(im, w=880, cx=500, cy=640):
    cr, pos = g['car']('/tmp/icv_hero_lit.png', w, cx, cy)
    im.alpha_composite(g['shadow'](cx, cy + w * 0.205, w * 0.44, 55, 0.7, 24)); im.alpha_composite(cr, pos)
    im.alpha_composite(g['lamp_glow']('/tmp/icv_hero_lit.png', '/tmp/icv_hero_deep.png', w, cx, cy, (255, 236, 190, 255), 40, 7.0))
def text(im, ch, cx, cy, sz, col, ital=True, shadow=None, wt=860):
    f = font(sz, ital, wt); lay = Image.new('RGBA', (S, S)); d = ImageDraw.Draw(lay)
    if shadow:
        sh = Image.new('RGBA', (S, S)); ImageDraw.Draw(sh).text((cx + shadow[0], cy + shadow[1]), ch, font=f, fill=shadow[2], anchor='mm')
        im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(shadow[3])))
    d.text((cx, cy), ch, font=f, fill=col, anchor='mm'); im.alpha_composite(lay)

# 1: the S inside the sun, car below it
im = bg(330, 250); text(im, 'S', 560, 330, 420, (92, 50, 130, 255)); put_car(im, 820, 500, 720); im.convert('RGB').save('icon_A1.png')
# 2: giant S behind the car, sunlit cream, car in front
im = bg(430, 230); text(im, 'S', 545, 400, 900, (247, 217, 168, 255), shadow=(0, 18, (20, 10, 40, 150), 18)); put_car(im, 880, 500, 680); im.convert('RGB').save('icon_A2.png')
# 3: S top-left in orchid over the scene, car as before
im = bg(430, 230); put_car(im, 880, 500, 660); text(im, 'S', 210, 210, 330, (200, 10, 220, 255), shadow=(0, 10, (10, 5, 25, 170), 12)); im.convert('RGB').save('icon_A3.png')

W, H = 1200, 900
P = Image.new('RGB', (W, H), (233, 228, 220)); d = ImageDraw.Draw(P); fl = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 34); fs = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 22)
for i, k in enumerate(['A1', 'A2', 'A3']):
    t = Image.open(f'icon_{k}.png').resize((340, 340), Image.LANCZOS); m = Image.new('L', (340, 340), 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, 339, 339), 76, fill=255)
    x = 40 + i * 385; P.paste(t, (x, 60), m); d.text((x + 170, 430), k, fill=(43, 39, 64), font=fl, anchor='mm')
d.rounded_rectangle((40, 500, W - 40, H - 40), 30, fill=(30, 34, 58)); d.text((W // 2, 540), 'Actual home-screen size', fill=(246, 240, 228), font=fs, anchor='mm')
for i, k in enumerate(['A1', 'A2', 'A3']):
    t = Image.open(f'icon_{k}.png').resize((120, 120), Image.LANCZOS); m = Image.new('L', (120, 120), 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, 119, 119), 27, fill=255)
    x = 150 + i * 340; P.paste(t, (x, 620), m); d.text((x + 60, 780), k, fill=(246, 240, 228), font=fs, anchor='mm')
P.save('icon_S_options.png')
