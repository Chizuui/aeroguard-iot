#!/usr/bin/env python3
"""Aktifkan autentikasi + otorisasi MQTT di EMQX (idempoten, aman dijalankan ulang).

Hasil akhir:
  * Anonim DITOLAK.
  * Akun tetap (password dari .env): esp32-sensor, esp32-actuator, backend.
  * Pengguna aplikasi/web: login dengan token JWT backend sebagai password MQTT,
    username = email. Izin per peran dibaca dari klaim `acl` di token.
  * Aturan akses (file ACL) menolak semua yang tidak disebut.

Pemakaian (di VM, folder cloud/):
    python3 deploy/setup_mqtt_auth.py                # memakai .env dan http://localhost:18083
    python3 deploy/setup_mqtt_auth.py --api http://localhost:28083 --env /path/.env

PERINGATAN: begitu dijalankan di broker produksi, semua klien yang belum memakai
login (ESP32 lama, APK lama, web lama) langsung ditolak.
"""
import argparse
import json
import sys
import urllib.error
import urllib.request

ACL_RULES = """\
{allow, {username, "esp32-sensor"}, publish, ["aeroguard/room/smoke", "aeroguard/room/climate"]}.
{allow, {username, "esp32-sensor"}, subscribe, ["aeroguard/room/control/calibrate"]}.
{allow, {username, "esp32-actuator"}, publish, ["aeroguard/room/climate", "aeroguard/room/status"]}.
{allow, {username, "esp32-actuator"}, subscribe, ["aeroguard/room/smoke", "aeroguard/room/control/fan", "aeroguard/room/control/siren"]}.
{allow, {username, "backend"}, all, ["aeroguard/room/#"]}.
{deny, all}.
"""


def load_env(path):
    env = {}
    with open(path, encoding="utf-8") as f:
        for raw in f:
            line = raw.strip().replace("\r", "")
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            env[k.strip()] = v.strip()
    return env


class Emqx:
    def __init__(self, base, user, password):
        self.base = base.rstrip("/") + "/api/v5"
        self.token = self.call("POST", "/login", {"username": user, "password": password}, auth=False)["token"]

    def call(self, method, path, body=None, auth=True, ok=(200, 201, 204)):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(self.base + path, data=data, method=method)
        req.add_header("Content-Type", "application/json")
        if auth:
            req.add_header("Authorization", "Bearer " + self.token)
        try:
            with urllib.request.urlopen(req, timeout=15) as r:
                raw = r.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            if e.code in ok:
                return {}
            detail = e.read().decode(errors="replace")[:300]
            raise SystemExit(f"{method} {path} -> HTTP {e.code}: {detail}")

    def status(self, method, path, body=None):
        try:
            self.call(method, path, body)
            return 200
        except SystemExit as e:
            return int(str(e).split("HTTP ")[1].split(":")[0])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--api", default="http://localhost:18083")
    ap.add_argument("--env", default=".env")
    a = ap.parse_args()
    env = load_env(a.env)
    need = ["EMQX_DASH_USER", "EMQX_DASH_PASS", "JWT_SECRET",
            "MQTT_BACKEND_PASS", "MQTT_SENSOR_PASS", "MQTT_ACTUATOR_PASS"]
    miss = [k for k in need if not env.get(k)]
    if miss:
        sys.exit("Kunci belum ada di .env: " + ", ".join(miss))

    e = Emqx(a.api, env["EMQX_DASH_USER"], env["EMQX_DASH_PASS"])

    # --- 1. Autentikasi: database internal (akun tetap) lalu JWT (aplikasi/web)
    existing = {x["id"] for x in e.call("GET", "/authentication")} if True else set()
    builtin = {
        "mechanism": "password_based", "backend": "built_in_database",
        "user_id_type": "username",
        "password_hash_algorithm": {"name": "sha256", "salt_position": "suffix"},
    }
    jwt = {
        "mechanism": "jwt", "use_jwks": False, "algorithm": "hmac-based",
        "secret": env["JWT_SECRET"], "secret_base64_encoded": False,
        "from": "password", "acl_claim_name": "acl",
        "disconnect_after_expire": True,  # putus otomatis saat token kedaluwarsa
        # username MQTT wajib sama dengan email di token -> pengguna tidak bisa
        # menyamar jadi akun tetap seperti "backend" (email selalu memuat "@").
        "verify_claims": {"email": "${username}"},
    }
    if "password_based:built_in_database" not in existing:
        e.call("POST", "/authentication", builtin)
    if "jwt" not in existing:
        e.call("POST", "/authentication", jwt)
    else:
        e.call("PUT", "/authentication/jwt", jwt)

    users = {"esp32-sensor": env["MQTT_SENSOR_PASS"],
             "esp32-actuator": env["MQTT_ACTUATOR_PASS"],
             "backend": env["MQTT_BACKEND_PASS"]}
    base = "/authentication/password_based:built_in_database/users"
    for name, pw in users.items():
        if e.status("POST", base, {"user_id": name, "password": pw}) == 409:
            e.call("PUT", f"{base}/{name}", {"password": pw})

    # --- 2. Otorisasi: ganti aturan file bawaan (yang berakhir "allow all")
    e.call("PUT", "/authorization/sources/file", {"type": "file", "enable": True, "rules": ACL_RULES})

    print("OK: autentikasi + otorisasi MQTT aktif")
    print("  authenticators :", [x["id"] for x in e.call("GET", "/authentication")])
    print("  akun tetap     :", sorted(users))
    print("  sources authz  :", [x["type"] for x in e.call("GET", "/authorization/sources")["sources"]])


if __name__ == "__main__":
    main()
