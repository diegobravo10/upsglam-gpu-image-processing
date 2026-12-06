"""Resultado de referencia VALIDADO del escenario de carga (sin carga concurrente).

Para cada imagen del escenario (una por cuenta de prueba) hace el flujo completo de la
app, de forma secuencial y sin otra carga:
  login (Supabase Auth) -> POST /api/process (WebFlux -> Storage -> PyCUDA -> Storage -> BD)
  -> GET de la URL firmada del resultado (Supabase Storage)
y lo repite DOS veces para comprobar que el resultado es determinista (mismo SHA-256).

Valida: estado DONE, userId = cuenta que envió, filtro, dimensiones, métricas GPU no nulas,
total de hilos = Σ hilos de cada lanzamiento, y que el resultado difiere de la entrada.
Guarda load-tests/data/expected/*.jpg y load-tests/data/expected.json, que k6 usa para
verificar cada resultado bajo carga.

Uso: py load-tests/scripts/make_reference.py
"""
from __future__ import annotations

import hashlib
import io
import json
import math

import httpx
from PIL import Image

from common import DATA_DIR, USERS_FILE, api_url, load_env, login, test_password

SCENARIO = {"filter": "firma_don_bosco", "params": {}, "output_format": "jpeg",
            "width": 1280, "height": 960}


def process(env, token, img_path):
    with open(img_path, "rb") as f:
        r = httpx.post(f"{api_url(env)}/api/process", headers={"Authorization": f"Bearer {token}"},
                       files={"image": (img_path.name, f, "image/jpeg")},
                       data={"filter": SCENARIO["filter"], "params": json.dumps(SCENARIO["params"]),
                             "output_format": SCENARIO["output_format"]}, timeout=180)
    r.raise_for_status()
    body = r.json()
    dl = httpx.get(body["resultUrl"], timeout=60)
    dl.raise_for_status()
    return body, dl.content


def main():
    env = load_env()
    users = json.loads(USERS_FILE.read_text(encoding="utf-8"))
    images = sorted((DATA_DIR / "images").glob("*.jpg"))
    assert len(images) >= len(users), "ejecute make_dataset.py"
    exp_dir = DATA_DIR / "expected"
    exp_dir.mkdir(parents=True, exist_ok=True)
    out = {"scenario": SCENARIO, "images": {}}
    for u, img in zip(users, images):
        tok = login(env, u["email"], test_password(env))["access_token"]
        hashes, body = [], None
        for _ in range(2):
            body, data = process(env, tok, img)
            hashes.append(hashlib.sha256(data).hexdigest())
        m = body["metrics"]
        launches = m.get("launches") or []
        res = Image.open(io.BytesIO(data))
        checks = {
            "status_DONE": body["status"] == "DONE",
            "userId_correcto": body["userId"] == u["id"],
            "filtro_correcto": body["filter"] == SCENARIO["filter"],
            "dimensiones": res.size == (SCENARIO["width"], SCENARIO["height"]) and
                           (m["width"], m["height"]) == res.size,
            "metricas_no_nulas": all(m.get(k) is not None for k in
                                     ("block", "grid", "totalThreads", "gpuTimeMs", "kernelLaunches")),
            "hilos=suma_lanzamientos": bool(launches) and
                m["totalThreads"] == sum(math.prod(l["block"]) * math.prod(l["grid"]) for l in launches),
            "determinista_2_ejecuciones": hashes[0] == hashes[1],
            "difiere_de_la_entrada": hashlib.sha256(img.read_bytes()).hexdigest() != hashes[0],
        }
        ok = all(checks.values())
        (exp_dir / f"{img.stem}.jpg").write_bytes(data)
        out["images"][img.name] = {"user_index": u["index"], "user_id": u["id"], "sha256": hashes[0],
                                   "bytes": len(data), "request_ids": body["requestId"],
                                   "gpu_time_ms": m["gpuTimeMs"], "checks": checks, "valid": ok}
        print(f"{img.name:34s} {u['email']:26s} sha={hashes[0][:12]} gpu={m['gpuTimeMs']} ms  "
              f"{'VALIDADO' if ok else 'FALLA ' + str([k for k, v in checks.items() if not v])}")
    (DATA_DIR / "expected.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    if not all(v["valid"] for v in out["images"].values()):
        raise SystemExit("La referencia NO quedó validada")
    print("-> load-tests/data/expected.json")


if __name__ == "__main__":
    main()
