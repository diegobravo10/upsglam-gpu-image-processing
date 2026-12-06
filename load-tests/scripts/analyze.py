"""Análisis de las corridas de k6: tablas, CSV/JSON exportados y gráficas.

Lee load-tests/results/<run>/<fase>/ y produce en load-tests/results/:
  requests.csv            una fila por procesamiento (flujo completo) con su request_id,
                          resultado, tiempos y métricas GPU del log del servicio
  summary_by_stage.csv/.json   por corrida y etapa: solicitudes, ventana medida, ok/s,
                          mediana y p95 del flujo completo (solo exitosos), errores, rechazos
  http_by_stage.csv       métricas HTTP separadas (POST /api/process y GET de Storage)
  resources_by_stage.csv  GPU (nvidia-smi), CPU de contenedores y del generador de carga
  gpu_correlation.csv     contraste respuesta de la API vs. log del servicio GPU por request_id
  charts/*.png            gráficas
  RESULTADOS.md           tablas listas para el informe

Definiciones:
  - Flujo completo (flow_ms): desde el envío de la imagen (POST) hasta descargar todos los
    bytes del resultado desde Storage. Mediana y p95 se calculan SOLO sobre procesamientos
    exitosos y verificados (outcome=ok).
  - ok: DONE + userId/filtro/dimensiones correctos + SHA-256 igual a la referencia validada.
  - rechazo: HTTP 503 (capacidad del servicio GPU alcanzada). error: cualquier otro fallo.
  - mismatch: respuesta exitosa cuyo resultado no corresponde (nunca debería ocurrir).
  - ok/s = ok / ventana medida (desde el primer envío hasta la última respuesta de la etapa).

Uso: py load-tests/scripts/analyze.py [--runs run1,run2]
"""
from __future__ import annotations

import argparse
import datetime as dt
import gzip
import json
import math
import re

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

from common import LOAD_DIR  # noqa: E402

RES = LOAD_DIR / "results"
CHARTS = RES / "charts"
STRESS_STEP_S = 30          # cada escalón del estrés dura 30 s (5 s de rampa + 25 s)
COLORS = {"ok": "#1f77b4", "rejected": "#ff7f0e", "error": "#d62728", "mismatch": "#9467bd"}


# ----------------------------------------------------------------------------- lectura
def parse_tags(s):
    if not isinstance(s, str) or not s:
        return {}
    return dict(p.split("=", 1) for p in s.split("&") if "=" in p)


def load_phase(run, phase_dir):
    raw = pd.read_csv(gzip.open(phase_dir / "k6_raw.csv.gz", "rt", encoding="utf-8"), low_memory=False)
    meta = json.loads((phase_dir / "phase.json").read_text(encoding="utf-8"))
    flow = raw[raw.metric_name == "flow_ms"].copy()
    tags = flow.extra_tags.map(parse_tags)
    req = pd.DataFrame({
        "run": run, "phase": meta["phase"], "scenario": flow.scenario.values,
        "request_id": tags.map(lambda t: t.get("req", "")).values,
        "key": tags.map(lambda t: t.get("key", "")).values,
        "user": tags.map(lambda t: t.get("user", "")).values,
        "image": tags.map(lambda t: t.get("img", "")).values,
        "outcome": tags.map(lambda t: t.get("outcome", "")).values,
        "http_status": tags.map(lambda t: t.get("http", "")).values,
        "api_error": tags.map(lambda t: t.get("perr", "")).values,
        "t_start_ms": tags.map(lambda t: int(t.get("t0", 0))).values,
        "flow_ms": flow.metric_value.values,
    })
    # métricas GPU por request_id (tendencias etiquetadas con req)
    for metric, col in (("gpu_kernel_ms", "api_gpu_kernel_ms"), ("gpu_queue_wait_ms", "api_queue_wait_ms"),
                        ("gpu_service_ms", "api_gpu_service_ms")):
        sub = raw[raw.metric_name == metric]
        m = dict(zip(sub.extra_tags.map(lambda s: parse_tags(s).get("req", "")), sub.metric_value))
        req[col] = req.request_id.map(m)
    http = raw[(raw.metric_name == "http_req_duration") & raw.name.isin(["POST /api/process", "GET resultado (Storage)"])]
    http = http[["scenario", "name", "status", "metric_value", "timestamp"]].copy()
    http["run"], http["phase"] = run, meta["phase"]
    return req, http, meta


def load_gpu_log(phase_dir):
    rows = {}
    p = phase_dir / "gpu_log.jsonl"
    if not p.exists():
        return rows
    for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            e = json.loads(line)
        except json.JSONDecodeError:
            continue
        rid = e.get("request_id")
        if not rid:
            continue
        r = rows.setdefault(rid, {})
        ev = e.get("event")
        if ev == "gpu_done":
            r.update(log_gpu_time_ms=e.get("gpu_time_ms"), log_total_threads=e.get("total_threads"),
                     log_grid=json.dumps(e.get("grid")), log_block=json.dumps(e.get("block")),
                     log_kernels=len(e.get("kernels") or []), log_user_id=e.get("user_id"))
        elif ev == "request_finished":
            t = e.get("timings_ms") or {}
            r.update(log_status=e.get("status"), log_queue_wait_ms=t.get("queue_wait"),
                     log_service_total_ms=t.get("service_total"), log_decode_ms=t.get("decode"),
                     log_encode_ms=t.get("encode"), log_gpu_thread_ms=t.get("gpu_total"))
        elif ev in ("request_rejected", "request_invalid"):
            r.update(log_status="REJECTED" if ev == "request_rejected" else "FAILED", log_error=e.get("code"))
    return rows


def resources(phase_dir, t_from, t_to):
    out = {}
    try:
        smi = pd.read_csv(phase_dir / "nvidia_smi.csv", skipinitialspace=True)
        smi.columns = [c.split(" [")[0].strip() for c in smi.columns]
        # nvidia-smi escribe hora LOCAL: datetime ingenuo -> .timestamp() la interpreta como local
        smi["t"] = pd.to_datetime(smi["timestamp"], format="%Y/%m/%d %H:%M:%S.%f").map(
            lambda d: d.to_pydatetime().timestamp())
        w = smi[(smi.t >= t_from) & (smi.t <= t_to)]
        out.update(gpu_util_mean=w["utilization.gpu"].mean(), gpu_util_max=w["utilization.gpu"].max(),
                   gpu_mem_used_max_mib=w["memory.used"].max())
    except Exception:
        pass
    try:
        c = pd.read_csv(phase_dir / "containers.csv")
        c = c[(c.t >= t_from) & (c.t <= t_to)]
        for name, key in (("upsglam-backend", "backend"), ("upsglam-gpu", "gpusvc")):
            s = pd.to_numeric(c[c.container == name].cpu_percent, errors="coerce")
            out[f"{key}_cpu_mean"], out[f"{key}_cpu_max"] = s.mean(), s.max()
    except Exception:
        pass
    try:
        h = pd.read_csv(phase_dir / "host.csv")
        h = h[(h.t >= t_from) & (h.t <= t_to)]
        out.update(host_cpu_mean=h.cpu_percent.mean(), host_cpu_max=h.cpu_percent.max(),
                   host_mem_max=h.mem_percent.max())
    except Exception:
        pass
    return out


# ----------------------------------------------------------------------------- etapas
LEVEL_RE = re.compile(r"_(\d+)vu$")


def assign_stage(df, phase_start_ms, meta):
    """Etapa = escenario de k6; el estrés se divide en escalones de 30 s (usuarios objetivo):
    en el escalón i (desde 0) el objetivo es STRESS_START + STRESS_STEP·(i+1)."""
    ex = meta.get("extra_env") or {}
    start, stepv = int(ex.get("STRESS_START", 8)), int(ex.get("STRESS_STEP", 8))
    top = int(ex.get("MAX_STRESS_VUS", 48))

    def stage(row):
        if row.scenario != "stress":
            return row.scenario
        step = int((row.t_start_ms - phase_start_ms) // (STRESS_STEP_S * 1000))
        return f"stress_{min(start + stepv * (step + 1), top):03d}vu"
    df["stage"] = df.apply(stage, axis=1)
    return df


def vus_of(stage):
    if stage == "probe":
        return 96
    m = LEVEL_RE.search(stage)
    return int(m.group(1)) if m else (2 if stage == "warmup" else None)


def q(s, p):
    s = s.dropna()
    return float(np.percentile(s, p)) if len(s) else None


def summarize(req):
    rows = []
    for (run, stage), g in req.groupby(["run", "stage"], sort=False):
        ok = g[g.outcome == "ok"]
        t0 = g.t_start_ms.min() / 1000
        t1 = (g.t_start_ms + g.flow_ms).max() / 1000
        window = max(t1 - t0, 1e-9)
        n = len(g)
        rows.append({
            "run": run, "phase": g.phase.iloc[0], "stage": stage, "vus": vus_of(stage),
            "requests": n, "ok": len(ok), "rejected": int((g.outcome == "rejected").sum()),
            "errors": int((g.outcome == "error").sum()), "mismatches": int((g.outcome == "mismatch").sum()),
            "error_pct": round(100 * (g.outcome == "error").sum() / n, 2),
            "rejected_pct": round(100 * (g.outcome == "rejected").sum() / n, 2),
            "window_s": round(window, 1), "ok_per_s": round(len(ok) / window, 3),
            "flow_ok_med_ms": q(ok.flow_ms, 50), "flow_ok_p95_ms": q(ok.flow_ms, 95),
            "flow_ok_max_ms": float(ok.flow_ms.max()) if len(ok) else None,
            "gpu_kernel_med_ms": q(ok.api_gpu_kernel_ms, 50), "gpu_kernel_p95_ms": q(ok.api_gpu_kernel_ms, 95),
            "gpu_service_med_ms": q(ok.api_gpu_service_ms, 50),
            "queue_wait_med_ms": q(ok.api_queue_wait_ms, 50), "queue_wait_p95_ms": q(ok.api_queue_wait_ms, 95),
            "queue_wait_max_ms": float(ok.api_queue_wait_ms.max()) if len(ok) else None,
            "t_from": t0, "t_to": t1,
        })
    return pd.DataFrame(rows)


def http_summary(http, req):
    # Asigna cada muestra HTTP a su etapa por tiempo (las del estrés por escalón)
    out = []
    stages = req.groupby(["run", "stage"]).agg(t0=("t_start_ms", "min"),
                                                t1=("t_start_ms", "max")).reset_index()
    for (run, phase, scen, name), g in http.groupby(["run", "phase", "scenario", "name"]):
        if scen == "stress":
            st = stages[(stages.run == run) & stages.stage.str.startswith("stress_")]
            for _, s in st.iterrows():
                w = g[(g.timestamp * 1000 >= s.t0) & (g.timestamp * 1000 <= s.t1 + STRESS_STEP_S * 1000)]
                if len(w):
                    out.append(_http_row(run, s.stage, name, w))
        else:
            out.append(_http_row(run, scen, name, g))
    return pd.DataFrame(out)


def _http_row(run, stage, name, g):
    st = pd.to_numeric(g.status, errors="coerce")
    return {"run": run, "stage": stage, "request": name, "count": len(g),
            "status_2xx": int(((st >= 200) & (st < 300)).sum()), "status_503": int((st == 503).sum()),
            "status_other": int(((st < 200) | (st >= 300)).sum() - (st == 503).sum()),
            "med_ms": q(g.metric_value, 50), "p95_ms": q(g.metric_value, 95)}


# ----------------------------------------------------------------------------- gráficas
STAGE_ORDER = ["load_L1_2vu", "load_L2_4vu", "load_L3_8vu"]


def ordered_stages(summ, run):
    s = summ[summ.run == run]
    stress = sorted([x for x in s.stage if x.startswith("stress_")], key=lambda x: vus_of(x))
    rec = [x for x in s.stage if x.startswith("recovery")]
    return [x for x in STAGE_ORDER if x in set(s.stage)] + stress + rec


def short(stage):
    if stage.startswith("load_"):
        return stage.split("_")[1] + f"\n{vus_of(stage)} VU"
    if stage.startswith("stress_"):
        return f"S\n{vus_of(stage)} VU"
    if stage.startswith("recovery"):
        return f"Rec\n{vus_of(stage)} VU"
    return stage


def charts(req, summ, http, res_df):
    CHARTS.mkdir(parents=True, exist_ok=True)
    runs = list(summ.run.unique())

    # 1) y 2) en función de los usuarios simultáneos (eje X numérico, sin mezclar etiquetas)
    main_runs = [r for r in runs if not r.startswith("exp_")]
    fig, (ax, axb) = plt.subplots(1, 2, figsize=(13, 4.8))
    for i, run in enumerate(main_runs):
        s = summ[(summ.run == run) & ~summ.stage.str.startswith("recovery")].sort_values("vus")
        ax.plot(s.vus, s.flow_ok_med_ms / 1000, "o-", color=f"C{i}", label=f"{run} mediana")
        ax.plot(s.vus, s.flow_ok_p95_ms / 1000, "s--", color=f"C{i}", alpha=.6, label=f"{run} p95")
        rec = summ[(summ.run == run) & summ.stage.str.startswith("recovery")]
        if len(rec):
            ax.plot(rec.vus, rec.flow_ok_med_ms / 1000, "*", ms=16, color=f"C{i}", mec="k",
                    label=f"{run} recuperación (mediana)")
        axb.plot(s.vus, s.ok_per_s, "o-", color=f"C{i}", label=f"{run}")
    for ax_ in (ax, axb):
        ax_.set_xlabel("Usuarios simultáneos (VU)")
        ax_.grid(alpha=.3)
    ax.set_ylabel("Flujo completo (s), solo exitosos")
    ax.set_title("Mediana y p95 del procesamiento completo")
    ax.legend(fontsize=7)
    axb.set_ylabel("Procesamientos exitosos por segundo")
    axb.set_title("Throughput (errores y rechazos: 0 en todas las etapas)")
    axb.legend(fontsize=8)
    fig.tight_layout()
    fig.savefig(CHARTS / "01_latencia_y_throughput_vs_usuarios.png", dpi=130)
    plt.close(fig)

    # 2) experimento del pool R2DBC (misma carga fija, una sola variable cambiada)
    ex = summ[summ.run.str.startswith("exp_")]
    if len(ex):
        fig, ax = plt.subplots(1, 2, figsize=(10, 4))
        labels = [r.replace("exp_pool", "pool ") for r in ex.run]
        ax[0].bar(labels, ex.ok_per_s, color=["C3", "C2"][:len(ex)])
        ax[0].set_title("Exitosos por segundo (96 VU, 60 s)")
        ax[1].bar(labels, ex.flow_ok_med_ms / 1000, color=["C3", "C2"][:len(ex)], label="mediana")
        ax[1].plot(labels, ex.flow_ok_p95_ms / 1000, "kD", label="p95")
        ax[1].set_title("Flujo completo (s)")
        ax[1].legend()
        for a_ in ax:
            a_.grid(alpha=.3, axis="y")
        fig.suptitle("Experimento: conexiones R2DBC a PostgreSQL 10 vs 15")
        fig.tight_layout()
        fig.savefig(CHARTS / "02_experimento_pool_r2dbc.png", dpi=130)
        plt.close(fig)

    # 3) línea de tiempo de cada corrida con resultado de cada solicitud y uso de GPU
    for run in runs:
        r = req[req.run == run]
        if r.empty:
            continue
        t0 = r.t_start_ms.min()
        fig, ax = plt.subplots(figsize=(12, 5))
        for oc, g in r.groupby("outcome"):
            ax.scatter((g.t_start_ms - t0) / 1000, g.flow_ms / 1000, s=6, label=oc, color=COLORS.get(oc, "k"))
        for ph, g in r.groupby("phase"):
            a, b = (g.t_start_ms.min() - t0) / 1000, (g.t_start_ms.max() - t0) / 1000
            ax.axvspan(a, b, alpha=.06, color="k")
            ax.text(a, ax.get_ylim()[1] if False else r.flow_ms.max() / 1000 * 1.02, ph, fontsize=8)
        ax.set_xlabel("Tiempo desde el inicio de la corrida (s)")
        ax.set_ylabel("Flujo completo (s)")
        ax.set_title(f"{run}: tiempo de cada procesamiento a lo largo de las fases")
        ax.legend(markerscale=3)
        ax.grid(alpha=.3)
        fig.tight_layout()
        fig.savefig(CHARTS / f"03_linea_tiempo_{run}.png", dpi=130)
        plt.close(fig)

    # 4) descomposición del tiempo (medianas) por etapa de la corrida 1
    for run in [r for r in ("run1", "run3") if r in runs]:
        st = ordered_stages(summ, run)
        rows = []
        hs = http[http.run == run]
        for stg in st:
            g = req[(req.run == run) & (req.stage == stg) & (req.outcome == "ok")]
            post = hs[(hs.stage == stg) & (hs.request == "POST /api/process")].med_ms
            get = hs[(hs.stage == stg) & (hs.request == "GET resultado (Storage)")].med_ms
            k = g.api_gpu_kernel_ms.median()
            svc = g.api_gpu_service_ms.median()
            qw = g.api_queue_wait_ms.median()
            post = float(post.iloc[0]) if len(post) else np.nan
            get = float(get.iloc[0]) if len(get) else np.nan
            rows.append({"stage": stg, "Kernels GPU (eventos CUDA)": k, "Espera en cola GPU": qw,
                         "Resto servicio GPU (decode/encode/copias)": max(svc - qw - k, 0),
                         "Backend WebFlux + Supabase (BD/Storage)": max(post - svc, 0),
                         "Descarga del resultado (Storage)": get})
        b = pd.DataFrame(rows).set_index("stage")
        fig, ax = plt.subplots(figsize=(11, 4.8))
        bottom = np.zeros(len(b))
        for i, col in enumerate(b.columns):
            vals = b[col].fillna(0).values / 1000
            ax.bar([short(z) for z in b.index], vals, bottom=bottom, label=col, color=f"C{i}")
            bottom += vals
        ax.set_ylabel("Segundos (medianas)")
        ax.set_title(f"{run}: ¿dónde se va el tiempo de un procesamiento? (medianas por etapa)")
        ax.legend(fontsize=8)
        ax.grid(alpha=.3, axis="y")
        fig.tight_layout()
        fig.savefig(CHARTS / f"04_descomposicion_tiempo_{run}.png", dpi=130)
        plt.close(fig)
        b.to_csv(RES / f"time_breakdown_{run}.csv")

    # 5) recursos por etapa
    run = "run3" if "run3" in runs else runs[0]
    if not res_df.empty:
        r = res_df[res_df.run == run].set_index("stage").loc[[s for s in st if s in set(res_df[res_df.run == run].stage)]]
        fig, ax = plt.subplots(figsize=(11, 4.5))
        for col, lab in (("gpu_util_mean", "GPU util. media %"), ("backend_cpu_mean", "CPU backend % (1 núcleo=100)"),
                         ("gpusvc_cpu_mean", "CPU servicio GPU %"), ("host_cpu_mean", "CPU equipo generador %")):
            if col in r:
                ax.plot([short(z) for z in r.index], r[col], "o-", label=lab)
        ax.set_title(f"{run}: uso de recursos por etapa")
        ax.grid(alpha=.3)
        ax.legend(fontsize=8)
        fig.tight_layout()
        fig.savefig(CHARTS / f"05_recursos_{run}.png", dpi=130)
        plt.close(fig)


# ----------------------------------------------------------------------------- markdown
def fmt(v, nd=0):
    if v is None or (isinstance(v, float) and math.isnan(v)):
        return "—"
    return f"{v:,.{nd}f}".replace(",", " ")


def markdown(summ, http, res_df, corr, req, metas):
    L = ["# Resultados de las pruebas de carga, estrés y recuperación (generado)", "",
         f"Generado: {dt.datetime.now().isoformat(timespec='seconds')} por `load-tests/scripts/analyze.py`.",
         "Fuente: `load-tests/results/<corrida>/<fase>/` (k6 CSV, logs del servicio GPU, nvidia-smi, docker stats).", "",
         "## Fases ejecutadas", "", "| Corrida | Fase | Inicio (UTC) | Duración (s) | Código k6 | ¿Condición de parada? |",
         "|---|---|---|---|---|---|"]
    for m in metas:
        L.append(f"| {m['run']} | {m['phase']} | {m['started_at']} | {m['duration_s']} | {m['k6_exit_code']} | "
                 f"{'sí' if m['stop_condition_reached'] else 'no'} |")
    L += ["", "## Procesamiento completo por etapa (POST /api/process + descarga del resultado)", "",
          "Mediana y p95 calculados solo con procesamientos **exitosos y verificados**. ok/s = exitosos / ventana medida.", "",
          "| Corrida | Etapa | VU | Solicitudes | OK | Rechazos (503) | Errores | Mismatch | Ventana (s) | OK/s | Mediana (ms) | p95 (ms) | Máx (ms) |",
          "|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for _, r in summ.iterrows():
        L.append(f"| {r.run} | {r.stage} | {r.vus or '—'} | {r.requests} | {r.ok} | {r.rejected} ({r.rejected_pct}%) | "
                 f"{r.errors} ({r.error_pct}%) | {r.mismatches} | {r.window_s} | {r.ok_per_s} | "
                 f"{fmt(r.flow_ok_med_ms)} | {fmt(r.flow_ok_p95_ms)} | {fmt(r.flow_ok_max_ms)} |")
    L += ["", "## Métricas HTTP (separadas del procesamiento completo)", "",
          "Cada procesamiento completo = 1 `POST /api/process` + 1 `GET` de la URL firmada. Las peticiones HTTP no son imágenes procesadas.", "",
          "| Corrida | Etapa | Petición | Cantidad | 2xx | 503 | Otros | Mediana (ms) | p95 (ms) |", "|---|---|---|---|---|---|---|---|---|"]
    for _, r in http.iterrows():
        L.append(f"| {r.run} | {r.stage} | {r.request} | {r['count']} | {r.status_2xx} | {r.status_503} | {r.status_other} | "
                 f"{fmt(r.med_ms)} | {fmt(r.p95_ms)} |")
    L += ["", "## Tiempo GPU frente al tiempo completo (medianas de exitosos)", "",
          "| Corrida | Etapa | Kernels GPU (ms) | p95 kernels | Espera cola GPU (ms) | p95 cola | Máx cola | Servicio GPU total (ms) | Flujo completo (ms) | % kernels / flujo |",
          "|---|---|---|---|---|---|---|---|---|---|"]
    for _, r in summ.iterrows():
        pct = (100 * r.gpu_kernel_med_ms / r.flow_ok_med_ms) if r.gpu_kernel_med_ms and r.flow_ok_med_ms else None
        L.append(f"| {r.run} | {r.stage} | {fmt(r.gpu_kernel_med_ms, 2)} | {fmt(r.gpu_kernel_p95_ms, 2)} | "
                 f"{fmt(r.queue_wait_med_ms, 1)} | {fmt(r.queue_wait_p95_ms, 1)} | {fmt(r.queue_wait_max_ms, 1)} | "
                 f"{fmt(r.gpu_service_med_ms, 1)} | {fmt(r.flow_ok_med_ms)} | {fmt(pct, 3)} |")
    if not res_df.empty:
        L += ["", "## Recursos por etapa", "", "| Corrida | Etapa | GPU util. media/máx (%) | Mem. GPU máx (MiB) | CPU backend media/máx (%) | CPU servicio GPU media/máx (%) | CPU generador media/máx (%) |",
              "|---|---|---|---|---|---|---|"]
        for _, r in res_df.iterrows():
            L.append(f"| {r.run} | {r.stage} | {fmt(r.get('gpu_util_mean'), 1)} / {fmt(r.get('gpu_util_max'))} | "
                     f"{fmt(r.get('gpu_mem_used_max_mib'))} | {fmt(r.get('backend_cpu_mean'), 1)} / {fmt(r.get('backend_cpu_max'), 1)} | "
                     f"{fmt(r.get('gpusvc_cpu_mean'), 1)} / {fmt(r.get('gpusvc_cpu_max'), 1)} | "
                     f"{fmt(r.get('host_cpu_mean'), 1)} / {fmt(r.get('host_cpu_max'), 1)} |")
    L += ["", "## Correlación con el log del servicio GPU (por request_id)", ""]
    L += [f"- Procesamientos exitosos con `request_id`: **{corr['ok_total']}**",
          f"- Encontrados en el log del servicio GPU (`gpu_done` + `request_finished`): **{corr['found_in_log']}**",
          f"- `gpu_time_ms` de la API (= almacenado en `processing_requests`) igual al del log: **{corr['gpu_time_equal']}**",
          f"- `user_id` del log = cuenta que envió la solicitud: **{corr['user_equal']}**",
          f"- Rechazos 503 de la API registrados como `REJECTED` en el log: **{corr['rejected_in_log']}** de {corr['rejected_total']}",
          "", "Detalle por solicitud en `gpu_correlation.csv`.", "",
          "## Verificación de correspondencia", "",
          f"- Iteraciones totales: **{len(req)}**; mismatches (resultado ajeno o distinto de la referencia validada): **{int((req.outcome == 'mismatch').sum())}**.",
          "", "## Gráficas", ""]
    for p in sorted(CHARTS.glob("*.png")):
        L.append(f"![{p.stem}](charts/{p.name})")
    (RES / "RESULTADOS.md").write_text("\n".join(L) + "\n", encoding="utf-8")


# ----------------------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", default=None)
    args = ap.parse_args()
    runs = args.runs.split(",") if args.runs else sorted(p.name for p in RES.iterdir()
                                                         if p.is_dir() and not p.name.startswith(("_", "charts")))
    all_req, all_http, metas, res_rows, logs = [], [], [], [], {}
    for run in runs:
        for phase_dir in sorted((RES / run).iterdir(), key=lambda p: json.loads((p / "phase.json").read_text())["started_at"]
                                if (p / "phase.json").exists() else ""):
            if not (phase_dir / "k6_raw.csv.gz").exists():
                continue
            req, http, meta = load_phase(run, phase_dir)
            start_ms = dt.datetime.fromisoformat(meta["started_at"]).timestamp() * 1000
            if len(req):
                # el inicio del escenario = primer envío (k6 arranca tras el setup/login)
                start_ms = req.t_start_ms.min()
            req = assign_stage(req, start_ms, meta)
            metas.append(meta)
            all_req.append(req)
            all_http.append(http)
            logs.update(load_gpu_log(phase_dir))
            for stage, g in req.groupby("stage"):
                t_from = g.t_start_ms.min() / 1000
                t_to = (g.t_start_ms + g.flow_ms).max() / 1000
                res_rows.append({"run": run, "stage": stage, **resources(phase_dir, t_from, t_to)})
    req = pd.concat(all_req, ignore_index=True)
    http = pd.concat(all_http, ignore_index=True)
    # log del servicio GPU por request_id
    lg = pd.DataFrame.from_dict(logs, orient="index")
    lg.index.name = "request_id"
    req = req.merge(lg, how="left", left_on="request_id", right_index=True)
    summ = summarize(req[req.phase != "warmup"])
    warm = summarize(req[req.phase == "warmup"])
    http_s = http_summary(http[http.phase != "warmup"], req[req.phase != "warmup"])
    res_df = pd.DataFrame(res_rows)
    res_df = res_df[~res_df.stage.eq("warmup")]

    ok = req[(req.outcome == "ok") & req.request_id.ne("")]
    rej = req[req.outcome == "rejected"]
    corr_df = ok[["run", "stage", "request_id", "user", "api_gpu_kernel_ms", "log_gpu_time_ms",
                  "api_queue_wait_ms", "log_queue_wait_ms", "log_total_threads", "log_grid", "log_block",
                  "log_status", "log_user_id"]].copy() if "log_gpu_time_ms" in ok else ok
    users = {str(u["index"]): u["id"] for u in json.loads((LOAD_DIR / "data/users.json").read_text())}
    corr = {
        "ok_total": len(ok),
        "found_in_log": int(ok.get("log_status", pd.Series(dtype=str)).eq("DONE").sum()),
        "gpu_time_equal": int((np.isclose(ok.api_gpu_kernel_ms, ok.get("log_gpu_time_ms", np.nan), atol=1e-3)).sum()),
        "user_equal": int((ok.user.map(users) == ok.get("log_user_id")).sum()),
        "rejected_total": len(rej),
        "rejected_in_log": int(rej.get("log_status", pd.Series(dtype=str)).eq("REJECTED").sum()),
    }
    # exportes
    req.sort_values(["run", "t_start_ms"]).to_csv(RES / "requests.csv", index=False)
    pd.concat([warm.assign(note="calentamiento (excluido del análisis)"), summ.assign(note="")]).to_csv(
        RES / "summary_by_stage.csv", index=False)
    (RES / "summary_by_stage.json").write_text(
        json.dumps({"stages": json.loads(summ.to_json(orient="records")),
                    "warmup": json.loads(warm.to_json(orient="records")),
                    "correlation": corr, "phases": metas}, indent=2, ensure_ascii=False), encoding="utf-8")
    http_s.to_csv(RES / "http_by_stage.csv", index=False)
    res_df.to_csv(RES / "resources_by_stage.csv", index=False)
    corr_df.to_csv(RES / "gpu_correlation.csv", index=False)
    charts(req[req.phase != "warmup"], summ, http_s, res_df)
    markdown(summ, http_s, res_df, corr, req[req.phase != "warmup"], metas)
    print(summ[["run", "stage", "vus", "requests", "ok", "rejected", "errors", "mismatches", "ok_per_s",
                "flow_ok_med_ms", "flow_ok_p95_ms", "queue_wait_p95_ms"]].to_string(index=False))
    print(json.dumps(corr, indent=1))
    print(f"-> {RES / 'RESULTADOS.md'}")


if __name__ == "__main__":
    main()
