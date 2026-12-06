# Análisis de capacidad, estabilidad, recuperación y cuellos de botella

Datos: [`RESULTADOS.md`](RESULTADOS.md) (tablas generadas), `summary_by_stage.csv`, `requests.csv` y
`charts/`. Metodología: [`../README.md`](../README.md). Ejecución: 6 de diciembre de 2026, servicios en
Docker sobre el portátil con RTX 4070 Laptop. El generador de carga corre en el mismo equipo y Supabase
está en la nube.

**Escenario fijo:** `firma_don_bosco` (efecto UPS: 2 convoluciones y una composición, 6 kernels),
imágenes de 1280×960 en JPEG, 8 cuentas autenticadas con 8 imágenes distintas y 0,5 s de pausa entre
iteraciones. Flujo medido: `POST /api/process`, que incluye WebFlux, Storage, PyCUDA y PostgreSQL, más
la descarga del resultado desde Storage.

| Corrida | Fases | Propósito |
|---|---|---|
| run1 | calentamiento → L1 2 VU → L2 4 VU → L3 8 VU → estrés 16…48 VU → pausa 30 s → recuperación 2 VU | escenario completo |
| run2 | calentamiento → L1 → L2 → L3 | **repetición** del escenario principal |
| run3 | calentamiento → estrés 32…160 VU (+16 cada 30 s) → pausa → recuperación 2 VU | run1 llegó a 48 VU **sin degradación**, así que se extendió para encontrar el límite |
| exp_pool10 / exp_pool15 | 96 VU fijos durante 60 s, con 10 y luego 15 conexiones R2DBC | **experimento** para verificar la causa del límite |

En total se ejecutaron **8764 procesamientos completos**: 8741 exitosos y verificados, 22 rechazados con
503 controlado y 1 error. Hubo **0 *mismatches***: ningún usuario recibió un resultado ajeno ni distinto
de la referencia validada. El calentamiento se excluye de todas las cifras siguientes.

---

## 1. ¿Cómo cambian el tiempo de respuesta, el p95, los procesamientos por segundo y los errores al aumentar la carga?

![latencia y throughput](charts/01_latencia_y_throughput_vs_usuarios.png)

| Etapa | VU | Exitosos | OK/s | Mediana (s) | p95 (s) | Errores | Rechazos |
|---|---|---|---|---|---|---|---|
| run1 L1 | 2 | 38 | 0,62 | 2,87 | 3,16 | 0 | 0 |
| run1 L2 | 4 | 78 | 1,27 | 2,57 | 3,55 | 0 | 0 |
| run1 L3 | 8 | 157 | 2,52 | 2,67 | 3,36 | 0 | 0 |
| run1 estrés | 16 | 160 | 4,96 | 2,56 | 3,16 | 0 | 0 |
| run1 estrés | 32 | 310 | 9,63 | 2,53 | 3,39 | 0 | 0 |
| run1 estrés | 48 | 448 | 13,45 | 2,65 | 3,42 | 0 | 0 |
| run3 estrés | 64 | 490 | 14,00 | 3,43 | 4,17 | 0 | 0 |
| run3 estrés | 96 | 494 | 13,63 | 5,38 | 6,11 | 0 | 0 |
| run3 estrés | 128 | 491 | 12,67 | 7,42 | 8,10 | 0 | 0 |
| run3 estrés | 160 | 491 | 13,56 | 9,23 | 10,15 | 0 | 0 |

*(Las ventanas son de ~62 s en carga y ~33–39 s en cada escalón de estrés. Detalle completo en `RESULTADOS.md`.)*

Hay dos regímenes claros:

- **Hasta ~48 usuarios** el throughput crece **linealmente** con la carga: 0,6 → 2,5 → 5,0 → 9,6 →
  13,4 procesamientos/s. La mediana se mantiene **estable en 2,3–2,9 s** y el p95 en 3,0–3,8 s. Cada
  usuario más aporta trabajo útil sin esperar a los demás.
- **Desde ~48–64 usuarios** el throughput **se satura en ~13–14 procesamientos/s** y deja de crecer. A
  partir de ahí la latencia crece en proporción a la carga: la mediana va de 2,6 s a 9,2 s y el p95 de
  3,4 s a 10,2 s con 160 usuarios. Esto cumple la ley de Little (tiempo ≈ usuarios / throughput). Con
  160 VU: 160 / 13,6 ≈ 11,8 s por ciclo, que es ≈ 9,2 s de flujo + 0,5 s de pausa más la rampa.
- **Errores y rechazos:** 0 en todas las etapas de carga y estrés. El sistema se degrada **solo en
  latencia**: no pierde solicitudes ni entrega resultados incorrectos. Las únicas fallas aparecieron en el
  experimento de 96 VU, que arranca los 96 usuarios **a la vez**. Ahí hubo 8 y 14 rechazos 503
  `QUEUE_FULL`, **todos en la primera iteración**: la cola GPU de 16 se llenó con la ráfaga inicial y el
  servicio rechazó de forma controlada, con `REJECTED` en la base y en el log. Hubo también 1 error 500.
- **Métricas HTTP frente a procesamiento completo** (`http_by_stage.csv`): cada procesamiento son 2
  peticiones. En run3, el `GET` de Storage se mantiene en 0,65–0,88 s de mediana en todos los escalones,
  mientras que el `POST /api/process` sube de 1,66 s (32 VU) a 8,41 s (160 VU). **Toda la degradación está
  en el POST**.

**Consistencia (run1 frente a run2):** el throughput es igual (0,62/0,64, 1,27/1,27 y 2,52/2,70 OK/s) y no
hubo errores en ninguna de las dos. La mediana de run2 fue entre 4 % y 14 % menor (2,46 frente a 2,87 s en
L1; 2,37 frente a 2,67 s en L3) y los p95 quedaron dentro de ±0,5 s. Los tiempos de GPU son idénticos
(~1,3 ms de kernels y ~33 ms de servicio GPU). La diferencia está en la parte de red y Supabase, que
depende de la latencia de Internet de cada momento. Es una variación esperable entre corridas y no cambia
ninguna conclusión. La recuperación de run1 y la de run3 dan medianas de 2,78 y 2,71 s, consistentes entre sí.

## 2. ¿Qué límite o degradación se observó y qué componente lo explica?

**Límite observado (medido):** ~14 procesamientos completos por segundo. Se alcanza con ~48–64 usuarios
simultáneos. Por encima, la latencia crece en forma lineal sin errores.

![descomposición](charts/04_descomposicion_tiempo_run3.png)

**Descarte de componentes, con evidencia:**

| Componente | Evidencia | ¿Es el límite? |
|---|---|---|
| **GPU (kernels)** | 0,8–1,3 ms por solicitud según eventos CUDA, sin variación con la carga | **No**. Es < 0,05 % del flujo |
| **Servicio PyCUDA (cola + decode/encode)** | Total del servicio 33–42 ms. Espera en cola: mediana 0,3 ms y p95 ≤ 23 ms incluso con 160 VU. Su capacidad serial es ≈ 1000 / 40 ≈ 25 solicitudes/s, casi el doble de lo observado | **No** |
| Uso de la GPU (`nvidia-smi`) | ~32–35 % de media **en todas las etapas, también con 2 VU y en recuperación**. Es la carga de base del escritorio de Windows en la GPU del portátil, no la del servicio | **No** |
| Descarga del resultado (Storage) | `GET` estable en ~0,7–0,9 s en todos los escalones | **No** |
| CPU del backend | 30–45 % de media (100 % = 1 núcleo) en el contenedor, con más núcleos disponibles | **No** |
| Equipo generador de carga | CPU del portátil 45–51 % de media y máx. 69 %, sin saturar | **No**, aunque comparte el equipo (ver limitaciones) |
| **Backend → PostgreSQL (pool R2DBC de 10 conexiones)** | El tiempo que crece es el de "backend + Supabase" dentro del POST: 1,6 s → 8,4 s | **Sí (verificado, ver abajo)** |

**Hipótesis cuantitativa.** Cada procesamiento hace 5 consultas a PostgreSQL por el pool R2DBC:
`existsByCode`, `insertQueued`, `markProcessing`, `markDone` y `findByIdAndUser`. La base está en la nube
y se llega a ella por el *session pooler*, con decenas a cientos de ms por consulta. Con 10 conexiones, la
capacidad máxima es ≈ 10 / (5 × t<sub>consulta</sub>). Con t ≈ 0,14 s eso da ≈ 14/s, que coincide con el
techo observado. Las subidas y firmas de Storage no consumen conexiones del pool.

**Verificación experimental (conclusión verificada, no solo hipótesis).** Se repitió la misma carga fija
(96 VU durante 60 s) cambiando **una sola variable**, el tamaño del pool R2DBC
(`R2DBC_POOL_MAX_SIZE`):

![experimento](charts/02_experimento_pool_r2dbc.png)

| Pool | Exitosos | OK/s | Mediana | p95 |
|---|---|---|---|---|
| 10 conexiones (valor entregado) | 942 | **14,7** | 5,65 s | 7,92 s |
| 15 conexiones | 1286 | **20,4** (+39 %) | 3,87 s (−32 %) | 6,36 s |

Con 1,5 veces más conexiones, el throughput sube un 39 % y la mediana baja un 32 %. Es lo que predice el
modelo para un recurso de capacidad proporcional a las conexiones; el aumento no llega al 50 % porque
aparecen otros costos fijos. **Queda verificado que el límite de la aplicación es el pool de conexiones a
PostgreSQL combinado con la latencia de red hacia Supabase, y no la GPU.**

**Límites de Supabase frente a los de la aplicación.** Storage no mostró degradación (descarga estable, sin
errores de subida a ~14/s, incluso con la limpieza continua de archivos). El cuello está en la cantidad de
consultas en serie de la aplicación por cada procesamiento y en el tamaño de su pool. Con 15 conexiones
apareció **1 error 500 sin `request_id`** (1 de 1301). Por falta de un identificador, ocurrió antes de crear
la fila. La hipótesis, **no verificada** porque el log del contenedor se perdió al recrearlo, es que el
*session pooler* del plan gratuito rechazó una conexión adicional. Por eso **no** se dejó el pool en 15 sin
más pruebas.

## 3. ¿Cómo se relaciona el tiempo GPU de cada solicitud con el tiempo completo y con las colas?

| | 2 VU (L1) | 48 VU | 160 VU |
|---|---|---|---|
| Kernels GPU (eventos CUDA, mediana) | 1,2 ms | 0,8 ms | 0,8 ms |
| Servicio GPU completo (decode + cola + H2D + kernels + D2H + encode) | 32,5 ms | 40,5 ms | 41,7 ms |
| Espera en la cola del servicio GPU: p95 / máx. | 0,4 / 1,8 ms | 22,7 / 55 ms | 20,8 / 48 ms |
| Flujo completo (mediana) | 2 870 ms | 2 640 ms | 9 227 ms |
| **Kernels / flujo completo** | **0,04 %** | **0,03 %** | **0,009 %** |

- El tiempo de **cálculo en GPU es despreciable** frente al flujo completo. Los 6 kernels sobre 1280×960
  lanzan 4 055 040 hilos (grid 80×60 de bloques 16×16 para la imagen completa) y tardan alrededor de 1 ms.
  Dentro del servicio GPU domina la CPU: decodificar el JPEG (~10–13 ms) y codificar el resultado (~7 ms).
- La **cola GPU casi nunca se llena**. Con 160 usuarios el p95 de espera es de ~20 ms, porque solo llega a
  la GPU lo que el backend deja pasar (~14/s), y el servicio atiende ~25/s. La cola de 16 solo se llenó
  ante una ráfaga simultánea de 96 llegadas (experimento), y respondió con el rechazo controlado de su
  diseño.
- La demora bajo estrés **no se debe al cálculo ni a la cola GPU**, sino a las esperas del backend por
  conexiones a PostgreSQL. La gráfica de descomposición lo muestra: la franja roja (backend + Supabase)
  crece y las de la GPU no cambian.
- **Correlación verificada por `request_id`** (`gpu_correlation.csv`): los **8741** procesamientos
  exitosos de todas las corridas, calentamientos incluidos, aparecen en el log del servicio GPU con
  `gpu_done` y `request_finished`. En los 8741 el `gpu_time_ms` almacenado en `processing_requests`
  (devuelto por la API) es **igual** al del log, y el `user_id` del log es la cuenta que envió la solicitud.
  Los **22 rechazos 503** también figuran como `REJECTED` (`QUEUE_FULL`) en el log, con su `request_id` y
  sin métricas.

## 4. ¿El servicio se recupera al reducir la carga y mantiene la correspondencia entre usuarios, solicitudes y resultados?

**Sí.**

| | Inicio (L1, 2 VU) | Estrés máximo | Recuperación (2 VU, tras 30 s sin carga) |
|---|---|---|---|
| run1 | 2,87 s mediana / 3,16 s p95 / 0,62 OK/s | 48 VU: 2,65 s / 3,42 s | **2,78 s / 3,29 s / 0,63 OK/s**, 0 errores |
| run3 | (L1 de run1/run2: 2,46–2,87 s) | 160 VU: 9,23 s / 10,15 s | **2,71 s / 3,59 s / 0,61 OK/s**, 0 errores |

- Tras el estrés a 160 VU (9,2 s de mediana), la recuperación vuelve a **2,7 s**, dentro del rango del
  escenario inicial. La línea de tiempo de run3 (`charts/03_linea_tiempo_run3.png`) muestra la caída de la
  latencia en cuanto termina la rampa. No quedaron colas acumuladas: la espera GPU vuelve a 0,4 ms y la
  memoria de la GPU baja de 619 a ~600 MiB, sin fugas entre solicitudes.
- **Correspondencia:** en **cada** procesamiento, k6 comprobó que el `userId` de la respuesta fuera la
  cuenta que envió y que el SHA-256 de la imagen descargada fuera igual a la referencia validada sin carga
  de **la imagen de esa cuenta**. Resultado: **0 *mismatches* en 8741 procesamientos**, incluidos los 160
  VU con 20 sesiones por cuenta.

## 5. Mejora concreta y limitaciones del entorno

**Mejoras propuestas, en orden de impacto esperado:**
1. **Menos idas y vueltas a PostgreSQL por solicitud.** Fusionar `insertQueued` y `markProcessing`, y hacer
   que `markDone` devuelva la fila (`UPDATE … RETURNING`) para eliminar `findByIdAndUser`. Además, cachear
   el catálogo de filtros en memoria (cambia muy poco) para eliminar `existsByCode`. Se pasa de 5 a 2
   consultas, lo que según el modelo verificado eleva el techo de ~14/s a ~35/s con el mismo pool de 10, y
   sin pedir más conexiones a Supabase.
2. **Ajustar el pool R2DBC** al límite del pooler de Supabase. El experimento muestra +39 % con 15
   conexiones, pero antes hay que validar el error 500 observado.
3. **Subir el original a Storage en paralelo** con el procesamiento GPU (`Mono.zip`), en vez de antes. Así
   se quita esa subida del camino crítico de cada solicitud.
4. Para picos simultáneos (como la ráfaga del experimento), aumentar `GPU_QUEUE_CAPACITY`, o hacer que el
   backend reintente un 503 con *backoff* respetando `Retry-After`. El servicio GPU tiene holgura
   (~25/s de capacidad).

**Limitaciones que condicionan las conclusiones:**
- **Un solo equipo** genera la carga y ejecuta el backend y la GPU. La CPU del equipo no se saturó (≤ 51 %
  de media), pero ambos compiten por recursos. Con un generador separado, los tiempos absolutos podrían
  bajar un poco.
- **Supabase en la nube con plan gratuito y conexión doméstica.** Los tiempos absolutos (~2,5 s por
  procesamiento con poca carga, de los cuales ~2,4 s son red, Storage y BD) dependen de la latencia de
  Internet. Esto explica la variación de ~10 % entre run1 y run2. El techo de ~14/s es específico de esta
  latencia y del pool de 10.
- La **GPU también atiende el escritorio** de Windows (~33 % de uso de base), así que `nvidia-smi` no
  aísla el uso del servicio. Por eso el tiempo GPU se mide con eventos CUDA por solicitud, no con el uso
  global de la GPU.
- Escalones de estrés de 30 s (5 s de rampa y 25 s sostenidos). Durante el estrés se borraron cada 20 s los
  archivos de prueba ya verificados, para no agotar la cuota de Storage. Esto agrega algunas operaciones de
  Storage a la carga y se documenta en `phase.json`.
- El estrés se detuvo en **160 VU**, el tope definido para el entorno, sin activar las condiciones de
  parada (fallos ≥ 30 % o p95 ≥ 30 s). No se buscó provocar una caída.
- Después de las mediciones se corrigió en el backend el manejo de una URL firmada de un archivo
  inexistente, que antes rompía el historial completo; lo detectó la validación V7. El cambio solo afecta
  esa ruta de error, no el camino exitoso medido.
