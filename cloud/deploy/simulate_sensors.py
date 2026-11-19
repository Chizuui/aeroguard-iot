#!/usr/bin/env python3
"""Publish fake AeroGuard telemetry so the whole stack can be demoed without hardware.

    pip3 install paho-mqtt
    python3 simulate_sensors.py --host localhost --scenario normal
    python3 simulate_sensors.py --host localhost --scenario danger

Payload shape and topics match hardware/node{1,2}/src/main.cpp exactly.
"""
from __future__ import annotations

import argparse
import json
import math
import random
import time

import paho.mqtt.client as mqtt

TOPIC_SMOKE = "aeroguard/room/smoke"
TOPIC_CLIMATE = "aeroguard/room/climate"


def classify(smoke: int, co: int, temp: float) -> str:
    if smoke >= 300 or co >= 200 or temp >= 50:
        return "BAHAYA"
    if smoke >= 200 or co >= 100 or temp >= 35:
        return "WASPADA"
    return "AMAN"


def main() -> None:
    parser = argparse.ArgumentParser(description="AeroGuard sensor simulator")
    parser.add_argument("--host", default="mqtt.chizuui.com")
    parser.add_argument("--port", type=int, default=443)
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

    client.connect(args.host, args.port, keepalive=30)
    client.loop_start()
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
                    co = random.randint(210, 320)
                    temp = round(random.uniform(50.0, 58.0), 1)
                elif rnd < 0.35:  # 20% peluang waspada
                    smoke = random.randint(200, 290)
                    co = random.randint(100, 195)
                    temp = round(random.uniform(35.0, 48.0), 1)
                else:  # 65% kondisi normal bervariasi
                    smoke = random.randint(50, 190)
                    co = random.randint(20, 85)
                    temp = round(random.uniform(25.0, 33.5), 1)
            elif args.scenario == "danger":
                smoke = int(320 + wave * 120 + random.random() * 15)
                co = int(210 + wave * 60)
                temp = round(51.0 + wave * 4, 1)
            elif args.scenario == "warning":
                smoke = int(205 + wave * 60)
                co = int(105 + wave * 30)
                temp = round(36.0 + wave * 4, 1)
            else:
                smoke = int(70 + wave * 110 + random.random() * 10)
                co = int(30 + wave * 45)
                temp = round(27.5 + wave * 5 + random.random(), 1)
            humidity = round(60 - wave * 8 + random.random(), 1)
            status = classify(smoke, co, temp)
            now = int(time.time())

            client.publish(
                TOPIC_SMOKE,
                json.dumps(
                    {
                        "node_id": "ESP32-SENS-01",
                        "smoke_adc": smoke,
                        "co_adc": co,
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

            print(f"[{tick:04d}] smoke={smoke} co={co} temp={temp} hum={humidity} -> {status}")
            time.sleep(args.interval)
    except KeyboardInterrupt:
        print("\nDihentikan.")
    finally:
        client.loop_stop()
        client.disconnect()


if __name__ == "__main__":
    main()
