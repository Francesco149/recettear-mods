#!/usr/bin/env python3
"""sheet_up.py ROOT OUT.png NAME:x,y,w,h ...  — compare upscalers on texture crops as the game shows them at 1080p.

ROOT holds in/ (the original textures as PNG) and out_<arm>/ (each upscaler's output, any scale).  Every crop is
shown at DISPLAY× its original texel size (1080p = 2.25): `game` = bilinear from the original (what the GPU does
today), each arm = its output resampled to the same size (bilinear when magnifying, box when minifying: what a
mipmapped / linear sampler gives).  RGBA is composited over a dark background (halos show)."""
import glob, os, sys
from PIL import Image, ImageDraw

DISPLAY = 2.25
BG = (40, 20, 50, 255)

def show(im, size):
    m = Image.BILINEAR if size[0] >= im.width else Image.BOX
    im = im.convert("RGBA").resize(size, m)
    bg = Image.new("RGBA", size, BG)
    bg.alpha_composite(im)
    return bg.convert("RGB")

def main():
    root, out, crops = sys.argv[1], sys.argv[2], sys.argv[3:]
    arms = ["game"] + sorted(os.path.basename(d)[4:] for d in glob.glob(os.path.join(root, "out_*")))
    tiles = []
    for c in crops:
        name, box = c.split(":")
        x, y, w, h = map(int, box.split(","))
        src = Image.open(os.path.join(root, "in", name + ".png"))
        dw, dh = int(w * DISPLAY), int(h * DISPLAY)
        row = []
        for a in arms:
            if a == "game":
                im = src.crop((x, y, x + w, y + h))
            else:
                f = os.path.join(root, "out_" + a, name + ".png")
                if not os.path.exists(f):
                    row.append((a, None)); continue
                up = Image.open(f)
                s = up.width / src.width
                im = up.crop((int(x * s), int(y * s), int((x + w) * s), int((y + h) * s)))
            row.append((a, show(im, (dw, dh))))
        tiles.append((name, dw, dh, row))
    if os.environ.get("GRID"):   # arms as columns, crops as rows
        cw = max(dw for _, dw, _, _ in tiles)
        W, H = cw * len(arms), sum(dh + 14 for _, _, dh, _ in tiles)
        sheet = Image.new("RGB", (W, H), (0, 0, 0))
        d = ImageDraw.Draw(sheet)
        y = 0
        for name, dw, dh, row in tiles:
            for i, (a, im) in enumerate(row):
                d.text((i * cw + 2, y), f"{name[:18]} {a}", fill=(255, 255, 0))
                if im: sheet.paste(im, (i * cw, y + 14))
            y += dh + 14
        sheet.save(out); print(out, sheet.size); return
    W = max(dw for _, dw, _, _ in tiles)
    H = sum((dh + 14) * len(row) for _, _, dh, row in tiles)
    sheet = Image.new("RGB", (W, H), (0, 0, 0))
    d = ImageDraw.Draw(sheet)
    y = 0
    for name, dw, dh, row in tiles:
        for a, im in row:
            d.text((2, y), f"{name} — {a}", fill=(255, 255, 0))
            if im: sheet.paste(im, (0, y + 14))
            y += dh + 14
    sheet.save(out)
    print(out, sheet.size)

main()
