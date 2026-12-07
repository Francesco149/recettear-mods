#!/usr/bin/env python3
"""wf.py — ComfyUI API workflows for widening a 4:3 picture (outpainting the side strips).

Every workflow takes `image` (the padded canvas: the picture centred, grey sides) and, for the masked
variants, `mask` (white = regenerate).  Two families:

  free    the edit model draws the whole canvas from the reference + prompt (EmptyLatent, denoise 1);
          the centre may drift, the stitcher only keeps the sides.
  masked  the canvas is VAE-encoded and only the masked sides are noised (SetLatentNoiseMask +
          DifferentialDiffusion): the centre stays the picture, so the seam lines up by construction.

  python3 wf.py OUTDIR      writes every workflow as OUTDIR/<name>.json
"""
import json
import os
import sys

PROMPT = "{{prompt}}"


def node(cls, **inputs):
    return {"class_type": cls, "inputs": inputs}


def masked_latent(g, vae, img, mask_img, start=100):
    """VAE-encode the canvas, attach the soft mask; returns the latent link."""
    g[str(start)] = node("VAEEncode", pixels=[img, 0], vae=vae)
    g[str(start + 1)] = node("LoadImage", image="{{mask}}")
    g[str(start + 2)] = node("ImageToMask", image=[str(start + 1), 0], channel="red")
    g[str(start + 3)] = node("SetLatentNoiseMask", samples=[str(start), 0], mask=[str(start + 2), 0])
    return [str(start + 3), 0]


def qedit(masked, lora=None, steps=4):
    g = {
        "1": node("UnetLoaderGGUF", unet_name="{{unet}}"),
        "2": node("LoraLoaderModelOnly", model=["1", 0],
                  lora_name="Qwen-Image-Edit-2511-Lightning-4steps-V1.0-bf16.safetensors", strength_model=1.0),
        "5": node("CLIPLoader", clip_name="qwen_2.5_vl_7b_fp8_scaled.safetensors", type="qwen_image", device="default"),
        "6": node("VAELoader", vae_name="qwen_image_vae.safetensors"),
        "7": node("LoadImage", image="{{image}}"),
    }
    model = ["2", 0]
    if lora:
        g["20"] = node("LoraLoaderModelOnly", model=model, lora_name=lora, strength_model="{{lora_strength}}")
        model = ["20", 0]
    g["3"] = node("ModelSamplingAuraFlow", model=model, shift=3.1)
    g["4"] = node("CFGNorm", model=["3", 0], strength=1.0)
    model = ["4", 0]
    if masked:
        g["21"] = node("DifferentialDiffusion", model=model)
        model = ["21", 0]
    g["9"] = node("TextEncodeQwenImageEditPlus", clip=["5", 0], prompt=PROMPT, vae=["6", 0], image1=["7", 0])
    g["10"] = node("TextEncodeQwenImageEditPlus", clip=["5", 0], prompt="", vae=["6", 0], image1=["7", 0])
    g["11"] = node("FluxKontextMultiReferenceLatentMethod", conditioning=["9", 0], reference_latents_method="index_timestep_zero")
    g["12"] = node("FluxKontextMultiReferenceLatentMethod", conditioning=["10", 0], reference_latents_method="index_timestep_zero")
    if masked:
        lat = masked_latent(g, ["6", 0], "7", None)
    else:
        g["13"] = node("EmptySD3LatentImage", width="{{width}}", height="{{height}}", batch_size=1)
        lat = ["13", 0]
    g["14"] = node("KSampler", model=model, positive=["11", 0], negative=["12", 0], latent_image=lat, seed="{{seed}}",
                   steps="{{steps}}", cfg=1.0, sampler_name="euler", scheduler="simple", denoise="{{denoise}}")
    g["15"] = node("VAEDecode", samples=["14", 0], vae=["6", 0])
    g["16"] = node("SaveImage", images=["15", 0], filename_prefix="{{prefix}}")
    g["_params"] = {"unet": "qwen-image-edit-2511-Q5_K_S.gguf", "seed": 1, "steps": steps, "prefix": "widebg/qedit", "lora_strength": 1.0, "denoise": 1.0}
    return g


def klein(masked, steps=16):
    g = {
        "1": node("UnetLoaderGGUF", unet_name="flux3_image_klein_sd-Q8_0.gguf"),
        "2": node("CLIPLoader", clip_name="qwen3vl_4b_int8_convrot.safetensors", type="flux3", device="default"),
        "3": node("VAELoader", vae_name="flux2-vae.safetensors"),
        "4": node("LoadImage", image="{{image}}"),
        "5": node("CLIPTextEncode", clip=["2", 0], text=PROMPT),
        "6": node("ConditioningZeroOut", conditioning=["5", 0]),
        "8": node("ReferenceMultiLatent", positive=["5", 0], negative=["6", 0], vae=["3", 0], resolution="resize",
                  **{"resolution.megapixels": 1.4, "images.image0": ["4", 0]}),
    }
    model = ["1", 0]
    if masked:
        g["21"] = node("DifferentialDiffusion", model=model)
        model = ["21", 0]
        lat = masked_latent(g, ["3", 0], "4", None)
    else:
        g["7"] = node("EmptyFlux2LatentImage", width="{{width}}", height="{{height}}", batch_size=1)
        lat = ["7", 0]
    g["9"] = node("KSampler", model=model, positive=["8", 0], negative=["8", 1], latent_image=lat, seed="{{seed}}",
                  steps=steps, cfg=1.0, sampler_name="er_sde", scheduler="simple", denoise=1.0)
    g["10"] = node("VAEDecode", samples=["9", 0], vae=["3", 0])
    g["11"] = node("SaveImage", images=["10", 0], filename_prefix="{{prefix}}")
    g["_params"] = {"seed": 1, "prefix": "widebg/klein"}
    return g


def h3img(masked, steps=6):
    # MiniMax H3-Image edit; the conditioning node takes the reference itself (width/height 0 = the reference's size)
    g = {
        "1": node("UNETLoader", unet_name="minimax_h3_image_pruned_int8_convrot.safetensors", weight_dtype="default"),
        "2": node("CLIPLoader", clip_name="qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors", type="minimax", device="default"),
        "3": node("VAELoader", vae_name="minimax_h3_image_vae_fp16.safetensors"),
        "4": node("LoadImage", image="{{image}}"),
        "6": node("MiniMaxH3ImageConditioning", clip=["2", 0], vae=["3", 0], prompt="<Picture 1> " + PROMPT,
                  width="{{width}}", height="{{height}}", **{"images.image_1": ["4", 0]}),
        "7": node("ConditioningZeroOut", conditioning=["6", 0]),
    }
    model = ["1", 0]
    if masked:
        g["21"] = node("DifferentialDiffusion", model=model)
        model = ["21", 0]
        lat = masked_latent(g, ["3", 0], "4", None)
    else:
        lat = ["6", 1]
    g["8"] = node("KSampler", model=model, positive=["6", 0], negative=["7", 0], latent_image=lat, seed="{{seed}}",
                  steps=steps, cfg=1.0, sampler_name="euler", scheduler="simple", denoise="{{denoise}}")
    g["9"] = node("VAEDecode", samples=["8", 0], vae=["3", 0])
    g["10"] = node("SaveImage", images=["9", 0], filename_prefix="{{prefix}}")
    g["_params"] = {"seed": 1, "prefix": "widebg/h3img", "denoise": 1.0}
    return g


def t2i_inpaint(kind, steps=8):
    """A plain text-to-image model inpainting the masked sides (no reference: the prompt describes the scene)."""
    if kind == "zimage":
        g = {"1": node("UNETLoader", unet_name="z_image_turbo_bf16.safetensors", weight_dtype="default"),
             "2": node("CLIPLoader", clip_name="qwen_3_4b.safetensors", type="lumina2", device="default"),
             "3": node("VAELoader", vae_name="ae.safetensors"),
             "4": node("ModelSamplingAuraFlow", model=["1", 0], shift=3)}
        model, sampler = ["4", 0], "res_multistep"
    else:  # krea2
        g = {"1": node("UNETLoader", unet_name="krea2_turbo_int8_convrot.safetensors", weight_dtype="default"),
             "2": node("CLIPLoader", clip_name="qwen3vl_4b_int8_convrot.safetensors", type="krea2", device="default"),
             "3": node("VAELoader", vae_name="qwen_image_vae.safetensors")}
        model, sampler = ["1", 0], "euler"
    g["5"] = node("CLIPTextEncode", clip=["2", 0], text=PROMPT)
    g["6"] = node("ConditioningZeroOut", conditioning=["5", 0])
    g["7"] = node("LoadImage", image="{{image}}")
    g["21"] = node("DifferentialDiffusion", model=model)
    lat = masked_latent(g, ["3", 0], "7", None)
    g["8"] = node("KSampler", model=["21", 0], positive=["5", 0], negative=["6", 0], latent_image=lat, seed="{{seed}}",
                  steps=steps, cfg=1.0, sampler_name=sampler, scheduler="simple", denoise=1.0)
    g["9"] = node("VAEDecode", samples=["8", 0], vae=["3", 0])
    g["10"] = node("SaveImage", images=["9", 0], filename_prefix="{{prefix}}")
    g["_params"] = {"seed": 1, "prefix": f"widebg/{kind}"}
    return g


def flux_fill(steps=24, guidance=30.0):
    """FLUX.1-Fill-dev native 384-channel inpainting/outpainting via InpaintModelConditioning."""
    g = {
        "1": node("UnetLoaderGGUF", unet_name="{{unet}}"),
        "2": node("DualCLIPLoader", clip_name1="clip_l.safetensors",
                  clip_name2="t5xxl_fp8_e4m3fn_scaled.safetensors", type="flux", device="default"),
        "3": node("VAELoader", vae_name="ae.safetensors"),
        "4": node("LoadImage", image="{{image}}"),
        "5": node("LoadImage", image="{{mask}}"),
        "6": node("ImageToMask", image=["5", 0], channel="red"),
        "7": node("CLIPTextEncode", clip=["2", 0], text=PROMPT),
        "8": node("FluxGuidance", conditioning=["7", 0], guidance="{{guidance}}"),
        "9": node("ConditioningZeroOut", conditioning=["7", 0]),
        "10": node("InpaintModelConditioning", positive=["8", 0], negative=["9", 0], vae=["3", 0],
                   pixels=["4", 0], mask=["6", 0], noise_mask=True),
        "11": node("KSampler", model=["1", 0], positive=["10", 0], negative=["10", 1], latent_image=["10", 2],
                   seed="{{seed}}", steps="{{steps}}", cfg=1.0, sampler_name="euler", scheduler="normal",
                   denoise="{{denoise}}"),
        "12": node("VAEDecode", samples=["11", 0], vae=["3", 0]),
        "13": node("SaveImage", images=["12", 0], filename_prefix="{{prefix}}"),
    }
    g["_params"] = {"unet": "flux1-fill-dev-Q6_K.gguf", "seed": 1, "steps": steps, "guidance": guidance,
                    "denoise": 1.0, "prefix": "widebg/flux_fill"}
    return g


ALL = {
    "qedit_free": lambda: qedit(False),
    "qedit_mask": lambda: qedit(True),
    "qedit_tex_mask": lambda: qedit(True, lora="TextureInpaintAndOutpaintLora_000001000_V0.5.safetensors"),
    "klein_free": lambda: klein(False),
    "klein_mask": lambda: klein(True),
    "h3img_free": lambda: h3img(False),
    "h3img_mask": lambda: h3img(True),
    "zimage_mask": lambda: t2i_inpaint("zimage"),
    "krea2_mask": lambda: t2i_inpaint("krea2"),
    "flux_fill_mask": lambda: flux_fill(),
}

if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "workflows"
    os.makedirs(out, exist_ok=True)
    for name, f in ALL.items():
        with open(os.path.join(out, name + ".json"), "w") as fh:
            json.dump(f(), fh, indent=1)
    print("wrote", len(ALL), "workflows to", out)
