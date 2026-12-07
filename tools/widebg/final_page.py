#!/usr/bin/env python3
"""final_page.py OUT.html [--pack DIR] [--before DIR] — the review page of the shipped wide backgrounds, as the game
draws them: per scene the 4:3 picture with its strips (the index's inset applied: the strips cover the picture's outer
k columns), two views (toggle):

  HD off   the game's picture + mods/wide-backgrounds/strips (native scale), shown ×2 bilinear (~ a 960-row screen)
  HD on    the hd-textures pack's picture (<pack>/<path>.png) + its HD strips (<pack>/widebg/<strip>.png: rml-hd
           --widen), at the pack's ×2

--before DIR: an older strips folder (same names) → a third view (HD off) for a before / after look.
Seam guides mark the picture's edges.  Self-contained (JPEG q92 inlined); the game's pictures come from the user's own
extracted files and are never shipped.
"""
import argparse, base64, io, os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
STRIPS = os.path.join(HERE, "..", "..", "mods", "wide-backgrounds", "strips")
EXTRACTED = "/mnt/ephemeral/openrecet/extracted_full"


def b64(im, q=92):
    b = io.BytesIO(); im.convert("RGB").save(b, "JPEG", quality=q, subsampling=0)
    return base64.b64encode(b.getvalue()).decode()


def index(d):
    for line in open(os.path.join(d, "index.txt")):
        p = line.split()
        if len(p) < 3 or p[0].startswith("#"):
            continue
        rect, inset = [0, 0, 640, 480], 0
        nums = [x for x in p[3:] if x.isdigit()]
        if len(nums) == 4:
            rect = list(map(int, nums))
        for x in p[3:]:
            if x.startswith("inset="):
                inset = int(x[6:])
        yield p[0], p[1], p[2], rect, inset


def compose(pic, L, R, inset, s):
    """the screen: L | picture | R, the strips drawn over the picture's outer `inset` columns (s = texel scale)"""
    k = inset * s
    W = L.width + pic.width + R.width - 2 * k
    c = Image.new("RGB", (W, pic.height))
    c.paste(pic, (L.width - k, 0))
    for im, x in ((L, 0), (R, L.width - k + pic.width - k)):   # a feathered strip blends by its alpha, as in game
        c.paste(im.convert("RGB"), (x, 0), im.split()[3] if im.mode == "RGBA" else None)
    return c, (L.width - k) / W, (L.width - k + pic.width) / W


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out"); ap.add_argument("--pack", default="/mnt/ephemeral/rml-hd/pack3")
    ap.add_argument("--before"); ap.add_argument("--strips", default=STRIPS)
    a = ap.parse_args()
    figs, n = [], 0
    for path, lf, rf, (x, y, w, h), inset in index(a.strips):
        n += 1
        name = os.path.splitext(os.path.basename(path))[0]
        pic = Image.open(os.path.join(EXTRACTED, path)).convert("RGB").crop((x, y, x + w, y + h))
        L = Image.open(os.path.join(a.strips, lf)); R = Image.open(os.path.join(a.strips, rf))
        L, R = (im.convert("RGBA") if im.mode in ("RGBA", "LA", "P") else im.convert("RGB") for im in (L, R))
        off, s0, s1 = compose(pic, L, R, inset, 1)
        off = off.resize((off.width * 2, off.height * 2), Image.BILINEAR)
        views = [("off", off)]
        hp = os.path.join(a.pack, path + ".png")
        hl, hr = (os.path.join(a.pack, "widebg", f + ".png") for f in (lf, rf))
        if all(os.path.exists(f) for f in (hp, hl, hr)):
            hpic = Image.open(hp).convert("RGB").crop((2 * x, 2 * y, 2 * (x + w), 2 * (y + h)))
            on, _, _ = compose(hpic, Image.open(hl), Image.open(hr), inset, 2)
            views.append(("on", on))
        if a.before and os.path.exists(os.path.join(a.before, lf)):
            bl = Image.open(os.path.join(a.before, lf)).convert("RGB"); br = Image.open(os.path.join(a.before, rf)).convert("RGB")
            bl = bl.resize((round(bl.width * h / bl.height), h), Image.LANCZOS); br = br.resize((round(br.width * h / br.height), h), Image.LANCZOS)
            bc, _, _ = compose(pic, bl, br, 0, 1)
            views.append(("before", bc.resize((bc.width * 2, bc.height * 2), Image.BILINEAR)))
        imgs = "".join(f'<img class="v-{v}" src="data:image/jpeg;base64,{b64(im)}" width="{im.width}" height="{im.height}">'
                       for v, im in views)
        kb = (os.path.getsize(os.path.join(a.strips, lf)) + os.path.getsize(os.path.join(a.strips, rf))) // 1024
        figs.append(f'''<figure id="{name}"><figcaption><strong>{name}</strong><span>{path}</span>
<span>strips {L.width}×{L.height}{f", inset {inset}" if inset else ""}, {kb} KB pair</span>
<span class="hint">{" · ".join(v for v, _ in views)}</span></figcaption>
<div class="frame" onclick="this.classList.toggle('full')">{imgs}
<div class="seam" style="left:{s0 * 100:.4f}%"></div><div class="seam" style="left:{s1 * 100:.4f}%"></div></div></figure>''')
    css = """body{background:#121116;color:#e2e0ea;font:14px/1.5 system-ui,sans-serif;margin:0;padding:24px}
header{max-width:1800px;margin:0 auto 24px;display:flex;flex-wrap:wrap;align-items:center;gap:16px;border-bottom:1px solid #333;padding-bottom:14px}
h1{font-size:20px;margin:0}.controls{display:flex;gap:10px;margin-left:auto}
button{background:#2a2736;color:#eee;border:1px solid #4a4560;padding:6px 12px;border-radius:6px;cursor:pointer;font:inherit}
button.active{background:#4a3f78;border-color:#8b7ae0}.hint{color:#9a96ab;font-size:13px}
figure{max-width:1800px;margin:0 auto 36px}figcaption{display:flex;flex-wrap:wrap;gap:12px;align-items:baseline;margin-bottom:8px;color:#b7b3c7}
figcaption strong{color:#fff;font-size:16px}
.frame{position:relative;display:inline-block;max-width:100%;overflow:auto;cursor:zoom-in;border:1px solid #2a2835;background:#000}
.frame img{display:none;max-width:100%;height:auto}.frame.full{cursor:zoom-out;max-width:none}.frame.full img{max-width:none}
body.m-off .v-off,body.m-on .v-on,body.m-before .v-before{display:block}
body.m-on .frame:not(:has(.v-on)) .v-off,body.m-before .frame:not(:has(.v-before)) .v-off{display:block}
.seam{display:none;position:absolute;top:0;bottom:0;width:1px;background:rgba(255,40,40,.8)}body.show-seams .seam{display:block}"""
    js = """function mode(m){document.body.className=document.body.className.replace(/m-\\w+/,'m-'+m);
document.querySelectorAll('[data-m]').forEach(b=>b.classList.toggle('active',b.dataset.m==m))}"""
    has_hd = any('class="v-on"' in f for f in figs)
    before_btn = '<button data-m="before" onclick="mode(\'before\')">Before (v5)</button>' if a.before else ""
    html = f"""<!doctype html><meta charset="utf-8"><title>wide-backgrounds — shipped strips (v6)</title><style>{css}</style>
<body class="{'m-on' if has_hd else 'm-off'}"><header><h1>wide-backgrounds — shipped strips v6 ({n} scenes)</h1>
<span class="hint">As the game draws them: the picture + its strips (aluet: the strips cover its bright border columns).
Shown as shipped: the game's own picture + the native strips, magnified like the game does (no AI upscale). Click an image for 1:1.</span>
<div class="controls">{'<button data-m="on" class="active" onclick="mode(\'on\')">HD on</button>' if has_hd else ''}
<button data-m="off" {'' if has_hd else 'class="active"'} onclick="mode('off')">{'HD off' if has_hd else 'As shipped'}</button>{before_btn}
<button onclick="document.body.classList.toggle('show-seams');this.classList.toggle('active')">Seam guides</button>
<button onclick="const on=this.classList.toggle('active');document.querySelectorAll('.frame').forEach(f=>f.classList.toggle('full',on))">All 1:1</button>
</div></header><script>{js}</script>
{"".join(figs)}</body>"""
    open(a.out, "w").write(html)
    print(a.out, os.path.getsize(a.out) // 1024, "KB,", n, "scenes")


if __name__ == "__main__":
    main()
