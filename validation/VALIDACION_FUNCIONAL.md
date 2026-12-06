# Validación funcional de UPSGlam (generado)

Ejecutado: 2026-12-06T14:32:44 · Generado por `validation/run_functional.py` contra el sistema desplegado (backend `http://localhost:8080`, servicio GPU en Docker, Supabase Auth/PostgreSQL/Storage/Realtime).

**Resultado: 8/8 pruebas superadas.**

| ID | Prueba | Entradas | Pasos | Resultado esperado | Resultado obtenido | Evidencia | Estado |
|---|---|---|---|---|---|---|---|
| V1 | Filtros y efecto UPS | Pruebas unitarias GPU con entradas pequeñas de resultado conocido (impulso, constante, referencia antes del recorte, región afectada de la composición UPS) + los seis filtros oficiales por la API con fotos representativas 1280×960 (catedral y retrato). | 1. `docker exec upsglam-gpu python -m pytest -v` (tests/test_filters.py y tests/test_service.py)<br>2. POST /api/process con cada filtro oficial y descarga del resultado desde la URL firmada | Todas las pruebas unitarias pasan; los 6 filtros responden DONE, conservan 1280×960, el resultado difiere de la entrada y trae métricas GPU. | pytest: ============================== 49 passed in 2.25s ==============================. API: media DONE 2 kernels 1.1346 ms; nitidez DONE 2 kernels 4.438 ms; laplaciano DONE 3 kernels 0.7629 ms; montaje_don_bosco DONE 7 kernels 6.1884 ms; firma_don_bosco DONE 6 kernels 1.2644 ms; comic DONE 3 kernels 1.0233 ms | [pytest_gpu.txt](../validation/evidence/V1_filtros/pytest_gpu.txt)<br>[media_resultado.jpg](../validation/evidence/V1_filtros/media_resultado.jpg)<br>[media_original.jpg](../validation/evidence/V1_filtros/media_original.jpg)<br>[nitidez_resultado.jpg](../validation/evidence/V1_filtros/nitidez_resultado.jpg)<br>[nitidez_original.jpg](../validation/evidence/V1_filtros/nitidez_original.jpg)<br>[laplaciano_resultado.jpg](../validation/evidence/V1_filtros/laplaciano_resultado.jpg)<br>(+8 archivos) | ✅ Superada |
| V2 | Uso real de GPU | Una solicitud identificable (firma_don_bosco, 1280×960) enviada por la API. | 1. POST /api/process<br>2. Buscar su request_id en el log JSON del servicio GPU<br>3. Comparar dispositivo, kernels, grid/bloque/hilos del log con lo devuelto por la API<br>4. `docker exec upsglam-gpu nvidia-smi` | El log del servicio muestra request_received → request_queued → gpu_start → gpu_done (dispositivo NVIDIA, kernels propios lanzados, grid, bloque, hilos, tiempo con eventos CUDA) → request_finished con el MISMO request_id y user_id; los valores coinciden con la API; health indica cpu_fallback=false. | request_id 83e31ea88bae42c1ae31c7deb670514f: eventos ['request_received', 'request_queued', 'gpu_start', 'gpu_done', 'request_finished']; dispositivo NVIDIA GeForce RTX 4070 Laptop GPU; kernels ['conv2d_u8_f32', 'f32_to_u8', 'edge_scrim', 'conv2d_u8_f32', 'f32_to_u8', 'overlay_signature']; grid [80, 60, 1] bloque [16, 16, 1]; hilos 4055040; 5.0156 ms (eventos CUDA). | [log_83e31ea88bae42c1ae31c7deb670514f.json](../validation/evidence/V2_gpu/log_83e31ea88bae42c1ae31c7deb670514f.json)<br>[respuesta_api.json](../validation/evidence/V2_gpu/respuesta_api.json)<br>[health.json](../validation/evidence/V2_gpu/health.json)<br>[nvidia-smi_contenedor.txt](../validation/evidence/V2_gpu/nvidia-smi_contenedor.txt) | ✅ Superada |
| V3 | Flujo completo (API que usa la APK) | Cuenta loadtest01; foto 1280×960; filtro firma_don_bosco. | 1. Iniciar sesión (Supabase Auth)<br>2. Cargar y procesar: POST /api/process<br>3. Visualizar: originalUrl y resultUrl firmadas<br>4. Descargar/guardar el resultado<br>5. Publicar: POST /api/posts {processingId}<br>6. Consultar: GET /api/feed y GET /api/posts/{id}<br>7. Descargar la imagen publicada desde el feed<br>8. Gestionar: PATCH y DELETE de la publicación propia | Cada paso responde 2xx; la publicación aparece en el feed con la misma imagen procesada; editar y eliminar la publicación propia funciona. | process 200 DONE → post 201 → en feed: True (imagen idéntica: True) → PATCH 200 → DELETE 204 → GET 404. | [resultado_descargado.jpg](../validation/evidence/V3_flujo/resultado_descargado.jpg)<br>[pasos.json](../validation/evidence/V3_flujo/pasos.json) | ✅ Superada |
| V4 | Aislamiento entre usuarios (solicitudes simultáneas) | Dos cuentas (loadtest01 y loadtest02) con imágenes distintas del mismo tamaño; 6 solicitudes de cada una enviadas a la vez (12 concurrentes, intercaladas). | 1. Lanzar las 12 solicitudes en paralelo<br>2. Descargar cada resultado<br>3. Comparar userId y SHA-256 con la referencia validada de la imagen de cada cuenta<br>4. La cuenta B intenta consultar una solicitud de A (GET /api/requests/{id}) | Cada respuesta pertenece a la cuenta que la envió y su imagen es exactamente la referencia de SU imagen; B recibe 404 al consultar la solicitud de A. | 12/12 DONE; userId correcto 12/12; SHA-256 = referencia 12/12; espera máx. en cola GPU 26.627 ms (hubo concurrencia real); B→solicitud de A: HTTP 404. | [resultados.json](../validation/evidence/V4_aislamiento/resultados.json) | ✅ Superada |
| V5 | Entradas inválidas y continuidad del servicio | (a) texto renombrado a .jpg; (b) imagen de 5000×200 px (lado > 4096); (c) PNG de ruido > 10 MB; (d) filtro 'no_existe'; (e) media con k=4 (par); (f) media con k=99 (fuera de rango); (g) parámetro desconocido; (h) params que no es JSON; luego una solicitud válida. | 1. Enviar cada entrada por POST /api/process<br>2. Registrar HTTP, código y mensaje<br>3. Enviar una solicitud válida y consultar /health del servicio GPU | (a) 415 UNSUPPORTED_FORMAT; (b) 413 IMAGE_DIMENSIONS; (c) 413 FILE_TOO_LARGE; (d) 400 UNKNOWN_FILTER; (e)(f)(g)(h) 422 INVALID_PARAMS; mensajes claros; después la solicitud válida responde 200 DONE y el servicio sigue sano. | a_txt_renombrado: 415 UNSUPPORTED_FORMAT; b_dimensiones: 413 IMAGE_DIMENSIONS; c_archivo_grande: 413 FILE_TOO_LARGE; d_filtro_desconocido: 400 UNKNOWN_FILTER; e_k_par: 422 INVALID_PARAMS; f_k_fuera_de_rango: 422 INVALID_PARAMS; g_parametro_desconocido: 422 INVALID_PARAMS; h_params_no_json: 422 INVALID_PARAMS; valida_despues: 200 DONE | [resultados.json](../validation/evidence/V5_entradas_invalidas/resultados.json) | ✅ Superada |
| V6 | Acceso y funciones sociales entre dos sesiones | Sesión A (loadtest01, dueña) y sesión B (loadtest02); A suscrita a Supabase Realtime como la app. | 1. A procesa y publica; B intenta editar/eliminar la publicación de A y publicar con el procesamiento de A<br>2. B intenta leer, subir y sobrescribir archivos en la carpeta de A en Storage con su JWT<br>3. B da like y comenta; A recibe los eventos por Realtime y ve los contadores actualizados<br>4. B intenta borrar el comentario de A; B quita su like | Toda acción de B sobre recursos de A es rechazada (4xx) y A no pierde nada; los archivos privados de A no son legibles por B, pero la imagen publicada sí; like y comentario llegan a A por Realtime en segundos y los contadores cambian. | Storage B→A: leer original 400, leer resultado privado 400, subir 400, sobrescribir 400, borrar 400 (archivo intacto: True); B lee la imagen ya publicada: 200. Post de A: B PATCH 404, DELETE 404, publicar proc. ajeno 404. Realtime: like en 0.41 s, comentario en 0.49 s; contadores likes=1 comentarios=2; B borra comentario de A: 404; unlike → likes=0. | [resultados.json](../validation/evidence/V6_acceso_social/resultados.json) | ✅ Superada |
| V7 | Historial, métricas y modelo relacional | Solicitud de A (firma_don_bosco, 1280×960). | 1. POST /api/process<br>2. GET /api/me/history (A) y GET /api/me/history (B)<br>3. Leer la fila de processing_requests directamente en PostgreSQL<br>4. Contrastar con la línea gpu_done del log del servicio GPU (mismo request_id)<br>5. Recalcular grid = ⌈W/16⌉×⌈H/16⌉ y hilos = Σ bloque×grid de cada lanzamiento | La fila queda asociada al usuario, filtro, imagen original y resultado correctos; persisten bloque, grid, hilos, tiempo GPU y estado; coinciden con el log; A ve su solicitud y B no. | Fila 5da11f55-5431-44b8-ad48-0128578735d7: user_id A, filtro firma_don_bosco, estado DONE, 1280×960, bloque [16, 16, 1], grid [80, 60, 1], 6 kernels, hilos 4055040 (recalculado 4055040), 5.2193 ms; log GPU: grid [80, 60, 1], hilos 4055040, 5.2193 ms. En historial de A: True; en el de B: False. | [fila_processing_requests.json](../validation/evidence/V7_historial/fila_processing_requests.json)<br>[historial_A_item.json](../validation/evidence/V7_historial/historial_A_item.json)<br>[log_gpu_done.json](../validation/evidence/V7_historial/log_gpu_done.json) | ✅ Superada |
| V8 | Recuperación tras una solicitud fallida | Solicitud inválida que llega al servicio GPU (media con k=4) seguida de una válida. | 1. POST /api/process inválida<br>2. POST /api/process válida<br>3. Consultar ambas en el historial y en PostgreSQL<br>4. Revisar el log del servicio GPU | La fallida responde 422, queda como FAILED con el error y SIN métricas GPU (null, no inventadas); la siguiente válida responde 200 DONE con métricas; el servicio sigue sano. | Inválida: HTTP 422 INVALID_PARAMS → fila FAILED con error {'code': 'INVALID_PARAMS', 'message': "'k' debe ser impar (recibido 4)"} y gpu_time_ms=None; válida: HTTP 200 DONE (1.493 ms GPU). | [resultados.json](../validation/evidence/V8_recuperacion/resultados.json) | ✅ Superada |

## Comprobaciones automáticas por prueba

### V1 · Filtros y efecto UPS
- ✅ `pytest_sin_fallos`
- ✅ `media_DONE`
- ✅ `media_1280x960`
- ✅ `media_difiere_de_la_entrada`
- ✅ `media_metricas`
- ✅ `nitidez_DONE`
- ✅ `nitidez_1280x960`
- ✅ `nitidez_difiere_de_la_entrada`
- ✅ `nitidez_metricas`
- ✅ `laplaciano_DONE`
- ✅ `laplaciano_1280x960`
- ✅ `laplaciano_difiere_de_la_entrada`
- ✅ `laplaciano_metricas`
- ✅ `montaje_don_bosco_DONE`
- ✅ `montaje_don_bosco_1280x960`
- ✅ `montaje_don_bosco_difiere_de_la_entrada`
- ✅ `montaje_don_bosco_metricas`
- ✅ `firma_don_bosco_DONE`
- ✅ `firma_don_bosco_1280x960`
- ✅ `firma_don_bosco_difiere_de_la_entrada`
- ✅ `firma_don_bosco_metricas`
- ✅ `comic_DONE`
- ✅ `comic_1280x960`
- ✅ `comic_difiere_de_la_entrada`
- ✅ `comic_metricas`

### V2 · Uso real de GPU
- ✅ `secuencia_de_eventos`
- ✅ `dispositivo_nvidia`
- ✅ `kernels_propios_log=api`
- ✅ `grid_y_bloque_log=api`
- ✅ `hilos_log=api`
- ✅ `tiempo_gpu_log=api`
- ✅ `user_id_en_log`
- ✅ `sin_respaldo_cpu`

### V3 · Flujo completo (API que usa la APK)
- ✅ `procesar_200_DONE`
- ✅ `original_visible`
- ✅ `resultado_descargado`
- ✅ `publicar_2xx`
- ✅ `aparece_en_feed`
- ✅ `imagen_del_feed=resultado`
- ✅ `editar_propia_2xx`
- ✅ `eliminar_propia_2xx`
- ✅ `ya_no_esta`

### V4 · Aislamiento entre usuarios (solicitudes simultáneas)
- ✅ `todas_DONE`
- ✅ `userId_correcto_en_todas`
- ✅ `imagen_correcta_en_todas`
- ✅ `request_ids_unicos`
- ✅ `B_no_ve_solicitud_de_A`

### V5 · Entradas inválidas y continuidad del servicio
- ✅ `a_txt_renombrado`
- ✅ `b_dimensiones`
- ✅ `c_archivo_grande`
- ✅ `d_filtro_desconocido`
- ✅ `e_k_par`
- ✅ `f_k_fuera_de_rango`
- ✅ `g_parametro_desconocido`
- ✅ `h_params_no_json`
- ✅ `valida_despues_200_DONE`
- ✅ `servicio_sano`
- ✅ `mensajes_no_vacios`

### V6 · Acceso y funciones sociales entre dos sesiones
- ✅ `B_no_lee_original_de_A`
- ✅ `B_no_lee_resultado_privado_de_A`
- ✅ `A_lee_su_original`
- ✅ `B_no_sube_en_carpeta_de_A`
- ✅ `B_no_sobrescribe_resultado_de_A`
- ✅ `resultado_de_A_intacto`
- ✅ `B_no_edita_post_de_A`
- ✅ `B_no_elimina_post_de_A`
- ✅ `B_no_publica_procesamiento_de_A`
- ✅ `B_lee_imagen_publicada`
- ✅ `A_suscrito_a_realtime`
- ✅ `like_2xx`
- ✅ `like_llega_a_A_por_realtime`
- ✅ `comentario_2xx`
- ✅ `comentario_llega_a_A_por_realtime`
- ✅ `contador_likes_1`
- ✅ `contador_comentarios_2`
- ✅ `B_no_borra_comentario_de_A`
- ✅ `unlike_actualiza_contador`

### V7 · Historial, métricas y modelo relacional
- ✅ `en_historial_de_A`
- ✅ `historial_con_original_resultado_filtro`
- ✅ `no_en_historial_de_B`
- ✅ `fila_user_id=A`
- ✅ `fila_filtro`
- ✅ `fila_rutas_en_carpeta_de_A`
- ✅ `fila_estado_DONE`
- ✅ `persisten_bloque_grid_hilos_tiempo`
- ✅ `grid=ceil(W/16)xceil(H/16)`
- ✅ `hilos=Σlanzamientos`
- ✅ `bd=log_servicio(grid,bloque,hilos)`
- ✅ `bd=log_servicio(tiempo_gpu)`

### V8 · Recuperación tras una solicitud fallida
- ✅ `fallida_422`
- ✅ `fallida_FAILED_en_bd`
- ✅ `fallida_con_error`
- ✅ `fallida_sin_metricas_inventadas`
- ✅ `fallida_visible_como_FAILED_en_historial`
- ✅ `valida_200_DONE`
- ✅ `valida_con_metricas`
- ✅ `log_registra_el_rechazo`
