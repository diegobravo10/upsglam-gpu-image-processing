# UPSGlam · App móvil (Flutter, Android)

App de la plataforma. Se autentica con Supabase Auth, procesa imágenes a través del backend WebFlux
(filtros en GPU) y recibe likes, comentarios y mensajes en vivo con Supabase Realtime.

## Requisitos

- Flutter 3.50+ / Dart 3.14 (`flutter doctor` sin errores para Android)
- Android SDK (minSdk = el de Flutter por defecto) y un teléfono con *depuración USB* o la APK copiada al teléfono

## Compilar la APK

```bash
cd mobile
flutter pub get
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://<proyecto>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-o-publishable-key> \
  --dart-define=API_URL=http://<IP-del-servidor>:8080
# Salida: build/app/outputs/flutter-apk/app-release.apk
```

- En la APK solo van la **URL de Supabase y la clave pública (anon/publishable)**, que de todos modos son
  visibles para cualquier cliente. La *service role key* **nunca** va en la app: solo la usa el backend.
- `API_URL` es solo el valor inicial y se puede cambiar dentro de la app. Si se omite, se usa el dominio
  público del proyecto (`https://upsglam.bravoserver.fun`).

## Instalar

```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```
También se puede copiar el `.apk` al teléfono y abrirlo (hay que permitir "instalar apps de origen desconocido").

## Configurar la URL de la API (en la app)

**Perfil → ☰ → Ajustes → URL de la API.** Ejemplos:

| Entorno | URL |
|---|---|
| Teléfono en la misma Wi-Fi que el servidor | `http://<IP-LAN-del-servidor>:8080` (abrir el puerto 8080 en el firewall del servidor) |
| Emulador de Android en el mismo equipo | `http://10.0.2.2:8080` |
| Remoto (Cloudflare Tunnel) | `https://upsglam.bravoserver.fun` |

El valor se guarda en el teléfono y se usa en las solicitudes siguientes. La URL de Supabase no cambia.

## Probar

1. Registrarse o iniciar sesión.
2. Tocar la cámara, cargar una foto, elegir un filtro (por ejemplo **Firma Don Bosco**) y ajustar sus
   parámetros. Mientras se procesa, el botón queda deshabilitado para evitar envíos duplicados.
3. Ver el antes y el después y las métricas GPU, guardar en la galería y publicar.
4. Desde otra cuenta o dispositivo, dar like y comentar: los contadores se actualizan en vivo.

Lista completa de pasos y capturas para la demostración: [`../validation/apk/README.md`](../validation/apk/README.md).

## Estructura

```
lib/
├── config/app_config.dart   URL de la API (dart-define + ajuste guardado), Supabase
├── core/                    api_client (REST del backend), models, state (Riverpod + Realtime)
├── screens/                 auth, feed, cámara, procesamiento, perfil, historial, chats, misiones, ajustes
├── widgets/                 tarjeta de post, trazas GPU, navegación, compartir
└── theme/ups_theme.dart     colores institucionales UPS
```
