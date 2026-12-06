"""Borra de Supabase Storage las imágenes generadas por las cuentas de prueba.

Las pruebas suben ~450 KB por solicitud (original + resultado); se limpian después de
cada fase para no agotar la cuota de Storage del proyecto. Solo toca las carpetas
{user_id}/ de las cuentas loadtestNN@upsglam.test (load-tests/data/users.json).

Las filas de processing_requests (historial + métricas GPU) se CONSERVAN como evidencia,
salvo que se pase --rows. Con --accounts también elimina las cuentas de prueba.

Uso: py load-tests/scripts/cleanup.py [--rows] [--accounts]
"""
from __future__ import annotations

import argparse
import json

import httpx

from common import USERS_FILE, admin_headers, load_env

BUCKETS = ("originals", "processed")


def list_paths(env, bucket, prefix, older_than_s=None):
    import datetime as dt
    limit_t = (dt.datetime.now(dt.timezone.utc) - dt.timedelta(seconds=older_than_s)) if older_than_s else None
    paths, offset = [], 0
    while True:
        r = httpx.post(f"{env['SUPABASE_URL']}/storage/v1/object/list/{bucket}", headers=admin_headers(env),
                       json={"prefix": prefix, "limit": 1000, "offset": offset}, timeout=60)
        r.raise_for_status()
        items = r.json()
        for it in items:
            if not it.get("id"):
                continue
            if limit_t is not None:
                created = dt.datetime.fromisoformat(it["created_at"].replace("Z", "+00:00"))
                if created > limit_t:
                    continue
            paths.append(f"{prefix}{it['name']}")
        if len(items) < 1000:
            return paths
        offset += 1000


def clean_storage(env, users, older_than_s=None) -> int:
    total = 0
    for u in users:
        for b in BUCKETS:
            paths = list_paths(env, b, f"{u['id']}/", older_than_s)
            for i in range(0, len(paths), 100):
                httpx.request("DELETE", f"{env['SUPABASE_URL']}/storage/v1/object/{b}",
                              headers=admin_headers(env), json={"prefixes": paths[i:i + 100]},
                              timeout=60).raise_for_status()
            total += len(paths)
    return total


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rows", action="store_true", help="también borra processing_requests de las cuentas")
    ap.add_argument("--accounts", action="store_true", help="también elimina las cuentas de prueba")
    args = ap.parse_args()
    env = load_env()
    users = json.loads(USERS_FILE.read_text(encoding="utf-8"))
    print(f"Storage: {clean_storage(env, users)} archivos eliminados")
    if args.rows or args.accounts:
        ids = ",".join(u["id"] for u in users)
        r = httpx.delete(f"{env['SUPABASE_URL']}/rest/v1/processing_requests?user_id=in.({ids})",
                         headers=admin_headers(env), timeout=60)
        r.raise_for_status()
        print("processing_requests de las cuentas de prueba eliminadas")
    if args.accounts:
        for u in users:
            httpx.delete(f"{env['SUPABASE_URL']}/auth/v1/admin/users/{u['id']}",
                         headers=admin_headers(env), timeout=30).raise_for_status()
        print(f"{len(users)} cuentas eliminadas")


if __name__ == "__main__":
    main()
