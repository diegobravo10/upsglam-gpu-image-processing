"""Genera las imágenes de entrada del escenario de carga (deterministas).

Escenario fijo: 1280×960 px (4:3, lo que entrega la app tras redimensionar una foto del
celular), JPEG calidad 90. Se generan 8 imágenes DISTINTAS del mismo tamaño, una por
cuenta de prueba, a partir de dos fotos reales del repositorio con transformaciones
geométricas (original, espejo horizontal, espejo vertical, rotación 180°). Todas tienen
el mismo costo de cómputo, pero resultados diferentes: así se puede verificar
automáticamente que cada usuario recibe SU resultado.

Uso: py load-tests/scripts/make_dataset.py
"""
from __future__ import annotations

from PIL import Image, ImageOps

from common import DATA_DIR, ROOT

W, H = 1280, 960
SOURCES = [ROOT / "gpu-service/samples/input/catedral.png",
           ROOT / "data/joven-hombre-barbudo-camisa-rayas_273609-5677.png"]
TRANSFORMS = [("orig", lambda im: im),
              ("espejo_h", ImageOps.mirror),
              ("espejo_v", ImageOps.flip),
              ("rot180", lambda im: im.rotate(180))]


def main():
    out_dir = DATA_DIR / "images"
    out_dir.mkdir(parents=True, exist_ok=True)
    n = 0
    for src in SOURCES:
        base = ImageOps.fit(Image.open(src).convert("RGB"), (W, H), Image.LANCZOS)
        for name, fn in TRANSFORMS:
            n += 1
            path = out_dir / f"img{n:02d}_{src.stem.split('-')[0]}_{name}.jpg"
            fn(base).save(path, "JPEG", quality=90, optimize=False)
            print(path.relative_to(ROOT), path.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
