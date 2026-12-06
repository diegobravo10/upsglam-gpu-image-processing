"""Pruebas de corrección de los filtros GPU con entradas pequeñas de resultado conocido.

Se comparan los valores float32 ANTES del recorte a 8 bits (want_raw=True) cuando
el filtro es una convolución. La referencia NumPy solo existe para las pruebas.
Ejecutar:  python -m pytest -v
"""
import math

import numpy as np
import pytest

from upsglam_gpu import (GpuEngine, InvalidImageError, InvalidParamsError, UnknownFilterError)
from upsglam_gpu import assets
from upsglam_gpu.filters import laplacian_mask, mean_mask, sharpen_mask


@pytest.fixture(scope="module")
def eng():
    e = GpuEngine()
    yield e
    e.close()


def gray_img(values: np.ndarray) -> np.ndarray:
    """Imagen RGB con los tres canales iguales (gris exacto)."""
    v = np.asarray(values, dtype=np.uint8)
    return np.repeat(v[:, :, None], 3, axis=2).copy()


def ref_conv(img2d: np.ndarray, mask: np.ndarray, border: str) -> np.ndarray:
    """Convolución de referencia (correlación, como el kernel) en float64."""
    k = mask.shape[0]
    r = k // 2
    mode = {"replicar": "edge", "espejo": "reflect", "cero": "constant"}[border]
    p = np.pad(img2d.astype(np.float64), r, mode=mode)
    out = np.zeros(img2d.shape, np.float64)
    for j in range(k):
        for i in range(k):
            out += mask[j, i] * p[j:j + img2d.shape[0], i:i + img2d.shape[1]]
    return out


# ---------------------------------------------------------------- media
def test_media_impulso(eng):
    a = np.zeros((9, 9), np.uint8)
    a[4, 4] = 90
    res = eng.run("media", gray_img(a), {"k": 3}, want_raw=True)
    raw = res.raw[..., 0]
    assert np.allclose(raw[3:6, 3:6], 10.0, atol=1e-4)      # 90/9 en la vecindad 3x3
    assert raw[0, 0] == 0 and raw[4, 6] == 0
    assert res.image[4, 4, 0] == 10


def test_media_constante_bordes(eng):
    img = gray_img(np.full((8, 8), 77))
    for borde in ("replicar", "espejo"):
        raw = eng.run("media", img, {"k": 5, "borde": borde}, want_raw=True).raw
        assert np.allclose(raw, 77.0, atol=1e-3), borde
    raw = eng.run("media", img, {"k": 3, "borde": "cero"}, want_raw=True).raw[..., 0]
    assert math.isclose(raw[0, 0], 77 * 4 / 9, rel_tol=1e-5)     # esquina: 4 de 9 vecinos


@pytest.mark.parametrize("borde", ["replicar", "espejo", "cero"])
@pytest.mark.parametrize("k", [3, 7])
def test_media_vs_referencia_dimensiones_irregulares(eng, borde, k):
    rng = np.random.default_rng(k)
    a = rng.integers(0, 256, (23, 37), dtype=np.uint8)       # no múltiplo de 16
    raw = eng.run("media", gray_img(a), {"k": k, "borde": borde}, want_raw=True).raw[..., 0]
    assert np.allclose(raw, ref_conv(a, mean_mask(k), borde), atol=1e-3)


# ---------------------------------------------------------------- nitidez
def test_nitidez_impulso_y_constante(eng):
    a = np.full((8, 8), 50, np.uint8)
    raw = eng.run("nitidez", gray_img(a), {"intensidad": 1.0}, want_raw=True).raw
    assert np.allclose(raw, 50.0, atol=1e-4)                  # suma de coeficientes = 1
    a = np.zeros((9, 9), np.uint8)
    a[4, 4] = 40
    res = eng.run("nitidez", gray_img(a), {"intensidad": 1.0, "vecinos": "4"}, want_raw=True)
    raw = res.raw[..., 0]
    assert math.isclose(raw[4, 4], 200.0, abs_tol=1e-4)       # (1+4a)*40
    assert math.isclose(raw[3, 4], -40.0, abs_tol=1e-4)       # -a*40 (antes del recorte)
    assert res.image[3, 4, 0] == 0 and res.image[4, 4, 0] == 200


def test_nitidez_vs_referencia(eng):
    rng = np.random.default_rng(3)
    a = rng.integers(0, 256, (20, 31), dtype=np.uint8)
    raw = eng.run("nitidez", gray_img(a), {"intensidad": 0.7, "vecinos": "8", "borde": "espejo"},
                  want_raw=True).raw[..., 0]
    assert np.allclose(raw, ref_conv(a, sharpen_mask(0.7, 8), "espejo"), atol=1e-3)


# ---------------------------------------------------------------- laplaciano
def test_laplaciano_impulso(eng):
    a = np.zeros((9, 9), np.uint8)
    a[4, 4] = 30
    raw = eng.run("laplaciano", gray_img(a), {"vecinos": "4"}, want_raw=True).raw
    assert raw[4, 4] == -120 and raw[3, 4] == 30 and raw[3, 3] == 0
    raw8 = eng.run("laplaciano", gray_img(a), {"vecinos": "8"}, want_raw=True).raw
    assert raw8[4, 4] == -240 and raw8[3, 3] == 30


def test_laplaciano_bordes_y_visualizacion(eng):
    img = gray_img(np.full((8, 8), 60))
    assert np.all(eng.run("laplaciano", img, {"vecinos": "4"}, want_raw=True).raw == 0)
    raw = eng.run("laplaciano", img, {"vecinos": "4", "borde": "cero"}, want_raw=True).raw
    assert raw[0, 0] == -120 and raw[0, 4] == -60 and raw[4, 4] == 0
    a = np.zeros((9, 9), np.uint8)
    a[4, 4] = 30
    out = eng.run("laplaciano", gray_img(a), {"vecinos": "4", "ganancia": 1.0}).image
    assert out[4, 4, 0] == 120 and out[3, 4, 0] == 30           # |v|
    out = eng.run("laplaciano", gray_img(a), {"vecinos": "4", "modo": "desplazado",
                                               "ganancia": 1.0}).image
    assert out[4, 4, 0] == 8 and out[3, 4, 0] == 158            # v + 128


def test_laplaciano_vs_referencia(eng):
    rng = np.random.default_rng(5)
    a = rng.integers(0, 256, (17, 29), dtype=np.uint8)
    raw = eng.run("laplaciano", gray_img(a), {"vecinos": "8", "borde": "replicar"}, want_raw=True).raw
    assert np.allclose(raw, ref_conv(a, laplacian_mask(8), "replicar"), atol=1e-3)


# ---------------------------------------------------------------- montaje Don Bosco
def synthetic_face(W=320, H=400, cx=160, cy=170, rx=60, ry=78):
    img = np.zeros((H, W, 3), np.uint8)
    img[:] = (40, 70, 120)
    yy, xx = np.mgrid[0:H, 0:W]
    inside = ((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2 <= 1
    img[inside] = (224, 172, 140)                                # tono piel
    return img


def test_montaje_deteccion_automatica(eng):
    res = eng.run("montaje_don_bosco", synthetic_face(), {"foco": 0.0})
    f = res.extra["face"]
    assert f["method"] == "auto"
    assert abs(f["cx"] - 160) < 8
    assert abs(f["w"] - 120) < 0.15 * 120                        # ancho ~ 2*rx


def test_montaje_ignora_cuerpo_bajo_la_cabeza(eng):
    """Ropa de color piel bajo la cabeza (más grande) no debe ganarle al rostro."""
    img = synthetic_face(W=400, H=500, cx=200, cy=120, rx=50, ry=65)
    img[260:, 40:360] = (224, 172, 140)                          # "camisa" color piel
    f = eng.run("montaje_don_bosco", img, {"foco": 0.0}).extra["face"]
    assert f["method"] == "auto"
    assert abs(f["cx"] - 200) < 12 and f["cy"] < 200             # en la cabeza, no en el torso
    assert abs(f["w"] - 100) < 0.25 * 100


def test_montaje_sin_rostro_usa_respaldo(eng):
    img = np.zeros((200, 200, 3), np.uint8)
    img[:] = (30, 90, 200)
    assert eng.run("montaje_don_bosco", img).extra["face"]["method"] == "fallback"


def test_montaje_manual_solo_afecta_region(eng):
    img = np.full((400, 400, 3), 128, np.uint8)
    res = eng.run("montaje_don_bosco", img, {"rostro_x": 0.25, "rostro_y": 0.25,
                                             "rostro_ancho": 0.15, "foco": 0.0})
    assert res.extra["face"]["method"] == "manual"
    assert np.array_equal(res.image[300:, 300:], img[300:, 300:])  # lejos del rostro
    assert not np.array_equal(res.image[60:140, 60:140], img[60:140, 60:140])


def test_montaje_estilos(eng):
    img = synthetic_face()
    outs = [eng.run("montaje_don_bosco", img, {"estilo": e, "foco": 0.0}).image
            for e in ("color", "poster", "fusion")]
    assert not np.array_equal(outs[0], outs[1]) and not np.array_equal(outs[1], outs[2])


def test_montaje_todo_en_gpu(eng):
    """Restitución del rostro y luminancia son kernels; la imagen sube UNA sola vez."""
    res = eng.run("montaje_don_bosco", synthetic_face())
    kernels = [l["kernel"] for l in res.metrics["launches"]]
    assert kernels == ["skin_grid", "conv2d_u8_f32", "f32_to_u8", "face_restore",
                       "luma_partial", "face_spotlight", "overlay_bosco"]


def _ctx(eng, W, H):
    from upsglam_gpu.engine import RunContext
    return RunContext(eng, W, H, eng.default_block)


@pytest.mark.parametrize("W,H", [(53, 37), (320, 241)])           # incluye bloques incompletos
def test_luma_partial_igual_a_numpy(eng, W, H):
    rng = np.random.default_rng(7)
    img = rng.integers(0, 256, (H, W, 3), dtype=np.uint8)
    rc = _ctx(eng, W, H)
    try:
        src = rc.upload(img)
        gw, gh = math.ceil(W / rc.block[0]), math.ceil(H / rc.block[1])
        part = rc.alloc(gw * gh * 4)
        rc.launch("luma_partial", src, np.int32(W), np.int32(H), part)
        got = rc.download(part, (gh, gw), np.float32).sum(dtype=np.float64)
    finally:
        rc.free_all()
    ref = (img.astype(np.float64) @ np.array([0.299, 0.587, 0.114])).sum()
    assert got == pytest.approx(ref, rel=1e-5)


def test_face_restore_copia_solo_la_elipse(eng):
    W, H, cx, cy, rx, ry = 97, 83, 41.3, 37.7, 22.6, 29.4
    rng = np.random.default_rng(3)
    src_img = rng.integers(0, 256, (H, W, 3), dtype=np.uint8)
    dst_img = np.zeros_like(src_img)
    rc = _ctx(eng, W, H)
    try:
        src, dst = rc.upload(src_img), rc.upload(dst_img)
        rc.launch("face_restore", dst, src, np.int32(W), np.int32(H), np.float32(cx),
                  np.float32(cy), np.float32(rx), np.float32(ry))
        out = rc.download(dst, (H, W, 3), np.uint8)
    finally:
        rc.free_all()
    yy, xx = np.mgrid[0:H, 0:W]
    d = ((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2
    inside, outside = d < 1 - 1e-4, d > 1 + 1e-4            # se excluye el borde exacto
    assert np.array_equal(out[inside], src_img[inside])
    assert not out[outside].any()


# ---------------------------------------------------------------- firma Don Bosco
def test_firma_solo_afecta_borde_inferior(eng):
    img = np.full((300, 400, 3), 128, np.uint8)
    res = eng.run("firma_don_bosco", img)
    b = res.extra["firma"]
    assert b["y"] > 150 and b["x"] > 150                         # esquina inferior derecha
    assert np.array_equal(res.image[:100], img[:100])            # gris plano: realce = identidad
    region = res.image[int(b["y"]):int(b["y"] + b["h"]), int(b["x"]):int(b["x"] + b["w"])]
    gold = (region[..., 0] > 180) & (region[..., 2] < 120)
    assert gold.sum() > 50                                       # trazo dorado visible


def test_firma_dentro_del_encuadre_visible_en_vertical(eng):
    img = np.full((1280, 720, 3), 128, np.uint8)                 # 9:16, la app muestra 4:5
    b = eng.run("firma_don_bosco", img).extra["firma"]
    fy0 = (1280 - 720 / 0.8) / 2                                 # 190 px recortados arriba/abajo
    assert b["y"] >= fy0 and b["y"] + b["h"] <= 1280 - fy0


def test_firma_superior_y_sin_velo(eng):
    img = np.full((300, 400, 3), 128, np.uint8)
    res = eng.run("firma_don_bosco", img, {"posicion": "superior_derecha", "velo": 0.0})
    assert res.extra["firma"]["y"] < 50
    assert np.array_equal(res.image[200:], img[200:])


# ---------------------------------------------------------------- cómic
def test_comic_posterizacion_plana(eng):
    img = np.zeros((32, 32, 3), np.uint8)
    img[:, :16] = 250
    img[:, 16:] = 10
    out = eng.run("comic", img, {"niveles": 2, "saturacion": 1.0, "tinta": 0.0}).image
    assert np.all(out[:, :8] == 255)                             # claro -> 255, sin semitono
    assert np.all(out[:, 24:] == 0)                              # oscuro -> 0


def test_comic_tinta_en_borde(eng):
    img = np.zeros((32, 32, 3), np.uint8)
    img[:, :16] = 250
    out = eng.run("comic", img, {"niveles": 2, "saturacion": 1.0, "tinta": 1.0,
                                 "umbral_borde": 100}).image
    assert out[10, 15, 0] == 18 and out[10, 16, 0] == 18         # bordes en tinta


# ---------------------------------------------------------------- métricas
@pytest.mark.parametrize("block", [(16, 16), (32, 8), (8, 8)])
def test_metricas_hilos_y_grid(eng, block):
    img = np.zeros((50, 70, 3), np.uint8)
    m = eng.run("media", img, {"k": 3}, block=block).metrics
    gx, gy = math.ceil(70 / block[0]), math.ceil(50 / block[1])
    assert m["block"] == [block[0], block[1], 1] and m["grid"] == [gx, gy, 1]
    assert m["kernel_launches"] == 2
    assert m["total_threads"] == 2 * gx * gy * block[0] * block[1]
    assert m["gpu_time_ms"] > 0 and m["status"] == "DONE" and m["time_unit"] == "ms"




# ---------------------------------------------------------------- entradas inválidas
def test_errores_de_entrada(eng):
    img = np.zeros((16, 16, 3), np.uint8)
    with pytest.raises(UnknownFilterError):
        eng.run("no_existe", img)
    with pytest.raises(InvalidParamsError):
        eng.run("media", img, {"k": 4})                           # par
    with pytest.raises(InvalidParamsError):
        eng.run("media", img, {"k": 17})                          # fuera de rango
    with pytest.raises(InvalidParamsError):
        eng.run("media", img, {"radio": 3})                       # no permitido
    with pytest.raises(InvalidParamsError):
        eng.run("laplaciano", img, {"vecinos": "6"})
    with pytest.raises(InvalidImageError):
        eng.run("media", np.zeros((16, 16), np.uint8))            # sin canales
    with pytest.raises(InvalidImageError):
        eng.run("media", np.zeros((4, 4, 3), np.uint8))           # demasiado pequeña
    with pytest.raises(InvalidImageError):
        eng.run("media", img, block=(3, 3))                       # bloque inválido


def test_recuperacion_tras_error(eng):
    img = np.full((16, 16, 3), 9, np.uint8)
    with pytest.raises(InvalidParamsError):
        eng.run("media", img, {"k": 2})
    assert eng.run("media", img, {"k": 3}).metrics["status"] == "DONE"


def test_todos_los_filtros_conservan_forma(eng):
    from upsglam_gpu import FILTERS
    img = np.random.default_rng(0).integers(0, 256, (45, 61, 3), dtype=np.uint8)
    for code in FILTERS:
        r = eng.run(code, img)
        assert r.image.shape == img.shape and r.image.dtype == np.uint8, code
