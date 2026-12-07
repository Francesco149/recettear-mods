# tools/widebg — the wide-backgrounds strips (S9)

How the outpainted side strips of `mods/wide-backgrounds` are made (lab GPUs: ComfyUI on lame / ampere,
`../../nix-lab/research/local-gen/comfy.py`). The strips are new pixels painted by a model around each 4:3 picture;
the original picture is never shipped or changed — the loader draws the strips beside the user's own picture
(`mod.screen.widen`).

    run.py prep  EXTRACTED_DIR OUT          canvases (picture ×1.6 centred, grey sides) + soft masks, per scenes.json
    run.py gen   OUT --box ampere --wf h3img_mask [--only a,b] [--seed N] [--canvas _from --tag T -p denoise=0.75]
    run.py derive OUT hiro2=hiro1,…         a time-of-day variant's canvas from its base's sides (colour LUT)
    run.py stitch OUT; run.py sheet OUT     native 1120×480 composites (hard seam, as in game) + comparison sheets
    run.py export OUT --pick picks.txt --scale 0 --dest ../../mods/wide-backgrounds/strips   (+ index.txt)

`wf.py` = the ComfyUI workflows: `*_mask` VAE-encode the canvas and noise only the sides (SetLatentNoiseMask +
DifferentialDiffusion), so the picture's own pixels anchor the seam; `*_free` let the model redraw everything.

## Round 2026-12-07 (18 scenes × arms, then variants + the title)

| arm | verdict |
|---|---|
| **MiniMax H3-Image, masked** (ampere, 27 s) | picked: continuous seams, calm and in style, fills shaped sides (soto / yoru) |
| Qwen-Image-Edit 2511 + Lightning 4-step, masked (lame, 53 s) | close second: more detail / objects, a few cut props at the seam, left soto / yoru sides grey |
| Qwen-Image-Edit, free canvas | hard seams (the middle drifts: doubled benches) |
| FLUX 3 Klein edit (free / masked) | blurry sides, colour step at the seam |
| Z-Image Turbo / Krea 2 masked inpaint (t2i, no reference) | different style, hard seams |
| Qwen-Edit + TextureInpaintAndOutpaint LoRA | no better than plain masked |

Variants: evening / indoor-night / map variants are *derived* from the day picture (colour LUT on the day sides +
H3 masked relight at denoise 0.75: same buildings at every time of day); outdoor nights (plaza, terrace) are
generated on their own (the derivation kept day clouds as pale blobs). `sougen` is skipped (its white frame is part
of the original). Picks: `picks.txt`.
