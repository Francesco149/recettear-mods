#!/usr/bin/env python3
"""report.py OUT.html — the S9 review page (self-contained: pictures inlined as JPEG): wide backgrounds (the picks,
arms per scene, variants), HD textures (in-game crops, upscaler sheets), numbers.  Inputs from the round folders."""
import base64, glob, io, json, os, sys
from PIL import Image

WB = "/mnt/ephemeral/rml-hd/wb1"
INV = "/mnt/ephemeral/rml-hd/inv"
HERE = os.path.dirname(os.path.abspath(__file__))

def img(path, maxw=1100, q=85):
    im = Image.open(path).convert("RGB")
    if im.width > maxw:
        im = im.resize((maxw, round(im.height * maxw / im.width)), Image.LANCZOS)
    b = io.BytesIO(); im.save(b, "JPEG", quality=q)
    return f'<img src="data:image/jpeg;base64,{base64.b64encode(b.getvalue()).decode()}" style="max-width:100%">'

def pillar(orig, nw):
    o = Image.open(orig).convert("RGB")
    c = Image.new("RGB", (nw, o.height), (0, 0, 0)); c.paste(o, ((nw - o.width) // 2, 0))
    p = os.path.join("/tmp", "pillar_" + os.path.basename(orig)); c.save(p); return p

h = ["<!doctype html><meta charset=utf-8><title>S9 — wide backgrounds + HD textures</title>",
     "<style>body{background:#16141a;color:#ddd;font:15px sans-serif;max-width:1150px;margin:auto;padding:20px}"
     "h2{border-bottom:1px solid #555}figure{margin:10px 0}figcaption{color:#aaa;font-size:13px}td,th{padding:3px 8px}</style>",
     "<h1>S9 — wide backgrounds + HD textures</h1>"]
sections = sys.argv[2:] if len(sys.argv) > 2 else []
for name in sections:
    if os.path.exists(name) and name.endswith(".html.part"):
        h.append(open(name).read())
picks = [l.strip().split("=") for l in open(os.path.join(HERE, "picks.txt")) if "=" in l and not l.startswith("#")]
h.append("<h2>Wide backgrounds — the shipped picks (21:9 = full strips; the red marks = the 4:3 picture's edges)</h2>")
for k, t in picks:
    f = os.path.join(WB, "wide", f"{k}__{t}.png")
    if not os.path.exists(f): continue
    w = Image.open(f).width
    h.append(f"<figure>{img(pillar(os.path.join(WB, 'in', k + '_orig.png'), w), 560)}{img(f, 560)}"
             f"<figcaption>{k} — left: today (pillarbox), right: widened ({t})</figcaption></figure>")
h.append("<h2>Arms per scene (all at 21:9)</h2>")
for k in ["hiro1", "guild", "sakaba", "soto"]:
    p = os.path.join(WB, "sheets", k + ".png")
    if os.path.exists(p): h.append(f"<figure>{img(p, 900)}<figcaption>{k}</figcaption></figure>")
for p, cap in [(f"{INV}/variants_all.png", "time-of-day variants: base | generated alone | derived from the base (relight 0.9; shipped: 0.75 for evening / indoor / map)")]:
    if os.path.exists(p): h.append(f"<figure>{img(p)}<figcaption>{cap}</figcaption></figure>")
h.append("<h2>In game</h2>")
for p, cap in [(f"{INV}/wb_2.png", "1920×1080, the plaza event with the strips"), (f"{INV}/title_wide_s.png", "2520×1080 title (wine): the town widened (was a 1.75× zoom)"), (f"{INV}/win_shot_4800.png", "the Steam exe on the RTX 5060, 1924×1061: title widened"),
               (f"{INV}/hd_cmp1.png", "1080p HUD: top = today, bottom = HD pack (Real-ESRGAN ×2)"), (f"{INV}/ingame_cmp.png", "1080p, vanilla vs both mods")]:
    if os.path.exists(p): h.append(f"<figure>{img(p)}<figcaption>{cap}</figcaption></figure>")
h.append("<h2>Upscalers on game textures (as shown at 1080p)</h2>")
for p, cap in [(f"{INV}/up_grid1.png", "columns: game (bilinear) | Real-CUGAN se ×2 | Real-ESRGAN animevideov3 ×2 | ×4 | waifu2x cunet | waifu2x upconv"),
               (f"{INV}/up_grid2.png", "with the no-GPU fallback: game | classic (Lanczos-3 + clamped sharpen) | Real-CUGAN | Real-ESRGAN (shipped) | waifu2x")]:
    if os.path.exists(p): h.append(f"<figure>{img(p)}<figcaption>{cap}</figcaption></figure>")
open(sys.argv[1], "w").write("\n".join(h))
print(sys.argv[1], os.path.getsize(sys.argv[1]) // 1024, "KB")
