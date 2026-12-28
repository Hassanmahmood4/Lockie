"""The demo wallpaper from Lockie's README, 16:9, with the lighthouse as its own layer,
and the Big View's blurred background. Run: python3 tools/make-art.py assets/img"""
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

out = sys.argv[1]
W, H, k, off = 3840, 2160, 2.4, 80   # 1600 x 900 points; the 1440 design is centred
rng = np.random.default_rng(7)

def grad(stops, h, w):
    y = np.linspace(0, 1, h)
    a = np.stack([np.interp(y, [s[0] for s in stops], [s[1][c] for s in stops]) for c in range(3)], -1)
    return np.repeat(a[:, None, :], w, 1)

to8 = lambda a: Image.fromarray(np.clip(a, 0, 255).astype("uint8"))
sky = grad([(0, (28,30,78)), (.25, (74,52,122)), (.45, (178,84,128)), (.6, (244,140,110)), (.7, (255,196,132)), (1, (255,196,132))], H, W)
yy, xx = np.mgrid[0:H, 0:W]
sx, sy = (1010 + off) * k, 560 * k
sky += np.exp(-(np.hypot(xx - sx, yy - sy) / (260 * k)) ** 2)[..., None] * np.array([70, 60, 40])
im = to8(sky + rng.normal(0, 1.2, sky.shape)); D = ImageDraw.Draw(im)
for _ in range(120):
    x, y, r = rng.uniform(0, W), rng.uniform(0, H * .3), rng.uniform(.8, 2.6)
    D.ellipse((x-r, y-r, x+r, y+r), fill=(235, 225, 255))
D.ellipse((sx-46*k, sy-46*k, sx+46*k, sy+46*k), fill=(255, 232, 190))
top = int(630 * k)
im.paste(to8(grad([(0, (214,120,122)), (.3, (120,70,122)), (1, (30,28,70))], H-top, W) + rng.normal(0, 1.2, (H-top, W, 3))), (0, top))
D = ImageDraw.Draw(im)
for _ in range(420):
    t = rng.uniform(0, 1) ** 1.4; y = (632 + 262 * t) * k
    c = sx + rng.normal(0, (40 + 130 * t) * k); w = rng.uniform(8, 46) * k * (.4 + t)
    D.rounded_rectangle((c-w, y, c+w, y + (.8 + 2*t) * k), radius=2, fill=(255, int(200-40*t), int(150-10*t)))
im = im.filter(ImageFilter.GaussianBlur(1.2))
r = np.random.default_rng(3); x = np.arange(W)
y = sum(34 / (i+1) * np.sin(x / W * 1.3 * (i+1) * 2 * np.pi + r.uniform(0, 6)) for i in range(5))
ImageDraw.Draw(im).polygon([(0, int(632*k))] + [(int(a), int(628*k - b*k)) for a, b in zip(x[::6], np.abs(y)[::6])] + [(W, int(628*k - abs(y[-1])*k)), (W, int(632*k))], fill=(150, 82, 128))

q = 2; L = Image.new("RGBA", (W*q//2, H*q), (0, 0, 0, 0)); G = ImageDraw.Draw(L); ox = W*q//4; s = k*q
P = lambda x, y: (ox + x*s, y*s); INK = (48, 34, 60)
G.polygon([P(*p) for p in [(-330,905),(-300,820),(-240,760),(-190,742),(-150,690),(-92,668),(-60,640),(66,636),(96,672),(160,694),(200,752),(262,776),(310,840),(340,905)]], fill=(38,28,56))
G.polygon([P(*p) for p in [(66,636),(96,672),(160,694),(200,752),(262,776),(310,840),(340,905),(120,905),(70,760)]], fill=(66,40,70))
t0, b0 = 292, 642; half = lambda y: 27 + (y-t0) / (b0-t0) * 22
for i in range(5):
    a = t0 + (b0-t0)*i/5; b = t0 + (b0-t0)*(i+1)/5; c = (246,238,230) if i % 2 == 0 else (206,58,62); dk = tuple(int(v*.66) for v in c)
    G.polygon([P(-half(a),a), P(half(a),a), P(half(b),b), P(-half(b),b)], fill=c)
    G.polygon([P(-half(a),a), P(-half(a)*.2,a), P(-half(b)*.2,b), P(-half(b),b)], fill=dk)
for y in (385, 515): G.rounded_rectangle((*P(6,y), *P(17,y+20)), radius=5*s, fill=INK)
G.rectangle((*P(-41,280), *P(41,292)), fill=INK)
for x in range(-38, 42, 9): G.rectangle((*P(x,264), *P(x+1.8,281)), fill=INK)
G.rectangle((*P(-40,262), *P(40,265)), fill=INK); G.rectangle((*P(-21,236), *P(21,281)), fill=(255,226,150))
for x in (-21, -8, 6, 19): G.rectangle((*P(x,236), *P(x+2.4,281)), fill=INK)
G.polygon([P(-29,237), P(29,237), P(0,208)], fill=(176,44,54)); G.ellipse((*P(-4,201), *P(4,210)), fill=INK)
L = L.resize((W//2, H), Image.LANCZOS)
im.paste(L, (W//4, 0), L); im.save(out + "/wallpaper.jpg", quality=93); L.save(out + "/lighthouse.png")

# Big View background, as BigView draws it: the cover filling the screen, blurred, richer, with a vignette
n = 1280
c = to8(grad([(0, (18,70,92)), (.6, (34,130,140)), (1, (240,170,110))], n, n)); E = ImageDraw.Draw(c)
for i, col in enumerate([(250,196,110), (246,150,92), (232,104,88), (180,66,92)]):
    r = 430 - i*95; E.ellipse((640-r, 560-r, 640+r, 560+r), fill=col)
for i in range(7): y = 640 + i*92; E.rectangle((0, y, n, y + 22 + i*8), fill=(18, 58, 82))
c = c.resize((640, 640), Image.LANCZOS).filter(ImageFilter.GaussianBlur(12))
S = int(1920 * 1.15); c = ImageEnhance.Color(c.resize((S, S), Image.BICUBIC)).enhance(1.35)
c = np.asarray(c.crop(((S-1920)//2, (S-1080)//2, (S-1920)//2 + 1920, (S-1080)//2 + 1080))).astype(float)
yy, xx = np.mgrid[0:1080, 0:1920]
dim = np.interp(np.hypot(xx-960, yy-447) / 1050, [.15, 1], [.18, .55])
to8(c * (1 - dim[..., None]) + np.random.default_rng(1).normal(0, 1, c.shape)).save(out + "/big-bg.jpg", quality=94)
