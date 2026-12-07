#!/usr/bin/env python3
"""showcase_page.py SHOTS_DIR OUT.html — hd-textures as shipped, stock vs HD: <name>_stock.png / <name>_hd.png pairs (the
same moment, mod.assets.hd toggled live; the loader recipe: tools/rml up … then assets.hd(nil | pack) + reload('bmp/*')
+ rml shot).  Full frames with a stock / HD flip, then 1:1 crops side by side.  Self-contained (PNG crops, JPEG frames)."""
import base64, io, os, sys
from PIL import Image

CROPS = {   # name: [(x, y, w, h, caption)] in 1920×1080 shots
    "title": [(560, 100, 800, 400, "logo"), (700, 640, 560, 320, "menu")],
    "plaza": [(0, 240, 560, 560, "portrait"), (760, 680, 860, 360, "event box")],
    "haggle": [(0, 0, 520, 140, "money / day HUD"), (0, 940, 460, 120, "merchant level"), (980, 520, 420, 140, "item label")],
    "menu": [(380, 380, 1160, 270, "event box"), (0, 0, 520, 140, "HUD")],
}
CAPS = {"title": "Title (widescreen, backgrounds untouched)", "plaza": "Plaza event: portraits + event box",
        "haggle": "Shop: HUD and item label", "menu": "Shop event: question box"}


def enc(im, fmt="PNG"):
    b = io.BytesIO(); im.convert("RGB").save(b, fmt, **({"quality": 92} if fmt == "JPEG" else {}))
    return f"data:image/{fmt.lower()};base64,{base64.b64encode(b.getvalue()).decode()}"


def main():
    d, out = sys.argv[1], sys.argv[2]
    parts = []
    for n in CROPS:
        s, h = (os.path.join(d, f"{n}_{k}.png") for k in ("stock", "hd"))
        if not (os.path.exists(s) and os.path.exists(h)):
            continue
        S, H = Image.open(s), Image.open(h)
        crops = "".join(f'<div class="pair"><div><span>stock</span><img src="{enc(S.crop((x, y, x + w, y + hh)))}"></div>'
                        f'<div><span>HD</span><img src="{enc(H.crop((x, y, x + w, y + hh)))}"></div><p>{c}</p></div>'
                        for x, y, w, hh, c in CROPS[n])
        parts.append(f'''<section><h2>{CAPS[n]}</h2>
<div class="flip" onclick="this.classList.toggle('hd')"><img class="s" src="{enc(S, "JPEG")}"><img class="h" src="{enc(H, "JPEG")}">
<b class="tag"></b></div>{crops}</section>''')
    css = """body{background:#121116;color:#e2e0ea;font:14px/1.5 system-ui,sans-serif;margin:0;padding:24px;max-width:1940px}
h1{font-size:20px}h2{font-size:16px;border-bottom:1px solid #333;padding-bottom:4px}.hint{color:#9a96ab}
.flip{position:relative;display:inline-block;cursor:pointer;max-width:100%}.flip img{max-width:100%;display:block}
.flip .h,.flip.hd .s{display:none}.flip.hd .h{display:block}
.tag{position:absolute;top:8px;left:8px;background:#000a;padding:2px 8px;border-radius:4px}.tag:after{content:"stock — click for HD"}
.flip.hd .tag:after{content:"HD — click for stock"}
.pair{display:flex;flex-wrap:wrap;gap:8px;margin:12px 0}.pair div{position:relative}.pair span{position:absolute;top:4px;left:4px;
background:#000a;padding:0 6px;border-radius:3px}.pair p{width:100%;margin:0;color:#9a96ab}
body.all .flip{} button{background:#2a2736;color:#eee;border:1px solid #4a4560;padding:6px 12px;border-radius:6px;cursor:pointer}"""
    html = f"""<!doctype html><meta charset="utf-8"><title>hd-textures as shipped — stock vs HD</title><style>{css}</style>
<h1>hd-textures as shipped — stock vs HD (1920×1080, widescreen)</h1>
<p class="hint">The shipped pack: Real-ESRGAN ×2 on menus, HUD, labels, portraits, icons; the full-screen backgrounds and the
wide strips are NOT upscaled (the game's own magnification, same pixels in both), the pixel-art field sprites are off.
Each pair is the same moment with the pack toggled live. Crops are 1:1 screen pixels.
<button onclick="document.querySelectorAll('.flip').forEach(f=>f.classList.toggle('hd'))">Flip all</button></p>
{"".join(parts)}"""
    open(out, "w").write(html)
    print(out, os.path.getsize(out) // 1024, "KB")


if __name__ == "__main__":
    main()
