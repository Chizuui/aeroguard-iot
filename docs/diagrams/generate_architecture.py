"""
Generator Model Desain / Arsitektur Data AeroGuard (Tanpa Aktuator).
Menghasilkan 2 diagram PNG di docs/diagrams/:
  1. arsitektur_data_flow.png  -> Model arsitektur aliran data (siapa kirim ke siapa, diproses di mana)
  2. dfd_aeroguard.png         -> Data Flow Diagram (DFD) Level 0 & Level 1
Jalankan: python docs/diagrams/generate_architecture.py
"""
import os
from PIL import Image, ImageDraw, ImageFont

OUT_DIR = os.path.dirname(os.path.abspath(__file__))

# Palet warna konsisten
BG = "#FFFFFF"
INK = "#1A1C1E"
MUTED = "#5F6368"
BLUE = "#1B6EF3"
BLUE_BG = "#EAF1FE"
GREEN = "#147D45"
GREEN_BG = "#E8F5EE"
ORANGE = "#B45309"
ORANGE_BG = "#FEF3C7"
PURPLE = "#6B21A8"
PURPLE_BG = "#F3E8FF"
TEAL = "#0F766E"
TEAL_BG = "#E6FFFA"
RED = "#B91C1C"
RED_BG = "#FEE2E2"
GREY_BG = "#F1F3F4"
LINE = "#4B5563"


def font(size, bold=False):
    candidates = [
        "C:/Windows/Fonts/segoeuib.ttf" if bold else "C:/Windows/Fonts/segoeui.ttf",
        "C:/Windows/Fonts/arialbd.ttf" if bold else "C:/Windows/Fonts/arial.ttf",
    ]
    for c in candidates:
        if os.path.exists(c):
            return ImageFont.truetype(c, size)
    return ImageFont.load_default()


def rounded(d, box, radius=16, fill=BG, outline=LINE, width=2):
    d.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)


def center_text(d, box, text, fnt, fill=INK, line_gap=6):
    lines = text.split("\n")
    heights = []
    for ln in lines:
        bbox = d.textbbox((0, 0), ln, font=fnt)
        heights.append(bbox[3] - bbox[1])
    total = sum(heights) + line_gap * (len(lines) - 1)
    y = box[1] + (box[3] - box[1] - total) / 2
    for ln, h in zip(lines, heights):
        bbox = d.textbbox((0, 0), ln, font=fnt)
        w = bbox[2] - bbox[0]
        d.text((box[0] + (box[2] - box[0] - w) / 2, y - bbox[1]), ln, font=fnt, fill=fill)
        y += h + line_gap


def arrow(d, pts, color=LINE, width=4, head=16, label=None, label_font=None, label_at=None, label_color=None, dashed=False):
    """Gambar polyline berpanah dengan kepala panah di ujung."""
    if dashed:
        # gambar segmen putus-putus
        for i in range(len(pts) - 1):
            x1, y1 = pts[i]
            x2, y2 = pts[i + 1]
            dist = ((x2 - x1) ** 2 + (y2 - y1) ** 2) ** 0.5
            step = 18
            t = 0
            while t < dist:
                t2 = min(t + 11, dist)
                ax = x1 + (x2 - x1) * t / dist
                ay = y1 + (y2 - y1) * t / dist
                bx = x1 + (x2 - x1) * t2 / dist
                by = y1 + (y2 - y1) * t2 / dist
                d.line([(ax, ay), (bx, by)], fill=color, width=width)
                t += step
    else:
        d.line(pts, fill=color, width=width, joint="curve")

    # kepala panah
    x1, y1 = pts[-2]
    x2, y2 = pts[-1]
    import math
    ang = math.atan2(y2 - y1, x2 - x1)
    left = (x2 - head * math.cos(ang - 0.45), y2 - head * math.sin(ang - 0.45))
    right = (x2 - head * math.cos(ang + 0.45), y2 - head * math.sin(ang + 0.45))
    d.polygon([(x2, y2), left, right], fill=color)

    if label:
        lf = label_font or font(19, True)
        lx, ly = label_at if label_at else ((pts[0][0] + pts[-1][0]) / 2, (pts[0][1] + pts[-1][1]) / 2)
        bbox = d.textbbox((0, 0), label, font=lf)
        w = bbox[2] - bbox[0]
        h = bbox[3] - bbox[1]
        d.rounded_rectangle((lx - w / 2 - 8, ly - h / 2 - 5, lx + w / 2 + 8, ly + h / 2 + 7), radius=8, fill=BG)
        d.text((lx - w / 2, ly - h / 2 - bbox[1] + 1), label, font=lf, fill=label_color or color)


# =============================================================================
# 1. MODEL ARSITEKTUR ALIRAN DATA (TANPA AKTUATOR)
# =============================================================================
def generate_architecture():
    W, H = 2100, 1420
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)

    d.text((70, 46), "AEROGUARD IoT — MODEL ARSITEKTUR ALIRAN DATA", font=font(44, True), fill=INK)
    d.text((70, 108), "Alur pengiriman data sensor: dari Edge Device → Broker → Backend → Database → Klien (tanpa aktuator)",
           font=font(24), fill=MUTED)

    # ---- LAYER: EDGE ----
    rounded(d, (60, 190, 2010, 470), radius=24, fill=GREY_BG, outline="#DADCE0", width=2)
    d.text((90, 208), "LAYER 1 · EDGE DEVICE (On-Device Processing)", font=font(22, True), fill=MUTED)

    # Device 1
    rounded(d, (100, 252, 660, 440), radius=18, fill=BLUE_BG, outline=BLUE, width=3)
    center_text(d, (110, 262, 650, 310),
                "DEVICE 1 — SENSOR & HAZARD NODE\n(ESP32 WROOM-32)",
                font(21, True), BLUE)
    center_text(d, (110, 316, 650, 370),
                "Baca ADC:\nMQ-2 (asap) + MQ-135 (CO) + DHT22",
                font(19), INK)
    center_text(d, (110, 372, 650, 430),
                "Proses lokal:\n• Konversi ADC → PPM\n• Klasifikasi AMAN / WASPADA / BAHAYA",
                font(18), INK)

    # Device 2
    rounded(d, (1410, 252, 1970, 440), radius=18, fill=GREEN_BG, outline=GREEN, width=3)
    center_text(d, (1420, 262, 1960, 310),
                "DEVICE 2 — CLIMATE NODE\n(ESP32 WROOM-32)",
                font(21, True), GREEN)
    center_text(d, (1420, 316, 1960, 370),
                "Baca DHT22:\ntemperature (°C) & humidity (%RH)",
                font(19), INK)
    center_text(d, (1420, 372, 1960, 430),
                "Proses lokal:\n• Validasi & pembulatan nilai\n• Format JSON telemetri",
                font(18), INK)

    # ---- LAYER: TRANSPORT / BROKER ----
    rounded(d, (760, 250, 1310, 445), radius=18, fill=ORANGE_BG, outline=ORANGE, width=3)
    center_text(d, (770, 260, 1300, 316),
                "BROKER MQTT — MOSQUITTO\nNode C / VM3 (Backup & Message Router)",
                font(21, True), ORANGE)
    center_text(d, (770, 322, 1300, 382),
                "Topic PUBLISH (device → broker):\n• aeroguard/room/smoke\n• aeroguard/room/climate",
                font(18), INK)
    center_text(d, (770, 388, 1300, 440),
                "Topic SUBSCRIBE (backend → broker): sama\nTransport: TCP 1883 / WebSocket 8083",
                font(17), MUTED)

    # Panah device → broker
    arrow(d, [(660, 346), (756, 346)], BLUE, 5, label="PUBLISH\n2 detik",
          label_at=(708, 300), label_font=font(17, True), label_color=BLUE)
    arrow(d, [(1410, 346), (1314, 346)], GREEN, 5, label="PUBLISH\n3 detik",
          label_at=(1362, 300), label_font=font(17, True), label_color=GREEN)

    # ---- LAYER: BACKEND ----
    rounded(d, (60, 540, 1330, 900), radius=24, fill=PURPLE_BG, outline=PURPLE, width=3)
    d.text((90, 558), "LAYER 2 · ON-SERVER PROCESSING — BACKEND NODE A (Node.js + Express :3000)", font=font(22, True), fill=PURPLE)

    rounded(d, (100, 610, 640, 720), radius=14, fill=BG, outline=PURPLE, width=2)
    center_text(d, (110, 618, 630, 712),
                "MQTT CONSUMER\nSubscriber topic smoke & climate\n→ parse JSON → validasi tipe data",
                font(18), INK)

    rounded(d, (700, 610, 1290, 720), radius=14, fill=BG, outline=PURPLE, width=2)
    center_text(d, (710, 618, 1280, 712),
                "ANALYTICS ENGINE (analytics.service.ts)\n• Moving Average 5 sampel (anti-noise)\n"
                "• Rate-of-Rise suhu (ΔT/Δt)\n• Gabung telemetri asap + iklim",
                font(18), INK)

    rounded(d, (100, 760, 640, 870), radius=14, fill=BG, outline=PURPLE, width=2)
    center_text(d, (110, 768, 630, 862),
                "EVALUASI HAZARD STATE\nBand: AMAN / WASPADA / BAHAYA\n→ simpan status akhir + timestamp",
                font(18), INK)

    rounded(d, (700, 760, 1290, 870), radius=14, fill=BG, outline=PURPLE, width=2)
    center_text(d, (710, 768, 1280, 862),
                "REST API GATEWAY (Swagger /docs)\nGET /api/v1/telemetry/latest | history\n| summary | export-csv  — auth Bearer",
                font(17), INK)

    arrow(d, [(370, 720), (370, 756)], PURPLE, 4)
    arrow(d, [(640, 664), (696, 664)], PURPLE, 4)
    arrow(d, [(995, 720), (995, 756)], PURPLE, 4)

    # Broker → Backend
    arrow(d, [(995, 449), (995, 604)], ORANGE, 5,
          label="CONSUME (subscribe)", label_at=(1090, 522), label_font=font(18, True), label_color=ORANGE)

    # ---- LAYER: DATABASE ----
    rounded(d, (1410, 540, 1970, 900), radius=24, fill=TEAL_BG, outline=TEAL, width=3)
    d.text((1436, 558), "LAYER 3 · PERSISTENSI", font=font(22, True), fill=TEAL)
    # silinder DB
    cx0, cx1 = 1520, 1860
    d.ellipse((cx0, 612, cx1, 672), fill=BG, outline=TEAL, width=4)
    d.rectangle((cx0, 642, cx1, 820), fill=BG, outline=BG)
    d.line([(cx0, 642), (cx0, 820)], fill=TEAL, width=4)
    d.line([(cx1, 642), (cx1, 820)], fill=TEAL, width=4)
    d.arc((cx0, 790, cx1, 850), 0, 180, fill=TEAL, width=4)
    center_text(d, (cx0, 646, cx1, 790),
                "DATABASE POSTGRESQL\nNode B (VM2)\n\ntelemetry_logs\nid · node_id · smoke_adc\nco_adc · temp · humidity\n"
                "status · recorded_at",
                font(17), INK)
    d.text((1450, 858), "Backup harian: pg_dump → Node C (cron 02:00)", font=font(16), fill=MUTED)

    arrow(d, [(1050, 875), (1050, 930), (1690, 930), (1690, 856)], PURPLE, 5,
          label="WRITE log telemetri", label_at=(1330, 990), label_font=font(18, True), label_color=TEAL)

    # ---- LAYER: CLIENT ----
    rounded(d, (60, 1010, 1970, 1340), radius=24, fill=GREY_BG, outline="#DADCE0", width=2)
    d.text((90, 1028), "LAYER 4 · PRESENTASI (Client)", font=font(22, True), fill=MUTED)

    rounded(d, (100, 1075, 900, 1270), radius=18, fill=BLUE_BG, outline=BLUE, width=3)
    center_text(d, (110, 1085, 890, 1135),
                "APLIKASI ANDROID FLUTTER (Thin Client)", font(21, True), BLUE)
    center_text(d, (110, 1142, 890, 1260),
                "• HTTP GET → konsumsi REST API Node A\n• MQTT subscribe → live realtime gauge\n"
                "• Render UI: gauge asap, suhu, grafik history",
                font(18), INK)

    rounded(d, (1130, 1075, 1930, 1270), radius=18, fill=ORANGE_BG, outline=ORANGE, width=3)
    center_text(d, (1140, 1085, 1920, 1135),
                "DASHBOARD / SWAGGER WEB (:3000/docs)", font(21, True), ORANGE)
    center_text(d, (1140, 1142, 1920, 1260),
                "• Dokumentasi REST API & uji endpoint\n• Akses langsung ke Node A backend\n"
                "• Monitoring & health check /api/v1/health",
                font(18), INK)

    arrow(d, [(995, 875), (995, 1070)], PURPLE, 5,
          label="RESPONSE JSON (REST)", label_at=(1120, 1000), label_font=font(18, True), label_color=PURPLE)
    arrow(d, [(1340, 445), (1340, 960), (500, 960), (500, 1071)], ORANGE, 4,
          label="DELIVER (MQTT subscribe)", label_at=(880, 940), label_font=font(17, True), label_color=ORANGE, dashed=True)

    # Catatan
    d.text((70, 1360), "Catatan: Skema ini TIDAK memuat aktuator (relay kipas, pompa, sirine). "
                       "Fokus hanya aliran data: baca sensor → kirim → proses → simpan → tampilkan.",
           font=font(19), fill=MUTED)

    out = os.path.join(OUT_DIR, "arsitektur_data_flow.png")
    img.save(out)
    print("[OK] Arsitektur data:", out)


# =============================================================================
# 2. DATA FLOW DIAGRAM (DFD) LEVEL 0 & LEVEL 1
# =============================================================================
def generate_dfd():
    W, H = 2100, 1560
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)

    d.text((70, 46), "AEROGUARD IoT — DATA FLOW DIAGRAM (DFD)", font=font(44, True), fill=INK)
    d.text((70, 108), "Level 0 (Konteks) & Level 1 (Dekomposisi Proses) · Tanpa Aktuator", font=font(24), fill=MUTED)

    # ================= LEVEL 0 =================
    d.text((70, 166), "DFD LEVEL 0 — DIAGRAM KONTEKS", font=font(26, True), fill=BLUE)
    rounded(d, (60, 208, 2010, 560), radius=24, fill="#FAFBFC", outline="#DADCE0", width=2)

    # Entitas eksternal
    rounded(d, (110, 300, 500, 460), radius=8, fill=BLUE_BG, outline=BLUE, width=3)
    center_text(d, (120, 310, 490, 450), "E1\nSENSOR NODE\n(MQ-2, MQ-135, DHT22)", font(20, True), BLUE)
    rounded(d, (110, 480, 500, 540), radius=8, fill=BG, outline=BLUE, width=2) if False else None

    rounded(d, (1600, 300, 1990, 460), radius=8, fill=GREEN_BG, outline=GREEN, width=3)
    center_text(d, (1610, 310, 1980, 450), "E2\nPENGGUNA\n(Teknisi / Admin)", font(20, True), GREEN)

    # Proses utama (bulat)
    d.ellipse((770, 262, 1300, 502), fill=PURPLE_BG, outline=PURPLE, width=4)
    center_text(d, (790, 300, 1280, 465), "P0\nSISTEM PEMANTAUAN\nKUALITAS UDARA AEROGUARD", font(22, True), PURPLE)

    # Data store
    rounded(d, (110, 430, 500, 500), radius=6, fill=TEAL_BG, outline=TEAL, width=2) if False else None

    # Aliran data
    arrow(d, [(500, 344), (766, 344)], BLUE, 5, label="JSON telemetri sensor", label_at=(633, 318), label_font=font(17, True), label_color=BLUE)
    arrow(d, [(1600, 380), (1304, 380)], GREEN, 5, label="Permintaan dashboard", label_at=(1450, 352), label_font=font(17, True), label_color=GREEN)
    arrow(d, [(1304, 440), (1600, 440)], GREEN, 5, label="Data dashboard & riwayat", label_at=(1450, 466), label_font=font(17, True), label_color=GREEN)

    rounded(d, (800, 490, 1270, 540), radius=6, fill=TEAL_BG, outline=TEAL, width=2)
    center_text(d, (805, 494, 1265, 536), "D1 · telemetry_logs (PostgreSQL)", font(17, True), TEAL)

    # ================= LEVEL 1 =================
    d.text((70, 610), "DFD LEVEL 1 — DEKOMPOSISI PROSES P0", font=font(26, True), fill=BLUE)
    rounded(d, (60, 652, 2010, 1470), radius=24, fill="#FAFBFC", outline="#DADCE0", width=2)

    def proc(box, num, title, who):
        rounded(d, box, radius=70, fill=PURPLE_BG, outline=PURPLE, width=3)
        center_text(d, (box[0] + 12, box[1] + 14, box[2] - 12, box[3] - 14),
                    f"{num}\n{title}\n\n{who}", font(18), PURPLE)

    def ds(box, text):
        d.rectangle(box, fill=TEAL_BG, outline=TEAL, width=2)
        d.line([(box[0], box[1]), (box[0] + 22, box[1])], fill=TEAL, width=2)
        d.rectangle((box[0], box[1], box[0] + 22, box[1] + 10), fill=TEAL, outline=TEAL)
        center_text(d, (box[0] + 26, box[1] + 4, box[2] - 10, box[3] - 4), text, font(17, True), TEAL)

    def ext(box, text, color, bg):
        rounded(d, box, radius=8, fill=bg, outline=color, width=3)
        center_text(d, box, text, font(18, True), color)

    # Sumber & tujuan
    ext((90, 720, 400, 830), "E1 · SENSOR NODE\n(Device 1 & Device 2)", BLUE, BLUE_BG)
    ext((90, 1220, 400, 1330), "E2 · PENGGUNA\nAplikasi Flutter / Web", GREEN, GREEN_BG)

    # Proses
    proc((520, 700, 900, 860), "P1", "AKUISISI & VALIDASI DATA", "Broker Mosquitto\n+ MQTT Consumer")
    proc((1020, 700, 1420, 860), "P2", "PENGOLAHAN ANALITIKA", "Node A · analytics.service")
    proc((1520, 700, 1960, 860), "P3", "EVALUASI STATUS HAZARD", "Node A · ingestSmoke")

    proc((500, 1000, 900, 1160), "P4", "PENYIMPANAN LOG", "Node A → PostgreSQL")
    proc((1020, 1000, 1420, 1160), "P5", "PENYAJIAN API", "Node A · REST /api/v1")
    proc((1520, 1000, 1960, 1160), "P6", "BACKUP & RESTORE", "Node C · cron pg_dump")

    # Data store
    ds((560, 1380, 940, 1432), "D1 · telemetry_logs")
    ds((1080, 1380, 1460, 1432), "D2 · file backup .sql.gz")

    # Aliran: E1 → P1
    arrow(d, [(400, 776), (516, 776)], BLUE, 5, label="JSON mentah\n(asap, CO,\nsuhu, RH)", label_at=(455, 726), label_font=font(15, True), label_color=BLUE)
    # P1 → P2
    arrow(d, [(900, 776), (1016, 776)], PURPLE, 5, label="data tervalidasi", label_at=(958, 744), label_font=font(15, True), label_color=PURPLE)
    # P2 → P3
    arrow(d, [(1420, 776), (1516, 776)], PURPLE, 5, label="moving avg,\nrate-of-rise", label_at=(1468, 726), label_font=font(15, True), label_color=PURPLE)
    # P3 → P4
    arrow(d, [(1700, 862), (1700, 930), (700, 930), (700, 996)], PURPLE, 5, label="status final AMAN/WASPADA/BAHAYA", label_at=(1200, 912), label_font=font(16, True), label_color=PURPLE)
    # P4 → D1
    arrow(d, [(700, 1162), (700, 1376)], TEAL, 4)
    # P4 → P5 (permintaan data)
    arrow(d, [(902, 1150), (1016, 1150)], TEAL, 4, label="query", label_at=(959, 1124), label_font=font(15, True), label_color=TEAL)
    # P5 → E2
    arrow(d, [(1100, 1164), (1100, 1276), (404, 1276)], GREEN, 5, label="respons JSON (gauge, chart)", label_at=(700, 1250), label_font=font(15, True), label_color=GREEN)
    # P4 → P6
    arrow(d, [(1740, 1164), (1740, 1224), (930, 1224), (930, 1164)], ORANGE, 4, label="job harian 02:00 (cron)", label_at=(1330, 1206), label_font=font(15, True), label_color=ORANGE)
    # P6 → D2
    arrow(d, [(1860, 1164), (1860, 1330), (1300, 1330), (1300, 1376)], TEAL, 4, label="dump .sql.gz", label_at=(1600, 1312), label_font=font(15, True), label_color=TEAL)

    d.text((70, 1500), "Keterangan: Kotak persegi = entitas eksternal · Lingkaran/bulat = proses · "
                       "Balok terbuka = data store. Tidak ada alur kontrol aktuator pada diagram ini.",
           font=font(18), fill=MUTED)

    out = os.path.join(OUT_DIR, "dfd_aeroguard.png")
    img.save(out)
    print("[OK] DFD:", out)


if __name__ == "__main__":
    generate_architecture()
    generate_dfd()
