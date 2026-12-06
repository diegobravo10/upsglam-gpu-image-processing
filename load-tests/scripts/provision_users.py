"""Crea (idempotente) las cuentas de prueba loadtest01..NN@upsglam.test en Supabase Auth.

Usa la API de administración de Supabase Auth con la service role key, con el correo
ya confirmado, para no depender de la confirmación por email ni de los límites de
registro. El trigger `on_auth_user_created` crea el perfil de cada cuenta.

Uso:  py load-tests/scripts/provision_users.py --users 8
Salida: load-tests/data/users.json  (emails e ids; las contraseñas NO se guardan)
"""
from __future__ import annotations

import argparse
import json

import httpx

from common import DATA_DIR, USERS_FILE, admin_headers, email_for, load_env, login, test_password


def find_user(env, email):
    r = httpx.get(f"{env['SUPABASE_URL']}/auth/v1/admin/users", headers=admin_headers(env),
                  params={"page": 1, "per_page": 1000}, timeout=30)
    r.raise_for_status()
    for u in r.json().get("users", []):
        if u.get("email") == email:
            return u
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--users", type=int, default=8)
    args = ap.parse_args()
    env = load_env()
    pw = test_password(env)
    users = []
    for i in range(1, args.users + 1):
        email = email_for(i)
        u = find_user(env, email)
        if u is None:
            r = httpx.post(f"{env['SUPABASE_URL']}/auth/v1/admin/users", headers=admin_headers(env),
                           json={"email": email, "password": pw, "email_confirm": True,
                                 "user_metadata": {"username": f"loadtest{i:02d}",
                                                   "display_name": f"Prueba de carga {i:02d}"}},
                           timeout=30)
            r.raise_for_status()
            u = r.json()
            state = "creada"
        else:
            # asegura que la contraseña coincide con LOADTEST_PASSWORD
            httpx.put(f"{env['SUPABASE_URL']}/auth/v1/admin/users/{u['id']}", headers=admin_headers(env),
                      json={"password": pw, "email_confirm": True}, timeout=30).raise_for_status()
            state = "existente"
        login(env, email, pw)            # comprueba que el login real funciona
        users.append({"index": i, "email": email, "id": u["id"]})
        print(f"{email}  {u['id']}  ({state}, login OK)")
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    USERS_FILE.write_text(json.dumps(users, indent=2), encoding="utf-8")
    print(f"-> {USERS_FILE}")


if __name__ == "__main__":
    main()
