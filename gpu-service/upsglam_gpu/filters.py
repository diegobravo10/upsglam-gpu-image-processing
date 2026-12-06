"""Registro de filtros UPSGlam: parámetros + orquestación de kernels.

Cada runner recibe (rc: RunContext, img: (H,W,3) uint8, p: params validados)
y devuelve (imagen_salida, raw_float_o_None, extra_dict).
"""
from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Callable

import numpy as np

from . import assets
from .params import Param, ParamSet

i32, f32 = np.int32, np.float32
BORDERS = {"replicar": 0, "espejo": 1, "cero": 2}
_NULL = np.intp(0)


def _rgb(color) -> tuple:
    return tuple(f32(c) for c in color)


@dataclass(frozen=True)
class FilterSpec:
    code: str
    name: str
    category: str           # "convolución" | "transformación" | "composición" | mezcla
    official: bool          # cuenta dentro de los 6 filtros evaluados
    description: str
    params: ParamSet
    runner: Callable

    def to_dict(self) -> dict:
        return {"code": self.code, "name": self.name, "category": self.category,
                "official": self.official, "description": self.description,
                "params": [p.to_dict() for p in self.params.params]}


def _border_param() -> Param:
    return Param("borde", "choice", "replicar", "Tratamiento de bordes", choices=tuple(BORDERS))


# ---------------------------------------------------------------------------
# Convoluciones genéricas
# ---------------------------------------------------------------------------
def _convolve_rgb(rc, img, mask, border) -> tuple[np.ndarray, np.ndarray | None]:
    W, H = rc.W, rc.H
    k = mask.shape[0]
    src = rc.upload(img)
    raw = rc.alloc(W * H * 3 * 4)
    out = rc.alloc(W * H * 3)
    rc.set_mask(mask)
    rc.launch("conv2d_u8_f32", src, raw, i32(W), i32(H), i32(3), i32(k), i32(border))
    rc.launch("f32_to_u8", raw, out, i32(W), i32(H), i32(3), i32(3), f32(1), f32(0), i32(0))
    res = rc.download(out, (H, W, 3), np.uint8)
    raw_h = rc.download(raw, (H, W, 3), np.float32) if rc.want_raw else None
    return res, raw_h


def mean_mask(k: int) -> np.ndarray:
    return np.full((k, k), 1.0 / (k * k), np.float32)


def sharpen_mask(amount: float, neighbors: int) -> np.ndarray:
    a = amount
    if neighbors == 4:
        return np.array([[0, -a, 0], [-a, 1 + 4 * a, -a], [0, -a, 0]], np.float32)
    return np.array([[-a, -a, -a], [-a, 1 + 8 * a, -a], [-a, -a, -a]], np.float32)


def laplacian_mask(neighbors: int) -> np.ndarray:
    if neighbors == 4:
        return np.array([[0, 1, 0], [1, -4, 1], [0, 1, 0]], np.float32)
    return np.array([[1, 1, 1], [1, -8, 1], [1, 1, 1]], np.float32)


def run_media(rc, img, p):
    out, raw = _convolve_rgb(rc, img, mean_mask(p["k"]), BORDERS[p["borde"]])
    return out, raw, {}


def run_nitidez(rc, img, p):
    out, raw = _convolve_rgb(rc, img, sharpen_mask(p["intensidad"], int(p["vecinos"])),
                             BORDERS[p["borde"]])
    return out, raw, {}


def run_laplaciano(rc, img, p):
    W, H = rc.W, rc.H
    src = rc.upload(img)
    gray = rc.alloc(W * H)
    raw = rc.alloc(W * H * 4)
    out = rc.alloc(W * H * 3)
    rc.set_mask(laplacian_mask(int(p["vecinos"])))
    rc.launch("rgb_to_gray_u8", src, gray, i32(W), i32(H))
    rc.launch("conv2d_u8_f32", gray, raw, i32(W), i32(H), i32(1), i32(3), i32(BORDERS[p["borde"]]))
    absmode, offset = (1, 0.0) if p["modo"] == "absoluto" else (0, 128.0)
    rc.launch("f32_to_u8", raw, out, i32(W), i32(H), i32(1), i32(3),
              f32(p["ganancia"]), f32(offset), i32(absmode))
    res = rc.download(out, (H, W, 3), np.uint8)
    raw_h = rc.download(raw, (H, W), np.float32) if rc.want_raw else None
    return res, raw_h, {}


# ---------------------------------------------------------------------------
# Montaje Don Bosco sobre el rostro
BOSCO_STYLES = {"color": 2, "poster": 0, "fusion": 1}

def _bosco_overlay(rc, buf, bx, by, bw, bh, opacity, outline_px, mode, fade_start, scene_luma):
    W, H = rc.W, rc.H
    asset, aw, ah = rc.engine.bosco_device()
    pad = outline_px + 2
    rx0 = max(0, int(math.floor(bx - pad)))
    ry0 = max(0, int(math.floor(by - pad)))
    rx1 = min(W, int(math.ceil(bx + bw + pad)))
    ry1 = min(H, int(math.ceil(by + bh + pad)))
    rw, rh = rx1 - rx0, ry1 - ry0
    if rw <= 0 or rh <= 0:
        return
    rc.launch("overlay_bosco", buf, i32(W), i32(H), asset, i32(aw), i32(ah),
              f32(bx), f32(by), f32(bw), f32(bh), i32(rx0), i32(ry0), i32(rw), i32(rh),
              *_rgb(assets.NAVY), *_rgb(assets.GOLD),
              f32(opacity), f32(outline_px), i32(mode), f32(fade_start), f32(scene_luma),
              w=rw, h=rh)

# ---------------------------------------------------------------------------
SKIN_CELL_ON = 0.35      # fracción mínima de piel para que una celda cuente


def _components(on: np.ndarray) -> list[list[tuple[int, int]]]:
    """Componentes 4-conexas de un mapa booleano pequeño (celdas de ~16 px)."""
    gh, gw = on.shape
    seen = np.zeros_like(on, bool)
    comps = []
    for y0, x0 in zip(*np.nonzero(on)):
        if seen[y0, x0]:
            continue
        stack, comp = [(y0, x0)], []
        seen[y0, x0] = True
        while stack:
            y, x = stack.pop()
            comp.append((y, x))
            for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                if 0 <= ny < gh and 0 <= nx < gw and on[ny, nx] and not seen[ny, nx]:
                    seen[ny, nx] = True
                    stack.append((ny, nx))
        comps.append(comp)
    return comps


def _head_from_component(comp, frac, cw, ch):
    """Recorre la mancha desde arriba: la cabeza termina cuando la mancha se
    ensancha (hombros/ropa) o ya mide ~1.6 anchos de alto (cuello)."""
    rows: dict[int, list[int]] = {}
    for y, x in comp:
        rows.setdefault(y, []).append(x)
    top = min(rows)
    maxw, cells, last = 0.0, [], top
    for y in range(top, max(rows) + 1):
        xs = rows.get(y, [])
        width = sum(frac[y, x] for x in xs) * cw       # ancho de piel en la fila (px)
        height = (y - top + 1) * ch
        # (las 2 primeras filas son la coronilla: se ensanchan sin ser hombros)
        if y - top >= 2 and height > 0.9 * maxw and (width > 1.35 * maxw or height > 1.6 * maxw):
            break
        if width < 0.5 * cw and maxw > 0:
            break
        maxw = max(maxw, width)
        cells += [(y, x) for x in xs]
        last = y
    if not cells or maxw <= 0:
        return None
    wts = np.array([frac[y, x] for y, x in cells])
    xs = np.array([(x + 0.5) * cw for _, x in cells])
    cx = float((xs * wts).sum() / wts.sum())
    height = (last - top + 1) * ch
    area = float(wts.sum()) * cw * ch
    return {"cx": cx, "top": top * ch, "w": maxw, "h": height, "area": area,
            "fill": area / (maxw * height), "last_row": last}


def estimate_face(rc, src) -> dict:
    """Detección de piel en GPU (mapa por celdas, reducción en memoria compartida)
    + análisis de la mancha de la cabeza en el host sobre ese mapa pequeño."""
    W, H = rc.W, rc.H
    cw, ch = rc.block[0], rc.block[1]
    gw, gh = math.ceil(W / cw), math.ceil(H / ch)
    grid = rc.alloc(gw * gh * 4)
    rc.launch("skin_grid", src, i32(W), i32(H), grid)
    frac = rc.download(grid, (gh, gw), np.float32)
    S = min(W, H)
    best = None
    for comp in _components(frac > SKIN_CELL_ON):
        if len(comp) < 4:
            continue
        head = _head_from_component(comp, frac, cw, ch)
        if head is None or head["w"] < 0.03 * S or head["w"] > 0.95 * W:
            continue
        # forma de cabeza: más alta que ancha (frente -> mentón/cuello) y compacta
        if not (0.75 <= head["h"] / head["w"] <= 2.2) or head["fill"] < 0.45:
            continue
        head["score"] = head["area"] * (1.0 - head["top"] / H) ** 2      # la cabeza va arriba
        if head["last_row"] >= frac.shape[0] - 1:
            head["score"] *= 0.25            # sigue fuera del cuadro: torso/ropa, no cabeza
        if best is None or head["score"] > best["score"]:
            best = head
    if best is None:
        return {"method": "fallback", "cx": 0.5 * W, "cy": 0.42 * H, "w": 0.30 * S,
                "skin_pixels": 0}
    # el ancho de piel incluye las orejas: ~0.9 = de mejilla a mejilla.
    # El centro del rostro (entre línea del cabello y mentón) está ~0.6 anchos bajo la frente.
    fw = 0.9 * best["w"]
    return {"method": "auto", "cx": float(best["cx"]), "cy": float(best["top"] + 0.6 * best["w"]),
            "w": float(fw), "skin_pixels": int(best["area"])}


def run_montaje(rc, img, p):
    W, H = rc.W, rc.H
    S = min(W, H)
    src = rc.upload(img)                 # única copia H->D: todo lo demás ocurre en la GPU
    if p["rostro_x"] >= 0 and p["rostro_y"] >= 0 and p["rostro_ancho"] > 0:
        face = {"method": "manual", "cx": p["rostro_x"] * W, "cy": p["rostro_y"] * H,
                "w": p["rostro_ancho"] * W}
    else:
        face = estimate_face(rc, src)
    # fondo difuminado: convolución media kxk sobre la imagen ya residente en la GPU
    k = int(p.get("desenfoque_fondo", 9))
    if k < 3:
        k = 3
    if k % 2 == 0:
        k += 1
    raw = rc.alloc(W * H * 3 * 4)
    out = rc.alloc(W * H * 3)
    rc.set_mask(mean_mask(k))
    rc.launch("conv2d_u8_f32", src, raw, i32(W), i32(H), i32(3), i32(k), i32(BORDERS["replicar"]))
    rc.launch("f32_to_u8", raw, out, i32(W), i32(H), i32(3), i32(3), f32(1), f32(0), i32(0))
    # restituir el rostro nítido (elipse) copiando de src a out, en la GPU
    fw = face["w"]
    fh = fw * 1.3
    rc.launch("face_restore", out, src, i32(W), i32(H), f32(face["cx"]), f32(face["cy"]),
              f32(fw * 0.62 + 1e-6), f32(fh * 0.62 + 1e-6))
    # luminancia media de la escena: reducción por bloques en memoria compartida
    gw, gh = math.ceil(W / rc.block[0]), math.ceil(H / rc.block[1])
    partial = rc.alloc(gw * gh * 4)
    rc.launch("luma_partial", src, i32(W), i32(H), partial)
    scene_luma = float(rc.download(partial, (gh, gw), np.float32).sum(dtype=np.float64)) / (W * H * 255.0)

    if p["foco"] > 0:
        rc.launch("face_spotlight", out, i32(W), i32(H), f32(face["cx"]), f32(face["cy"]),
                  f32(fw * 0.62), f32(fh * 0.62), f32(p["foco"]),
                  *_rgb(assets.NAVY), *_rgb(assets.GOLD))
    _, aw, ah = rc.engine.bosco_device()
    ref = assets.BOSCO_FACE
    bw = fw / ref["w"] * p["escala"]
    bh = bw * ah / aw
    bx = face["cx"] - ref["cx"] * bw
    by = face["cy"] - ref["cy"] * bh
    mode = BOSCO_STYLES[p["estilo"]]
    outline = max(1.5, min(0.006 * S, 0.025 * bw)) if p["contorno"] else 0.0
    _bosco_overlay(rc, out, bx, by, bw, bh, p["opacidad"], outline, mode, 2.0, scene_luma)
    face = {k: (round(v, 2) if isinstance(v, float) else v) for k, v in face.items()}
    return rc.download(out, (H, W, 3), np.uint8), None, {"face": face, "blur_k": k}


# ---------------------------------------------------------------------------
# Firma de Don Bosco (convolución de realce + sombra gaussiana de la firma)
# ---------------------------------------------------------------------------
def gaussian_mask(k: int, sigma: float | None = None) -> np.ndarray:
    sigma = sigma or k / 4.0
    ax = np.arange(k, dtype=np.float32) - k // 2
    g = np.exp(-(ax * ax) / (2 * sigma * sigma))
    m = np.outer(g, g)
    return (m / m.sum()).astype(np.float32)


# La app y el feed muestran las fotos recortadas (BoxFit.cover) a una proporción
# ancho/alto entre 4:5 y 1.91:1, como Instagram. La firma se coloca dentro de ese
# encuadre centrado para que nunca quede en la zona recortada.
FRAME_MIN_ASPECT, FRAME_MAX_ASPECT = 0.8, 1.91


def visible_frame(W: int, H: int) -> tuple[float, float, float, float]:
    aspect = W / H
    if aspect < FRAME_MIN_ASPECT:
        fh = W / FRAME_MIN_ASPECT
        return 0.0, (H - fh) / 2, float(W), fh
    if aspect > FRAME_MAX_ASPECT:
        fw = H * FRAME_MAX_ASPECT
        return (W - fw) / 2, 0.0, fw, float(H)
    return 0.0, 0.0, float(W), float(H)


SIGNATURE_COLORS = {"dorado": assets.GOLD, "blanco": assets.WHITE, "azul": assets.NAVY}
SIGNATURE_POSITIONS = ("inferior_derecha", "inferior_izquierda", "inferior_centro",
                       "superior_derecha")


def run_firma(rc, img, p):
    W, H = rc.W, rc.H
    S = min(W, H)
    # 1) foto: convolución de realce (nitidez 3x3) -> buffer de trabajo uint8
    src = rc.upload(img)
    raw = rc.alloc(W * H * 3 * 4)
    out = rc.alloc(W * H * 3)
    rc.set_mask(sharpen_mask(p["realce"], 4))
    rc.launch("conv2d_u8_f32", src, raw, i32(W), i32(H), i32(3), i32(3), i32(BORDERS["espejo"]))
    rc.launch("f32_to_u8", raw, out, i32(W), i32(H), i32(3), i32(3), f32(1), f32(0), i32(0))

    # 2) caja de la firma, dentro del encuadre que la app muestra (4:5 .. 1.91:1)
    sig, aw, ah = rc.engine.firma_device()
    fx0, fy0, fw, fh = visible_frame(W, H)
    pos = p["posicion"]
    bw = p["tamano"] * fw
    bh = bw * ah / aw
    margin = 0.045 * min(fw, fh)
    top = pos.startswith("superior")
    bx = fx0 + {"inferior_izquierda": margin,
                "inferior_centro": (fw - bw) / 2}.get(pos, fw - bw - margin)
    by = fy0 + (margin if top else fh - bh - margin)

    # 3) velo degradado hacia el borde de la firma (legibilidad)
    if p["velo"] > 0:
        extent = min(0.6, (bh + 3.5 * margin) / fh)
        rc.launch("edge_scrim", out, i32(W), i32(H), f32(fy0), f32(fh), f32(extent),
                  f32(p["velo"]), i32(top), *_rgb(assets.NAVY))

    # 4) sombra = firma convolucionada con gaussiana k×k en GPU (en el espacio del recurso)
    ks = int(p["sombra_k"])
    shadow_raw = rc.alloc(aw * ah * 4)
    shadow = rc.alloc(aw * ah)
    rc.set_mask(gaussian_mask(ks))
    rc.launch("conv2d_u8_f32", sig, shadow_raw, i32(aw), i32(ah), i32(1), i32(ks),
              i32(BORDERS["cero"]), w=aw, h=ah)
    rc.launch("f32_to_u8", shadow_raw, shadow, i32(aw), i32(ah), i32(1), i32(1),
              f32(1.6), f32(0), i32(0), w=aw, h=ah)

    # 5) composición de sombra + trazo en la región de la firma
    off = max(1.0, 0.004 * S)
    pad = off + ks * bw / aw
    rx0, ry0 = max(0, int(bx - pad)), max(0, int(by - pad))
    rx1, ry1 = min(W, int(math.ceil(bx + bw + pad))), min(H, int(math.ceil(by + bh + pad)))
    color = SIGNATURE_COLORS[p["color"]]
    rc.launch("overlay_signature", out, i32(W), i32(H), sig, shadow, i32(aw), i32(ah),
              f32(bx), f32(by), f32(bw), f32(bh), i32(rx0), i32(ry0),
              i32(rx1 - rx0), i32(ry1 - ry0), *_rgb(color), f32(p["opacidad"]),
              f32(off), f32(off), f32(0.0 if p["color"] == "azul" else 0.85),
              w=rx1 - rx0, h=ry1 - ry0)
    box = {"x": round(bx, 1), "y": round(by, 1), "w": round(bw, 1), "h": round(bh, 1)}
    return rc.download(out, (H, W, 3), np.uint8), None, {"firma": box, "sombra_k": ks}


# ---------------------------------------------------------------------------
# Cómic / pop-art
# ---------------------------------------------------------------------------
def _sobel(rc, src, with_angle=False):
    W, H = rc.W, rc.H
    gray = rc.alloc(W * H)
    mag = rc.alloc(W * H * 4)
    ang = rc.alloc(W * H * 4) if with_angle else None
    rc.launch("rgb_to_gray_u8", src, gray, i32(W), i32(H))
    rc.launch("sobel_u8", gray, mag, ang if ang is not None else _NULL, i32(W), i32(H), i32(0))
    return mag, ang


def run_comic(rc, img, p):
    W, H = rc.W, rc.H
    src = rc.upload(img)
    out = rc.alloc(W * H * 3)
    mag, _ = _sobel(rc, src)
    cell = p["punto"] if p["punto"] > 0 else max(4.0, min(W, H) / 120)
    rc.launch("comic", src, mag, out, i32(W), i32(H), i32(p["niveles"]), f32(p["umbral_borde"]),
              f32(cell), f32(p["saturacion"]), f32(p["tinta"]))
    return rc.download(out, (H, W, 3), np.uint8), None, {"dot_cell_px": round(cell, 2)}


# ---------------------------------------------------------------------------
# Extras (fuera de los 6 evaluados)
# ---------------------------------------------------------------------------
def run_glitch(rc, img, p):
    W, H = rc.W, rc.H
    src = rc.upload(img)
    out = rc.alloc(W * H * 3)
    shift = max(1, int(p["desplazamiento"] * W / 100))
    band = max(2, int(H / p["bandas"]))
    rc.launch("glitch", src, out, i32(W), i32(H), i32(shift), i32(band), f32(p["probabilidad"]),
              np.uint32(p["semilla"]), f32(p["barrido"]))
    return rc.download(out, (H, W, 3), np.uint8), None, {}


def run_neon(rc, img, p):
    W, H = rc.W, rc.H
    src = rc.upload(img)
    mag, ang = _sobel(rc, src, with_angle=True)
    mag8 = rc.alloc(W * H)
    glow = rc.alloc(W * H * 4)
    out = rc.alloc(W * H * 3)
    k = int(p["resplandor"])
    rc.set_mask(mean_mask(k))
    rc.launch("f32_to_u8", mag, mag8, i32(W), i32(H), i32(1), i32(1), f32(1), f32(0), i32(0))
    rc.launch("conv2d_u8_f32", mag8, glow, i32(W), i32(H), i32(1), i32(k), i32(0))
    rc.launch("neon", src, mag, ang, glow, out, i32(W), i32(H), f32(p["fondo"]), f32(p["ganancia"]))
    return rc.download(out, (H, W, 3), np.uint8), None, {}


# ---------------------------------------------------------------------------
# Registro
# ---------------------------------------------------------------------------
_SPECS = [
    FilterSpec("media", "Media (desenfoque)", "convolución", True,
               "Promedio de la vecindad k×k con máscara de coeficientes 1/k².",
               ParamSet((Param("k", "int", 5, "Tamaño de la máscara (impar)", 3, 15, odd=True),
                         _border_param())), run_media),
    FilterSpec("nitidez", "Nitidez", "convolución", True,
               "Realce: identidad + a·(−laplaciano). La suma de coeficientes es 1.",
               ParamSet((Param("intensidad", "float", 1.0, "Factor a del realce", 0.1, 5.0),
                         Param("vecinos", "choice", "4", "Vecindad 4 u 8", choices=("4", "8")),
                         _border_param())), run_nitidez),
    FilterSpec("laplaciano", "Laplaciano (bordes)", "convolución", True,
               "Segunda derivada sobre escala de grises. Visualización |v|·g o v·g+128.",
               ParamSet((Param("vecinos", "choice", "8", "Vecindad 4 u 8", choices=("4", "8")),
                         Param("modo", "choice", "absoluto", "Visualización",
                               choices=("absoluto", "desplazado")),
                         Param("ganancia", "float", 2.0, "Multiplicador de visualización", 0.1, 10.0),
                         _border_param())), run_laplaciano),
    FilterSpec("montaje_don_bosco", "Montaje Don Bosco", "composición + transformación geométrica", True,
               "Detecta el rostro (piel + reducción paralela en GPU) o usa la caja enviada "
               "por la app, y monta la máscara de Don Bosco escalada con contorno dorado, "
               "foco y fondo desenfocado.",
               ParamSet((Param("rostro_x", "float", -1.0, "Centro X del rostro (0..1)", 0.0, 1.0,
                               allow_auto=True),
                         Param("rostro_y", "float", -1.0, "Centro Y del rostro (0..1)", 0.0, 1.0,
                               allow_auto=True),
                         Param("rostro_ancho", "float", -1.0, "Ancho del rostro (0..1 del ancho)",
                               0.02, 1.0, allow_auto=True),
                         Param("estilo", "choice", "color", "Estilo de la máscara",
                               choices=tuple(BOSCO_STYLES)),
                         Param("opacidad", "float", 1.0, "Opacidad de la máscara", 0.0, 1.0),
                         Param("escala", "float", 1.15, "Escala relativa al rostro", 0.5, 2.0),
                         Param("contorno", "bool", True, "Contorno dorado"),
                         Param("foco", "float", 0.6, "Viñeta y halo alrededor del rostro", 0.0, 1.0),
                         Param("desenfoque_fondo", "int", 9, "Desenfoque de fondo (convolución kxk, impar)", 3, 31, odd=True))),
               run_montaje),
    FilterSpec("firma_don_bosco", "Firma Don Bosco", "convolución + composición", True,
               "Realce por convolución 3×3 y la firma de Don Bosco con sombra suave "
               "(la firma convolucionada con una gaussiana en GPU) sobre un velo degradado.",
               ParamSet((Param("realce", "float", 0.35, "Intensidad del realce (nitidez)", 0.0, 3.0),
                         Param("posicion", "choice", "inferior_derecha", "Posición de la firma",
                               choices=SIGNATURE_POSITIONS),
                         Param("color", "choice", "dorado", "Color de la firma",
                               choices=tuple(SIGNATURE_COLORS)),
                         Param("tamano", "float", 0.48, "Ancho de la firma (fracción del ancho)",
                               0.15, 0.9),
                         Param("opacidad", "float", 0.95, "Opacidad de la firma", 0.0, 1.0),
                         Param("velo", "float", 0.6, "Velo degradado bajo la firma", 0.0, 1.0),
                         Param("sombra_k", "int", 9, "Desenfoque de la sombra (gaussiana kxk, impar)",
                               3, 31, odd=True))),
               run_firma),
    FilterSpec("comic", "Cómic pop-art", "convolución (Sobel) + transformación de color", True,
               "Saturación y posterización, semitono a 45° y tinta negra en bordes Sobel.",
               ParamSet((Param("niveles", "int", 5, "Niveles de posterización por canal", 2, 16),
                         Param("umbral_borde", "float", 120.0, "Umbral de magnitud Sobel", 10.0, 1000.0),
                         Param("punto", "float", -1.0, "Celda del semitono en px (-1 auto)", 2.0, 64.0,
                               allow_auto=True),
                         Param("saturacion", "float", 1.4, "Factor de saturación", 0.0, 3.0),
                         Param("tinta", "float", 1.0, "Intensidad de la tinta", 0.0, 1.0))),
               run_comic),
    FilterSpec("glitch", "Glitch", "transformación", False,
               "Bandas desplazadas, separación RGB, líneas de barrido (extra).",
               ParamSet((Param("desplazamiento", "float", 1.2, "Separación RGB (% del ancho)", 0.0, 10.0),
                         Param("bandas", "int", 40, "Número de bandas", 4, 400),
                         Param("probabilidad", "float", 0.25, "Prob. de banda alterada", 0.0, 1.0),
                         Param("semilla", "int", 7, "Semilla", 0, 1_000_000),
                         Param("barrido", "float", 0.18, "Oscurecimiento de líneas", 0.0, 1.0))),
               run_glitch),
    FilterSpec("neon", "Neón", "convolución + transformación", False,
               "Bordes coloreados por orientación con resplandor (extra).",
               ParamSet((Param("resplandor", "int", 9, "Tamaño del resplandor (impar)", 3, 15, odd=True),
                         Param("fondo", "float", 0.25, "Brillo de la foto de fondo", 0.0, 1.0),
                         Param("ganancia", "float", 1.2, "Ganancia de bordes", 0.1, 5.0))),
               run_neon),
]

FILTERS: dict[str, FilterSpec] = {s.code: s for s in _SPECS}
OFFICIAL_FILTERS = [s.code for s in _SPECS if s.official]
