# Diagnóstico de concurrencia del servicio GPU aislado

> **Alcance:** estas ráfagas se envían **directamente** al servicio PyCUDA (`:8000`), sin WebFlux, sin
> autenticación y sin Supabase. Sirven para diagnosticar la cola y el aislamiento del servicio GPU, pero
> **no** son el plan de carga de la rúbrica. Ese plan (k6, usuarios autenticados, API de la app, tres
> niveles, estrés, recuperación, repetición y exportes) está en [`load-tests/`](../load-tests/README.md).

Fecha: 2026-12-05  
Servicio: `upsglam-gpu` (Docker, GPU RTX 4070 Laptop GPU).  
Filtro probado: `montaje_don_bosco` (incluye desenfoque de fondo por convolución `kxk`).

## 0. Preparación / salud

**Comando**
```powershell
docker compose up -d --build gpu-service
docker compose exec gpu-service curl -s http://localhost:8000/health
```

**Salida (health)**
```json
{"status":"ok","gpu":{"gpu":"NVIDIA GeForce RTX 4070 Laptop GPU","compute_capability":"8.9","total_memory_mb":8187,"free_memory_mb":7052,"cuda_driver_version":13040,"max_threads_per_block":1024,"kernel_compile_s":1.539},"gpu_error":null,"queue":{"size":0,"capacity":16,"processing":null},"cpu_fallback":false}
```

## 1. Carga automatizada (concurrencia)

Se lanza una ráfaga de solicitudes concurrentes mezclando usuarios; el script valida que cada respuesta corresponda a su `request_id/user_id` y a los píxeles esperados (`mismatches`).

**Comando**
```powershell
docker compose exec gpu-service python scripts/smoke_concurrency.py --url http://localhost:8000 --users 4 --requests 20 --filter montaje_don_bosco --size 1280x960
```

**Salida**
```json
{
  "scenario": {
    "filter": "montaje_don_bosco",
    "params": {},
    "size": "1280x960",
    "users": 4,
    "concurrent_requests": 20
  },
  "done": 18,
  "rejected_queue_full": 2,
  "other_errors": 0,
  "mismatches": 0,
  "wall_s": 1.625,
  "completed_per_s": 11.08,
  "latency_ms_median": 986.5,
  "latency_ms_p95": 1497.9,
  "gpu_ms_median": 10.079,
  "queue_wait_ms_max": 839.4,
  "service_stats": {
    "counters": {
      "received": 24,
      "accepted": 22,
      "rejected_queue_full": 2,
      "invalid_input": 0,
      "done": 22,
      "failed": 0
    },
    "records_by_status": {
      "DONE": 22,
      "REJECTED": 2
    },
    "records": 24,
    "queue": {
      "size": 0,
      "capacity": 16,
      "processing": null
    },
    "gpu_processed": 22,
    "gpu_busy_ratio": 0.0841,
    "uptime_s": 15.1
  }
}
```

## 2. Estrés (saturación de cola)

Se incrementa concurrencia y tamaño de imagen para saturar la cola (`capacity=16`). Se espera ver rechazos `QUEUE_FULL` controlados (HTTP 503 en el servicio), sin resultados cruzados ni caídas.

**Comando**
```powershell
docker compose exec gpu-service python scripts/smoke_concurrency.py --url http://localhost:8000 --users 6 --requests 60 --filter montaje_don_bosco --size 1920x1440
```

**Salida**
```json
{
  "scenario": {
    "filter": "montaje_don_bosco",
    "params": {},
    "size": "1920x1440",
    "users": 6,
    "concurrent_requests": 60
  },
  "done": 21,
  "rejected_queue_full": 39,
  "other_errors": 0,
  "mismatches": 0,
  "wall_s": 4.288,
  "completed_per_s": 4.9,
  "latency_ms_median": 2716.5,
  "latency_ms_p95": 4014.1,
  "gpu_ms_median": 15.623,
  "queue_wait_ms_max": 1652.7,
  "service_stats": {
    "counters": {
      "received": 90,
      "accepted": 49,
      "rejected_queue_full": 41,
      "invalid_input": 0,
      "done": 49,
      "failed": 0
    },
    "records_by_status": {
      "DONE": 49,
      "REJECTED": 41
    },
    "records": 90,
    "queue": {
      "size": 0,
      "capacity": 16,
      "processing": null
    },
    "gpu_processed": 49,
    "gpu_busy_ratio": 0.1495,
    "uptime_s": 28.6
  }
}
```

## 3. Recuperación (error de entrada + solicitud válida)

Se envía una solicitud inválida (filtro inexistente) y luego una solicitud válida. El servicio responde el error correctamente y la siguiente petición válida se procesa con éxito (el servicio no queda degradado).

**Comando**
```powershell
docker compose exec gpu-service python -c "
import io, json, httpx, numpy as np
from PIL import Image
# solicitud invalida
r=httpx.post('http://localhost:8000/process', data={'filter':'no_existe','params':'{}'}, files={'image':('x.png',b'notpng','image/png')}, timeout=30)
print('INVALID_STATUS=', r.status_code)
print('INVALID_ERROR=', r.json().get('error'))
# solicitud valida despues del error
rng=np.random.default_rng(2); img=Image.fromarray(rng.integers(0,256,(120,160,3),dtype=np.uint8))
buf=io.BytesIO(); img.save(buf,'PNG'); data=buf.getvalue()
r2=httpx.post('http://localhost:8000/process', data={'filter':'montaje_don_bosco','params':'{}','user_id':'u-rec2','request_id':'rec-ok-2'}, files={'image':('x.png',data,'image/png')}, timeout=120)
j=r2.json()
print('RECOVERY_STATUS=', r2.status_code)
print(json.dumps({'status':j.get('status'),'filter':j.get('filter'),'request_id':j.get('request_id'),'gpu_time_ms':j.get('metrics',{}).get('gpu_time_ms'),'kernel_launches':j.get('metrics',{}).get('kernel_launches'),'blur_k':j.get('extra',{}).get('blur_k')}, ensure_ascii=False))
"
```

**Salida**
```text
INVALID_STATUS= 400
INVALID_ERROR= UNKNOWN_FILTER
RECOVERY_STATUS= 200
{"status": "DONE", "filter": "montaje_don_bosco", "request_id": "rec-ok-2", "gpu_time_ms": 0.6697, "kernel_launches": 6, "blur_k": 9}
```

**Estado posterior (stats)**
```powershell
docker compose exec gpu-service curl -s http://localhost:8000/stats
```
```json
{"counters":{"received":91,"accepted":50,"rejected_queue_full":41,"invalid_input":0,"done":50,"failed":0},"records_by_status":{"DONE":50,"REJECTED":41},"records":91,"queue":{"size":0,"capacity":16,"processing":null},"gpu_processed":50,"gpu_busy_ratio":0.0798,"uptime_s":53.8}
```

## Conclusión

- **Carga:** 20 solicitudes concurrentes (4 usuarios, 1280x960) procesadas sin desajustes (`mismatches: 0`).
- **Estrés:** 60 solicitudes concurrentes (6 usuarios, 1920x1440) saturaron la cola: 21 `DONE` + 39 `QUEUE_FULL`, `other_errors: 0`, `mismatches: 0` (rechazo controlado, sin caída).
- **Recuperación:** tras una entrada inválida (`400 UNKNOWN_FILTER`), la siguiente solicitud válida respondió `200 DONE` con métricas GPU normales.
