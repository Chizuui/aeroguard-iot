#!/usr/bin/env python3
"""Publish fake AeroGuard telemetry so the whole stack can be demoed without hardware.

    pip3 install paho-mqtt
    python3 simulate_sensors.py --host localhost --scenario normal
    python3 simulate_sensors.py --host localhost --scenario danger

Broker produksi menolak klien anonim. Login sebagai akun sensor:

    export MQTT_USER=esp32-sensor MQTT_PASS=<MQTT_SENSOR_PASS dari cloud/.env>
    python3 simulate_sensors.py --scenario danger

Bila MQTT_PASS kosong, skrip membaca MQTT_SENSOR_PASS dari --env-file (default cloud/.env).
Payload dan topik sama dengan firmware Device 1.
"""
from __future__ import annotations

import argparse
import os
import json
import math
import random
import sys
import threading
import time

import paho.mqtt.client as mqtt

TOPIC_SMOKE = "aeroguard/room/smoke"
TOPIC_CLIMATE = "aeroguard/room/climate"



def index_to_ppm(idx: int) -> int:
    """Kira-kira ppm firmware Device 1 untuk indeks asap 0-1000 (waspada 200 ~16 ppm, bahaya 300 ~50 ppm)."""
    if idx <= 200:
        return round(6 + idx * 10 / 200)
    if idx <= 300:
        return round(16 + (idx - 200) * 34 / 100)
    return round(50 + (idx - 300) * 0.5)

def classify(smoke: int, flame: int, temp: float) -> str:
    if smoke >= 300 or flame >= 60 or temp >= 50:
        return "BAHAYA"
    if smoke >= 200 or flame >= 30 or temp >= 35:
        return "WASPADA"
    return "AMAN"


def read_env_file(path: str) -> dict:
    env = {}
    try:
        for line in open(path, encoding="utf-8"):
            if "=" in line and not line.lstrip().startswith("#"):
                k, v = line.strip().split("=", 1)
                env[k.strip()] = v.strip()
    except OSError:
        pass
    return env


def main() -> None:
    parser = argparse.ArgumentParser(description="AeroGuard sensor simulator")
    parser.add_argument("--host", default="mqtt.chizuui.com")
    parser.add_argument("--port", type=int, default=443)
    parser.add_argument("--user", default=os.environ.get("MQTT_USER"), help="username MQTT (akun esp32-sensor); atau env MQTT_USER")
    parser.add_argument("--password", default=os.environ.get("MQTT_PASS"), help="password MQTT; atau env MQTT_PASS")
    parser.add_argument("--env-file", default=os.path.join(os.path.dirname(__file__), "..", ".env"), help="sumber MQTT_SENSOR_PASS bila --password kosong")
    parser.add_argument("--interval", type=float, default=2.0, help="seconds between packets")
    parser.add_argument("--scenario", choices=["random", "normal", "danger", "warning"], default="random")
    parser.add_argument("--transport", choices=["tcp", "websockets"], default=None, help="Auto-detect based on port if omitted")
    args = parser.parse_args()

    transport = args.transport
    if transport is None:
        transport = "websockets" if args.port in (443, 8083, 8084) else "tcp"

    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=f"sim-{random.randint(1000, 9999)}", transport=transport)
    if transport == "websockets":
        client.ws_set_options(path="/mqtt")
        if args.port == 443:
            import ssl
            client.tls_set_context(ssl.create_default_context())

    if not args.user and not args.password:
        # Broker produksi wajib login; pakai akun sensor bila password tersedia.
        pw = read_env_file(args.env_file).get("MQTT_SENSOR_PASS")
        if pw:
            args.user, args.password = "esp32-sensor", pw
    if args.user:
        client.username_pw_set(args.user, args.password)

    connected = threading.Event()
    rejected = []

    def on_connect(_c, _u, _f, reason, _p):
        if reason.is_failure:
            rejected.append(str(reason))
        connected.set()

    client.on_connect = on_connect
    client.connect(args.host, args.port, keepalive=30)
    client.loop_start()
    if not connected.wait(10) or rejected:
        client.loop_stop()
        sys.exit(f"Gagal terhubung: {rejected[0] if rejected else 'timeout'}. "
                 "Broker butuh login: set MQTT_USER=esp32-sensor dan MQTT_PASS (MQTT_SENSOR_PASS di cloud/.env).")
    print(f"Terhubung ke {args.host}:{args.port} [{transport}] — skenario {args.scenario}. Ctrl+C untuk berhenti.")

    tick = 0
    try:
        while True:
            tick += 1
            wave = (math.sin(tick / 9.0) + 1) / 2  # 0..1

            if args.scenario == "random":
                # Random dinamis berganti-ganti (fluktuasi aman, kadang melonjak waspada/bahaya)
                rnd = random.random()
                if rnd < 0.15:  # 15% peluang bahaya spike
                    smoke = random.randint(310, 520)
                    flame = random.randint(60, 100)
                    temp = round(random.uniform(50.0, 58.0), 1)
                elif rnd < 0.35:  # 20% peluang waspada
                    smoke = random.randint(200, 290)
                    flame = random.randint(30, 58)
                    temp = round(random.uniform(35.0, 48.0), 1)
                else:  # 65% kondisi normal bervariasi
                    smoke = random.randint(50, 190)
                    flame = random.randint(0, 20)
                    temp = round(random.uniform(25.0, 33.5), 1)
            elif args.scenario == "danger":
                smoke = int(320 + wave * 120 + random.random() * 15)
                flame = int(60 + wave * 35)
                temp = round(51.0 + wave * 4, 1)
            elif args.scenario == "warning":
                smoke = int(205 + wave * 60)
                flame = int(30 + wave * 25)
                temp = round(36.0 + wave * 4, 1)
            else:
                smoke = int(70 + wave * 110 + random.random() * 10)
                flame = int(2 + wave * 15)
                temp = round(27.5 + wave * 5 + random.random(), 1)
            humidity = round(60 - wave * 8 + random.random(), 1)
            status = classify(smoke, flame, temp)
            now = int(time.time())

            client.publish(
                TOPIC_SMOKE,
                json.dumps(
                    {
                        "node_id": "ESP32-SENS-01",
                        "smoke_adc": smoke,
                        "co_adc": flame,  # nama lama, kompatibel APK lama
                        "flame_pct": flame,
                        "flame_detected": flame >= 60,
                        "smoke_ppm": index_to_ppm(smoke),
                        "status": status,
                        "preheated": True,
                        "uptime_sec": tick * int(args.interval),
                        "timestamp": now,
                    }
                ),
            )
            client.publish(
                TOPIC_CLIMATE,
                json.dumps(
                    {
                        "node_id": "ESP32-ACT-01",
                        "temperature": temp,
                        "humidity": humidity,
                        # fan_state/siren_state sengaja TIDAK dikirim: status
                        # aktuator yang benar hanya berasal dari Device 2.
                        "timestamp": now,
                    }
                ),
            )

            print(f"[{tick:04d}] smoke={smoke} flame={flame} temp={temp} hum={humidity} -> {status}")
            time.sleep(args.interval)
    except KeyboardInterrupt:
        print("\nDihentikan.")
    finally:
        client.loop_stop()
        client.disconnect()


if __name__ == "__main__":
    main()
