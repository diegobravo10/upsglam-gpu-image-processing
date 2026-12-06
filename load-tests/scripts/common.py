"""Utilidades compartidas por las pruebas de carga (load-tests/) y la validación funcional (validation/).

- Lee el .env de la raíz del repositorio (nunca imprime secretos).
- Inicia sesión con Supabase Auth (el mismo endpoint que usa la app Flutter).
- Administra las cuentas de prueba loadtestNN@upsglam.test con la service role key
  (solo desde este equipo; la clave nunca va a la APK ni al repositorio).
"""
from __future__ import annotations

import os
import pathlib

import httpx

ROOT = pathlib.Path(__file__).resolve().parents[2]
LOAD_DIR = ROOT / "load-tests"
DATA_DIR = LOAD_DIR / "data"
USERS_FILE = DATA_DIR / "users.json"            # solo emails e ids (sin contraseñas)
TEST_DOMAIN = "upsglam.test"


def load_env() -> dict:
    env = {}
    path = ROOT / ".env"
    if path.exists():
        for line in path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            env[k.strip()] = v.strip().strip('"').strip("'")
    env.update({k: v for k, v in os.environ.items() if k.startswith(("SUPABASE_", "LOADTEST_", "API_"))})
    for key in ("SUPABASE_URL", "SUPABASE_ANON_KEY"):
        if not env.get(key):
            raise SystemExit(f"Falta {key} en .env")
    return env


def test_password(env: dict) -> str:
    pw = env.get("LOADTEST_PASSWORD") or "UpsGlam-Pruebas-2026!"
    return pw


def email_for(i: int) -> str:
    return f"loadtest{i:02d}@{TEST_DOMAIN}"


def login(env: dict, email: str, password: str) -> dict:
    """Supabase Auth: grant_type=password. Devuelve {access_token, user:{id,...}}."""
    r = httpx.post(f"{env['SUPABASE_URL']}/auth/v1/token?grant_type=password",
                   headers={"apikey": env["SUPABASE_ANON_KEY"]},
                   json={"email": email, "password": password}, timeout=30)
    r.raise_for_status()
    return r.json()


def admin_headers(env: dict) -> dict:
    key = env.get("SUPABASE_SERVICE_ROLE_KEY")
    if not key:
        raise SystemExit("Falta SUPABASE_SERVICE_ROLE_KEY en .env (necesaria para crear/limpiar cuentas de prueba)")
    return {"apikey": key, "Authorization": f"Bearer {key}"}


def api_url(env: dict) -> str:
    return env.get("API_URL", "http://localhost:8080").rstrip("/")
