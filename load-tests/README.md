# Pruebas automatizadas de carga, estrés y recuperación

Herramienta: **k6** (`grafana/k6:2.4.0`, en Docker). Plan: [`k6/upsglam-load.js`](k6/upsglam-load.js).
Orquestación, registro de recursos y análisis: [`scripts/`](scripts/).
Resultados: [`results/RESULTADOS.md`](results/RESULTADOS.md) (tablas generadas) y
[`results/ANALISIS.md`](results/ANALISIS.md) (interpretación).

## 1. Qué se mide (alcance)

La carga entra por **la misma API que usa la app móvil**, con usuarios autenticados y sin saltarse ninguna
etapa:

```
k6 (VU = usuario) ──login──► Supabase Auth                        (una vez por cuenta, en setup)
     │
     ├─ POST /api/process  ──► backend WebFlux ──► Supabase Storage (sube el original)
     │   JWT + imagen + filtro                 ──► PostgreSQL (QUEUED → PROCESSING)
     │                                         ──► servicio PyCUDA (cola + kernels propios en GPU)
     │                                         ──► Supabase Storage (sube el resultado)
     │                                         ──► PostgreSQL (DONE + métricas GPU)
     │                                         ◄── respuesta con resultUrl firmada y métricas
     └─ GET resultUrl      ──► Supabase Storage (descarga la imagen final)
```

- **Procesamiento completo (`flow_ms`)**: desde que se envía la imagen hasta descargar el último byte del
  resultado. El backend responde de forma síncrona cuando el procesamiento terminó, así que no hay
  peticiones de sondeo. Cada procesamiento son exactamente **2 peticiones HTTP**, y sus métricas se
  reportan **por separado** (`http_by_stage.csv`) para no confundir peticiones con imágenes procesadas.
- **Fuera del alcance:** el login, que se hace una vez por cuenta y cuyo token se reutiliza como en la
  app, y la interfaz del celular. La demostración funcional con la APK se hace aparte (validación V3).

## 2. Escenario representativo (fijo en todas las ejecuciones)

| Elemento | Valor | Justificación |
|---|---|---|
| Filtro | `firma_don_bosco` con parámetros por defecto | Es el efecto institucional UPS. Combina las dos operaciones evaluadas, **convolución** (nitidez 3×3 y gaussiana 9×9) y **composición**, en 6 lanzamientos de kernel. Su costo es representativo del catálogo |
| Imagen | 1280×960 px, JPEG calidad 90 (~140–200 KB) | Tamaño típico de una foto del celular después de que la app la redimensiona. Mantiene la transferencia a Supabase dentro de límites razonables |
| Salida | `jpeg` | Es lo que pide la app |
| Datos | 8 imágenes **distintas** del mismo tamaño (`data/images/`), una por cuenta | Mismo costo de cómputo, pero resultados diferentes, lo que permite comprobar automáticamente que cada usuario recibe **su** resultado |
| Cuentas | `loadtest01..08@upsglam.test` (Supabase Auth). El VU *n* usa la cuenta `((n−1) mod 8)+1` | Con más de 8 VU, varias sesiones comparten cuenta, como un mismo usuario con dos dispositivos |
| Tiempo de pensar | 0,5 s entre iteraciones de cada VU | Modelo cerrado: los "usuarios simultáneos" son los VU activos |

**Referencia validada.** `scripts/make_reference.py` procesa cada imagen **sin carga** y dos veces. Comprueba
estado, usuario, filtro, dimensiones, métricas y que el resultado sea determinista, y guarda su SHA-256 en
`data/expected.json`. Bajo carga, **cada** resultado descargado se compara contra esa referencia.

## 3. Etapas, duración y progresión

| Fase | Usuarios (VU) | Duración | Notas |
|---|---|---|---|
| Calentamiento (`warmup`) | 2 | 30 s | JIT de la JVM, pool R2DBC, conexiones TLS. **Se excluye de las mediciones** y se reporta aparte |
| Carga L1 | 2 | 60 s sostenidos | |
| Carga L2 | 4 | 60 s sostenidos | inicia 10 s después de terminar L1 |
| Carga L3 | 8 | 60 s sostenidos | inicia 10 s después de terminar L2 |
| Estrés (`stress`, run1) | 8 → 16 → 24 → … → 48 | escalones de 30 s (5 s de rampa y 25 s sostenidos) | condiciones de parada abajo |
| Estrés extendido (run3) | 16 → 32 → 48 → … → 160 | escalones de 30 s | mismas condiciones de parada |
| Pausa | 0 | 30 s | incluye la limpieza de Storage |
| Recuperación (`recovery`) | 2 | 60 s | misma carga que L1, para comparar con el escenario inicial |

**Condiciones de finalización del estrés, definidas antes de ejecutar** (umbrales `abortOnFail` de k6,
evaluados desde los 30 s):
1. tasa acumulada de procesamientos fallidos (errores + rechazos + *mismatches*) **≥ 30 %**, o
2. p95 del flujo completo exitoso **≥ 30 s**, o
3. si no ocurre ninguna, se termina al llegar al tope (**48 VU** en run1, **160 VU** en run3). Es el límite documentado del entorno: un solo
   portátil genera la carga y a la vez ejecuta el backend y la GPU, y Supabase es del plan gratuito.

**Repetición.** El escenario principal (calentamiento y carga L1–L3) se ejecuta **dos veces** (`run1` y
`run2`) en las mismas condiciones para comprobar la consistencia. `run1` incluye además el estrés y la
recuperación.

**Estrés extendido (`run3`).** `run1` llegó a 48 VU sin degradación ni condición de parada. Para encontrar
el límite se repitió el estrés con escalones de **+16 VU cada 30 s, de 16 a 160 VU** (tope del entorno),
con las mismas condiciones de parada, seguido de pausa y recuperación. Para no agotar la cuota de Storage,
durante esa fase se borran cada 20 s los archivos de prueba con más de 45 s de antigüedad, que k6 ya
descargó y verificó (`--rolling-cleanup`, queda registrado en `phase.json`).

**Experimento de cuello de botella (`exp_pool10` / `exp_pool15`).** Misma carga fija (`probe`: 96 VU durante
60 s), cambiando **una sola variable**: las conexiones R2DBC del backend a PostgreSQL
(`R2DBC_POOL_MAX_SIZE` = 10, el valor entregado, frente a 15). Sirve para verificar la causa del límite
observado.

## 4. Métricas y cómo se cuentan

| Métrica | Definición |
|---|---|
| `ok` | HTTP 200 + `status=DONE` + `userId` = cuenta que envió + filtro + 1280×960 + métricas GPU presentes + **SHA-256 del archivo descargado = referencia** |
| rechazo | HTTP **503** del backend (cola del servicio GPU llena, `QUEUE_FULL`). Queda `REJECTED` en la base |
| error | cualquier otro fallo: HTTP distinto de 200/503, timeout, `status`≠DONE o fallo de la descarga |
| *mismatch* | respuesta exitosa cuyo resultado no corresponde al usuario o a la referencia. **Debe ser 0** |
| Mediana / p95 | del `flow_ms` de los **`ok`** solamente |
| OK/s | `ok` / ventana medida (del primer envío a la última respuesta de la etapa) |
| Tiempo GPU | `metrics.gpuTimeMs` (suma de kernels medida con **eventos CUDA** y sincronización), espera en cola y tiempo total del servicio GPU, devueltos por la API y guardados en `processing_requests` |

Cada procesamiento queda en `results/requests.csv` con su **`request_id`**, la cuenta, la imagen, el
resultado y los tiempos. Ese id es el mismo de la fila en `processing_requests` y de las líneas del log
del servicio GPU (`results/<run>/<fase>/gpu_log.jsonl`). `gpu_correlation.csv` contrasta ambos registros.

## 5. Condiciones de ejecución

| Elemento | Valor |
|---|---|
| Servidor | Portátil: Intel Core Ultra 9 185H, 31,5 GB RAM, **NVIDIA GeForce RTX 4070 Laptop (8 GB, CC 8.9)**, controlador 617.42, Windows 11 + Docker Desktop (WSL 2) |
| Servicios | `docker compose up -d`: `upsglam-backend` (WebFlux) y `upsglam-gpu` (PyCUDA, cola 16) |
| Generador de carga | **El mismo portátil**: k6 en un contenedor (`grafana/k6:2.4.0`) que llama a `http://host.docker.internal:8080`, es decir, al puerto publicado del backend, como un cliente de la LAN |
| Supabase | Proyecto en la nube (Auth, PostgreSQL por *session pooler*, Storage, Realtime), plan gratuito, accesible por Internet desde el servidor |
| Red | Conexión doméstica del servidor a Internet. Entre k6 y el backend, la red local de Docker Desktop |
| Recursos registrados | `nvidia_smi.csv` (uso de GPU cada 0,5 s), `containers.csv` (CPU y memoria de los contenedores), `host.csv` (CPU del equipo, que también genera la carga) |
| Equivalencia | Mismos scripts, datos, imágenes, cuentas y servicios en todas las corridas. Storage se limpia después de cada fase para que el volumen acumulado no afecte la siguiente |

## 6. Cómo reproducir

```bash
# 0) servicios arriba y .env con SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY y LOADTEST_PASSWORD
docker compose up -d --build
pip install httpx psutil pandas matplotlib pillow numpy      # (Python 3.12+)

# 1) datos y cuentas de prueba (idempotente)
py load-tests/scripts/make_dataset.py           # 8 imágenes 1280x960
py load-tests/scripts/provision_users.py --users 8
py load-tests/scripts/make_reference.py         # referencia validada (expected.json)

# 2) corridas (cada fase guarda su evidencia en load-tests/results/<run>/<fase>/)
py load-tests/scripts/run_tests.py --run run1 --phases warmup,load,stress,recovery
py load-tests/scripts/run_tests.py --run run2 --phases warmup,load
py load-tests/scripts/run_tests.py --run run3 --phases warmup,stress,recovery --stress-start 16 --stress-step 16 --max-stress-vus 160 --rolling-cleanup

# experimento del pool R2DBC (reinicia solo el backend con otro tamaño de pool)
py load-tests/scripts/run_tests.py --run exp_pool10 --phases warmup,probe --probe-vus 96 --rolling-cleanup
R2DBC_POOL_MAX_SIZE=15 docker compose up -d backend
py load-tests/scripts/run_tests.py --run exp_pool15 --phases warmup,probe --probe-vus 96 --rolling-cleanup
docker compose up -d backend          # vuelve al valor por defecto (10)

# 3) análisis: tablas, CSV/JSON y gráficas en load-tests/results/
py load-tests/scripts/analyze.py --runs run1,run2,run3,exp_pool10,exp_pool15

# 4) limpieza opcional de las cuentas de prueba
py load-tests/scripts/cleanup.py --rows --accounts
```

Sin Python, una fase se puede ejecutar directamente con k6 (instalado o en Docker):
```bash
k6 run -e PHASE=load -e API_URL=http://localhost:8080 -e SUPABASE_URL=... -e SUPABASE_ANON_KEY=... \
       -e LOADTEST_PASSWORD=... --out csv=resultados.csv.gz load-tests/k6/upsglam-load.js
```

## 7. Archivos de resultados

| Archivo | Contenido |
|---|---|
| `results/<run>/<fase>/k6_raw.csv.gz` | Todas las muestras de k6. Incluye una muestra `flow_ms` por procesamiento con su `request_id` |
| `results/<run>/<fase>/k6_summary.json` | Resumen exportado por k6 |
| `results/<run>/<fase>/gpu_log.jsonl` | Log JSON del servicio GPU durante la fase (`gpu_start`, `gpu_done`, `request_rejected`, …) |
| `results/<run>/<fase>/{nvidia_smi,containers,host}.csv` | Recursos durante la fase |
| `results/<run>/<fase>/gpu_stats_{before,after}.json` | Contadores del servicio GPU |
| `results/requests.csv` | Una fila por procesamiento (todas las corridas) |
| `results/summary_by_stage.{csv,json}` | Resumen por corrida y etapa |
| `results/http_by_stage.csv` | Métricas HTTP separadas por tipo de petición |
| `results/resources_by_stage.csv`, `time_breakdown_run1.csv`, `gpu_correlation.csv` | Recursos, descomposición del tiempo y correlación con el log |
| `results/charts/*.png` | Gráficas |
