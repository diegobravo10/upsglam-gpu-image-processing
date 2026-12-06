# UPSGlam · Servicio GPU (FastAPI + PyCUDA)

Recibe una imagen y los parámetros, ejecuta los **kernels propios** en la GPU y permite recuperar el resultado. Para cada solicitud registra el estado, los tiempos y las métricas GPU.

## Ejecutar

```bash
# Con Docker (recomendado): desde la raíz del repositorio
docker compose up -d --build gpu-service
curl http://localhost:8000/health

# Local (Windows/Linux con CUDA Toolkit + compilador host)
cd gpu-service
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8000 --workers 1
```

> Usa siempre `--workers 1`: un único proceso con un único hilo es dueño del contexto CUDA.

Para las pruebas:
```bash
python -m pytest -v                                    # 49 pruebas (filtros + servicio)
docker exec upsglam-gpu python -m pytest -q -p no:cacheprovider   # dentro del contenedor
python scripts/smoke_concurrency.py --users 4 --requests 40       # concurrencia y aislamiento
```

## Variables de entorno

| Variable | Defecto | Descripción |
|---|---|---|
| `GPU_QUEUE_CAPACITY` | 16 | Solicitudes en espera antes de rechazar con 503 |
| `GPU_MAX_IMAGE_MB` | 10 | Tamaño máximo del archivo |
| `GPU_MAX_SIDE_PX` | 4096 | Lado máximo de la imagen |
| `GPU_MAX_PIXELS` | 16777216 | Píxeles máximos (protección contra *decompression bomb*) |
| `GPU_SYNC_TIMEOUT_S` | 60 | Espera máxima de `POST /process` antes de responder 504 |
| `GPU_RESULT_TTL_S` | 300 | Tiempo que se conserva el resultado en memoria |
| `CUDA_DEVICE` | 0 | Índice de la GPU |
| `GPU_BLOCK_X` / `GPU_BLOCK_Y` | 16 / 16 | Dimensiones de bloque. `bx·by` debe ser potencia de 2 y ≤ 1024 |
| `GPU_LOG_FILE` | — | Archivo de logs JSON (en Docker: `/app/logs/gpu-service.log`) |

## Endpoints

| Método | Ruta | Respuesta |
|---|---|---|
| GET | `/health` | 200 `{status:"ok", gpu:{...}, queue:{size,capacity,processing}, cpu_fallback:false}`; **503** si no hay GPU |
| GET | `/filters` | Lista de filtros con sus parámetros (tipo, rango, valor por defecto) |
| POST | `/process` | **Síncrono.** Espera a que termine y devuelve 200 con la *tarea* (ver abajo) |
| POST | `/tasks` | **Asíncrono.** Responde 202 con la tarea en estado `QUEUED` y el header `Location: /tasks/{id}` |
| GET | `/tasks/{id}` | Estado, métricas y tiempos de la solicitud |
| GET | `/tasks/{id}/result` | La imagen (`image/png` o `image/jpeg`), con los headers `X-Request-Id`, `X-User-Id` y `X-Filter` |
| DELETE | `/tasks/{id}` | 204. Libera el resultado; el backend lo llama después de subirlo a Supabase Storage |
| GET | `/stats` | Contadores (recibidas, aceptadas, rechazadas, terminadas, fallidas), cola y uso de la GPU |

### Petición (`multipart/form-data`) para `POST /process` y `POST /tasks`

| Campo | Obligatorio | Descripción |
|---|---|---|
| `image` | sí | Archivo JPEG, PNG o WEBP. Se valida la **firma real** (magic bytes), no la extensión |
| `filter` | sí | Código del filtro: `media`, `nitidez`, `laplaciano`, `montaje_don_bosco`, `firma_don_bosco`, `comic` (más los extra `glitch` y `neon`) |
| `params` | no | Objeto JSON en texto, por ejemplo `{"k":7,"borde":"espejo"}`. Si se omite, se usan los valores por defecto |
| `request_id` | no | Id de 1 a 64 caracteres `[A-Za-z0-9_-]`. **El backend debe enviar el id de `processing_requests`.** Si se omite, se genera un UUID |
| `user_id` | no | Id del usuario de Supabase, para correlacionar en los logs |
| `output_format` | no | `png` (por defecto, sin pérdida) o `jpeg` |

```bash
curl -X POST http://localhost:8000/process \
  -F image=@foto.jpg -F filter=montaje_don_bosco -F 'params={"estilo":"color","escala":1.15}' \
  -F request_id=8f1c... -F user_id=2b7e...
curl -o resultado.png http://localhost:8000/tasks/8f1c.../result
```

### Respuesta (la "tarea")

```json
{
  "request_id": "demo-001", "user_id": "demo-user", "status": "DONE",
  "filter": "montaje_don_bosco", "params": {"estilo": "poster", "escala": 1.15},
  "input": {"format": "PNG", "bytes": 1301334, "width": 873, "height": 792},
  "metrics": {
    "width": 873, "height": 792, "block": [16,16,1], "grid": [55,50,1],
    "kernel_launches": 4,
    "launches": [{"kernel":"ups_tone","block":[16,16,1],"grid":[55,50,1],"threads":704000,"time_ms":0.21}, "..."],
    "total_threads": 1550336, "gpu_time_ms": 0.861, "h2d_ms": 0.4, "d2h_ms": 0.5,
    "time_unit": "ms", "status": "DONE"
  },
  "timings_ms": {"decode": 23.9, "queue_wait": 0.18, "gpu_total": 8.78, "encode": 33.8, "service_total": 71.4},
  "extra": {"bosco_box": ["..."]},
  "received_at": "2026-11-25T21:51:02.120+00:00", "started_at": "...", "finished_at": "...",
  "result": {"url": "/tasks/demo-001/result", "content_type": "image/png", "bytes": 840594},
  "error": null
}
```

**Qué mide cada tiempo:**
- `metrics.gpu_time_ms`: suma de los tiempos de **los kernels**, medidos con eventos CUDA. No incluye las transferencias, que van en `h2d_ms` y `d2h_ms`.
- `timings_ms.gpu_total`: todo lo que ocurre en el hilo GPU (memoria, transferencias, kernels).
- `queue_wait`: tiempo de espera en la cola.
- `decode` y `encode`: tiempo de CPU para leer la imagen recibida y escribir el resultado.
- `service_total`: desde que el servicio recibe la solicitud hasta que el resultado está listo.

### Estados
`QUEUED` → `PROCESSING` → `DONE` o `FAILED`. Una solicitud rechazada porque la cola estaba llena queda como `REJECTED`.

Si la solicitud falla **antes de lanzar un kernel** (entrada inválida, cola llena, GPU no disponible), `metrics.block`, `grid`, `total_threads` y `gpu_time_ms` valen **`null`**. No se inventan valores.

### Errores (siempre `{error, message, status, request_id, task?}`)

| HTTP | `error` | Causa |
|---|---|---|
| 400 | `EMPTY_FILE` | Archivo vacío |
| 400 | `CORRUPT_IMAGE` | La firma es válida pero la imagen no se puede decodificar |
| 400 | `UNKNOWN_FILTER` | El filtro no existe |
| 400 | `INVALID_REQUEST_ID` | El formato del id es inválido |
| 404 | `NOT_FOUND` | La tarea no existe o ya expiró |
| 409 | `DUPLICATE_REQUEST` | Ya existe una solicitud con ese `request_id` |
| 409 | `RESULT_NOT_READY` / `NO_RESULT` | El resultado aún no está listo, o la tarea falló o fue liberada |
| 413 | `FILE_TOO_LARGE` / `IMAGE_DIMENSIONS` | Se superó el tamaño o las dimensiones permitidas |
| 415 | `UNSUPPORTED_FORMAT` | El archivo no es JPEG, PNG ni WEBP (por ejemplo, un .txt renombrado) |
| 422 | `INVALID_PARAMS` | Parámetro desconocido, de tipo incorrecto, fuera de rango o par donde se exige impar; también `params` que no es JSON u `output_format` inválido |
| 500 | `GPU_PROCESSING_ERROR` | Fallo CUDA durante el procesamiento. El contexto se verifica y se recrea si quedó dañado |
| 503 | `QUEUE_FULL` | Capacidad alcanzada. Incluye el header `Retry-After: 2` |
| 503 | `GPU_UNAVAILABLE` | No hay GPU o driver. **El servicio nunca procesa en CPU** |
| 504 | `TIMEOUT` | Se superó `GPU_SYNC_TIMEOUT_S`. La tarea sigue en curso y se puede consultar con `GET /tasks/{id}` |

## Filtros: operación, parámetros, coeficientes y bordes

Código: [`upsglam_gpu/filters.py`](upsglam_gpu/filters.py) (orquestación y parámetros) y
[`upsglam_gpu/kernels/*.cu`](upsglam_gpu/kernels/) (kernels propios). Los seis evaluados son los que
tienen `official=True`. Glitch y Neón son extras.

| Filtro | Tipo | Operación y coeficientes | Parámetros (rango, defecto) | Bordes | Kernels (en orden) |
|---|---|---|---|---|---|
| **media** | Convolución | Máscara k×k con todos los coeficientes = 1/k² (suman 1). Salida = promedio de la vecindad por canal | `k` impar 3–15 (5); `borde` | `replicar` (clamp), `espejo` (reflect-101), `cero` (relleno con ceros: los vecinos fuera de la imagen aportan 0) | `conv2d_u8_f32` → `f32_to_u8` |
| **nitidez** | Convolución | Identidad + a·(−laplaciano). 4 vecinos: centro 1+4a, cruz −a. 8 vecinos: centro 1+8a, resto −a. Suma = 1, por lo que conserva el brillo medio | `intensidad` a 0,1–5 (1,0); `vecinos` 4/8 (4); `borde` | igual que media | `conv2d_u8_f32` → `f32_to_u8` |
| **laplaciano** | Convolución | Sobre gris BT.601 (0,299R+0,587G+0,114B). 4 vecinos `[0 1 0;1 −4 1;0 1 0]`, 8 vecinos `[1 1 1;1 −8 1;1 1 1]` (suma 0). Visualización: `absoluto` = \|v\|·g, `desplazado` = v·g+128, con recorte a [0,255] | `vecinos` (8); `modo` (absoluto); `ganancia` g 0,1–10 (2,0); `borde` | igual que media | `rgb_to_gray_u8` → `conv2d_u8_f32` → `f32_to_u8` |
| **montaje_don_bosco** *(UPS)* | Detección + convolución + composición | (1) Mapa de piel por celdas: cada **bloque** es una celda de 16×16 px y reduce en memoria `__shared__` la fracción de piel (reglas YCbCr + RGB). El host busca la componente con forma de cabeza en ese mapa pequeño, o usa la caja que manda la app. (2) Fondo desenfocado con media k×k (convolución GPU). (3) Restitución del rostro nítido dentro de una elipse: un hilo por píxel copia el original si está dentro (`face_restore`). (4) Luminancia media BT.601 de la escena por reducción en memoria `__shared__`, un parcial por bloque (`luma_partial`); el host solo suma los parciales. (5) Viñeta azul y halo dorado (`face_spotlight`). (6) Silueta de Don Bosco escalada con muestreo bilineal, contorno dorado (máximo de cobertura en 16 direcciones) y estilo color/poster/fusión con colores institucionales (`overlay_bosco`) | `rostro_x/y/ancho` (−1 = auto); `estilo`; `opacidad` 0–1 (1); `escala` 0,5–2 (1,15); `contorno`; `foco` 0–1 (0,6); `desenfoque_fondo` impar 3–31 (9) | conv.: replicar; recurso: bilineal con cero fuera | `skin_grid` → `conv2d_u8_f32` → `f32_to_u8` → `face_restore` → `luma_partial` → `face_spotlight` → `overlay_bosco` |
| **firma_don_bosco** *(UPS)* | Convolución + composición | (1) Realce por nitidez 3×3 (4 vecinos, a = `realce`), con bordes espejo. (2) Velo degradado con tinte azul UPS hacia el borde de la firma (`edge_scrim`). (3) Sombra = la firma de Don Bosco convolucionada con una **gaussiana k×k** en GPU (σ = k/4, normalizada a suma 1, bordes cero) y amplificada ×1,6. (4) Composición en la región de la firma: primero la sombra desplazada y luego el trazo en el color elegido, mezcla *alpha* `out = dst·(1−α) + color·α` con α = cobertura·opacidad. La firma se ubica dentro del encuadre visible de la app (4:5 a 1,91:1) | `realce` 0–3 (0,35); `posicion`; `color` dorado/blanco/azul; `tamano` 0,15–0,9 (0,48); `opacidad` (0,95); `velo` (0,6); `sombra_k` impar 3–31 (9) | foto: espejo; sombra: cero; recurso: bilineal | `conv2d_u8_f32` → `f32_to_u8` → `edge_scrim` → `conv2d_u8_f32` (gaussiana, grid sobre el recurso) → `f32_to_u8` → `overlay_signature` (grid sobre la región) |
| **comic** | Convolución (Sobel) + transformación de color | Sobel 3×3 sobre gris, `Gx=[−1 0 1;−2 0 2;−1 0 1]`, `Gy=Gxᵀ`, magnitud √(Gx²+Gy²) en float32. Luego, por píxel: saturación, posterización a N niveles por canal, semitono de puntos en una rejilla rotada 45° y tinta negra donde la magnitud supera el umbral | `niveles` 2–16 (5); `umbral_borde` 10–1000 (120); `punto` px (−1 auto = min(W,H)/120); `saturacion` 0–3 (1,4); `tinta` 0–1 (1) | Sobel: replicar | `rgb_to_gray_u8` → `sobel_u8` → `comic` |

**Resultados esperados (verificados en `tests/test_filters.py`):**
- Media de un impulso = 1/k² en cada celda de la ventana, y una imagen constante no cambia.
- Nitidez y laplaciano de un impulso devuelven exactamente los coeficientes de la máscara. Se comparan los
  valores **antes del recorte** (búfer float32) con una referencia NumPy, en dimensiones impares y en todos
  los modos de borde.
- Montaje y firma modifican **solo** la región calculada (caja del rostro o de la firma). Fuera de ella la
  imagen queda igual a la entrada, o al realce en el caso de la firma.
- Cómic: zonas planas posterizadas y tinta solo en los bordes.

## Paralelización, memoria y transferencias

- **Distribución:** un hilo por píxel (o por celda del recurso o región). El bloque es de 16×16 = 256 hilos
  (configurable con `GPU_BLOCK_X/Y`; el producto debe ser potencia de 2 y ≤ 1024 por la reducción en
  memoria compartida). El grid es `⌈W/16⌉ × ⌈H/16⌉ × 1`. En los kernels de composición el grid cubre solo
  la **región afectada** (la caja de la firma o de Don Bosco) y no toda la imagen. Por ejemplo, para
  1280×960 el grid es 80×60, que da 1 228 800 hilos por lanzamiento de imagen completa.
- **Límites de acceso:** cada kernel empieza con `if (x >= W || y >= H) return;` para descartar los hilos
  del último bloque que caen fuera de la imagen. Los índices se calculan como `(size_t)y*W + x` para evitar
  desbordes en imágenes grandes. Las lecturas de vecinos pasan por `border_index()`, que aplica replicar,
  espejo o cero.
- **Tipos numéricos:** entrada y salida en `uint8` RGB intercalado. Las convoluciones acumulan en `float32`
  y escriben un búfer `float32` **sin recortar**, que permite validar valores negativos o mayores que 255.
  La conversión a 8 bits (`f32_to_u8`) recorta a [0,255] y redondea. Las reducciones de piel usan
  `float` en memoria compartida.
- **Memoria:** la máscara de convolución está en memoria **`__constant__`** (`c_mask`, hasta 31×31), que se
  difunde a todos los hilos que leen el mismo coeficiente. Las imágenes y búferes intermedios están en
  memoria global y se reservan **por solicitud**. `RunContext.free_all()` los libera en `finally` aunque haya
  error. Los recursos fijos (máscara RGBA de Don Bosco y firma) se suben **una sola vez** y se reutilizan.
  Las reducciones de `skin_grid` y `luma_partial` usan memoria `__shared__`.
- **Transferencias:** una copia H→D de la imagen y una D→H del resultado por solicitud. El montaje sube la imagen
  una sola vez y la reutiliza en la GPU para detectar la piel, desenfocar, restituir el rostro y medir la
  luminancia; solo baja además el mapa de piel y los parciales de luminancia (unos KB). Todas se miden con eventos CUDA (`h2d_ms`,
  `d2h_ms`) y no se suman al tiempo de kernels.
- **Medición:** cada lanzamiento registra un par de eventos CUDA (`start.record()` antes y `end.record()`
  después). Al final se sincroniza `end.synchronize()` y se usa `end.time_since(start)`. `gpu_time_ms` es la
  suma de los kernels de la solicitud. El total de hilos suma bloque×grid **de todos** los lanzamientos.

## Política de solicitudes simultáneas

```
cliente ─► uvicorn (asyncio) ─► validar + decodificar (pool de hilos, CPU, en paralelo)
                                  │
                                  ▼
                       cola FIFO acotada (capacidad N) ──llena──► 503 QUEUE_FULL
                                  │
                                  ▼
                hilo GPU único (dueño del contexto CUDA): kernels de a una solicitud
                                  │
                                  ▼
                  codificar PNG/JPEG (pool de hilos, CPU) ─► resultado disponible
```

- **Se aceptan solicitudes concurrentes**, pero **los kernels de distintas solicitudes no se ejecutan a la vez**. Hay tres razones:
  1. Cada kernel ya ocupa toda la GPU con miles de bloques.
  2. El contexto CUDA de PyCUDA está ligado al hilo que lo crea.
  3. La máscara de convolución vive en memoria `__constant__`, que comparte todo el módulo.
- La cola está **acotada**. Al llegar a la capacidad, el servicio **rechaza de forma controlada** (503 con `Retry-After`) en lugar de acumular latencia y memoria sin límite.
- Cada solicitud tiene sus propios buffers en la GPU y su propio registro, por lo que **los datos y resultados nunca se mezclan**. La prueba `test_aislamiento_concurrente` y `smoke_concurrency.py` lo verifican comparando los píxeles con una referencia.
- Después de un error CUDA, el hilo comprueba el contexto (`Context.synchronize`). Si quedó inutilizable, lo recrea y el servicio sigue atendiendo.

## Evidencia de uso real de la GPU

Cada solicitud deja estas líneas JSON en los logs (`docker logs upsglam-gpu` o `logs/gpu-service.log`), todas con el mismo `request_id`:
```
request_received → request_queued → gpu_start → gpu_done {device, grid, block, total_threads,
gpu_time_ms, kernels:["ups_tone","ups_frame","overlay_text2","overlay_bosco"]} → request_finished
```
