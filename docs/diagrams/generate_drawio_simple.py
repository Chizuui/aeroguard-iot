"""
Generator model desain AeroGuard — VERSI SIMPLE, sesuai implementasi yang sudah ada.
Output (docs/diagrams/):
  1. aeroguard_simple_arsitektur.drawio  -> arsitektur ringkas (satu alur data)
  2. aeroguard_simple_dfd.drawio         -> DFD Level 0 & Level 1 ringkas
  3. aeroguard_simple_usecase.drawio     -> use case ringkas (sesuai layar aplikasi)

Acuan kebenaran (diambil langsung dari kode, bukan asumsi):
  - Firmware Node 1 (Wokwi + hardware/node1_esp32_sensor): klasifikasi AMAN/WASPADA/BAHAYA
    dilakukan DI DEVICE, lalu dikirim pada field "status".
  - Node 2 (hardware/node2_esp8266_actuator + Wokwi): mengirim "aeroguard/room/climate"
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
    d = D("AeroGuard - Arsitektur Ringkas", 1700, 980)

    d.title("AEROGUARD IoT — ARSITEKTUR RINGKAS", 60, 28)
    d.title("Sesuai kode yang sudah ada. Perangkat sensor/aktuator fisik masih rencana (garis putus-putus).",
            60, 64, 13, MUTED, 1200)

    # --- Layer perangkat (rencana) ---
    d.title("PERANGKAT IoT", 90, 120, 14, MUTED)
    n1 = d.plan_box(
        "<b>NODE 1 · SENSOR (MASIH RENCANA)</b><br>"
        "<font style='font-size:10px'>ESP32 DevKit + MQ-2 + MQ-135 + DHT22<br>"
        "Klasifikasi AMAN / WASPADA / BAHAYA<br>dilakukan <b>di device</b></font>",
        70, 160, 380, 130, BLUE_S, BLUE_F)
    n2 = d.plan_box(
        "<b>NODE 2 · IKLIM (MASIH RENCANA)</b><br>"
        "<font style='font-size:10px'>Wemos D1 Mini (ESP8266) + DHT22<br>"
        "Kirim suhu, kelembapan, fan_state, siren_state</font>",
        70, 330, 380, 130, GREEN_S, GREEN_F)

    # --- Broker ---
    broker = d.box("<b>BROKER MQTT · MOSQUITTO</b><br>"
                   "<font style='font-size:10px'>aeroguard/room/smoke (2 detik)<br>"
                   "aeroguard/room/climate (3 detik)</font>",
                   560, 220, 300, 130, ORANGE_S, ORANGE_F)

    # --- Backend ---
    backend = d.box("<b>BACKEND · NODE A</b><br>"
                    "<font style='font-size:10px'>Node.js :3000<br>"
                    "subscribe MQTT → moving average → rate-of-rise<br>"
                    "catat insiden (debounce 30 detik)<br>REST /api/v1/* + Swagger /docs</font>",
                    950, 165, 340, 170, PURPLE_S, PURPLE_F)

    # --- Database ---
    db = d.box("<b>DATABASE · NODE B</b><br>"
               "<font style='font-size:10px'>PostgreSQL<br>telemetry_logs<br>incident_events</font>",
               1400, 180, 250, 140, TEAL_S, TEAL_F)

    # --- Backup ---
    backup = d.box("<b>BACKUP · NODE C</b><br>"
                   "<font style='font-size:10px'>pg_dump harian 02:00<br>file .sql.gz</font>",
                   1400, 370, 250, 110, ORANGE_S, ORANGE_F)

    # --- Aplikasi ---
    app = d.box("<b>APLIKASI FLUTTER</b><br>"
                "<font style='font-size:10px'>Live: MQTT (WSS 443)<br>"
                "Gauge · Denah 3D · Riwayat · Alert</font>",
                560, 620, 300, 120, BLUE_S, BLUE_F)
    rest_client = d.box("<b>Riwayat &amp; Export CSV</b><br>"
                        "<font style='font-size:10px'>HTTP GET ke REST API</font>",
                        950, 620, 340, 90, GREY_S, GREY_F)

    # --- Panah ---
    d.edge(n1, broker, "publish JSON<br>+ status", BLUE_S, 2, exit=(1, 0.5), entry=(0, 0.3))
    d.edge(n2, broker, "publish JSON", GREEN_S, 2, exit=(1, 0.5), entry=(0, 0.7))
    d.edge(broker, backend, "consume", ORANGE_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(backend, db, "simpan log<br>+ insiden", TEAL_S, 2, exit=(1, 0.35), entry=(0, 0.35))
    d.edge(backend, backup, "jadwal backup", ORANGE_S, 2, exit=(1, 0.75), entry=(0, 0.5))
    d.edge(broker, app, "data live", BLUE_S, 2, exit=(0.5, 1), entry=(0.3, 0))
    d.edge(backend, rest_client, "REST JSON", PURPLE_S, 2, exit=(0.7, 1), entry=(0.5, 0))
    d.edge(rest_client, app, "", GREY_S, 2, exit=(0, 0.8), entry=(1, 0.8))

    # --- Kontrol (di luar cakupan diagram, hanya catatan) ---
    d.title("Catatan: alur perintah aktuator (relay kipas, sirine) sudah ada di backend & firmware, "
            "tetapi sengaja tidak digambar karena diagram ini fokus alur data.", 70, 800, 12, MUTED, 1500)
    d.title("Node 1 = ESP32 (rencana), Node 2 = ESP8266/Wemos D1 Mini (sesuai firmware saat ini).",
            70, 830, 12, MUTED, 1500)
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
    d.title("Sesuai fitur aplikasi Flutter yang sudah dibuat. Perangkat IoT masih rencana.", 60, 62, 13, MUTED, 1300)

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

    d.title("Data live masuk ke aplikasi lewat MQTT (WSS 443). Riwayat & CSV lewat REST API Node A.",
            70, 855, 12, MUTED, 1300)
    return save(d, "aeroguard_simple_usecase.drawio")


if __name__ == "__main__":
    simple_arsitektur()
    simple_dfd()
    simple_usecase()
