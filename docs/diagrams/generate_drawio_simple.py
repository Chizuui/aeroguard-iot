"""
Generator model desain AeroGuard — VERSI SIMPLE, sesuai implementasi yang sudah ada.
Output (docs/diagrams/):
  1. aeroguard_simple_arsitektur.drawio  -> arsitektur ringkas (satu alur data)
  2. aeroguard_simple_dfd.drawio         -> DFD Level 0 & Level 1 ringkas
  3. aeroguard_simple_usecase.drawio     -> use case ringkas (sesuai layar aplikasi)

Acuan kebenaran (diambil langsung dari kode, bukan asumsi):
  - Firmware Node 1 (Wokwi + hardware/node1_esp32_sensor): klasifikasi AMAN/WASPADA/BAHAYA
    dilakukan DI DEVICE, lalu dikirim pada field "status".
  - Node 2 (hardware/node2_esp32_actuator + Wokwi): mengirim "aeroguard/room/climate"
    (suhu, kelembapan, fan_state, siren_state) tiap 3 detik.
  - Backend Node A: subscribe smoke+climate, moving average, rate-of-rise, simpan ke
    PostgreSQL (telemetry_logs, incident_events), REST /api/v1/*, kirim perintah aktuator
    ke aeroguard/room/control/fan & /siren.
  - Aplikasi Flutter: data live dari MQTT (WSS 443), riwayat/summary/CSV dari REST API.

Status label:
  - "SUDAH JADI"        : sudah ada kode & jalan (backend, aplikasi, minimal 1 node)
  - "MASIH RENCANA"     : belum dirakit / belum dipasang
"""
import os
import xml.dom.minidom as minidom

OUT_DIR = os.path.dirname(os.path.abspath(__file__))

BLUE_S, BLUE_F = "#1B6EF3", "#EAF1FE"
GREEN_S, GREEN_F = "#147D45", "#E8F5EE"
ORANGE_S, ORANGE_F = "#B45309", "#FEF3C7"
PURPLE_S, PURPLE_F = "#6B21A8", "#F3E8FF"
TEAL_S, TEAL_F = "#0F766E", "#E6FFFA"
GREY_S, GREY_F = "#9AA0A6", "#F1F3F4"
RED_S, RED_F = "#B91C1C", "#FEE2E2"
INK, MUTED, LINE = "#1A1C1E", "#5F6368", "#4B5563"


def esc(v):
    out, i = [], 0
    while i < len(v):
        if v.startswith("&amp;", i): out.append("&amp;"); i += 5; continue
        if v.startswith("&lt;", i): out.append("&lt;"); i += 4; continue
        if v.startswith("&gt;", i): out.append("&gt;"); i += 4; continue
        ch = v[i]
        out.append({"&": "&amp;", "<": "&lt;", ">": "&gt;"}.get(ch, ch))
        i += 1
    return "".join(out)


class D:
    def __init__(self, name, w, h):
        self.name, self.w, self.h, self.cells, self.n = name, w, h, [], 0

    def _id(self):
        self.n += 1
        return f"n{self.n}"

    def box(self, text, x, y, w, h, stroke=LINE, fill="#FFFFFF", fs=12, bold=True,
            align="center", dashed=False, radius=6):
        cid = self._id()
        st = (f"rounded=1;arcSize={radius};whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
              f"strokeWidth=2;{'dashed=1;' if dashed else ''}fontColor={INK};fontSize={fs};"
              f"fontStyle={1 if bold else 0};align={align};verticalAlign=middle;")
        self.cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
        return cid

    def plan_box(self, text, x, y, w, h, stroke=BLUE_S, fill=BLUE_F, fs=11):
        """Kotak berlabel MASIH RENCANA (garis putus-putus)."""
        return self.box(text, x, y, w, h, stroke, fill, fs, True, dashed=True)

    def title(self, text, x, y, size=22, color=INK, w=900):
        cid = self._id()
        st = f"text;html=1;align=left;verticalAlign=middle;fontSize={size};fontStyle=1;fontColor={color};"
        self.cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="{w}" height="34" as="geometry"/></mxCell>')
        return cid

    def ellipse(self, text, x, y, w, h, stroke=PURPLE_S, fill=PURPLE_F, fs=13):
        cid = self._id()
        st = (f"ellipse;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};strokeWidth=3;"
              f"fontColor={stroke};fontSize={fs};fontStyle=1;align=center;verticalAlign=middle;")
        self.cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
        return cid

    def store(self, text, x, y, w, h=28):
        cid = self._id()
        st = (f"shape=partialRectangle;left=1;right=0;top=0;bottom=0;html=1;whiteSpace=wrap;"
              f"fillColor={TEAL_F};strokeColor={TEAL_S};strokeWidth=2;fontColor={TEAL_S};fontSize=12;"
              f"fontStyle=1;align=center;verticalAlign=middle;")
        self.cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
        return cid

    def actor(self, text, x, y):
        cid = self._id()
        st = ("shape=umlActor;verticalLabelPosition=bottom;verticalAlign=top;html=1;fontSize=12;"
              "fontStyle=1;outlineConnect=0;")
        self.cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="40" height="80" as="geometry"/></mxCell>')
        return cid

    def edge(self, src, tgt, label="", color=LINE, width=2, dashed=False, exit=None, entry=None):
        cid = self._id()
        st = (f"edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;strokeColor={color};strokeWidth={width};"
              f"endArrow=block;endFill=1;endSize=7;fontColor={color};fontSize=11;fontStyle=1;"
              f"labelBackgroundColor=#FFFFFF;{'dashed=1;' if dashed else ''}")
        if exit: st += f"exitX={exit[0]};exitY={exit[1]};exitDx=0;exitDy=0;"
        if entry: st += f"entryX={entry[0]};entryY={entry[1]};entryDx=0;entryDy=0;"
        self.cells.append(f'<mxCell id="{cid}" value="{esc(label)}" style="{st}" edge="1" parent="1" '
                          f'source="{src}" target="{tgt}"><mxGeometry relative="1" as="geometry"/></mxCell>')
        return cid

    def xml(self):
        cells = "\n        ".join(self.cells)
        return f'''<mxfile host="app.diagrams.net" agent="AeroGuard" version="24.0.0" type="device">
  <diagram id="{esc(self.name)}-p" name="{esc(self.name)}">
    <mxGraphModel dx="1200" dy="800" grid="1" gridSize="10" guides="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="{self.w}" pageHeight="{self.h}" math="0" shadow="0">
      <root>
        <mxCell id="0"/>
        <mxCell id="1" parent="0"/>
        {cells}
      </root>
    </mxGraphModel>
  </diagram>
</mxfile>'''


def save(d, filename):
    raw = minidom.parseString(d.xml()).toprettyxml(indent="  ")
    raw = "\n".join(l for l in raw.splitlines() if l.strip())
    p = os.path.join(OUT_DIR, filename)
    open(p, "w", encoding="utf-8").write(raw)
    print("[OK]", p)


# =============================================================================
# 1. ARSITEKTUR RINGKAS (sesuai implementasi)
# =============================================================================
def simple_arsitektur():
    d = D("AeroGuard - Arsitektur Ringkas", 2000, 1500)

    d.title("AEROGUARD IoT — ARSITEKTUR RINGKAS (LENGKAP)", 60, 24, 24)
    d.title("Alur data sensor dari perangkat → broker → backend → database → aplikasi. "
            "Kedua node ESP32 masih rencana perakitan.", 60, 62, 13, MUTED, 1600)

    # ================= LAYER PERANGKAT =================
    d.box("LAYER 1 · PERANGKAT IoT (edge)", 60, 110, 560, 300, "#DADCE0", "#FAFBFC", fs=13,
          bold=True, align="center", radius=2)

    n1 = d.plan_box(
        "<b>NODE 1 · SENSOR</b> &nbsp;<span style='color:#B91C1C'>(MASIH RENCANA)</span><br>"
        "<font style='font-size:10px'>ESP32 WROOM-32D 38-pin<br>"
        "MQ-2 (asap) · MQ-135 (CO) · DHT22 (suhu/RH)<br>"
        "<b>Menilai sendiri:</b> AMAN / WASPADA / BAHAYA<br>"
        "Kirim tiap <b>2 detik</b> ke topik smoke</font>",
        80, 165, 520, 130, BLUE_S, BLUE_F)

    n2 = d.plan_box(
        "<b>NODE 2 · AKTUATOR + IKLIM</b> &nbsp;<span style='color:#B91C1C'>(MASIH RENCANA)</span><br>"
        "<font style='font-size:10px'>ESP32 WROOM-32D 38-pin (board sama)<br>"
        "DHT22 · Relay kipas · Sirine (tidak digambar)<br>"
        "Kirim tiap <b>3 detik</b> ke topik climate</font>",
        80, 315, 520, 80, GREEN_S, GREEN_F)

    # ================= BROKER =================
    broker = d.box(
        "<b>BROKER MQTT · MOSQUITTO</b> (Node C)<br>"
        "<font style='font-size:10px'>VPS 192.168.54.80 · port 1883 (TCP) / 8083 (WebSocket)<br><br>"
        "Topik <b>aeroguard/room/smoke</b> &nbsp;→ tiap 2 detik<br>"
        "Topik <b>aeroguard/room/climate</b> → tiap 3 detik<br><br>"
        "Tugas: <b>meneruskan pesan</b> ke semua pelanggan topik</font>",
        760, 175, 460, 200, ORANGE_S, ORANGE_F)

    # ================= BACKEND =================
    backend = d.box(
        "<b>BACKEND · NODE A</b><br>"
        "<font style='font-size:10px'>Node.js + TypeScript · port 3000<br><br>"
        "<b>Subscriber</b> kedua topik di atas<br>"
        "<b>Moving average</b> → meredam lonjakan sesaat<br>"
        "<b>Rate-of-rise</b> → deteksi suhu naik ≥2 °C/menit<br>"
        "<b>Catat insiden</b> (debounce 30 detik)<br><br>"
        "REST API /api/v1/* &nbsp;·&nbsp; Swagger /docs</font>",
        1360, 160, 560, 230, PURPLE_S, PURPLE_F)

    # ================= DATABASE + BACKUP =================
    db = d.box(
        "<b>DATABASE · NODE B</b><br>"
        "<font style='font-size:10px'>PostgreSQL 15<br><br>"
        "<b>telemetry_logs</b><br>smoke_adc · co_adc · suhu · RH · status · waktu<br><br>"
        "<b>incident_events</b><br>jenis · tingkat · waktu kejadian</font>",
        1360, 470, 560, 180, TEAL_S, TEAL_F)

    backup = d.box(
        "<b>BACKUP · NODE C</b><br>"
        "<font style='font-size:10px'>pg_dump otomatis tiap hari <b>02:00</b><br>"
        "disimpan sebagai file .sql.gz</font>",
        1360, 700, 560, 90, ORANGE_S, ORANGE_F)

    # ================= APLIKASI =================
    app = d.box(
        "<b>APLIKASI FLUTTER</b> (thin client)<br>"
        "<font style='font-size:10px'>Android / Web · tidak menghitung ulang data<br><br>"
        "<b>Dashboard</b> gauge asap/CO/suhu + status<br>"
        "<b>Denah 3D</b> posisi node di ruangan<br>"
        "<b>Riwayat</b> grafik tren<br>"
        "<b>Alert</b> notifikasi bahaya</font>",
        80, 560, 520, 230, BLUE_S, BLUE_F)

    history = d.box(
        "<b>REST Client di dalam aplikasi</b><br>"
        "<font style='font-size:10px'>HTTP GET /api/v1/telemetry/&lt;latest|history|summary&gt;<br>"
        "dan /export-csv (unduh berkas CSV)</font>",
        760, 560, 460, 110, GREY_S, GREY_F)

    # ================= PANAH + KETERANGAN =================
    d.edge(n1, broker,
           "<b>PUBLISH</b> JSON + field status<br>tiap 2 detik → topik …/smoke",
           BLUE_S, 3, exit=(1, 0.35), entry=(0, 0.3))
    d.edge(n2, broker,
           "<b>PUBLISH</b> suhu, RH,<br>fan_state, siren_state<br>tiap 3 detik → …/climate",
           GREEN_S, 3, exit=(1, 0.6), entry=(0, 0.75))

    d.edge(broker, backend,
           "<b>CONSUME</b> (subscribe)<br>backend menerima<br>paket yang sama",
           ORANGE_S, 3, exit=(1, 0.35), entry=(0, 0.35))

    d.edge(backend, db,
           "<b>INSERT</b> baris telemetri<br>+ catat insiden",
           TEAL_S, 3, exit=(1, 0.3), entry=(0, 0.3))
    d.edge(backend, backup,
           "<b>jadwal</b> dump harian 02:00<br>(Node C mengambil dari Node B)",
           ORANGE_S, 2, dashed=True, exit=(1, 0.85), entry=(0, 0.3))

    # Live (push)
    d.edge(broker, app,
           "<b>DELIVER · data live (push)</b><br>langsung tanpa lewat backend<br>"
           "dipakai untuk gauge &amp; status warna",
           BLUE_S, 3, exit=(0.25, 1), entry=(0.75, 0), dashed=True)

    # REST (pull): app -> restclient -> backend
    d.edge(app, history, "<b>minta data</b><br>(buka layar Riwayat)", GREY_S, 2,
           exit=(0.85, 0), entry=(0, 0.5))
    d.edge(history, backend,
           "<b>HTTP GET</b> ke REST API<br>(diambil dari database)",
           PURPLE_S, 2, exit=(1, 0.35), entry=(0.55, 1))
    d.edge(backend, history,
           "<b>REST JSON</b> / CSV<br>(pull, hanya saat diminta)",
           PURPLE_S, 2, exit=(0.75, 1), entry=(0.5, 1))

    # ================= LEGENDA =================
    d.title("KETERANGAN JALUR DATA", 80, 860, 15, BLUE_S, 700)

    d.box("", 80, 895, 22, 22, BLUE_S, "#FFFFFF", bold=False, radius=0)
    d.title("<b>Garis biru (putus-putus)</b> = data LIVE dari broker langsung ke aplikasi "
            "(dorong/push, tanpa ditunda). Nilainya selalu data terbaru.", 115, 892, 12.5, INK, 1750)

    d.box("", 80, 935, 22, 22, PURPLE_S, "#FFFFFF", bold=False, radius=0)
    d.title("<b>Garis ungu</b> = data RIWAYAT lewat REST API (tarik/pull). "
            "Dipakai layar Riwayat &amp; Ekspor CSV; datanya dibaca dari database.", 115, 932, 12.5, INK, 1750)

    d.box("", 80, 975, 22, 22, ORANGE_S, "#FFFFFF", bold=False, radius=0)
    d.title("<b>Garis oranye</b> = jalur broker &amp; jadwal backup. "
            "Broker hanya meneruskan pesan, tidak mengolah data.", 115, 972, 12.5, INK, 1750)

    d.box("", 80, 1015, 22, 22, TEAL_S, "#FFFFFF", bold=False, radius=0)
    d.title("<b>Garis hijau tua</b> = penyimpanan ke database (INSERT).", 115, 1012, 12.5, INK, 1750)

    d.box("", 80, 1055, 22, 22, GREEN_S, "#FFFFFF", bold=False, radius=0)
    d.title("<b>Garis hijau</b> = publisher data dari Node 2 (climate).", 115, 1052, 12.5, INK, 1750)

    # ================= PERJALANAN SATU PAKET =================
    d.title("PERJALANAN SATU PAKET DATA (8 LANGKAH)", 80, 1110, 15, BLUE_S, 900)
    steps = [
        "1. Sensor MQ-2 membaca kadar asap → angka ADC 0–4095",
        "2. ESP32 menilai sendiri → status AMAN / WASPADA / BAHAYA (LED RGB ikut menyala)",
        "3. ESP32 menyusun JSON lalu PUBLISH ke broker (topik aeroguard/room/smoke)",
        "4. Broker meneruskan paket ke backend dan ke aplikasi yang berlangganan topik itu",
        "5. Backend: moving average + cek tren suhu + cek debounce insiden",
        "6. Backend menyimpan baris baru ke PostgreSQL (telemetry_logs)",
        "7. Aplikasi menerima paket yang sama → gauge &amp; warna status berubah",
        "8. Saat layar Riwayat dibuka, aplikasi meminta data lama lewat REST API",
    ]
    y = 1150
    for st in steps:
        d.title(st, 100, y, 12.5, INK, 1750)
        y += 30

    # ================= PENJELASAN DUA JALUR =================
    d.title("KENAPA APLIKASI PUNYA DUA JALUR DATA?", 80, 1400, 15, BLUE_S, 900)
    y = 1435
    for st in [
        "• MQTT (live/push) = seperti mendengarkan radio: data mengalir terus, cocok untuk gauge dan alarm.",
        "• REST (riwayat/pull) = seperti membuka arsip: data diminta sekali, cocok untuk grafik 24 jam dan ekspor CSV.",
    ]:
        d.title(st, 100, y, 12.5, MUTED, 1750)
        y += 28

    return save(d, "aeroguard_simple_arsitektur.drawio")


# =============================================================================
# 2. DFD RINGKAS (sesuai implementasi)
# =============================================================================
def simple_dfd():
    d = D("AeroGuard - DFD Ringkas", 1560, 1020)

    d.title("AEROGUARD IoT — DFD RINGKAS", 60, 26)
    d.title("Level 0 dan Level 1, sesuai kode. Tanpa aktuator. Node sensor masih rencana.", 60, 62, 13, MUTED, 1300)

    # ---------------- LEVEL 0 ----------------
    d.title("LEVEL 0", 60, 116, 16, BLUE_S)
    e1 = d.plan_box("<b>E1 · NODE SENSOR</b><br><font style='font-size:10px'>MQ-2, MQ-135, DHT22<br>"
                    "(MASIH RENCANA)</font>", 80, 190, 250, 110)
    p0 = d.ellipse("<b>P0</b><br>SISTEM PEMANTAUAN<br>KUALITAS UDARA", 470, 165, 340, 155)
    e2 = d.box("<b>E2 · APLIKASI</b><br><font style='font-size:10px'>Flutter<br>Teknisi / Admin</font>",
               960, 190, 240, 110, GREEN_S, GREEN_F)

    d.edge(e1, p0, "data sensor + status", BLUE_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(e2, p0, "minta riwayat", GREEN_S, 2, exit=(0, 0.4), entry=(1, 0.35))
    d.edge(p0, e2, "data &amp; riwayat", GREEN_S, 2, exit=(1, 0.7), entry=(0, 0.7))

    # ---------------- LEVEL 1 ----------------
    d.title("LEVEL 1", 60, 380, 16, BLUE_S)
    E1 = d.plan_box("<b>E1 · NODE SENSOR</b><br><font style='font-size:10px'>(MASIH RENCANA)</font>",
                    70, 470, 230, 100)
    P1 = d.ellipse("<b>P1</b><br>Terima dari broker<br>+ validasi", 400, 445, 270, 120, PURPLE_S, PURPLE_F, 12)
    P2 = d.ellipse("<b>P2</b><br>Moving average<br>+ rate-of-rise", 770, 445, 270, 120, PURPLE_S, PURPLE_F, 12)
    P3 = d.ellipse("<b>P3</b><br>simpan log &amp;<br>catat insiden", 400, 660, 270, 110, PURPLE_S, PURPLE_F, 12)
    P4 = d.ellipse("<b>P4</b><br>Sajikan REST API", 770, 660, 270, 110, PURPLE_S, PURPLE_F, 12)
    E2 = d.box("<b>E2 · APLIKASI FLUTTER</b>", 1160, 665, 250, 100, GREEN_S, GREEN_F)
    DS = d.store("D1 · telemetry_logs &amp; incident_events", 690, 900, 400)

    d.edge(E1, P1, "JSON sensor", BLUE_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(P1, P2, "bacaan valid", PURPLE_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(P2, P3, "nilai + status", PURPLE_S, 2, exit=(0.4, 1), entry=(0.5, 0))
    d.edge(P3, DS, "INSERT", TEAL_S, 2, exit=(0.3, 1), entry=(0.25, 0))
    d.edge(P3, P4, "query riwayat", TEAL_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(P4, E2, "JSON response", GREEN_S, 2, exit=(1, 0.5), entry=(0, 0.5))

    d.title("Status AMAN/WASPADA/BAHAYA ditentukan di Node 1 (firmware), bukan di backend.", 70, 960, 12, MUTED, 1300)
    return save(d, "aeroguard_simple_dfd.drawio")


# =============================================================================
# 3. USE CASE RINGKAS (sesuai layar aplikasi)
# =============================================================================
def simple_usecase():
    d = D("AeroGuard - Use Case Ringkas", 1500, 900)

    d.title("AEROGUARD IoT — USE CASE RINGKAS", 60, 26)
    d.title("Sesuai fitur aplikasi Flutter. Perangkat IoT (2x ESP32 WROOM-32D) masih rencana.", 60, 62, 13, MUTED, 1300)

    d.box("", 330, 115, 800, 720, GREY_S, "#FAFBFC", bold=False, align="left", radius=2)
    d.title("Sistem AeroGuard", 350, 120, 14, MUTED)

    admin = d.actor("Admin / Teknisi", 120, 380)
    device = d.actor("Node Sensor<br>(MASIH RENCANA)", 120, 620)

    uc = {}
    items = [
        ("Login (Firebase + biometrik)", 380, 160),
        ("Lihat dashboard realtime", 380, 265),
        ("Lihat denah ruangan 3D", 380, 370),
        ("Lihat riwayat &amp; analitik", 380, 475),
        ("Ekspor data CSV", 380, 580),
        ("Terima notifikasi bahaya", 380, 685),
        ("Kirim data telemetri", 800, 265),
    ]
    for label, x, y in items:
        uc[label] = d.ellipse(label, x, y, 300, 75, PURPLE_S, PURPLE_F, 12)

    for label in ["Login (Firebase + biometrik)", "Lihat dashboard realtime", "Lihat denah ruangan 3D",
                  "Lihat riwayat &amp; analitik", "Ekspor data CSV", "Terima notifikasi bahaya"]:
        d.edge(admin, uc[label], "", LINE, 1)
    d.edge(device, uc["Kirim data telemetri"], "", LINE, 1, dashed=True)

    d.title("Data live masuk ke aplikasi lewat MQTT. Riwayat & CSV lewat REST API Node A.",
            70, 855, 12, MUTED, 1300)
    return save(d, "aeroguard_simple_usecase.drawio")


if __name__ == "__main__":
    simple_arsitektur()
    simple_dfd()
    simple_usecase()
