"""Prepara los recursos gráficos de Don Bosco a partir de data/ (se ejecuta UNA vez, en CPU).

1) data/don_bosco_mascara.png (RGB, fondo negro)  ->  assets/don_bosco_mascara.png (RGBA)
   El fondo negro se separa con un relleno por inundación desde el borde de la
   imagen (solo píxeles casi negros y conectados al borde), así el cabello oscuro
   y la sotana negra NO se pierden. El alfa se suaviza 1-2 px para un borde limpio.

2) data/Don-Bosco-firma.jpg (tinta negra sobre blanco) -> assets/don_bosco_firma.png (L)
   L = cobertura de tinta (255 = trazo, 0 = papel), recortada al trazo.

Los kernels de GPU son los que escalan, colorean, difuminan (convolución) y mezclan.

Uso:  python scripts/prepare_bosco_assets.py [../data] [assets]
"""
import sys
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

MASK_MAX_SIDE = 640     # tamaño de trabajo en GPU (suficiente para fotos de hasta 4K)
BG_THRESHOLD = 14       # luminancia máxima considerada "fondo negro"


def prepare_mask(src: str, dst: str) -> None:
    im = Image.open(src).convert("RGB")
    rgb = np.asarray(im).astype(np.float32)
    lum = rgb @ np.array([0.299, 0.587, 0.114], np.float32)
    dark = Image.fromarray(np.where(lum <= BG_THRESHOLD, 255, 0).astype(np.uint8)).copy()
    # relleno desde todo el borde: solo el negro conectado al exterior es fondo
    W, H = dark.size
    seeds = [(x, 0) for x in range(0, W, 8)] + [(x, H - 1) for x in range(0, W, 8)] + \
            [(0, y) for y in range(0, H, 8)] + [(W - 1, y) for y in range(0, H, 8)]
    for s in seeds:
        if dark.getpixel(s) == 255:
            ImageDraw.floodfill(dark, s, 128)
    bg = np.asarray(dark) == 128
    alpha = Image.fromarray(np.where(bg, 0, 255).astype(np.uint8))
    alpha = alpha.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(1.6))
    out = Image.merge("RGBA", (*im.split(), alpha))
    out = out.crop(alpha.point(lambda v: 255 if v > 8 else 0).getbbox())
    scale = MASK_MAX_SIDE / max(out.size)
    if scale < 1:
        out = out.resize((round(out.width * scale), round(out.height * scale)), Image.LANCZOS)
    out.save(dst)
    print(f"guardado {dst} tamaño={out.size}")


def prepare_signature(src: str, dst: str) -> None:
    im = Image.open(src).convert("L")
    ink = np.clip((235.0 - np.asarray(im, np.float32)) * (255.0 / 175.0), 0, 255).astype(np.uint8)
    # trazo un poco más grueso: al reducirse a ~1/3 en la foto sigue siendo legible
    out = Image.fromarray(ink).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(0.8))
    bbox = out.point(lambda v: 255 if v > 24 else 0).getbbox()
    pad = 6
    out = out.crop((max(0, bbox[0] - pad), max(0, bbox[1] - pad),
                    min(out.width, bbox[2] + pad), min(out.height, bbox[3] + pad)))
    out.save(dst)
    print(f"guardado {dst} tamaño={out.size}")


if __name__ == "__main__":
    data = sys.argv[1] if len(sys.argv) > 1 else "../data"
    assets = sys.argv[2] if len(sys.argv) > 2 else "assets"
    prepare_mask(os.path.join(data, "don_bosco_mascara.png"),
                 os.path.join(assets, "don_bosco_mascara.png"))
    prepare_signature(os.path.join(data, "Don-Bosco-firma.jpg"),
                      os.path.join(assets, "don_bosco_firma.png"))
