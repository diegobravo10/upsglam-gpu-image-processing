"""Validación funcional automatizada de UPSGlam contra el sistema desplegado.

Ejecuta las 8 pruebas que pide la rúbrica usando la MISMA API que la app móvil
(Supabase Auth + backend WebFlux + Supabase Storage/Realtime) y el servicio GPU en Docker:

  V1 Filtros y efecto UPS          V5 Entradas inválidas
  V2 Uso real de GPU               V6 Acceso y funciones sociales (2 sesiones + Realtime)
  V3 Flujo completo                V7 Historial, métricas y modelo relacional
  V4 Aislamiento                   V8 Recuperación

Por cada prueba registra entradas, pasos, resultado esperado, resultado obtenido y
evidencia (archivos en validation/evidence/). Genera:
  validation/results.json
  validation/VALIDACION_FUNCIONAL.md

Requisitos: servicios arriba (docker compose up -d), cuentas de prueba creadas
(py load-tests/scripts/provision_users.py) y referencia (make_dataset.py + make_reference.py).

Uso: py validation/run_functional.py
"""
from __future__ import annotations

import asyncio
import concurrent.futures as cf
import datetime as dt
import hashlib
import io
import json
import math
import pathlib
import re
import subprocess
import sys
import threading
import time
import traceback

import httpx
import numpy as np
import websockets
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "load-tests" / "scripts"))
from common import USERS_FILE, api_url, load_env, login, test_password  # noqa: E402

VAL = ROOT / "validation"
EVID = VAL / "evidence"
DATA = ROOT / "load-tests" / "data"
GPU_LOG = ROOT / "gpu-service" / "logs" / "gpu-service.log"
EXPECTED = json.loads((DATA / "expected.json").read_text(encoding="utf-8"))
IMAGES = sorted((DATA / "images").glob("*.jpg"))

ENV = load_env()
API = api_url(ENV)
SUPA = ENV["SUPABASE_URL"]
ANON = ENV["SUPABASE_ANON_KEY"]


# ============================================================================ utilidades
class Session:
    """Una sesión de la app: login con Supabase Auth y llamadas autenticadas al backend."""

    def __init__(self, user):
        self.email, self.index = user["email"], user["index"]
        auth = login(ENV, user["email"], test_password(ENV))
        self.token, self.id = auth["access_token"], auth["user"]["id"]
        self.h = {"Authorization": f"Bearer {self.token}"}
        self.c = httpx.Client(timeout=180)

    def process(self, img_bytes, filter_code, params=None, name="foto.jpg", ctype="image/jpeg", fmt="jpeg"):
        return self.c.post(f"{API}/api/process", headers=self.h,
                           files={"image": (name, img_bytes, ctype)},
                           data={"filter": filter_code, "params": json.dumps(params or {}), "output_format": fmt})

    def get(self, path, **kw):
        return self.c.get(f"{API}{path}", headers=self.h, **kw)

    def post(self, path, body=None):
        return self.c.post(f"{API}{path}", headers=self.h, json=body)

    def patch(self, path, body):
        return self.c.patch(f"{API}{path}", headers=self.h, json=body)

    def delete(self, path):
        return self.c.delete(f"{API}{path}", headers=self.h)

    def storage(self, method, path, headers=None, **kw):
        h = {"Authorization": f"Bearer {self.token}", "apikey": ANON, **(headers or {})}
        return self.c.request(method, f"{SUPA}/storage/v1/{path}", headers=h, **kw)


def sha(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def jbody(r):
    try:
        return r.json()
    except Exception:
        return {"raw": r.text[:300]}


def gpu_log_for(request_id, wait_s=5.0):
    """Líneas JSON del log del servicio GPU con ese request_id."""
    deadline = time.time() + wait_s
    while True:
        lines = []
        if GPU_LOG.exists():
            for line in GPU_LOG.read_text(encoding="utf-8", errors="replace").splitlines():
                if request_id in line:
                    try:
                        lines.append(json.loads(line))
                    except json.JSONDecodeError:
                        pass
        if any(l.get("event") == "request_finished" for l in lines) or time.time() > deadline:
            return lines
        time.sleep(0.3)


_JWT = re.compile(r"eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+")


def redact(text: str) -> str:
    """Quita tokens JWT (sesión y URLs firmadas) de la evidencia antes de guardarla."""
    return _JWT.sub("<token-redactado>", text)


def save_json(name, obj):
    p = EVID / name
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(redact(json.dumps(obj, indent=2, ensure_ascii=False, default=str)), encoding="utf-8")
    return str(p.relative_to(ROOT)).replace("\\", "/")


def save_bytes(name, data):
    p = EVID / name
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(data)
    return str(p.relative_to(ROOT)).replace("\\", "/")


def db_row(request_id):
    """Fila de processing_requests leída directamente de PostgreSQL (PostgREST, service role)."""
    key = ENV["SUPABASE_SERVICE_ROLE_KEY"]
    r = httpx.get(f"{SUPA}/rest/v1/processing_requests", params={"request_id": f"eq.{request_id}", "select": "*"},
                  headers={"apikey": key, "Authorization": f"Bearer {key}"}, timeout=30)
    r.raise_for_status()
    rows = r.json()
    return rows[0] if rows else None


RESULTS = []


def test(code, name, inputs, steps, expected):
    def deco(fn):
        def run(*a):
            t0 = time.time()
            rec = {"id": code, "name": name, "inputs": inputs, "steps": steps, "expected": expected}
            try:
                obtained, evidence, checks = fn(*a)
                rec.update(obtained=obtained, evidence=evidence, checks=checks,
                           passed=all(checks.values()))
            except Exception as e:
                rec.update(obtained=f"EXCEPCIÓN: {e}", evidence=[], checks={"sin_excepcion": False},
                           passed=False, trace=traceback.format_exc())
            rec["duration_s"] = round(time.time() - t0, 1)
            RESULTS.append(rec)
            print(f"[{'OK ' if rec['passed'] else 'FALLA'}] {code} {name} ({rec['duration_s']} s)")
            for k, v in rec["checks"].items():
                if not v:
                    print(f"      x {k}")
            return rec
        return run
    return deco


# ============================================================================ V1
OFFICIAL = [("media", {"k": 5, "borde": "replicar"}), ("nitidez", {"intensidad": 1.0, "vecinos": "4"}),
            ("laplaciano", {"vecinos": "8", "modo": "absoluto", "ganancia": 2.0}),
            ("montaje_don_bosco", {}), ("firma_don_bosco", {}), ("comic", {})]


@test("V1", "Filtros y efecto UPS",
      "Pruebas unitarias GPU con entradas pequeñas de resultado conocido (impulso, constante, referencia "
      "antes del recorte, región afectada de la composición UPS) + los seis filtros oficiales por la API "
      "con fotos representativas 1280×960 (catedral y retrato).",
      ["`docker exec upsglam-gpu python -m pytest -v` (tests/test_filters.py y tests/test_service.py)",
       "POST /api/process con cada filtro oficial y descarga del resultado desde la URL firmada"],
      "Todas las pruebas unitarias pasan; los 6 filtros responden DONE, conservan 1280×960, el resultado "
      "difiere de la entrada y trae métricas GPU.")
def v1(a):
    out = subprocess.run(["docker", "exec", "upsglam-gpu", "python", "-m", "pytest", "-v", "-p", "no:cacheprovider"],
                         capture_output=True, text=True, encoding="utf-8", errors="replace")
    ev = [save_bytes("V1_filtros/pytest_gpu.txt", out.stdout.encode("utf-8"))]
    summary = out.stdout.strip().splitlines()[-1] if out.stdout.strip() else out.stderr[-200:]
    checks = {"pytest_sin_fallos": out.returncode == 0}
    rows = []
    for code, params in OFFICIAL:
        img = IMAGES[4] if code == "montaje_don_bosco" else IMAGES[0]   # retrato para el montaje
        data = img.read_bytes()
        r = a.process(data, code, params)
        b = jbody(r)
        ok = r.status_code == 200 and b.get("status") == "DONE"
        res = httpx.get(b["resultUrl"], timeout=60).content if ok else b""
        size = Image.open(io.BytesIO(res)).size if res else None
        if res:
            ev.append(save_bytes(f"V1_filtros/{code}_resultado.jpg", res))
            ev.append(save_bytes(f"V1_filtros/{code}_original.jpg", data))
        m = b.get("metrics") or {}
        rows.append({"filtro": code, "http": r.status_code, "estado": b.get("status"), "tamano": size,
                     "kernels": m.get("kernelLaunches"), "hilos": m.get("totalThreads"),
                     "gpu_ms": m.get("gpuTimeMs"), "request_id": b.get("requestId")})
        checks[f"{code}_DONE"] = ok
        checks[f"{code}_1280x960"] = size == (1280, 960)
        checks[f"{code}_difiere_de_la_entrada"] = bool(res) and sha(res) != sha(data)
        checks[f"{code}_metricas"] = m.get("gpuTimeMs") is not None and m.get("totalThreads") is not None
    ev.append(save_json("V1_filtros/resumen_api.json", rows))
    obtained = (f"pytest: {summary}. API: " +
                "; ".join(f"{r['filtro']} {r['estado']} {r['kernels']} kernels {r['gpu_ms']} ms" for r in rows))
    return obtained, ev, checks


# ============================================================================ V2
@test("V2", "Uso real de GPU",
      "Una solicitud identificable (firma_don_bosco, 1280×960) enviada por la API.",
      ["POST /api/process", "Buscar su request_id en el log JSON del servicio GPU",
       "Comparar dispositivo, kernels, grid/bloque/hilos del log con lo devuelto por la API",
       "`docker exec upsglam-gpu nvidia-smi`"],
      "El log del servicio muestra request_received → request_queued → gpu_start → gpu_done (dispositivo "
      "NVIDIA, kernels propios lanzados, grid, bloque, hilos, tiempo con eventos CUDA) → request_finished "
      "con el MISMO request_id y user_id; los valores coinciden con la API; health indica cpu_fallback=false.")
def v2(a):
    r = a.process(IMAGES[0].read_bytes(), "firma_don_bosco")
    b = jbody(r)
    rid = b.get("requestId", "")
    lines = gpu_log_for(rid)
    events = [l.get("event") for l in lines]
    done = next((l for l in lines if l.get("event") == "gpu_done"), {})
    m = b.get("metrics") or {}
    health = httpx.get("http://localhost:8000/health", timeout=10).json()
    smi = subprocess.run(["docker", "exec", "upsglam-gpu", "nvidia-smi"], capture_output=True, text=True,
                         encoding="utf-8", errors="replace").stdout
    ev = [save_json(f"V2_gpu/log_{rid}.json", lines), save_json("V2_gpu/respuesta_api.json", b),
          save_json("V2_gpu/health.json", health), save_bytes("V2_gpu/nvidia-smi_contenedor.txt", smi.encode())]
    checks = {
        "secuencia_de_eventos": all(e in events for e in
                                    ("request_received", "request_queued", "gpu_start", "gpu_done", "request_finished")),
        "dispositivo_nvidia": "NVIDIA" in str(done.get("device", "")),
        "kernels_propios_log=api": len(done.get("kernels") or []) == m.get("kernelLaunches"),
        "grid_y_bloque_log=api": done.get("grid") == m.get("grid") and done.get("block") == m.get("block"),
        "hilos_log=api": done.get("total_threads") == m.get("totalThreads"),
        "tiempo_gpu_log=api": done.get("gpu_time_ms") is not None and m.get("gpuTimeMs") is not None
                              and abs(done["gpu_time_ms"] - m["gpuTimeMs"]) < 1e-3,
        "user_id_en_log": done.get("user_id") == a.id,
        "sin_respaldo_cpu": health.get("cpu_fallback") is False and health.get("status") == "ok",
    }
    obtained = (f"request_id {rid}: eventos {events}; dispositivo {done.get('device')}; kernels "
                f"{done.get('kernels')}; grid {done.get('grid')} bloque {done.get('block')}; hilos "
                f"{done.get('total_threads')}; {done.get('gpu_time_ms')} ms (eventos CUDA).")
    return obtained, ev, checks


# ============================================================================ V3
@test("V3", "Flujo completo (API que usa la APK)",
      "Cuenta loadtest01; foto 1280×960; filtro firma_don_bosco.",
      ["Iniciar sesión (Supabase Auth)", "Cargar y procesar: POST /api/process",
       "Visualizar: originalUrl y resultUrl firmadas", "Descargar/guardar el resultado",
       "Publicar: POST /api/posts {processingId}", "Consultar: GET /api/feed y GET /api/posts/{id}",
       "Descargar la imagen publicada desde el feed", "Gestionar: PATCH y DELETE de la publicación propia"],
      "Cada paso responde 2xx; la publicación aparece en el feed con la misma imagen procesada; "
      "editar y eliminar la publicación propia funciona.")
def v3(a):
    ev, checks = [], {}
    r = a.process(IMAGES[0].read_bytes(), "firma_don_bosco")
    b = jbody(r)
    checks["procesar_200_DONE"] = r.status_code == 200 and b.get("status") == "DONE"
    orig = httpx.get(b["originalUrl"], timeout=60)
    res = httpx.get(b["resultUrl"], timeout=60)
    checks["original_visible"] = orig.status_code == 200 and orig.content == IMAGES[0].read_bytes()
    checks["resultado_descargado"] = res.status_code == 200 and len(res.content) > 0
    ev.append(save_bytes("V3_flujo/resultado_descargado.jpg", res.content))
    p = a.post("/api/posts", {"processingId": b["id"], "caption": "Validación funcional UPSGlam", "visibility": "public"})
    post = jbody(p)
    checks["publicar_2xx"] = p.is_success and bool(post.get("id"))
    feed = jbody(a.get("/api/feed", params={"limit": 20}))
    in_feed = next((x for x in feed if x.get("id") == post.get("id")), None) if isinstance(feed, list) else None
    checks["aparece_en_feed"] = in_feed is not None
    img_feed = httpx.get(in_feed["imageUrl"], timeout=60).content if in_feed else b""
    checks["imagen_del_feed=resultado"] = sha(img_feed) == sha(res.content)
    e = a.patch(f"/api/posts/{post['id']}", {"caption": "Editada en la validación"})
    checks["editar_propia_2xx"] = e.is_success and jbody(e).get("caption") == "Editada en la validación"
    d = a.delete(f"/api/posts/{post['id']}")
    checks["eliminar_propia_2xx"] = d.is_success
    checks["ya_no_esta"] = a.get(f"/api/posts/{post['id']}").status_code == 404
    ev.append(save_json("V3_flujo/pasos.json", {"proceso": b, "post": post, "en_feed": in_feed,
                                                "patch": e.status_code, "delete": d.status_code}))
    obtained = (f"process {r.status_code} {b.get('status')} → post {p.status_code} → en feed: "
                f"{in_feed is not None} (imagen idéntica: {checks['imagen_del_feed=resultado']}) → PATCH "
                f"{e.status_code} → DELETE {d.status_code} → GET 404.")
    return obtained, ev, checks


# ============================================================================ V4
@test("V4", "Aislamiento entre usuarios (solicitudes simultáneas)",
      "Dos cuentas (loadtest01 y loadtest02) con imágenes distintas del mismo tamaño; 6 solicitudes "
      "de cada una enviadas a la vez (12 concurrentes, intercaladas).",
      ["Lanzar las 12 solicitudes en paralelo", "Descargar cada resultado",
       "Comparar userId y SHA-256 con la referencia validada de la imagen de cada cuenta",
       "La cuenta B intenta consultar una solicitud de A (GET /api/requests/{id})"],
      "Cada respuesta pertenece a la cuenta que la envió y su imagen es exactamente la referencia de SU "
      "imagen; B recibe 404 al consultar la solicitud de A.")
def v4(a, b_sess):
    jobs = [(s, IMAGES[s.index - 1]) for _ in range(6) for s in (a, b_sess)]

    def one(job):
        s, img = job
        r = s.process(img.read_bytes(), "firma_don_bosco")
        body = jbody(r)
        data = httpx.get(body["resultUrl"], timeout=60).content if r.status_code == 200 else b""
        return {"cuenta": s.email, "imagen": img.name, "http": r.status_code, "status": body.get("status"),
                "userId_ok": body.get("userId") == s.id, "request_id": body.get("requestId"), "id": body.get("id"),
                "sha_ok": sha(data) == EXPECTED["images"][img.name]["sha256"],
                "queue_wait_ms": (body.get("timings") or {}).get("queue_wait")}
    with cf.ThreadPoolExecutor(max_workers=12) as ex:
        res = list(ex.map(one, jobs))
    a_req = next(x for x in res if x["cuenta"] == a.email)
    cross = b_sess.get(f"/api/requests/{a_req['id']}")
    ev = [save_json("V4_aislamiento/resultados.json", {"solicitudes": res, "B_consulta_A": cross.status_code})]
    checks = {"todas_DONE": all(x["status"] == "DONE" for x in res),
              "userId_correcto_en_todas": all(x["userId_ok"] for x in res),
              "imagen_correcta_en_todas": all(x["sha_ok"] for x in res),
              "request_ids_unicos": len({x["request_id"] for x in res}) == len(res),
              "B_no_ve_solicitud_de_A": cross.status_code == 404}
    qmax = max((x["queue_wait_ms"] or 0) for x in res)
    obtained = (f"{sum(x['status'] == 'DONE' for x in res)}/12 DONE; userId correcto {sum(x['userId_ok'] for x in res)}/12; "
                f"SHA-256 = referencia {sum(x['sha_ok'] for x in res)}/12; espera máx. en cola GPU {qmax} ms "
                f"(hubo concurrencia real); B→solicitud de A: HTTP {cross.status_code}.")
    return obtained, ev, checks


# ============================================================================ V5
def png_bytes(arr):
    buf = io.BytesIO()
    Image.fromarray(arr).save(buf, "PNG")
    return buf.getvalue()


@test("V5", "Entradas inválidas y continuidad del servicio",
      "(a) texto renombrado a .jpg; (b) imagen de 5000×200 px (lado > 4096); (c) PNG de ruido > 10 MB; "
      "(d) filtro 'no_existe'; (e) media con k=4 (par); (f) media con k=99 (fuera de rango); "
      "(g) parámetro desconocido; (h) params que no es JSON; luego una solicitud válida.",
      ["Enviar cada entrada por POST /api/process", "Registrar HTTP, código y mensaje",
       "Enviar una solicitud válida y consultar /health del servicio GPU"],
      "(a) 415 UNSUPPORTED_FORMAT; (b) 413 IMAGE_DIMENSIONS; (c) 413 FILE_TOO_LARGE; (d) 400 "
      "UNKNOWN_FILTER; (e)(f)(g)(h) 422 INVALID_PARAMS; mensajes claros; después la solicitud válida "
      "responde 200 DONE y el servicio sigue sano.")
def v5(a):
    rng = np.random.default_rng(1)
    wide = io.BytesIO()
    Image.fromarray(rng.integers(0, 256, (200, 5000, 3), dtype=np.uint8)).save(wide, "JPEG", quality=80)
    big = png_bytes(rng.integers(0, 256, (2100, 2100, 3), dtype=np.uint8))
    good = IMAGES[0].read_bytes()
    cases = [
        ("a_txt_renombrado", b"esto es un archivo de texto, no una imagen\n" * 20, "media", {}, "foto.jpg", 415, "UNSUPPORTED_FORMAT"),
        ("b_dimensiones", wide.getvalue(), "media", {}, "ancha.jpg", 413, "IMAGE_DIMENSIONS"),
        ("c_archivo_grande", big, "media", {}, "grande.png", 413, "FILE_TOO_LARGE"),
        ("d_filtro_desconocido", good, "no_existe", {}, "foto.jpg", 400, "UNKNOWN_FILTER"),
        ("e_k_par", good, "media", {"k": 4}, "foto.jpg", 422, "INVALID_PARAMS"),
        ("f_k_fuera_de_rango", good, "media", {"k": 99}, "foto.jpg", 422, "INVALID_PARAMS"),
        ("g_parametro_desconocido", good, "media", {"radio": 3}, "foto.jpg", 422, "INVALID_PARAMS"),
    ]
    rows, checks = [], {}
    for name, data, flt, params, fname, exp_http, exp_code in cases:
        ctype = "image/png" if fname.endswith(".png") else "image/jpeg"
        r = a.process(data, flt, params, name=fname, ctype=ctype)
        b = jbody(r)
        rows.append({"caso": name, "bytes": len(data), "http": r.status_code, "error": b.get("error"),
                     "mensaje": b.get("message"), "esperado": f"{exp_http} {exp_code}"})
        checks[name] = r.status_code == exp_http and b.get("error") == exp_code
    # (h) params no JSON
    r = a.c.post(f"{API}/api/process", headers=a.h, files={"image": ("foto.jpg", good, "image/jpeg")},
                 data={"filter": "media", "params": "{k:5", "output_format": "jpeg"})
    b = jbody(r)
    rows.append({"caso": "h_params_no_json", "http": r.status_code, "error": b.get("error"),
                 "mensaje": b.get("message"), "esperado": "422 INVALID_PARAMS"})
    checks["h_params_no_json"] = r.status_code == 422 and b.get("error") == "INVALID_PARAMS"
    ok = a.process(good, "media", {"k": 5})
    health = httpx.get("http://localhost:8000/health", timeout=10).json()
    checks["valida_despues_200_DONE"] = ok.status_code == 200 and jbody(ok).get("status") == "DONE"
    checks["servicio_sano"] = health.get("status") == "ok"
    checks["mensajes_no_vacios"] = all(x.get("mensaje") for x in rows)
    rows.append({"caso": "valida_despues", "http": ok.status_code, "estado": jbody(ok).get("status")})
    ev = [save_json("V5_entradas_invalidas/resultados.json", rows)]
    obtained = "; ".join(f"{x['caso']}: {x['http']} {x.get('error') or x.get('estado')}" for x in rows)
    return obtained, ev, checks


# ============================================================================ V6
async def realtime_listen(token, tables, ready, stop, sink):
    url = f"{SUPA.replace('https://', 'wss://')}/realtime/v1/websocket?apikey={ANON}&vsn=1.0.0"
    async with websockets.connect(url, max_size=None) as ws:
        cfg = {"broadcast": {"self": False}, "presence": {"key": ""},
               "postgres_changes": [{"event": "*", "schema": "public", "table": t} for t in tables]}
        await ws.send(json.dumps({"topic": "realtime:validacion", "event": "phx_join",
                                  "payload": {"config": cfg, "access_token": token}, "ref": "1", "join_ref": "1"}))
        last_hb = time.time()
        while not stop.is_set():
            try:
                msg = json.loads(await asyncio.wait_for(ws.recv(), timeout=0.5))
            except asyncio.TimeoutError:
                msg = None
            if time.time() - last_hb > 20:
                await ws.send(json.dumps({"topic": "phoenix", "event": "heartbeat", "payload": {}, "ref": "hb"}))
                last_hb = time.time()
            if not msg:
                continue
            if msg.get("event") == "system" and msg.get("payload", {}).get("status") == "ok":
                ready.set()
            if msg.get("event") == "phx_reply" and msg.get("ref") == "1":
                if msg["payload"].get("status") != "ok":
                    sink.append({"join_error": msg["payload"]})
            if msg.get("event") == "postgres_changes":
                d = msg["payload"]["data"]
                sink.append({"t": time.time(), "table": d.get("table"), "type": d.get("type"),
                             "record": d.get("record") or d.get("old_record")})


def start_listener(token, tables):
    ready, stop, sink = threading.Event(), threading.Event(), []
    th = threading.Thread(target=lambda: asyncio.run(realtime_listen(token, tables, ready, stop, sink)), daemon=True)
    th.start()
    ready.wait(15)
    time.sleep(1.0)
    return ready, stop, sink, th


def wait_event(sink, pred, timeout=10):
    t0 = time.time()
    while time.time() - t0 < timeout:
        for e in sink:
            if pred(e):
                return e
        time.sleep(0.1)
    return None


@test("V6", "Acceso y funciones sociales entre dos sesiones",
      "Sesión A (loadtest01, dueña) y sesión B (loadtest02); A suscrita a Supabase Realtime como la app.",
      ["A procesa y publica; B intenta editar/eliminar la publicación de A y publicar con el procesamiento de A",
       "B intenta leer, subir y sobrescribir archivos en la carpeta de A en Storage con su JWT",
       "B da like y comenta; A recibe los eventos por Realtime y ve los contadores actualizados",
       "B intenta borrar el comentario de A; B quita su like"],
      "Toda acción de B sobre recursos de A es rechazada (4xx) y A no pierde nada; los archivos "
      "privados de A no son legibles por B, pero la imagen publicada sí; like y comentario llegan a A "
      "por Realtime en segundos y los contadores cambian.")
def v6(a, b_sess):
    ev, checks, notes = [], {}, {}
    r = a.process(IMAGES[0].read_bytes(), "firma_don_bosco")
    proc = jbody(r)
    orig_path, res_path = proc["originalPath"], proc["resultPath"]
    # Storage antes de publicar: B no puede leer original ni resultado de A
    s1 = b_sess.storage("GET", f"object/authenticated/originals/{orig_path}")
    s2 = b_sess.storage("GET", f"object/authenticated/processed/{res_path}")
    s_own = a.storage("GET", f"object/authenticated/originals/{orig_path}")
    checks["B_no_lee_original_de_A"] = s1.status_code >= 400
    checks["B_no_lee_resultado_privado_de_A"] = s2.status_code >= 400
    checks["A_lee_su_original"] = s_own.status_code == 200
    up = b_sess.storage("POST", f"object/originals/{a.id}/intruso.jpg", content=b"x" * 100,
                        headers={"Content-Type": "image/jpeg"})
    ow = b_sess.storage("PUT", f"object/processed/{res_path}", content=b"x" * 100,
                        headers={"Content-Type": "image/jpeg", "x-upsert": "true"})
    rm = b_sess.storage("DELETE", f"object/processed/{res_path}")
    still = a.storage("GET", f"object/authenticated/processed/{res_path}")
    checks["B_no_sube_en_carpeta_de_A"] = up.status_code >= 400
    checks["B_no_sobrescribe_resultado_de_A"] = ow.status_code >= 400
    checks["resultado_de_A_intacto"] = still.status_code == 200 and len(still.content) > 1000
    notes["storage"] = {"B_lee_original": s1.status_code, "B_lee_resultado": s2.status_code,
                        "B_sube": up.status_code, "B_sobrescribe": ow.status_code, "B_borra": rm.status_code,
                        "A_resultado_tras_intentos": still.status_code}
    # Publicación de A y permisos de B sobre ella
    post = jbody(a.post("/api/posts", {"processingId": proc["id"], "caption": "post de A", "visibility": "public"}))
    pid = post["id"]
    bp = b_sess.patch(f"/api/posts/{pid}", {"caption": "hackeado"})
    bd = b_sess.delete(f"/api/posts/{pid}")
    bsteal = b_sess.post("/api/posts", {"processingId": proc["id"], "caption": "robado"})
    after = jbody(a.get(f"/api/posts/{pid}"))
    checks["B_no_edita_post_de_A"] = bp.status_code >= 400 and after.get("caption") == "post de A"
    checks["B_no_elimina_post_de_A"] = bd.status_code >= 400 and after.get("id") == pid
    checks["B_no_publica_procesamiento_de_A"] = bsteal.status_code >= 400
    s3 = b_sess.storage("GET", f"object/authenticated/processed/{res_path}")
    checks["B_lee_imagen_publicada"] = s3.status_code == 200
    notes["posts"] = {"B_patch": bp.status_code, "B_delete": bd.status_code, "B_publica_proc_de_A": bsteal.status_code,
                      "B_lee_resultado_publicado": s3.status_code}
    # Realtime: A escucha likes y comentarios; B interactúa
    ready, stop, sink, th = start_listener(a.token, ["likes", "comments"])
    checks["A_suscrito_a_realtime"] = ready.is_set()
    t_like = time.time()
    lk = b_sess.post(f"/api/posts/{pid}/likes")
    e_like = wait_event(sink, lambda e: e["table"] == "likes" and e["type"] == "INSERT"
                        and (e.get("record") or {}).get("post_id") == pid)
    t_com = time.time()
    cm = b_sess.post(f"/api/posts/{pid}/comments", {"body": "¡Qué buena foto! (comentario de B)"})
    e_com = wait_event(sink, lambda e: e["table"] == "comments" and e["type"] == "INSERT"
                       and (e.get("record") or {}).get("post_id") == pid)
    a_com = jbody(a.post(f"/api/posts/{pid}/comments", {"body": "Gracias (comentario de A)"}))
    bdc = b_sess.delete(f"/api/comments/{a_com['id']}")
    counts = jbody(a.get(f"/api/posts/{pid}"))
    comments = jbody(a.get(f"/api/posts/{pid}/comments"))
    t_unlike = time.time()
    ul = b_sess.delete(f"/api/posts/{pid}/likes")
    e_unlike = wait_event(sink, lambda e: e["table"] == "likes" and e["type"] == "DELETE", timeout=10)
    counts2 = jbody(a.get(f"/api/posts/{pid}"))
    stop.set()
    th.join(5)
    checks["like_2xx"] = lk.is_success
    checks["like_llega_a_A_por_realtime"] = e_like is not None
    checks["comentario_2xx"] = cm.is_success
    checks["comentario_llega_a_A_por_realtime"] = e_com is not None
    checks["contador_likes_1"] = counts.get("likeCount") == 1
    checks["contador_comentarios_2"] = counts.get("commentCount") == 2 and len(comments) == 2
    checks["B_no_borra_comentario_de_A"] = bdc.status_code >= 400
    checks["unlike_actualiza_contador"] = ul.is_success and counts2.get("likeCount") == 0
    notes["realtime"] = {
        "like_latencia_s": round(e_like["t"] - t_like, 2) if e_like else None,
        "comentario_latencia_s": round(e_com["t"] - t_com, 2) if e_com else None,
        "unlike_evento": e_unlike is not None,
        "unlike_latencia_s": round(e_unlike["t"] - t_unlike, 2) if e_unlike else None,
        "eventos_recibidos_por_A": sink}
    notes["social"] = {"like": lk.status_code, "comentario": cm.status_code, "B_borra_comentario_de_A": bdc.status_code,
                       "contadores": {"likes": counts.get("likeCount"), "comentarios": counts.get("commentCount")},
                       "tras_unlike": counts2.get("likeCount")}
    a.delete(f"/api/posts/{pid}")
    ev.append(save_json("V6_acceso_social/resultados.json", notes))
    rt = notes["realtime"]
    obtained = (f"Storage B→A: leer original {s1.status_code}, leer resultado privado {s2.status_code}, subir "
                f"{up.status_code}, sobrescribir {ow.status_code}, borrar {rm.status_code} (archivo intacto: "
                f"{checks['resultado_de_A_intacto']}); B lee la imagen ya publicada: {s3.status_code}. Post de A: B "
                f"PATCH {bp.status_code}, DELETE {bd.status_code}, publicar proc. ajeno {bsteal.status_code}. "
                f"Realtime: like en {rt['like_latencia_s']} s, comentario en {rt['comentario_latencia_s']} s; "
                f"contadores likes={counts.get('likeCount')} comentarios={counts.get('commentCount')}; B borra "
                f"comentario de A: {bdc.status_code}; unlike → likes={counts2.get('likeCount')}.")
    return obtained, ev, checks


# ============================================================================ V7
@test("V7", "Historial, métricas y modelo relacional",
      "Solicitud de A (firma_don_bosco, 1280×960).",
      ["POST /api/process", "GET /api/me/history (A) y GET /api/me/history (B)",
       "Leer la fila de processing_requests directamente en PostgreSQL",
       "Contrastar con la línea gpu_done del log del servicio GPU (mismo request_id)",
       "Recalcular grid = ⌈W/16⌉×⌈H/16⌉ y hilos = Σ bloque×grid de cada lanzamiento"],
      "La fila queda asociada al usuario, filtro, imagen original y resultado correctos; persisten bloque, "
      "grid, hilos, tiempo GPU y estado; coinciden con el log; A ve su solicitud y B no.")
def v7(a, b_sess):
    r = a.process(IMAGES[0].read_bytes(), "firma_don_bosco")
    b = jbody(r)
    rid = b["requestId"]
    hist = jbody(a.get("/api/me/history", params={"limit": 50}))
    hist_b = jbody(b_sess.get("/api/me/history", params={"limit": 100}))
    h = next((x for x in hist if x["requestId"] == rid), None)
    row = db_row(rid)
    log = next((l for l in gpu_log_for(rid) if l.get("event") == "gpu_done"), {})
    W, H = row["width"], row["height"]
    launches = row.get("launch_details") or (h or {}).get("metrics", {}).get("launches") or []
    if isinstance(launches, str):
        launches = json.loads(launches)
    threads = sum(math.prod(l["block"]) * math.prod(l["grid"]) for l in launches)
    checks = {
        "en_historial_de_A": h is not None and h["status"] == "DONE",
        "historial_con_original_resultado_filtro": bool(h and h["originalUrl"] and h["resultUrl"] and h["filter"] == "firma_don_bosco"),
        "no_en_historial_de_B": all(x["requestId"] != rid for x in hist_b),
        "fila_user_id=A": row["user_id"] == a.id,
        "fila_filtro": row["filter_code"] == "firma_don_bosco",
        "fila_rutas_en_carpeta_de_A": row["original_path"].startswith(a.id + "/") and row["result_path"].startswith(a.id + "/"),
        "fila_estado_DONE": row["status"] == "DONE",
        "persisten_bloque_grid_hilos_tiempo": all(row.get(k) is not None for k in ("block", "grid", "total_threads", "gpu_time_ms")),
        "grid=ceil(W/16)xceil(H/16)": row["grid"] == [math.ceil(W / 16), math.ceil(H / 16), 1],
        "hilos=Σlanzamientos": row["total_threads"] == threads,
        "bd=log_servicio(grid,bloque,hilos)": log.get("grid") == row["grid"] and log.get("block") == row["block"]
                                              and log.get("total_threads") == row["total_threads"],
        "bd=log_servicio(tiempo_gpu)": abs(float(row["gpu_time_ms"]) - float(log.get("gpu_time_ms", -1))) < 1e-3,
    }
    ev = [save_json("V7_historial/fila_processing_requests.json", row),
          save_json("V7_historial/historial_A_item.json", h), save_json("V7_historial/log_gpu_done.json", log)]
    obtained = (f"Fila {row['id']}: user_id A, filtro {row['filter_code']}, estado {row['status']}, {W}×{H}, "
                f"bloque {row['block']}, grid {row['grid']}, {row['kernel_launches']} kernels, hilos "
                f"{row['total_threads']} (recalculado {threads}), {row['gpu_time_ms']} ms; log GPU: grid "
                f"{log.get('grid')}, hilos {log.get('total_threads')}, {log.get('gpu_time_ms')} ms. En historial de A: "
                f"{h is not None}; en el de B: {not checks['no_en_historial_de_B']}.")
    return obtained, ev, checks


# ============================================================================ V8
@test("V8", "Recuperación tras una solicitud fallida",
      "Solicitud inválida que llega al servicio GPU (media con k=4) seguida de una válida.",
      ["POST /api/process inválida", "POST /api/process válida", "Consultar ambas en el historial y en PostgreSQL",
       "Revisar el log del servicio GPU"],
      "La fallida responde 422, queda como FAILED con el error y SIN métricas GPU (null, no inventadas); "
      "la siguiente válida responde 200 DONE con métricas; el servicio sigue sano.")
def v8(a):
    bad = a.process(IMAGES[0].read_bytes(), "media", {"k": 4})
    bb = jbody(bad)
    good = a.process(IMAGES[0].read_bytes(), "media", {"k": 5})
    gb = jbody(good)
    rb, rg = db_row(bb.get("requestId", "")), db_row(gb.get("requestId", ""))
    hist = jbody(a.get("/api/me/history", params={"limit": 20}))
    hb = next((x for x in hist if x["requestId"] == bb.get("requestId")), None)
    log_bad = gpu_log_for(bb.get("requestId", ""), wait_s=2)
    checks = {
        "fallida_422": bad.status_code == 422,
        "fallida_FAILED_en_bd": rb is not None and rb["status"] == "FAILED",
        "fallida_con_error": rb is not None and rb.get("error") is not None,
        "fallida_sin_metricas_inventadas": rb is not None and all(rb.get(k) is None for k in ("gpu_time_ms", "total_threads", "grid")),
        "fallida_visible_como_FAILED_en_historial": hb is not None and hb["status"] == "FAILED",
        "valida_200_DONE": good.status_code == 200 and gb.get("status") == "DONE",
        "valida_con_metricas": rg is not None and rg["gpu_time_ms"] is not None,
        "log_registra_el_rechazo": any(l.get("event") in ("request_invalid", "request_rejected") for l in log_bad),
    }
    ev = [save_json("V8_recuperacion/resultados.json",
                    {"fallida": {"http": bad.status_code, "respuesta": bb, "fila": rb, "log": log_bad},
                     "valida": {"http": good.status_code, "estado": gb.get("status"), "fila": rg}})]
    obtained = (f"Inválida: HTTP {bad.status_code} {bb.get('error')} → fila {rb and rb['status']} con error "
                f"{rb and rb.get('error')} y gpu_time_ms={rb and rb.get('gpu_time_ms')}; válida: HTTP "
                f"{good.status_code} {gb.get('status')} ({rg and rg['gpu_time_ms']} ms GPU).")
    return obtained, ev, checks


# ============================================================================ reporte
def md_escape(s):
    return str(s).replace("|", "\\|").replace("\n", " ")


def report(started):
    L = ["# Validación funcional de UPSGlam (generado)", "",
         f"Ejecutado: {started} · Generado por `validation/run_functional.py` contra el sistema desplegado "
         f"(backend `{API}`, servicio GPU en Docker, Supabase Auth/PostgreSQL/Storage/Realtime).", "",
         f"**Resultado: {sum(r['passed'] for r in RESULTS)}/{len(RESULTS)} pruebas superadas.**", "",
         "| ID | Prueba | Entradas | Pasos | Resultado esperado | Resultado obtenido | Evidencia | Estado |",
         "|---|---|---|---|---|---|---|---|"]
    for r in RESULTS:
        ev = "<br>".join(f"[{pathlib.Path(e).name}](../{e})" for e in r["evidence"][:6])
        if len(r["evidence"]) > 6:
            ev += f"<br>(+{len(r['evidence']) - 6} archivos)"
        steps = "<br>".join(f"{i + 1}. {md_escape(s)}" for i, s in enumerate(r["steps"]))
        L.append(f"| {r['id']} | {r['name']} | {md_escape(r['inputs'])} | {steps} | {md_escape(r['expected'])} | "
                 f"{md_escape(r['obtained'])} | {ev} | {'✅ Superada' if r['passed'] else '❌ Falla'} |")
    L += ["", "## Comprobaciones automáticas por prueba", ""]
    for r in RESULTS:
        L.append(f"### {r['id']} · {r['name']}")
        L += [f"- {'✅' if v else '❌'} `{k}`" for k, v in r["checks"].items()]
        L.append("")
    (VAL / "VALIDACION_FUNCIONAL.md").write_text(redact("\n".join(L)), encoding="utf-8")


def main():
    started = dt.datetime.now().isoformat(timespec="seconds")
    users = json.loads(USERS_FILE.read_text(encoding="utf-8"))
    a, b = Session(users[0]), Session(users[1])
    v1(a)
    v2(a)
    v3(a)
    v4(a, b)
    v5(a)
    v6(a, b)
    v7(a, b)
    v8(a)
    (VAL / "results.json").write_text(redact(json.dumps({"started_at": started, "api": API, "results": RESULTS},
                                                        indent=2, ensure_ascii=False, default=str)),
                                      encoding="utf-8")
    report(started)
    print(f"\n{sum(r['passed'] for r in RESULTS)}/{len(RESULTS)} pruebas superadas -> validation/VALIDACION_FUNCIONAL.md")


if __name__ == "__main__":
    main()
