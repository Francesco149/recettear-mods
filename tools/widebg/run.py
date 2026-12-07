#!/usr/bin/env python3
"""run.py — outpaint test rounds for the wide-background strips (S9 experiment).

  run.py prep  SRC_ROOT OUT            canvases + masks for every picture in scenes.json
  run.py gen   OUT --box B --wf NAME [--only a,b] [--seed N] [--tag T]
                                       run one workflow over the canvases on lame / ampere (ComfyUI)
  run.py stitch OUT                    every gen output → native strips + the stitched 1120×480 picture + seam score
  run.py sheet OUT [--only ...]        comparison sheets per picture (one row per arm)

Geometry: the 640×480 picture is scaled ×1.6 to 1024×768 and centred on a 1792×768 canvas (21:9); the model fills
384 px each side.  Strips are cut back at native scale: 240×480 each side of a 1120×480 picture (21:9); 16:9
(854×480) uses the inner 107 px of each strip.  The seam score compares the strip's last column with the picture's
first (hard seam, as the game draws it) against the picture's own column-to-column change.
"""
import argparse
import glob
import json
import os
import subprocess
import sys
import time

from PIL import Image, ImageDraw, ImageFilter
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
COMFY = "/opt/src/nix-lab/research/local-gen/comfy.py"
SW = 240                              # native strip width (texels): 21:9 beside a 480-row view
FEATHER = 0                           # 0 = mask strictly outside [x0, x0+PW) so original edge pixels stay locked


def geom(sc):
    """canvas (CW × CH, the picture PW wide at x0) and native (NW × NH, the picture PW0 wide) sizes of a scene.
    All canvas dimensions and x0 are exact multiples of 16 with exact scale ratio (x0 / CW == SW / NW):
    640×480 → 1792×768 (k=1.6, PW=1024, x0=384); 640×840 (title) → 1344×1008 (k=1.2, PW=768, x0=288)."""
    x, y, w, h = sc.get("rect", [0, 0, 640, 480])
    if w == 640 and h == 480:
        CW, CH, PW, x0 = 1792, 768, 1024, 384
    elif w == 640 and h == 840:
        CW, CH, PW, x0 = 1344, 1008, 768, 288
    else:
        CH = 768 if h <= 600 else 1008
        k = CH / h
        PW = round(w * k / 16) * 16
        side = round(SW * (PW / w) / 16) * 16
        CW = PW + 2 * side
        x0 = side
    return {"CW": CW, "CH": CH, "PW": PW, "x0": x0, "NW": w + 2 * SW, "NH": h, "PW0": w}


def scenes():
    # WIDEBG_SCENES=FILE: another scene list (a picture outside Recettear's data, e.g. the summoners camp)
    with open(os.environ.get("WIDEBG_SCENES") or os.path.join(HERE, "scenes.json")) as f:
        return {k: v for k, v in json.load(f).items() if not k.startswith("_")}


def picture(src_root, sc):
    im = Image.open(os.path.join(src_root, sc["file"])).convert("RGB")
    x, y, w, h = sc.get("rect", [0, 0, 640, 480])
    return im.crop((x, y, x + w, y + h))


def edge_fixed(p, k):
    """the picture with its outer k columns replaced by column k (a scene with "inset": k has a bright / dark border
    column; the model would continue it into the strips, which in game cover those columns instead)"""
    if not k:
        return p
    a = np.asarray(p).copy()
    a[:, :k] = a[:, k:k + 1]
    a[:, -k:] = a[:, -k - 1:-k]
    return Image.fromarray(a)


def prep(a):
    os.makedirs(os.path.join(a.out, "in"), exist_ok=True)
    for k, sc in scenes().items():
        g = geom(sc)
        CW, CH, PW, x0 = g["CW"], g["CH"], g["PW"], g["x0"]
        arr = np.zeros((CH, CW), dtype=np.float32)
        arr[:, :x0 + FEATHER] = 255
        arr[:, x0 + PW - FEATHER:] = 255
        for i in range(FEATHER):   # a soft ramp: 255 outside, 0 FEATHER px inside the picture
            v = 255 * (FEATHER - i) / FEATHER
            arr[:, x0 + i] = v
            arr[:, x0 + PW - 1 - i] = v
        Image.fromarray(arr.astype(np.uint8)).convert("RGB").save(os.path.join(a.out, "in", f"{k}_mask.png"))
        p = picture(a.src, sc)
        p.save(os.path.join(a.out, "in", f"{k}_orig.png"))
        big = edge_fixed(p, sc.get("edge_fix", sc.get("inset", 0))).resize((PW, CH), Image.LANCZOS)
        c = Image.new("RGB", (CW, CH), (128, 128, 128))
        c.paste(big, (x0, 0))
        c.save(os.path.join(a.out, "in", f"{k}_canvas.png"))
        # Edge-replicated + blurred canvas (zero grey-border VAE contamination at x0, zero mirrored objects)
        ba = np.asarray(big)
        pad_l = np.repeat(ba[:, :1], x0, axis=1)
        pad_r = np.repeat(ba[:, -1:], CW - x0 - PW, axis=1)
        cp = Image.fromarray(np.concatenate([pad_l, ba, pad_r], axis=1)).filter(ImageFilter.GaussianBlur(16))
        cp.paste(big, (x0, 0))
        cp.save(os.path.join(a.out, "in", f"{k}_canvas_pad.png"))
    print("prepped", len(scenes()), "scenes")


PROMPT = ("Outpaint this picture to a wider frame: replace the flat grey areas on the left and right with a seamless "
          "continuation of the scene ({hint}), in exactly the same hand-painted anime game background style, same "
          "lighting, colours, perspective and level of detail. The middle of the picture stays exactly as it is. "
          "No people, no characters, no text, no borders, no frame.")
T2I = ("A hand-painted anime game background illustration, {hint}. Same style, lighting and perspective across the "
       "whole picture, no people, no text.")


def gen(a):
    os.makedirs(os.path.join(a.out, "gen"), exist_ok=True)
    wf = os.path.join(a.out, "workflows", a.wf + ".json")
    if not os.path.exists(wf):
        subprocess.run([sys.executable, os.path.join(HERE, "wf.py"), os.path.join(a.out, "workflows")], check=True)
    sc = scenes()
    only = a.only.split(",") if a.only else list(sc)
    tag = a.tag or a.wf
    mask_up = None
    for k in only:
        dest = os.path.join(a.out, "gen", f"{k}__{tag}__s{a.seed}.png")
        if os.path.exists(dest) and not a.force:
            continue
        canvas = os.path.join(a.out, "in", f"{k}_canvas{a.canvas or ''}.png")
        tmpl = T2I if a.wf.startswith(("zimage", "krea2", "flux_fill")) else PROMPT
        if a.prompt:
            tmpl = a.prompt
        cmd = [sys.executable, COMFY, "--box", a.box, "run", wf, "-u", f"image={canvas}",
               "-p", f"prompt={tmpl.format(hint=sc[k]['hint'])}", "-p", f"seed={a.seed}",
               "-p", f"width={geom(sc[k])['CW']}", "-p", f"height={geom(sc[k])['CH']}", "-p", f"prefix=widebg/{k}_{tag}",
               "-o", os.path.join(a.out, "raw", a.box), "--log", os.path.join(a.out, "results.jsonl"), "--timeout", "900"]
        for kv in a.param or []:
            cmd += ["-p", kv]
        if "_mask" in a.wf:
            cmd += ["-u", f"mask={os.path.join(a.out, 'in', k + '_mask.png')}"]
        t0 = time.time()
        r = subprocess.run(cmd, capture_output=True, text=True)
        outs = [l.strip() for l in r.stdout.splitlines() if l.strip().endswith(".png")]
        if r.returncode or not outs:
            print(f"{k} {tag}: FAILED {r.stderr.strip()[-400:]}", flush=True)
            if "rejected" in r.stderr or "error in node" in r.stderr:
                break
            continue
        im = Image.open(outs[-1]).convert("RGB")
        g = geom(sc[k])
        if im.size != (g["CW"], g["CH"]):
            print(f"  ({k}: model gave {im.size}, resized)")
            im = im.resize((g["CW"], g["CH"]), Image.LANCZOS)
        im.save(dest)
        print(f"{k} {tag} s{a.seed}: {time.time() - t0:.0f}s", flush=True)


def seam_score(wide, orig):
    w = np.asarray(wide, dtype=np.float32)
    o = np.asarray(orig, dtype=np.float32)
    ow = o.shape[1]
    left = np.abs(w[:, SW - 1] - o[:, 0]).mean()
    right = np.abs(w[:, SW + ow] - o[:, ow - 1]).mean()
    natural = (np.abs(o[:, 1] - o[:, 0]).mean() + np.abs(o[:, ow - 2] - o[:, ow - 1]).mean()) / 2
    return round(float(max(left, right) / max(natural, 1.0)), 2)


def laplace_extend_1d(delta, sw, decay=90.0, pre_sigma=2.0, max_delta=14.0):
    """Exact 2D Laplace harmonic extension u(d, y) into a strip of width sw:
    u_hat(d, k_y) = delta_hat(k_y) * exp(-|k_y| * d) * exp(-d / decay).
    High vertical frequencies (roofs, trees, moldings) decay in a few pixels -> ZERO horizontal streaks;
    low vertical frequencies (global/gradual tone/tint drift) decay smoothly over `decay` pixels."""
    from scipy.ndimage import gaussian_filter1d
    d0 = np.clip(gaussian_filter1d(delta, sigma=pre_sigma, axis=0), -max_delta, max_delta)
    H = d0.shape[0]
    # Reflect-pad vertically to eliminate wrap-around at top/bottom edges
    padded = np.concatenate([d0, d0[::-1]], axis=0)
    N = padded.shape[0]
    ky = 2.0 * np.pi * np.abs(np.fft.rfftfreq(N)).astype(np.float32)  # (N//2+1,)
    spec = np.fft.rfft(padded, axis=0)  # (N//2+1, 3)
    ds = np.arange(sw, dtype=np.float32)  # 0 at seam, sw-1 at outer edge
    # atten: (N//2+1, sw)
    atten = np.exp(-(ky[:, None] + 1.0 / decay) * ds[None, :])
    # Compute inverse FFT per channel -> (N, sw, 3)
    out = np.zeros((H, sw, 3), dtype=np.float32)
    for c in range(3):
        u_pad = np.fft.irfft(spec[:, c:c + 1] * atten, n=N, axis=0)
        out[:, :, c] = u_pad[:H, :]
    return out


def harmonize(gen_im, orig_im, sw_px=None, decay=90.0, sigma_y=12.0, max_delta=14.0):
    """Cancel VAE/model tone drift at the hard seams using exact 2D Laplace harmonic decay (zero horizontal streaks)."""
    g = np.asarray(gen_im, dtype=np.float32)
    h, w = g.shape[:2]
    sw = sw_px if sw_px is not None else SW
    o = np.asarray(orig_im.resize((w - 2 * sw, h), Image.LANCZOS) if orig_im.height != h else orig_im, dtype=np.float32)
    ow = o.shape[1]
    out = g.copy()
    band = max(2, round(3 * h / 480))
    dec = decay * (h / 480)
    pre_sig = 3.0 * (h / 480)

    # Pass 1: pure VAE roundtrip drift (orig_edge - gen_center_edge)
    d_left = (o[:, :band] - g[:, sw:sw + band]).mean(axis=1)
    u_l = laplace_extend_1d(d_left, sw, decay=dec, pre_sigma=pre_sig, max_delta=max_delta)
    out[:, :sw] = np.clip(g[:, :sw] + u_l[:, ::-1, :], 0, 255)

    d_right = (o[:, -band:] - g[:, sw + ow - band:sw + ow]).mean(axis=1)
    u_r = laplace_extend_1d(d_right, sw, decay=dec, pre_sigma=pre_sig, max_delta=max_delta)
    out[:, sw + ow:] = np.clip(g[:, sw + ow:] + u_r, 0, 255)

    out[:, sw:sw + ow] = o

    # Pass 2: residual boundary step directly across the hard cut, extended harmonically in 2D
    el = o[:, :band].mean(axis=1) - out[:, sw - band:sw].mean(axis=1)
    u_l2 = laplace_extend_1d(el, sw, decay=dec, pre_sigma=pre_sig, max_delta=10.0)
    out[:, :sw] = np.clip(out[:, :sw] + u_l2[:, ::-1, :], 0, 255)

    er = o[:, -band:].mean(axis=1) - out[:, sw + ow:sw + ow + band].mean(axis=1)
    u_r2 = laplace_extend_1d(er, sw, decay=dec, pre_sigma=pre_sig, max_delta=10.0)
    out[:, sw + ow:] = np.clip(out[:, sw + ow:] + u_r2, 0, 255)

    return Image.fromarray(out.astype(np.uint8))


def match_grain(wide_im, orig_im, sw_px=SW, seed=42):
    """Match stock high-frequency monochrome/RGB paper grain on the side strips (at native texel pitch)."""
    from scipy.ndimage import gaussian_filter
    w = np.asarray(wide_im, dtype=np.float32)
    o = np.asarray(orig_im, dtype=np.float32)
    nh, nw = w.shape[:2]
    ow = nw - 2 * sw_px
    # Measure high-pass covariance on a smooth region near the left edge (river/sky) of orig vs left strip
    y0, y1 = min(100, nh // 6), min(228, nh // 2)
    p_o = o[y0:y1, 10:min(138, ow)]
    p_g = w[y0:y1, max(0, sw_px - 138):max(10, sw_px - 10)]
    hp_o = p_o - gaussian_filter(p_o, sigma=(1.5, 1.5, 0))
    hp_g = p_g - gaussian_filter(p_g, sigma=(1.5, 1.5, 0))
    cov_add = np.cov(hp_o.reshape(-1, 3).T) - np.cov(hp_g.reshape(-1, 3).T)
    eigvals, eigvecs = np.linalg.eigh(cov_add)
    L = eigvecs @ np.diag(np.sqrt(np.maximum(eigvals, 0.0)))
    rng = np.random.default_rng(seed)
    n = gaussian_filter(rng.standard_normal((nh, nw, 3)).astype(np.float32), sigma=(0.35, 0.42, 0))
    n /= n.std(axis=(0, 1), keepdims=True)
    grain = n @ L.T
    out = w.copy()
    out[:, :sw_px] = np.clip(out[:, :sw_px] + grain[:, :sw_px], 0, 255)
    out[:, sw_px + ow:] = np.clip(out[:, sw_px + ow:] + grain[:, sw_px + ow:], 0, 255)
    return Image.fromarray(out.astype(np.uint8))


def feather(g, sw, ins, sc_k=1.0):
    """a feathered seam (scene "feather": true, with "inset"): the strips' inset part fades in over the picture's edge
    (alpha 0 → 255, full 2 texels before the edge: the picture's outermost texel is filtered against its transparent
    texture border), and the strips' own step at the picture edge (the model's edge glow / dip) is removed, decaying
    outward.  The cut becomes a short crossfade: small geometry offsets (aluet's molding) and border glows vanish.
    Returns (RGB image, alpha "L" image) of the whole wide picture (only the strips are cut from it)."""
    a = np.asarray(g, dtype=np.float32).copy()
    H, W = a.shape[:2]
    k = round(ins * sc_k)
    band = max(2, round(2 * sc_k))
    for side in (0, 1):
        if side == 0:   # left strip: columns [0, sw); the picture edge at sw - k, the inset inside it
            e = sw - k
            d = a[:, e:e + band].mean(1) - a[:, e - band:e].mean(1)
            u = laplace_extend_1d(d, e, decay=40.0 * sc_k, pre_sigma=2.0, max_delta=14.0)
            a[:, :e] += u[:, ::-1]
        else:
            e = W - sw + k
            d = a[:, e - band:e].mean(1) - a[:, e:e + band].mean(1)
            u = laplace_extend_1d(d, W - e, decay=40.0 * sc_k, pre_sigma=2.0, max_delta=14.0)
            a[:, e:] += u
    ramp = np.clip((np.arange(k) + 0.5) / max(1, k - 2 * sc_k), 0, 1) * 255
    al = np.full((H, W), 255.0, dtype=np.float32)
    al[:, sw - k:sw] = ramp[::-1][None, :]
    al[:, W - sw:W - sw + k] = ramp[None, :]
    return (Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)), Image.fromarray(al.astype(np.uint8)))


def stitch(a):
    os.makedirs(os.path.join(a.out, "wide"), exist_ok=True)
    rows = {}
    for g in sorted(glob.glob(os.path.join(a.out, "gen", "*.png"))):
        k, tag, seed = os.path.basename(g)[:-4].split("__")
        orig = Image.open(os.path.join(a.out, "in", f"{k}_orig.png")).convert("RGB")
        gm = geom(scenes()[k])
        small = Image.open(g).convert("RGB").resize((gm["NW"], gm["NH"]), Image.LANCZOS)
        if a.harmonize:
            wide = harmonize(small, orig)
        else:
            wide = small.copy()
            wide.paste(orig, (SW, 0))
        if scenes()[k].get("grain"):
            wide = match_grain(wide, orig, sw_px=SW)
        wide.save(os.path.join(a.out, "wide", f"{k}__{tag}__{seed}.png"))
        rows[f"{k}__{tag}__{seed}"] = seam_score(wide, orig)
    with open(os.path.join(a.out, "seams.json"), "w") as f:
        json.dump(rows, f, indent=1)
    for r, s in rows.items():
        print(f"{s:6.2f}  {r}")


def sheet(a):
    from PIL import ImageFont
    os.makedirs(os.path.join(a.out, "sheets"), exist_ok=True)
    seams = json.load(open(os.path.join(a.out, "seams.json"))) if os.path.exists(os.path.join(a.out, "seams.json")) else {}
    sc = scenes()
    only = a.only.split(",") if a.only else list(sc)
    for k in only:
        fs = sorted(glob.glob(os.path.join(a.out, "wide", f"{k}__*.png")))
        if not fs:
            continue
        s = 0.75
        gm = geom(sc[k])
        NW, NH = gm["NW"], gm["NH"]
        s = min(0.75, 840 / NW, 600 / NH)
        tw, th = int(NW * s), int(NH * s)
        out = Image.new("RGB", (tw, (th + 16) * len(fs)), (24, 24, 24))
        d = ImageDraw.Draw(out)
        for i, f in enumerate(fs):
            im = Image.open(f).resize((tw, th), Image.LANCZOS)
            y = i * (th + 16)
            out.paste(im, (0, y + 16))
            name = os.path.basename(f)[:-4]
            d.text((4, y + 2), f"{name}   seam {seams.get(name, '?')}", fill=(255, 255, 0))
            # 4:3 and 16:9 guides
            for gx in (SW, SW + gm["PW0"]):
                d.line([(gx * s, y + 16), (gx * s, y + 16 + 6)], fill=(255, 0, 0))
            for gx in (SW - 107, SW + gm["PW0"] + 107):
                d.line([(gx * s, y + 16), (gx * s, y + 16 + 6)], fill=(0, 255, 0))
        out.save(os.path.join(a.out, "sheets", f"{k}.png"))
    print("sheets in", os.path.join(a.out, "sheets"))


def export(a):
    """strips for the game: <out>/strips/<texture stem>_L.png / _R.png at native scale × --scale (2 = 480×960)."""
    sc = scenes()
    dst = a.dest or os.path.join(a.out, "strips")
    os.makedirs(dst, exist_ok=True)
    picks = {}
    if a.pick:
        src = open(a.pick).read().split() if os.path.exists(a.pick) else a.pick.split(",")
        picks = dict(kv.split("=") for kv in src if "=" in kv and not kv.startswith("#"))
    index = []
    n = 0
    for k in sc:
        if picks and k not in picks:
            continue
        tag = picks.get(k, a.tag)
        f = os.path.join(a.out, "gen", f"{k}__{tag}.png")
        if not os.path.exists(f):
            continue
        g = Image.open(f).convert("RGB")
        gm = geom(sc[k])
        # Grained scenes (e.g. title) export at 1.0x native texel scale so grain pitch matches the stock texture 1:1
        if sc[k].get("grain"):
            sc_k = 1.0
        else:
            sc_k = a.scale if a.scale > 0 else gm["CH"] / gm["NH"]   # 0 = the generation's own resolution
        W, H = round(gm["NW"] * sc_k), round(gm["NH"] * sc_k)
        g = g.resize((W, H), Image.LANCZOS)
        ins = sc[k].get("inset", 0)          # the strips also cover the picture's outer `ins` columns (in game)
        sw = round((SW + ins) * sc_k)
        orig_p = os.path.join(a.out, "in", f"{k}_orig.png")
        if a.harmonize and os.path.exists(orig_p):
            o = Image.open(orig_p).convert("RGB")
            if ins:
                o = o.crop((ins, 0, o.width - ins, o.height))
            g = harmonize(g, o, sw_px=sw)
        alpha = None
        if sc[k].get("feather") and ins:
            g, alpha = feather(g, sw, ins, sc_k)
        if sc[k].get("grain") and os.path.exists(orig_p):
            g = match_grain(g, Image.open(orig_p).convert("RGB"), sw_px=sw)
        stem = os.path.splitext(os.path.basename(sc[k]["file"]))[0]
        ext = "jpg" if a.jpg and alpha is None else "png"   # opaque strips: JPEG q92 (retail's D3DX reads it), ~1/4 the size
        q = 95 if sc[k].get("grain") else 92
        kw = {"quality": q, "subsampling": 0} if a.jpg else {"optimize": True}
        if alpha is not None:
            kw = {"optimize": True}
            g = g.convert("RGBA"); g.putalpha(alpha)
        g.crop((0, 0, sw, H)).save(os.path.join(dst, f"{stem}_L.{ext}"), **kw)
        g.crop((W - sw, 0, W, H)).save(os.path.join(dst, f"{stem}_R.{ext}"), **kw)
        rect = sc[k].get("rect")
        index.append(f"{sc[k]['file']} {stem}_L.{ext} {stem}_R.{ext}" + (" " + " ".join(map(str, rect)) if rect else "")
                     + (f" inset={ins}" if ins else ""))
        n += 1
    with open(os.path.join(dst, "index.txt"), "w") as f:
        f.write("# game picture, left strip, right strip [x y w h of the picture in its texture] [inset=k: the strips cover "
                "the picture's outer k columns] — tools/widebg run.py export\n")
        f.write("\n".join(index) + "\n")
    print("exported", n, "strip pairs to", dst)


def derive(a):
    """A time-of-day variant from its base scene's widened picture: a colour LUT fitted on the two 4:3 originals
    (base → variant, 16³ bins, empty bins from the nearest filled) maps the base's generated sides; the variant's own
    picture goes in the middle → in/<variant>_canvas_from.png, for a partial-denoise pass (gen --canvas _from)."""
    for pair in a.pairs.split(","):
        v, b = pair.split("=")
        gm = geom(scenes()[v]); PW, CH, x0 = gm["PW"], gm["CH"], gm["x0"]
        bo = np.asarray(Image.open(os.path.join(a.out, "in", f"{b}_orig.png")).convert("RGB"), dtype=np.int32)
        vo = np.asarray(Image.open(os.path.join(a.out, "in", f"{v}_orig.png")).convert("RGB"), dtype=np.float64)
        q = (bo // 16).reshape(-1, 3)
        idx = q[:, 0] * 256 + q[:, 1] * 16 + q[:, 2]
        cnt = np.bincount(idx, minlength=4096).astype(np.float64)
        lut = np.zeros((4096, 3))
        for c in range(3):
            lut[:, c] = np.bincount(idx, weights=vo.reshape(-1, 3)[:, c], minlength=4096)
        filled = cnt > 0
        lut[filled] /= cnt[filled, None]
        coords = np.stack(np.meshgrid(np.arange(16), np.arange(16), np.arange(16), indexing="ij"), -1).reshape(-1, 3)
        fc, fl = coords[filled], lut[filled]
        for i in np.where(~filled)[0]:
            d = ((fc - coords[i]) ** 2).sum(1)
            lut[i] = fl[d.argmin()]
        g = np.asarray(Image.open(os.path.join(a.out, "gen", f"{b}__{a.tag}.png")).convert("RGB"), dtype=np.int32)
        gi = (g // 16)
        mapped = lut[gi[..., 0] * 256 + gi[..., 1] * 16 + gi[..., 2]].clip(0, 255).astype(np.uint8)
        c = Image.fromarray(mapped)
        big = Image.open(os.path.join(a.out, "in", f"{v}_orig.png")).convert("RGB").resize((PW, CH), Image.LANCZOS)
        c.paste(big, (x0, 0))
        c.save(os.path.join(a.out, "in", f"{v}_canvas_from.png"))
        print(f"{v} <- {b}: {filled.sum()} LUT bins")


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("prep"); p.add_argument("src"); p.add_argument("out")
    g = sub.add_parser("gen"); g.add_argument("out"); g.add_argument("--box", required=True); g.add_argument("--wf", required=True)
    g.add_argument("--only"); g.add_argument("--seed", type=int, default=1); g.add_argument("--tag"); g.add_argument("--force", action="store_true")
    g.add_argument("--prompt"); g.add_argument("-p", "--param", action="append")
    g.add_argument("--canvas", help="canvas suffix (derive: _from)")
    dv = sub.add_parser("derive"); dv.add_argument("out"); dv.add_argument("pairs", help="variant=base,... (e.g. hiro2=hiro1)")
    dv.add_argument("--tag", default="h3img_mask__s1")
    s = sub.add_parser("stitch"); s.add_argument("out"); s.add_argument("--harmonize", action="store_true")
    h = sub.add_parser("sheet"); h.add_argument("out"); h.add_argument("--only")
    x = sub.add_parser("export"); x.add_argument("out"); x.add_argument("--tag", default="qedit_mask__s1")
    x.add_argument("--pick", help="scene=tag__sN,... overrides"); x.add_argument("--scale", type=float, default=1.0); x.add_argument("--dest")
    x.add_argument("--jpg", action="store_true"); x.add_argument("--harmonize", action="store_true")
    a = ap.parse_args()
    {"prep": prep, "gen": gen, "stitch": stitch, "sheet": sheet, "export": export, "derive": derive}[a.cmd](a)


if __name__ == "__main__":
    main()
