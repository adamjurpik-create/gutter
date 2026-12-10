"""Draws the bundled sample comic (original art) into assets/sample/."""
import math, os, random
from PIL import Image, ImageDraw, ImageFont

W, H, G = 1000, 1500, 28  # page size, gutter
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'sample')
random.seed(7)

def font(size):
    for f in ['/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', '/usr/share/fonts/dejavu/DejaVuSans-Bold.ttf']:
        if os.path.exists(f): return ImageFont.truetype(f, size)
    return ImageFont.load_default()

def sky(d, box, top, bottom):
    x0, y0, x1, y1 = box
    for y in range(y0, y1):
        t = (y - y0) / max(1, y1 - y0)
        d.line([(x0, y), (x1, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))

def sea(d, box, horizon, color=(30, 60, 110)):
    x0, y0, x1, y1 = box
    d.rectangle([x0, horizon, x1, y1], fill=color)
    for k in range(10):
        y = horizon + 12 + k * (y1 - horizon) // 10
        for x in range(x0 + (k % 2) * 30, x1 - 40, 70):
            d.arc([x, y, x + 40, y + 14], 200, 340, fill=(160, 190, 230), width=3)

def lighthouse(d, cx, base, h, lit=True):
    w = h * 0.18
    d.polygon([(cx - w, base), (cx + w, base), (cx + w * 0.6, base - h), (cx - w * 0.6, base - h)], fill=(240, 240, 235), outline=(20, 20, 20), width=4)
    for k in range(1, 4):
        y = base - h * k / 4
        ww = w - (w * 0.4) * k / 4
        d.rectangle([cx - ww, y - h * 0.06, cx + ww, y + h * 0.04], fill=(200, 40, 40))
    d.rectangle([cx - w * 0.7, base - h - h * 0.16, cx + w * 0.7, base - h], fill=(255, 220, 90) if lit else (90, 90, 90), outline=(20, 20, 20), width=4)
    d.polygon([(cx - w * 0.85, base - h - h * 0.16), (cx + w * 0.85, base - h - h * 0.16), (cx, base - h - h * 0.3)], fill=(40, 40, 40))
    return (cx, base - h - h * 0.08)

def beam(img, src, ang, length, spread=0.12):
    layer = Image.new('RGBA', img.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    a1, a2 = ang - spread, ang + spread
    ld.polygon([src, (src[0] + length * math.cos(a1), src[1] + length * math.sin(a1)), (src[0] + length * math.cos(a2), src[1] + length * math.sin(a2))], fill=(255, 240, 150, 110))
    img.alpha_composite(layer)

def balloon(d, x, y, text, size=30, tail=None):
    f = font(size)
    lines = text.split('\n')
    tw = max(d.textlength(l, font=f) for l in lines)
    th = len(lines) * (size + 6)
    pad = 22
    box = [x, y, x + tw + pad * 2, y + th + pad * 2 - 6]
    if tail:
        mx = (box[0] + box[2]) / 2
        d.polygon([(mx - 16, box[3] - 8), (mx + 16, box[3] - 8), tail], fill='white', outline='black')
    d.ellipse([box[0] - 14, box[1] - 8, box[2] + 14, box[3] + 8], fill='white', outline='black', width=3)
    for i, l in enumerate(lines):
        d.text((x + pad, y + pad - 4 + i * (size + 6)), l, fill='black', font=f)

def caption(d, x, y, text, size=26):
    f = font(size)
    tw = d.textlength(text, font=f)
    d.rectangle([x, y, x + tw + 24, y + size + 18], fill=(255, 236, 160), outline='black', width=3)
    d.text((x + 12, y + 8), text, fill='black', font=f)

def stars(d, box, n=40):
    x0, y0, x1, y1 = box
    for _ in range(n):
        x, y = random.randint(x0, x1), random.randint(y0, y1)
        d.ellipse([x, y, x + 4, y + 4], fill=(255, 255, 230))

def frame(d, box):
    d.rectangle(box, outline='black', width=6)

def page(layout, painters, name, number):
    img = Image.new('RGBA', (W, H), (252, 250, 244, 255))
    for box, paint in zip(layout, painters):
        x0, y0, x1, y1 = box
        sub = Image.new('RGBA', (x1 - x0, y1 - y0), (255, 255, 255, 255))
        paint(sub)
        img.paste(sub, (x0, y0))
        frame(ImageDraw.Draw(img), box)
    d = ImageDraw.Draw(img)
    d.text((W // 2 - 8, H - 26), str(number), fill=(90, 90, 90), font=font(18))
    img.convert('RGB').save(os.path.join(OUT, name))

def P(fn):
    def run(sub):
        fn(sub, ImageDraw.Draw(sub), sub.size[0], sub.size[1])
    return run

# ---- page 1: title tier + 2 + wide ----
def p1a(im, d, w, h):
    sky(d, (0, 0, w, h), (20, 24, 60), (120, 70, 110)); stars(d, (0, 0, w, h // 2))
    sea(d, (0, 0, w, h), int(h * 0.72)); src = lighthouse(d, w * 0.78, h * 0.74, h * 0.5)
    beam(im, src, math.pi * 1.05, w * 0.8); d = ImageDraw.Draw(im)
    d.text((40, 40), 'THE LIGHTHOUSE', fill=(255, 230, 140), font=font(64))
    d.text((44, 118), 'KEEPER', fill=(255, 230, 140), font=font(64))
def p1b(im, d, w, h):
    sky(d, (0, 0, w, h), (40, 40, 80), (70, 60, 100)); sea(d, (0, 0, w, h), int(h * 0.6))
    caption(d, 20, 20, 'Every night for forty years...')
def p1c(im, d, w, h):
    d.rectangle([0, 0, w, h], fill=(110, 80, 60)); d.rectangle([w * 0.3, h * 0.3, w * 0.7, h], fill=(70, 50, 40))
    d.ellipse([w * 0.4, h * 0.42, w * 0.6, h * 0.62], fill=(240, 200, 160), outline='black', width=3)
    balloon(d, 20, 20, 'Lamp oil:\nfull.', 28, tail=(w * 0.45, h * 0.45))
def p1d(im, d, w, h):
    sky(d, (0, 0, w, h), (15, 15, 40), (40, 40, 80)); stars(d, (0, 0, w, h), 60)
    sea(d, (0, 0, w, h), int(h * 0.55)); src = lighthouse(d, w * 0.15, h * 0.6, h * 0.45)
    beam(im, src, -0.05, w * 0.95); d = ImageDraw.Draw(im)
    balloon(d, w * 0.45, 30, 'And the light goes round.', 32)
page([(G, G, W - G, 560), (G, 560 + G, W // 2 - G // 2, 1040), (W // 2 + G // 2, 560 + G, W - G, 1040), (G, 1040 + G, W - G, H - 50)],
     [P(p1a), P(p1b), P(p1c), P(p1d)], 'page1.png', 1)

# ---- page 2: 2x3 grid ----
def boat(d, x, y, s):
    d.polygon([(x - s, y), (x + s, y), (x + s * 0.7, y + s * 0.35), (x - s * 0.7, y + s * 0.35)], fill=(150, 80, 40), outline='black')
    d.line([(x, y), (x, y - s * 1.2)], fill='black', width=4)
    d.polygon([(x + 3, y - s * 1.15), (x + 3, y - s * 0.1), (x + s * 0.8, y - s * 0.1)], fill=(240, 240, 240), outline='black')
def p2(k):
    def f(im, d, w, h):
        sky(d, (0, 0, w, h), (30 + k * 10, 30, 70), (90, 70 + k * 8, 120)); sea(d, (0, 0, w, h), int(h * 0.62))
        if k in (0, 2, 4): boat(d, w * (0.3 + 0.1 * k), h * 0.6, 40 + k * 8)
        if k == 1: balloon(d, 20, 20, 'A sail!', 30, tail=(w * 0.5, h * 0.55))
        if k == 3: caption(d, 16, 16, 'Fog rolls in.')
        if k == 3: d.rectangle([0, h * 0.4, w, h], fill=(200, 200, 210))
        if k == 5: balloon(d, 20, 20, 'Too close\nto the rocks!', 28, tail=(w * 0.3, h * 0.7))
        if k == 5:
            for r in range(5): d.polygon([(w * 0.5 + r * 40, h), (w * 0.55 + r * 40, h * 0.68), (w * 0.62 + r * 40, h)], fill=(50, 45, 45))
    return P(f)
cols = [(G, W // 2 - G // 2), (W // 2 + G // 2, W - G)]
rows = [(G, 490), (490 + G, 970), (970 + G, H - 50)]
page([(c[0], r[0], c[1], r[1]) for r in rows for c in cols], [p2(k) for k in range(6)], 'page2.png', 2)

# ---- page 3: tall left + stacked right, then wide ----
def p3a(im, d, w, h):
    d.rectangle([0, 0, w, h], fill=(60, 50, 50))
    for k in range(9):
        d.rectangle([w * 0.3, h - (k + 1) * h / 10, w * 0.7, h - k * h / 10 - 12], fill=(120, 100, 90), outline='black')
    d.ellipse([w * 0.42, h * 0.1, w * 0.58, h * 0.2], fill=(240, 200, 160), outline='black', width=3)
    caption(d, 16, 16, 'Up the stairs.')
def p3b(im, d, w, h):
    d.rectangle([0, 0, w, h], fill=(30, 30, 30)); d.ellipse([w * 0.25, h * 0.15, w * 0.75, h * 0.85], fill=(255, 220, 90))
    balloon(d, 16, 16, 'Brighter!', 30)
def p3c(im, d, w, h):
    d.rectangle([0, 0, w, h], fill=(255, 240, 180)); d.text((30, h * 0.35), 'WHUMM', fill=(200, 60, 30), font=font(72))
def p3d(im, d, w, h):
    sky(d, (0, 0, w, h), (20, 20, 50), (60, 50, 90)); sea(d, (0, 0, w, h), int(h * 0.6))
    src = lighthouse(d, w * 0.1, h * 0.65, h * 0.55); beam(im, src, 0.05, w, 0.18); d = ImageDraw.Draw(im)
    boat(d, w * 0.75, h * 0.6, 50); balloon(d, w * 0.5, 24, 'The boat turns away!', 28)
page([(G, G, 560, 1000), (560 + G, G, W - G, 500), (560 + G, 500 + G, W - G, 1000), (G, 1000 + G, W - G, H - 50)],
     [P(p3a), P(p3b), P(p3c), P(p3d)], 'page3.png', 3)

# ---- page 4: full-bleed splash (no panels: shown whole) ----
img = Image.new('RGBA', (W, H)); d = ImageDraw.Draw(img)
sky(d, (0, 0, W, H), (250, 170, 120), (255, 230, 190)); sea(d, (0, 0, W, H), int(H * 0.7), (60, 100, 150))
lighthouse(d, W * 0.7, H * 0.72, H * 0.45, lit=False); boat(d, W * 0.25, H * 0.7, 60)
d.ellipse([W * 0.1, H * 0.12, W * 0.3, H * 0.25], fill=(255, 250, 220))
caption(d, 40, H - 160, 'Morning. Everyone home safe.', 32)
d.text((W - 220, H - 90), 'THE END', fill=(40, 30, 30), font=font(44))
img.convert('RGB').save(os.path.join(OUT, 'page4.png'))
print('ok')
