"""Orquesta las fases de carga con k6 y registra la evidencia de cada una.

Por fase guarda en load-tests/results/<run>/<fase>/:
  k6_raw.csv.gz     todas las muestras de k6 (incluye flow_ms por solicitud con request_id)
  k6_summary.json   resumen exportado por k6 (handleSummary)
  k6_stdout.txt     salida de consola de k6
  gpu_log.jsonl     líneas del log del servicio GPU emitidas durante la fase (por request_id)
  gpu_stats_before.json / gpu_stats_after.json   contadores del servicio GPU (GET /stats)
  nvidia_smi.csv    uso de GPU, memoria y temperatura cada 500 ms
  containers.csv    CPU y memoria de upsglam-backend y upsglam-gpu (docker stats)
  host.csv          CPU y memoria del equipo que genera la carga
  phase.json        inicio, fin, código de salida de k6 (99 = se cumplió una condición de parada)

k6 corre en el contenedor oficial grafana/k6 (versión fija) en el mismo equipo y llama a la
API por el puerto publicado (http://host.docker.internal:8080), igual que un cliente en la LAN.

Uso:
  py load-tests/scripts/run_tests.py --run run1 --phases warmup,load,stress,recovery
  py load-tests/scripts/run_tests.py --run run2 --phases warmup,load
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import json
import os
import subprocess
import threading
import time

import httpx
import psutil

from cleanup import clean_storage
from common import LOAD_DIR, ROOT, USERS_FILE, load_env

K6_IMAGE = "grafana/k6:2.4.0"
GPU_LOG = ROOT / "gpu-service" / "logs" / "gpu-service.log"


def now_iso():
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="milliseconds")


class Monitor:
    def __init__(self, out_dir):
        self.out = out_dir
        self.stop = threading.Event()
        self.threads = []
        self.smi = None

    def start(self):
        self.smi = subprocess.Popen(
            ["nvidia-smi", "--query-gpu=timestamp,utilization.gpu,utilization.memory,memory.used,temperature.gpu",
             "--format=csv,nounits", "-lms", "500"],
            stdout=open(self.out / "nvidia_smi.csv", "w", encoding="utf-8"), stderr=subprocess.DEVNULL)
        for fn in (self._host, self._containers):
            t = threading.Thread(target=fn, daemon=True)
            t.start()
            self.threads.append(t)

    def _host(self):
        with open(self.out / "host.csv", "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(["t", "cpu_percent", "mem_percent"])
            psutil.cpu_percent(None)
            while not self.stop.wait(1.0):
                w.writerow([round(time.time(), 3), psutil.cpu_percent(None), psutil.virtual_memory().percent])
                f.flush()

    def _containers(self):
        with open(self.out / "containers.csv", "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(["t", "container", "cpu_percent", "mem_usage"])
            while not self.stop.is_set():
                try:
                    r = subprocess.run(["docker", "stats", "--no-stream", "--format", "{{json .}}",
                                        "upsglam-backend", "upsglam-gpu"],
                                       capture_output=True, text=True, timeout=20)
                    t = round(time.time(), 3)
                    for line in r.stdout.splitlines():
                        d = json.loads(line)
                        w.writerow([t, d["Name"], d["CPUPerc"].rstrip("%"), d["MemUsage"]])
                    f.flush()
                except Exception:
                    pass
                self.stop.wait(2.0)

    def finish(self):
        self.stop.set()
        for t in self.threads:
            t.join(timeout=25)
        if self.smi:
            self.smi.terminate()


def gpu_stats():
    try:
        return httpx.get("http://localhost:8000/stats", timeout=10).json()
    except Exception as e:
        return {"error": str(e)}


class RollingCleaner:
    """Durante fases largas borra cada 20 s las imágenes de prueba con más de 45 s de antigüedad
    (ya descargadas y verificadas por k6), para no agotar la cuota de Storage."""

    def __init__(self, env):
        self.env, self.stop, self.deleted = env, threading.Event(), 0
        self.users = json.loads(USERS_FILE.read_text(encoding="utf-8"))
        self.t = threading.Thread(target=self._loop, daemon=True)

    def _loop(self):
        while not self.stop.wait(20):
            try:
                self.deleted += clean_storage(self.env, self.users, older_than_s=45)
            except Exception as e:
                print("limpieza continua:", e)

    def __enter__(self):
        self.t.start()
        return self

    def __exit__(self, *a):
        self.stop.set()
        self.t.join(60)


def run_phase(env, run, phase, extra_env, rolling_cleanup=False):
    out = LOAD_DIR / "results" / run / phase
    out.mkdir(parents=True, exist_ok=True)
    log_offset = GPU_LOG.stat().st_size if GPU_LOG.exists() else 0
    (out / "gpu_stats_before.json").write_text(json.dumps(gpu_stats(), indent=2), encoding="utf-8")
    mon = Monitor(out)
    mon.start()
    started = now_iso()
    t0 = time.time()
    container_out = f"/work/results/{run}/{phase}"
    k6_env = {"PHASE": phase, "API_URL": env.get("K6_API_URL", "http://host.docker.internal:8080"),
              "SUPABASE_URL": env["SUPABASE_URL"], "SUPABASE_ANON_KEY": env["SUPABASE_ANON_KEY"],
              "LOADTEST_PASSWORD": env["LOADTEST_PASSWORD"], "OUT_DIR": container_out, **extra_env}
    cmd = ["docker", "run", "--rm", "-v", f"{LOAD_DIR}:/work", "-w", "/work/k6"]
    for k in k6_env:
        cmd += ["-e", k]                      # el valor viaja por el entorno, no en la línea de comandos
    cmd += [K6_IMAGE, "run", "--quiet", "--out", f"csv={container_out}/k6_raw.csv.gz", "upsglam-load.js"]
    print(f"\n=== {run}/{phase}  ({started})")
    cleaner = RollingCleaner(env) if rolling_cleanup else None
    if cleaner:
        cleaner.__enter__()
    with open(out / "k6_stdout.txt", "w", encoding="utf-8") as f:
        proc = subprocess.run(cmd, env={**os.environ, **k6_env}, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
        f.write(proc.stdout)
    if cleaner:
        cleaner.__exit__()
    print(proc.stdout[-1500:])
    ended = now_iso()
    mon.finish()
    (out / "gpu_stats_after.json").write_text(json.dumps(gpu_stats(), indent=2), encoding="utf-8")
    if GPU_LOG.exists():
        with open(GPU_LOG, "rb") as f:
            f.seek(log_offset)
            (out / "gpu_log.jsonl").write_bytes(f.read())
    meta = {"run": run, "phase": phase, "started_at": started, "ended_at": ended,
            "duration_s": round(time.time() - t0, 1), "k6_exit_code": proc.returncode,
            "stop_condition_reached": proc.returncode == 99, "k6_image": K6_IMAGE,
            "api_url": k6_env["API_URL"], "extra_env": extra_env,
            "rolling_storage_cleanup": bool(rolling_cleanup),
            "files_deleted_during_phase": cleaner.deleted if cleaner else 0}
    (out / "phase.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"k6 exit={proc.returncode}  duracion={meta['duration_s']} s")
    return meta


def cleanup(env):
    users = json.loads(USERS_FILE.read_text(encoding="utf-8"))
    n = clean_storage(env, users)
    print(f"limpieza de Storage: {n} archivos de prueba eliminados")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--phases", default="warmup,load,stress,recovery")
    ap.add_argument("--pause-before-recovery", type=int, default=30)
    ap.add_argument("--think", default="0.5")
    ap.add_argument("--max-stress-vus", default="48")
    ap.add_argument("--stress-start", default="8")
    ap.add_argument("--stress-step", default="8")
    ap.add_argument("--probe-vus", default="96")
    ap.add_argument("--rolling-cleanup", action="store_true",
                    help="borrar imágenes de prueba antiguas DURANTE el estrés (cuota de Storage)")
    ap.add_argument("--keep-storage", action="store_true", help="no borrar las imágenes de prueba")
    args = ap.parse_args()
    env = load_env()
    if not env.get("LOADTEST_PASSWORD"):
        raise SystemExit("Falta LOADTEST_PASSWORD en .env")
    cleaned_at = None
    for phase in args.phases.split(","):
        if phase == "recovery" and args.pause_before_recovery:
            # La limpieza de Storage tras el estrés cuenta dentro de la pausa (carga = 0).
            left = args.pause_before_recovery - (time.time() - (cleaned_at or time.time()))
            print(f"pausa con carga 0 antes de la recuperacion: {args.pause_before_recovery} s")
            time.sleep(max(0, left))
        phase_end = time.time()
        run_phase(env, args.run, phase, {"THINK_S": args.think, "MAX_STRESS_VUS": args.max_stress_vus,
                                         "STRESS_START": args.stress_start, "STRESS_STEP": args.stress_step,
                                         "PROBE_VUS": args.probe_vus},
                  rolling_cleanup=args.rolling_cleanup and phase in ("stress", "probe"))
        if not args.keep_storage:
            phase_end = time.time()
            cleanup(env)
        cleaned_at = phase_end


if __name__ == "__main__":
    main()
