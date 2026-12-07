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

## Round 2026-12-07 v2 (seam methodology refinement)

Root causes fixed from Round 1:
- **Exact 16-aligned geometry (`geom()`)**: `title` (`640×840`) previously used `1376×1024` (`PW=780, x0=298`), which was misaligned to the 16× latent grid and shifted both strips by 2.56 native px (~5+ px at 2520×1080) on resize. Fixed to `1344×1008` (`PW=768, x0=288`, exact `1.2×` scale).
- **Hard outward-only mask (`FEATHER=0`)**: Masking `0` strictly inside `[x0, x0+PW)` prevents diffusion from overwriting the outer 32 px of the original image before the hard in-game cut.
- **Blurred edge-replicated canvas (`_canvas_pad.png`)**: Replaces flat `(128,128,128)` grey padding, which contaminated the VAE encoder's receptive field across `x0` (and avoids mirrored-object echoes from flip padding).
- **Boundary-anchored VAE tone harmonization (`--harmonize`)**: Measures pure VAE roundtrip drift `orig - gen_center` right inside the seam and smoothly decays the offset outward (`exp(-d/64)`), eliminating 1–5 RGB tint/brightness steps with zero edge smearing.
- **`gameover`**: Pure solid `#000000` strips (`solid_black__s0`, seam `0.00`) instead of AI outpainting.
- **FLUX.1-Fill-dev benchmark**: Tested `flux1-fill-dev-Q6_K.gguf` via `InpaintModelConditioning` on 7 scenes; hallucinated extra characters/mini-rooms/watermarks on anime backgrounds, losing cleanly to `Qwen-Image-Edit-2511` + edge-pad. `soto` and `yoru` keep H3-Image (which painted the right-side shop wall/window cleanly) with `--harmonize`.

## Round 2026-12-07 v6 (aluet: the bright border column; native export; HD strips)

- aluet's picture has a 1-px bright border column (col 0 is +4.2 / +3.2 over col 1; every other picture < 1.5): invisible
  at 4:3 (screen edge), a bright line beside strips; the model also continued it into the strips (a 60 → 67 ramp).
  Fix: `"inset": k` in scenes.json → prep builds the canvases from the picture with its outer k columns = column k
  (`edge_fixed`), export cuts strips k texels wider and harmonizes against the picture's inner columns, index.txt gets
  `inset=k` → the loader draws the strips over the picture's outer k columns (`mod.screen.widen` inset).  aluet
  regenerated (Qwen-Edit masked, `--canvas _padfix --tag qedit_padfix`, 4 seeds): s2 picked (symmetric balconies,
  seam profiles flat within 1 level on floor / wall).
- Export at native scale (`--scale 1`): the strips get the picture's texel pitch (the 1.6× strips were sharper than the
  480-row picture they sit beside).  With hd-textures, rml-hd `--widen` upscales [left | picture | right] as one
  image on the user's PC and the loader uses those HD strips: the same model treats both sides of the seam (the
  1.6× strips were grainy beside the ESRGAN-smoothed picture).

Export command: `run.py export /mnt/ephemeral/rml-hd/wb2 --pick picks.txt --scale 1 --jpg --harmonize --dest ../../mods/wide-backgrounds/strips`.

## Round 2026-12-08 (summoners: the camp's background)

The Summoners' Camp shows a Fortune Summoners picture (`bg_1971`, 640×480, from the user's own files), not a Recettear
one: `WIDEBG_SCENES=FILE` points `run.py` at another scene list (`scenes_summoners.json`; `prep`'s source root = the
summoners extract's `backgrounds/`).

    export WIDEBG_SCENES=$PWD/scenes_summoners.json
    run.py prep <summoners-extract>/enold/backgrounds /mnt/ephemeral/rml-hd/wb_camp
    run.py gen /mnt/ephemeral/rml-hd/wb_camp --box lame --wf qedit_mask --canvas _pad --tag qedit_edgepad --seed 1..4
    run.py stitch … --harmonize; run.py sheet …
    run.py export … --pick camp=qedit_edgepad__s4 --scale 1 --jpg --harmonize --dest DIR   → camp_L / camp_R.jpg (240×480)

Qwen-Image-Edit masked + edge-pad (lame, 37 s a seed).  Seam scores: s1 1.79, s2 1.76, s3 4.46 (sides left blurred),
s4 1.57.  Picked s4: lowest seam, soft painted sides in the picture's own haze (s1 / s2 drew crisp cel clouds beside
the soft sky).  The strips live in `mods/summoners/strips/` (gitignored, like wide-backgrounds'); without them the mod
mirrors the picture's own outer columns.  Preview: `/mnt/ephemeral/rml-hd/wb_camp/preview_camp.png`.
