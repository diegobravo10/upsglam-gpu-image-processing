# Evidencia del flujo completo desde la APK (validación V3 en el dispositivo)

La validación automática (`validation/run_functional.py`) recorre el flujo por la **misma API** que usa
la app. La rúbrica pide además demostrarlo **desde la APK** en un celular distinto del servidor. Guardar
aquí las capturas con estos nombres (o un video `flujo_apk.mp4`) y completar la tabla.

**Preparación:** servidor con `docker compose up -d`, celular en la misma red Wi-Fi (o en el dominio
público). En la app: **Perfil → ☰ → Ajustes → URL de la API** = `http://<IP-del-servidor>:8080`.

| # | Paso en la app | Resultado esperado | Captura | Obtenido |
|---|---|---|---|---|
| 1 | Abrir la APK en el celular (indicar modelo y Android) | Pantalla de inicio de sesión | `01_login.png` | |
| 2 | Iniciar sesión con una cuenta (o registrarse) | Entra al feed | `02_feed_inicial.png` | |
| 3 | Ajustes: mostrar la URL de la API configurada | URL del servidor (no localhost) | `03_url_api.png` | |
| 4 | Cámara o galería: cargar una foto | Vista previa de la foto | `04_carga.png` | |
| 5 | Elegir **Firma Don Bosco** (efecto UPS) y ajustar un parámetro | Indicador "procesando", botón deshabilitado (no hay envío doble) | `05_procesando.png` | |
| 6 | Ver el resultado y el comparador antes/después | Original y resultado | `06_resultado.png` | |
| 7 | Ver los detalles GPU (bloque, grid, hilos, tiempo) | Métricas de la solicitud | `07_metricas_gpu.png` | |
| 8 | Guardar en la galería | Mensaje "Guardada en tu galería" y foto en la galería del teléfono | `08_guardado.png` | |
| 9 | Publicar con un texto | La publicación aparece en el feed | `09_feed_publicacion.png` | |
| 10 | Segundo dispositivo o sesión: dar like y comentar | En el primer celular el contador y el comentario cambian **sin recargar** (Realtime) | `10_realtime.png` | |
| 11 | Editar y eliminar la publicación propia | Cambia el texto; luego desaparece del feed | `11_gestion_post.png` | |
| 12 | Ajustes → Mis procesamientos | Historial con filtro, estado y resultado | `12_historial.png` | |
| 13 | Probar un error: apagar el servidor o poner una URL errónea y procesar | Mensaje de error claro; la app sigue funcionando | `13_error.png` | |
| 14 | Mientras se procesa, `docker logs upsglam-gpu` en el servidor | Líneas `gpu_start` y `gpu_done` con el mismo `request_id` que muestra la app | `14_logs_gpu.png` | |
