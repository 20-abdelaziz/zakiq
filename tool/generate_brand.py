"""Draws the ZakIQ logo, every platform icon and the seed question images.

Run from the project root:  python tool/generate_brand.py   (needs Pillow)
"""
import math
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
TEAL, INK, SAFFRON, PAPER = (12, 107, 105), (9, 60, 62), (255, 179, 26), (255, 250, 240)
S = 4  # supersampling


def mark(size, ring=PAPER, bolt=SAFFRON):
    """A quiz 'Q' whose heart is a 'Z' lightning bolt. Transparent background."""
    n = size * S
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c, r, w = n * 0.48, n * 0.40, n * 0.115
    d.ellipse([c - r, c - r, c + r, c + r], outline=ring, width=round(w))
    # Tail of the Q, with round ends.
    a, b = c + r * 0.48, c + r * 0.98
    d.line([a, a, b, b], fill=ring, width=round(w * 1.0))
    for p in (a, b):
        h = w * 1.0 / 2
        d.ellipse([p - h, p - h, p + h, p + h], fill=ring)
    pts = [(-.40, -.50), (.44, -.50), (.06, -.07), (.40, -.07), (-.36, .60), (-.08, .12), (-.44, .12), (-.04, -.24), (-.40, -.24)]
    d.polygon([(c + x * r * 0.98 - r * .03, c + y * r * 0.98 - r * .03) for x, y in pts], fill=bolt)
    return im.resize((size, size), Image.LANCZOS)


def tile(size, scale=0.62, radius=0.22):
    """The mark on the brand gradient. radius=0 gives a full-bleed square."""
    n = size * 2
    grad = Image.new("RGB", (n, n))
    px = ImageDraw.Draw(grad)
    for y in range(n):
        t = y / n
        px.line([(0, y), (n, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(TEAL, INK)))
    m = mark(round(n * scale))
    o = (n - m.width) // 2
    grad.paste(m, (o, o), m)
    out = grad.convert("RGBA")
    if radius:
        mask = Image.new("L", (n, n), 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, n - 1, n - 1], n * radius, fill=255)
        out.putalpha(mask)
    return out.resize((size, size), Image.LANCZOS)


def centred(img, canvas):
    out = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    o = (canvas - img.width) // 2
    out.paste(img, (o, o), img)
    return out


def save(img, path):
    path = ROOT / path
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)


save(tile(512), "assets/brand/logo.png")
save(mark(512), "assets/brand/mark_light.png")
save(mark(512, ring=TEAL), "assets/brand/mark_dark.png")
save(tile(512, radius=0).convert("RGB"), "assets/brand/play_store_icon.png")

RES = "android/app/src/main/res"
for name, k in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
    save(tile(round(48 * k)), f"{RES}/mipmap-{name}/ic_launcher.png")
    fg = round(108 * k)
    save(centred(mark(round(fg * 0.50)), fg), f"{RES}/mipmap-{name}/ic_launcher_foreground.png")
    save(centred(mark(round(fg * 0.50), (255,) * 3, (255,) * 3), fg), f"{RES}/mipmap-{name}/ic_launcher_monochrome.png")
    save(mark(round(112 * k)), f"{RES}/drawable-{name}/splash_mark.png")
    # Android 12 crops the splash icon to a circle two thirds of the canvas.
    save(centred(mark(round(288 * k * 0.42)), round(288 * k)), f"{RES}/drawable-{name}/splash_icon.png")

for f in (ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset").glob("*.png"):
    save(tile(Image.open(f).width, radius=0).convert("RGB"), f.relative_to(ROOT))
for i, k in enumerate(("", "@2x", "@3x"), 1):
    save(mark(120 * i), f"ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage{k}.png")
for f in (ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset").glob("*.png"):
    save(tile(Image.open(f).width), f.relative_to(ROOT))
for size in (192, 512):
    save(tile(size), f"web/icons/Icon-{size}.png")
    save(tile(size, scale=0.5, radius=0), f"web/icons/Icon-maskable-{size}.png")
save(tile(48), "web/favicon.png")
tile(256).save(ROOT / "windows/runner/resources/app_icon.ico", sizes=[(s, s) for s in (16, 32, 48, 256)])

# --- Question images ---------------------------------------------------------
SEED = "functions/seed/images"


def polygon(sides):
    n = 480 * S
    im = Image.new("RGB", (n, n), PAPER)
    pts = [(n / 2 + n * .36 * math.sin(2 * math.pi * i / sides), n / 2 - n * .36 * math.cos(2 * math.pi * i / sides)) for i in range(sides)]
    d = ImageDraw.Draw(im)
    d.polygon(pts, fill=SAFFRON)
    d.line(pts + pts[:2], fill=INK, width=8 * S, joint="curve")
    return im.resize((480, 480), Image.LANCZOS)


def bands(colours, vertical):
    im = Image.new("RGB", (600, 400))
    d = ImageDraw.Draw(im)
    for i, c in enumerate(colours):
        d.rectangle([i * 200, 0, (i + 1) * 200, 400] if vertical else [0, i * 400 / 3, 600, (i + 1) * 400 / 3], fill=c)
    return im


japan = Image.new("RGB", (600 * S, 400 * S), "white")
ImageDraw.Draw(japan).ellipse([180 * S, 80 * S, 420 * S, 320 * S], fill="#BC002D")
save(polygon(5), f"{SEED}/pentagon.png")
save(polygon(6), f"{SEED}/hexagon.png")
save(japan.resize((600, 400), Image.LANCZOS), f"{SEED}/flag_japan.png")
save(bands(["#0055A4", "#FFFFFF", "#EF4135"], True), f"{SEED}/flag_france.png")
save(bands(["#169B62", "#FFFFFF", "#FF883E"], True), f"{SEED}/flag_ireland.png")
save(bands(["#0072CE", "#000000", "#FFFFFF"], False), f"{SEED}/flag_estonia.png")
print("Brand assets written.")
