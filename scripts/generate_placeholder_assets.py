#!/usr/bin/env python3
"""Generate placeholder covers/avatars into iPili/Assets.xcassets (offline, deterministic)."""
import json, os, colorsys
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.join(os.path.dirname(__file__), "..", "iPili", "Assets.xcassets")
FONT = "/System/Library/Fonts/Helvetica.ttc"

def font(size):
    try: return ImageFont.truetype(FONT, size)
    except Exception: return ImageFont.load_default(size)

def write_set(name, img):
    d = os.path.join(ROOT, f"{name}.imageset"); os.makedirs(d, exist_ok=True)
    img.save(os.path.join(d, f"{name}.png"))
    with open(os.path.join(d, "Contents.json"), "w") as f:
        json.dump({"images": [{"filename": f"{name}.png", "idiom": "universal", "scale": "1x"}],
                   "info": {"author": "xcode", "version": 1}}, f, indent=2)

def gradient(w, h, h1, h2):
    img = Image.new("RGB", (w, h)); px = img.load()
    c1 = colorsys.hsv_to_rgb(h1, .55, .95); c2 = colorsys.hsv_to_rgb(h2, .75, .55)
    for y in range(h):
        for x in range(w):
            t = (x / w * .4 + y / h * .6)
            px[x, y] = tuple(int((a + (b - a) * t) * 255) for a, b in zip(c1, c2))
    return img

for i in range(1, 9):
    img = gradient(640, 360, (i * .113) % 1, (i * .113 + .18) % 1)
    d = ImageDraw.Draw(img)
    for k in range(5):  # soft shapes for visual variety
        r = 40 + 28 * ((i + k) % 4); cx = 90 + k * 120 + i * 7 % 40; cy = 70 + (k * 67 + i * 31) % 220
        d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(255, 255, 255), width=3)
    d.text((28, 250), f"{i:02d}", font=font(96), fill=(255, 255, 255))
    write_set(f"cover_{i:02d}", img)

for i in range(1, 6):
    img = gradient(256, 256, (i * .19) % 1, (i * .19 + .3) % 1)
    d = ImageDraw.Draw(img)
    d.ellipse([88, 52, 168, 132], fill=(255, 255, 255)); d.ellipse([52, 150, 204, 300], fill=(255, 255, 255))
    write_set(f"avatar_{i:02d}", img)
print("done")
