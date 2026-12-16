"""照 OrangeSkin 的画法画 App 图标：浅色、深色、着色三版，1024 × 1024。"""
# 用法：python3 Design/AppIcon/make_icon.py App/Resources/Assets.xcassets/AppIcon.appiconset（需要 Pillow）
import math, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops, ImageOps

SS = 4                      # 先画 4 倍再缩小，边缘才平滑
N = 1024 * SS
CENTER = (N / 2, N / 2 + 8 * SS)
R = 392 * SS                # 橘子半径
U = R / 148                 # 画布里 1 点 = 多少像素（橘子皮肤半径 148）

def hexc(h): return ((h >> 16) & 255, (h >> 8) & 255, h & 255)
PEEL = [hexc(0xFFB65C), hexc(0xF58A1F), hexc(0xB4560A)]
FLESH = [hexc(0xFFC169), hexc(0xFF9A2E), hexc(0xD96A0B)]

def blank(): return Image.new("L", (N, N), 0)

def circle_mask(c, r):
    m = blank(); ImageDraw.Draw(m).ellipse([c[0]-r, c[1]-r, c[0]+r, c[1]+r], fill=255); return m

def point(a, d): return (CENTER[0] + math.cos(a) * d, CENTER[1] + math.sin(a) * d)

def wedge_mask(i, n):
    mid = -math.pi / 2 + (i + 0.5) * 2 * math.pi / n; half = math.pi / n
    corner = R * 0.085; inset = corner + R * 0.022; outer = R * 0.80
    spread = half - math.asin(inset / outer)
    pts = [point(mid, min(inset / math.sin(half), outer * 0.6))]
    for k in range(65):
        a = mid - spread + 2 * spread * k / 64
        pts.append(point(a, outer))
    m = blank(); d = ImageDraw.Draw(m)
    d.polygon(pts, fill=255)
    d.line(pts + [pts[0]], fill=255, width=int(corner * 2), joint="curve")
    for p in pts:
        d.ellipse([p[0]-corner, p[1]-corner, p[0]+corner, p[1]+corner], fill=255)
    return m

def pulp(i, n):
    mid = -math.pi / 2 + (i + 0.5) * 2 * math.pi / n; step = 2 * math.pi / n
    m = blank(); d = ImageDraw.Draw(m); w = 3.2 * U
    for turn, a, b in [(-0.24, 0.52, 0.72), (0.02, 0.42, 0.66), (0.26, 0.55, 0.70)]:
        p, q = point(mid + turn * step, R * a), point(mid + turn * step, R * b)
        d.line([p, q], fill=255, width=int(w))
        for e in (p, q): d.ellipse([e[0]-w/2, e[1]-w/2, e[0]+w/2, e[1]+w/2], fill=255)
    return m

def shift(m, dy): return ImageChops.offset(m, 0, int(dy))

def gradient(top, bottom, box):
    """从 box 顶到底的竖直渐变。"""
    g = Image.new("RGB", (1, N)); y0, y1 = box[1], box[3]
    for y in range(N):
        t = min(max((y - y0) / max(y1 - y0, 1), 0), 1)
        g.putpixel((0, y), tuple(int(top[k] + (bottom[k] - top[k]) * t) for k in range(3)))
    return g.resize((N, N))

def paint(canvas, mask, color, alpha=1.0):
    layer = Image.new("RGB", (N, N), color)
    canvas.paste(layer, (0, 0), mask.point(lambda v: int(v * alpha)))

def soft(canvas, mask, tone, lift, night):
    """Soft：上方来光、一线高光、底部微暗、身下染色的影子。"""
    if lift > 0:
        shadow = shift(mask, 5 * lift * U).filter(ImageFilter.GaussianBlur(7 * lift * U / 2))
        paint(canvas, shadow, (0, 0, 0) if night else tone[2], 0.4 if night else 0.28)
    box = mask.getbbox()
    canvas.paste(gradient(tone[0], tone[1], box), (0, 0), mask)
    # 上沿的高光：形状往下挪一点，挪出来的那条边就是受光的边。
    rim = ImageChops.subtract(mask, shift(mask, 2 * U)).filter(ImageFilter.GaussianBlur(2.5 * U / 2))
    paint(canvas, ImageChops.multiply(rim, mask), (255, 255, 255), 0.55)
    dark = ImageChops.subtract(mask, shift(mask, -3 * U)).filter(ImageFilter.GaussianBlur(5 * U / 2))
    paint(canvas, ImageChops.multiply(dark, mask), tone[2], 0.4)

def hollow(canvas, mask, tint):
    paint(canvas, mask, tint, 0.09)
    edge = ImageChops.subtract(mask, shift(mask, 1.5 * U)).filter(ImageFilter.GaussianBlur(3 * U / 2))
    paint(canvas, ImageChops.multiply(edge, mask), tint, 0.22)

def draw(night, count=8, missing=(1,), pith=None):
    canvas = Image.new("RGB", (N, N), hexc(0x1D1813 if night else 0xFDF8F0))
    soft(canvas, circle_mask(CENTER, R), PEEL, 1.5, night)
    paint(canvas, circle_mask(CENTER, R * 0.925), pith or hexc(0xF3E2C8 if night else 0xFFF1DC))
    for i in range(count):
        w = wedge_mask(i, count)
        if i in missing:
            hollow(canvas, w, PEEL[2]); continue
        soft(canvas, w, FLESH, 0.35, night)
        paint(canvas, pulp(i, count), (255, 255, 255), 0.42)
    return canvas.resize((1024, 1024), Image.LANCZOS)

out = sys.argv[1]
light = draw(False); light.save(f"{out}/AppIcon.png")
dark = draw(True); dark.save(f"{out}/AppIcon-Dark.png")
# 着色版：系统要灰度图，越亮染得越浓。瓣是主角，所以瓣最亮，瓤压暗，放在黑底上。
tinted = ImageOps.grayscale(draw(True, pith=hexc(0x3A3530)))
tinted = ImageOps.autocontrast(tinted, cutoff=1)
tinted.convert("RGB").save(f"{out}/AppIcon-Tinted.png")
