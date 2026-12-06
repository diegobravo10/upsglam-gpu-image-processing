// =============================================================================
// UPSGlam · Plan de carga, estrés y recuperación (k6)
//
// Flujo medido por iteración = lo que hace la app móvil para obtener una imagen procesada:
//   1. POST /api/process  (JWT de Supabase Auth; WebFlux -> Storage(original) -> PyCUDA
//                          -> Storage(resultado) -> PostgreSQL(historial+métricas))
//   2. GET  <resultUrl>   (URL firmada de Supabase Storage: descarga de la imagen final)
// El backend responde de forma síncrona cuando el procesamiento terminó, por lo que no hay
// sondeo de estado; el "tiempo de procesamiento completo" (flow_ms) va desde el envío de la
// imagen hasta tener descargados TODOS los bytes del resultado.
//
// Verificación automática por iteración: estado DONE, userId = cuenta que envió, filtro,
// dimensiones y SHA-256 de la imagen descargada = referencia validada sin carga
// (load-tests/data/expected.json). Si algo no coincide la iteración cuenta como "mismatch".
//
// Fases (variable PHASE): warmup | load | stress | recovery   (ver load-tests/README.md)
// =============================================================================
import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';
import crypto from 'k6/crypto';
import exec from 'k6/execution';

const PHASE = __ENV.PHASE || 'load';
const API = (__ENV.API_URL || 'http://localhost:8080').replace(/\/$/, '');
const SUPABASE_URL = __ENV.SUPABASE_URL;
const ANON = __ENV.SUPABASE_ANON_KEY;
const PASSWORD = __ENV.LOADTEST_PASSWORD;
const OUT_DIR = __ENV.OUT_DIR || '.';
const THINK_S = Number(__ENV.THINK_S || '0.5');
const MAX_STRESS_VUS = Number(__ENV.MAX_STRESS_VUS || '48');
const STRESS_START = Number(__ENV.STRESS_START || '8');    // VU al iniciar el estrés
const STRESS_STEP = Number(__ENV.STRESS_STEP || '8');      // VU agregados por escalón de 30 s

const expected = JSON.parse(open('../data/expected.json'));
const users = JSON.parse(open('../data/users.json'));
const SC = expected.scenario;                       // filtro, parámetros y formato fijos
const imageNames = Object.keys(expected.images).sort();
const images = imageNames.map((n) => open(`../data/images/${n}`, 'b'));

// ------------------------------------------------------------------ métricas propias
// flow_ms: una muestra por iteración, etiquetada con el resultado y el request_id
const flowMs = new Trend('flow_ms', true);
const processHttpMs = new Trend('process_http_ms', true);   // solo POST /api/process
const downloadMs = new Trend('download_ms', true);          // solo GET de Storage
const gpuKernelMs = new Trend('gpu_kernel_ms', true);       // eventos CUDA (Σ kernels)
const gpuQueueMs = new Trend('gpu_queue_wait_ms', true);    // espera en la cola del servicio GPU
const gpuServiceMs = new Trend('gpu_service_ms', true);     // total dentro del servicio GPU
const completed = new Counter('processed_ok');              // procesamientos completos y verificados
const rejected = new Counter('rejected');                   // 503 (cola GPU llena / capacidad)
const errors = new Counter('errors');                       // otros fallos (HTTP, timeout, descarga)
const mismatches = new Counter('mismatches');               // resultado que NO corresponde
const failed = new Rate('proc_failed');                     // 1 si la iteración no terminó en ok

// ------------------------------------------------------------------ fases
const NO_ABORT = { 'mismatches': ['count==0'] };
const PHASES = {
  // Prueba de humo del plan (no forma parte de las mediciones).
  smoke: {
    scenarios: { smoke: { executor: 'shared-iterations', vus: 2, iterations: 4, maxDuration: '120s' } },
    thresholds: NO_ABORT,
  },
  // Calentamiento: compila/carga cachés (JIT de la JVM, pool R2DBC, conexiones TLS a Supabase).
  warmup: {
    scenarios: { warmup: { executor: 'constant-vus', vus: 2, duration: '30s', gracefulStop: '30s' } },
    thresholds: NO_ABORT,
  },
  // Carga: tres niveles crecientes, cada uno sostenido 60 s (10 s de separación entre niveles).
  load: {
    scenarios: {
      load_L1_2vu: { executor: 'constant-vus', vus: 2, duration: '60s', startTime: '0s', gracefulStop: '30s' },
      load_L2_4vu: { executor: 'constant-vus', vus: 4, duration: '60s', startTime: '70s', gracefulStop: '30s' },
      load_L3_8vu: { executor: 'constant-vus', vus: 8, duration: '60s', startTime: '140s', gracefulStop: '30s' },
    },
    thresholds: NO_ABORT,
  },
  // Estrés: +STRESS_STEP usuarios cada 30 s (por defecto 8 -> 16, 24, ...) hasta MAX_STRESS_VUS. Condiciones de finalización definidas
  // ANTES de ejecutar (abortan la fase): tasa de fallos >= 30 % o p95 del flujo exitoso >= 30 s,
  // evaluadas después de 30 s; si no se cumplen, termina al llegar al tope de usuarios.
  stress: {
    scenarios: {
      stress: {
        executor: 'ramping-vus', startVUs: STRESS_START, gracefulRampDown: '30s', gracefulStop: '30s',
        stages: (() => {
          const s = [];
          for (let v = STRESS_START + STRESS_STEP; v <= MAX_STRESS_VUS; v += STRESS_STEP) s.push({ duration: '5s', target: v }, { duration: '25s', target: v });
          return s;
        })(),
      },
    },
    thresholds: {
      ...NO_ABORT,
      'proc_failed': [{ threshold: 'rate<0.30', abortOnFail: true, delayAbortEval: '30s' }],
      'flow_ms{outcome:ok}': [{ threshold: 'p(95)<30000', abortOnFail: true, delayAbortEval: '30s' }],
    },
  },
  // Experimento de cuello de botella: carga fija PROBE_VUS durante 60 s (se compara cambiando
  // una sola variable del sistema entre ejecuciones, p. ej. el pool R2DBC).
  probe: {
    scenarios: { probe: { executor: 'constant-vus', vus: Number(__ENV.PROBE_VUS || '96'), duration: '60s', gracefulStop: '30s' } },
    thresholds: NO_ABORT,
  },
  // Recuperación: tras el estrés, carga baja igual al nivel L1 para comparar con el inicio.
  recovery: {
    scenarios: { recovery_2vu: { executor: 'constant-vus', vus: 2, duration: '60s', gracefulStop: '30s' } },
    thresholds: NO_ABORT,
  },
};
if (!PHASES[PHASE]) throw new Error(`PHASE desconocida: ${PHASE}`);

export const options = {
  ...PHASES[PHASE],
  setupTimeout: '120s',
  summaryTrendStats: ['count', 'avg', 'min', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
  tags: { phase: PHASE },
};

// ------------------------------------------------------------------ setup: login real
// Cada cuenta de prueba inicia sesión UNA vez con Supabase Auth (como la app) y el token se
// reutiliza en todas sus solicitudes; el backend valida el JWT en cada POST.
export function setup() {
  if (!SUPABASE_URL || !ANON || !PASSWORD) throw new Error('Faltan SUPABASE_URL / SUPABASE_ANON_KEY / LOADTEST_PASSWORD');
  const sessions = users.map((u) => {
    const r = http.post(`${SUPABASE_URL}/auth/v1/token?grant_type=password`,
      JSON.stringify({ email: u.email, password: PASSWORD }),
      { headers: { apikey: ANON, 'Content-Type': 'application/json' }, tags: { name: 'auth login' } });
    if (r.status !== 200) throw new Error(`login ${u.email}: ${r.status}`);
    const b = r.json();
    if (b.user.id !== u.id) throw new Error(`id inesperado para ${u.email}`);
    return { index: u.index, id: u.id, token: b.access_token };
  });
  return { sessions };
}

// ------------------------------------------------------------------ iteración
export default function (data) {
  const vu = exec.vu.idInTest;
  const slot = (vu - 1) % data.sessions.length;    // VU -> cuenta -> imagen (fija)
  const user = data.sessions[slot];
  const imgName = imageNames[slot];
  const exp = expected.images[imgName];
  const key = `${vu}-${exec.vu.iterationInScenario}`;

  const t0 = Date.now();
  const res = http.post(`${API}/api/process`, {
    image: http.file(images[slot], imgName, 'image/jpeg'),
    filter: SC.filter,
    params: JSON.stringify(SC.params),
    output_format: SC.output_format,
  }, {
    headers: { Authorization: `Bearer ${user.token}` },
    timeout: '180s',
    tags: { name: 'POST /api/process' },
  });
  processHttpMs.add(res.timings.duration);

  let outcome = 'error';
  let requestId = '';
  let body = null;
  try { body = res.json(); } catch (_) { body = null; }
  if (body) requestId = body.requestId || '';

  if (res.status === 200 && body && body.status === 'DONE' && body.resultUrl) {
    const dl = http.get(body.resultUrl, { responseType: 'binary', timeout: '60s', tags: { name: 'GET resultado (Storage)' } });
    downloadMs.add(dl.timings.duration);
    if (dl.status === 200) {
      const sha = crypto.sha256(dl.body, 'hex');
      const m = body.metrics || {};
      const ok = check(null, {
        'userId = cuenta que envió': () => body.userId === user.id,
        'filtro del escenario': () => body.filter === SC.filter,
        'dimensiones 1280x960': () => m.width === SC.width && m.height === SC.height,
        'métricas GPU presentes': () => m.gpuTimeMs != null && m.totalThreads != null && m.grid != null,
        'SHA-256 = referencia validada': () => sha === exp.sha256,
      });
      outcome = ok ? 'ok' : 'mismatch';
      const t = body.timings || {};
      const tg = { req: requestId };
      if (m.gpuTimeMs != null) gpuKernelMs.add(m.gpuTimeMs, tg);
      if (t.queue_wait != null) gpuQueueMs.add(t.queue_wait, tg);
      if (t.service_total != null) gpuServiceMs.add(t.service_total, tg);
    }
  } else if (res.status === 503) {
    outcome = 'rejected';
  }
  const flow = Date.now() - t0;

  flowMs.add(flow, {
    outcome, req: requestId, key, user: String(user.index), img: imgName,
    http: String(res.status), t0: String(t0),
    perr: body && body.error ? String(body.error) : '',
  });
  failed.add(outcome !== 'ok');
  if (outcome === 'ok') completed.add(1);
  else if (outcome === 'rejected') rejected.add(1);
  else if (outcome === 'mismatch') mismatches.add(1);
  else errors.add(1);

  if (THINK_S > 0) sleep(THINK_S);
}

// ------------------------------------------------------------------ resumen exportado
export function handleSummary(data) {
  const m = data.metrics;
  const v = (name, stat) => (m[name] && m[name].values[stat] !== undefined ? m[name].values[stat] : null);
  const lines = [
    `Fase ${PHASE}: ok=${v('processed_ok', 'count') || 0} rechazadas=${v('rejected', 'count') || 0} ` +
    `errores=${v('errors', 'count') || 0} mismatches=${v('mismatches', 'count') || 0}`,
    `flow_ms(ok) med=${v('flow_ms', 'med')} p95=${v('flow_ms', 'p(95)')}  ` +
    `POST med=${v('process_http_ms', 'med')}  GET med=${v('download_ms', 'med')}`,
  ];
  delete data.setup_data;   // contiene los tokens de sesión de las cuentas de prueba: no se guarda
  return {
    stdout: lines.join('\n') + '\n',
    [`${OUT_DIR}/k6_summary.json`]: JSON.stringify(data, null, 2),
  };
}
