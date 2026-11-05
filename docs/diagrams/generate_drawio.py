"""
Generator file draw.io (.drawio / XML) untuk AeroGuard IoT — TANPA AKTUATOR.
Output:
  1. docs/diagrams/aeroguard_arsitektur.drawio   -> Model arsitektur aliran data (4 layer)
  2. docs/diagrams/aeroguard_dfd.drawio          -> DFD Level 0 & Level 1 (notasi Gane-Sarson)
  3. docs/diagrams/aeroguard_use_case.drawio     -> Use Case Diagram (monitoring saja)
File .drawio bisa dibuka di https://app.diagrams.net (File > Open From > Device) atau
VS Code extension "Draw.io Integration".
"""
import os
import xml.etree.ElementTree as ET
from xml.dom import minidom

OUT_DIR = os.path.dirname(os.path.abspath(__file__))

# ---- Palet (samakan dengan PNG) ----
BLUE_S, BLUE_F = "#1B6EF3", "#EAF1FE"
GREEN_S, GREEN_F = "#147D45", "#E8F5EE"
ORANGE_S, ORANGE_F = "#B45309", "#FEF3C7"
PURPLE_S, PURPLE_F = "#6B21A8", "#F3E8FF"
TEAL_S, TEAL_F = "#0F766E", "#E6FFFA"
GREY_S, GREY_F = "#9AA0A6", "#F1F3F4"
INK = "#1A1C1E"
MUTED = "#5F6368"


def esc(v):
    """Escape teks untuk atribut XML: & -> &amp; (tanpa merusak entitas yang sudah ada)."""
    out = []
    i = 0
    while i < len(v):
        if v.startswith("&amp;", i):
            out.append("&amp;"); i += 5; continue
        if v.startswith("&lt;", i):
            out.append("&lt;"); i += 4; continue
        if v.startswith("&gt;", i):
            out.append("&gt;"); i += 4; continue
        if v.startswith("&#", i):
            out.append("&"); i += 1; continue
        ch = v[i]
        if ch == "&":
            out.append("&amp;")
        elif ch == "<":
            out.append("&lt;")
        elif ch == ">":
            out.append("&gt;")
        else:
            out.append(ch)
        i += 1
    return "".join(out)


class Diagram:
    def __init__(self, name, page_w=2200, page_h=1600):
        self.name = name
        self.page_w = page_w
        self.page_h = page_h
        self.cells = []
        self._id = 0

    def nid(self, prefix="c"):
        self._id += 1
        return f"{prefix}{self._id}"

    # ---------- vertex builders ----------
    def vertex(self, value, x, y, w, h, style, shape="box"):
        cid = self.nid()
        st = style if "shape=" in style else f"shape={shape};{style}"
        base = f"whiteSpace=wrap;html=1;rounded=1;fontSize=12;verticalAlign=middle;align=center;arcSize=8;{st}"
        self.cells.append(
            f'<mxCell id="{cid}" value="{esc(value)}" style="{base}" vertex="1" parent="1">'
            f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>'
        )
        return cid

    def box(self, value, x, y, w, h, stroke, fill, font_size=12, bold=True, dashed=False, align="center", radius=8, extra=""):
        style = (f"rounded=1;arcSize={radius};fillColor={fill};strokeColor={stroke};strokeWidth=2;"
                 f"fontColor={INK};fontSize={font_size};fontStyle={1 if bold else 0};align={align};"
                 f"verticalAlign=middle;{'dashed=1;' if dashed else ''}{extra}")
        return self.vertex(value, x, y, w, h, style)

    def container(self, value, x, y, w, h, stroke="#DADCE0", fill="#111111"):
        style = (f"rounded=1;arcSize=2;fillColor=#FAFBFC;strokeColor={stroke};strokeWidth=1;"
                 f"verticalAlign=top;align=left;spacingLeft=14;spacingTop=8;fontColor={MUTED};"
                 f"fontSize=13;fontStyle=1;container=1;collapsible=0;")
        return self.vertex(value, x, y, w, h, style)

    def ellipse(self, value, x, y, w, h, stroke, fill, font_size=13, bold=True):
        style = (f"ellipse;fillColor={fill};strokeColor={stroke};strokeWidth=3;fontColor={stroke};"
                 f"fontSize={font_size};fontStyle={1 if bold else 0};align=center;verticalAlign=middle;")
        return self.vertex(value, x, y, w, h, style)

    def open_paren(self, value, x, y, w, h, stroke, fill, font_size=12):
        """Data store Gane-Sarson: balok terbuka (open rectangle)."""
        style = (f"shape=partialRectangle;fillColor={fill};strokeColor={stroke};strokeWidth=2;"
                 f"left=1;right=0;top=0;bottom=0;fontColor={stroke};fontSize={font_size};fontStyle=1;"
                 f"align=center;verticalAlign=middle;")
        return self.vertex(value, x, y, w, h, style)

    def cylinder(self, value, x, y, w, h, stroke=TEAL_S, fill=TEAL_F, font_size=12):
        style = (f"shape=cylinder3;boundedLbl=1;backgroundOutline=1;size=18;fillColor={fill};"
                 f"strokeColor={stroke};strokeWidth=2;fontColor={INK};fontSize={font_size};verticalAlign=middle;")
        return self.vertex(value, x, y, w, h, style)

    def group_rect(self, x, y, w, h, stroke, dashed=True):
        style = (f"rounded=0;fillColor=none;strokeColor={stroke};strokeWidth=2;"
                 f"{'dashed=1;' if dashed else ''}pointerEvents=0;")
        return self.vertex("", x, y, w, h, style)

    # ---------- edge builder ----------
    def edge(self, src, tgt, label="", color="#4B5563", width=2, dashed=False,
             exit=None, entry=None, points=None, font_size=11, source_xy=None, target_xy=None):
        cid = self.nid("e")
        st = (f"edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;strokeColor={color};strokeWidth={width};"
              f"endArrow=block;endFill=1;endSize=8;fontColor={color};fontSize={font_size};fontStyle=1;"
              f"labelBackgroundColor=#FFFFFF;{'dashed=1;' if dashed else ''}")
        if exit:
            st += f"exitX={exit[0]};exitY={exit[1]};exitDx=0;exitDy=0;"
        if entry:
            st += f"entryX={entry[0]};entryY={entry[1]};entryDx=0;entryDy=0;"
        if exit or entry:
            st += "exitPerimeter=0;"
        pts_xml = ""
        if points:
            px = "".join(f'<mxPoint x="{p[0]}" y="{p[1]}"/>' for p in points)
            pts_xml = f'<Array as="points">{px}</Array>'
        geom = f'<mxGeometry relative="1" as="geometry">{pts_xml}</mxGeometry>'
        self.cells.append(
            f'<mxCell id="{cid}" value="{esc(label)}" style="{st}" edge="1" parent="1" '
            f'source="{src}" target="{tgt}">{geom}</mxCell>'
        )
        return cid

    # ---------- output ----------
    def xml(self):
        cells = "\n        ".join(self.cells)
        doc = f'''<mxfile host="app.diagrams.net" modified="2026-11-05T00:00:00.000Z" agent="AeroGuard-Generator" version="24.0.0" type="device">
  <diagram id="{esc(self.name)}-page" name="{esc(self.name)}">
    <mxGraphModel dx="1400" dy="900" grid="1" gridSize="10" guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="{self.page_w}" pageHeight="{self.page_h}" math="0" shadow="1">
      <root>
        <mxCell id="0"/>
        <mxCell id="1" parent="0"/>
        {cells}
      </root>
    </mxGraphModel>
  </diagram>
</mxfile>'''
        return doc


def save(diagram, filename, as_png_sibling=True):
    raw = diagram.xml()
    pretty = minidom.parseString(raw).toprettyxml(indent="  ")
    # hapus baris kosong berlebih
    pretty = "\n".join([ln for ln in pretty.split("\n") if ln.strip()])
    path = os.path.join(OUT_DIR, filename)
    with open(path, "w", encoding="utf-8") as f:
        f.write(pretty)
    print(f"[OK] {path}")
    return path


# =============================================================================
# 1. ARSITEKTUR ALIRAN DATA
# =============================================================================
def build_architecture():
    dg = Diagram("AeroGuard - Arsitektur Aliran Data", 2300, 1500)

    # Judul
    dg.vertex("AEROGUARD IoT — MODEL ARSITEKTUR ALIRAN DATA",
              40, 20, 1200, 44,
              f"shape=text;align=left;fontSize=26;fontStyle=1;fontColor={INK};verticalAlign=middle;")
    dg.vertex("Alur pengiriman data sensor: Edge Device → Broker → Backend → Database → Client (tanpa aktuator)",
              40, 64, 1400, 30,
              f"shape=text;align=left;fontSize=14;fontColor={MUTED};verticalAlign=middle;")

    # ---- Layer 1 ----
    dg.container("LAYER 1 · EDGE DEVICE (On-Device Processing)", 40, 120, 2180, 280)

    dev1 = dg.box(
        "<b>DEVICE 1 — SENSOR &amp; HAZARD NODE</b><br>(ESP32 WROOM-32)"
        "<br><br>Baca ADC:<br>MQ-2 (asap) + MQ-135 (CO) + DHT22"
        "<br><br>Proses lokal:<br>• Konversi ADC → PPM<br>• Klasifikasi AMAN / WASPADA / BAHAYA",
        80, 175, 560, 200, BLUE_S, BLUE_F, font_size=12)

    broker = dg.box(
        "<b>BROKER MQTT — MOSQUITTO</b><br>Node C / VM3 (Backup &amp; Message Router)"
        "<br><br><b>Topic PUBLISH:</b><br>aeroguard/room/smoke<br>aeroguard/room/climate"
        "<br><br><b>Topic SUBSCRIBE</b> (backend): sama<br>Transport: TCP 1883 / WebSocket 8083",
        760, 175, 560, 200, ORANGE_S, ORANGE_F, font_size=12)

    dev2 = dg.box(
        "<b>DEVICE 2 — CLIMATE NODE</b><br>(ESP32 WROOM-32)"
        "<br><br>Baca DHT22:<br>temperature (°C) &amp; humidity (%RH)"
        "<br><br>Proses lokal:<br>• Validasi &amp; pembulatan nilai<br>• Format JSON telemetri",
        1450, 175, 560, 200, GREEN_S, GREEN_F, font_size=12)

    dg.edge(dev1, broker, "PUBLISH JSON<br>tiap 2 detik", BLUE_S, 3, exit=(1, 0.5), entry=(0, 0.5))
    dg.edge(dev2, broker, "PUBLISH JSON<br>tiap 3 detik", GREEN_S, 3, exit=(0, 0.5), entry=(1, 0.5))

    # ---- Layer 2 ----
    dg.container("LAYER 2 · ON-SERVER PROCESSING — BACKEND NODE A (Node.js + Express :3000)", 40, 460, 1330, 340)

    consumer = dg.box(
        "<b>MQTT CONSUMER</b><br>Subscriber topic smoke &amp; climate<br>→ parse JSON → validasi tipe data",
        80, 510, 540, 100, PURPLE_S, "#FFFFFF", font_size=12)
    analytics = dg.box(
        "<b>ANALYTICS ENGINE</b> (analytics.service.ts)<br>• Moving Average 5 sampel (anti-noise)<br>"
        "• Rate-of-Rise suhu (ΔT/Δt)<br>• Gabung telemetri asap + iklim",
        700, 510, 600, 100, PURPLE_S, "#FFFFFF", font_size=12)
    hazard = dg.box(
        "<b>EVALUASI HAZARD STATE</b><br>Band: AMAN / WASPADA / BAHAYA<br>→ simpan status akhir + timestamp",
        80, 660, 540, 100, PURPLE_S, "#FFFFFF", font_size=12)
    restapi = dg.box(
        "<b>REST API GATEWAY</b> (Swagger /docs)<br>GET /api/v1/telemetry/latest | history<br>"
        "| summary | export-csv — auth Bearer",
        700, 660, 600, 100, PURPLE_S, "#FFFFFF", font_size=12)

    dg.edge(consumer, hazard, "", PURPLE_S, 2, exit=(0.5, 1), entry=(0.5, 0))
    dg.edge(consumer, analytics, "", PURPLE_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    dg.edge(analytics, restapi, "", PURPLE_S, 2, exit=(0.5, 1), entry=(0.5, 0))

    dg.edge(broker, consumer, "CONSUME (subscribe)", ORANGE_S, 3, exit=(0.5, 1), entry=(0.5, 0))

    # ---- Layer 3 ----
    dg.container("LAYER 3 · PERSISTENSI", 1440, 460, 780, 340)
    db = dg.cylinder(
        "<b>DATABASE POSTGRESQL</b><br>Node B (VM2)<br><br><b>telemetry_logs</b><br>"
        "id · node_id · smoke_adc · co_adc<br>temp · humidity · status · recorded_at",
        1540, 530, 580, 190)
    dg.vertex("Backup harian: pg_dump → Node C (cron 02:00)",
              1540, 740, 580, 26,
              f"shape=text;align=left;fontSize=11;fontColor={MUTED};verticalAlign=middle;")

    dg.edge(restapi, db, "WRITE log telemetri", TEAL_S, 3,
            exit=(1, 0.5), entry=(0, 0.5), points=[(1380, 710), (1380, 625)])

    # ---- Layer 4 ----
    dg.container("LAYER 4 · PRESENTASI (Client)", 40, 880, 2180, 300)

    flutter = dg.box(
        "<b>APLIKASI ANDROID FLUTTER</b> (Thin Client)"
        "<br><br>• HTTP GET → konsumsi REST API Node A<br>• MQTT subscribe → live realtime gauge"
        "<br>• Render UI: gauge asap, suhu, grafik history",
        80, 945, 800, 190, BLUE_S, BLUE_F, font_size=12)

    web = dg.box(
        "<b>DASHBOARD / SWAGGER WEB</b> (:3000/docs)"
        "<br><br>• Dokumentasi REST API &amp; uji endpoint<br>• Akses langsung ke Node A backend"
        "<br>• Monitoring &amp; health check /api/v1/health",
        1240, 945, 800, 190, ORANGE_S, ORANGE_F, font_size=12)

    dg.edge(restapi, flutter, "RESPONSE JSON (REST)", PURPLE_S, 3,
            exit=(0.35, 1), entry=(0.6, 0))
    dg.edge(broker, flutter, "DELIVER (MQTT subscribe)", ORANGE_S, 2, dashed=True,
            exit=(1, 0.82), entry=(0.15, 0), points=[(1400, 339), (1400, 855), (200, 855), (200, 945)])

    dg.vertex("Catatan: Skema ini TIDAK memuat aktuator (relay kipas, pompa, sirine). "
              "Fokus hanya aliran data: baca sensor → kirim → proses → simpan → tampilkan.",
              40, 1215, 2000, 30,
              f"shape=text;align=left;fontSize=13;fontColor={MUTED};verticalAlign=middle;")

    return save(dg, "aeroguard_arsitektur.drawio")


# =============================================================================
# 2. DFD LEVEL 0 & LEVEL 1 (Gane-Sarson)
# =============================================================================
def build_dfd():
    dg = Diagram("AeroGuard - DFD Level 0 dan 1", 2400, 1700)

    dg.vertex("AEROGUARD IoT — DATA FLOW DIAGRAM (DFD)",
              40, 20, 1300, 44,
              f"shape=text;align=left;fontSize=26;fontStyle=1;fontColor={INK};verticalAlign=middle;")
    dg.vertex("Level 0 (Konteks) &amp; Level 1 (Dekomposisi Proses) · Tanpa Aktuator",
              40, 64, 1200, 30,
              f"shape=text;align=left;fontSize=14;fontColor={MUTED};verticalAlign=middle;")

    # ---------------- LEVEL 0 ----------------
    dg.vertex("<b>DFD LEVEL 0 — DIAGRAM KONTEKS</b>", 40, 110, 800, 30,
              f"shape=text;align=left;fontSize=18;fontStyle=1;fontColor={BLUE_S};verticalAlign=middle;")
    dg.box("", 40, 145, 2320, 330, "#DADCE0", "#FAFBFC", bold=False, radius=2)

    e1 = dg.box("<b>E1</b><br>SENSOR NODE<br>(MQ-2, MQ-135, DHT22)",
                90, 240, 330, 150, BLUE_S, BLUE_F, font_size=13)
    p0 = dg.ellipse("<b>P0</b><br>SISTEM PEMANTAUAN<br>KUALITAS UDARA<br>AEROGUARD",
                    790, 200, 560, 230, PURPLE_S, PURPLE_F, font_size=14)
    e2 = dg.box("<b>E2</b><br>PENGGUNA<br>(Teknisi / Admin)",
                1920, 240, 330, 150, GREEN_S, GREEN_F, font_size=13)

    d1 = dg.open_paren("D1 · telemetry_logs (PostgreSQL)", 1010, 445, 400, 26, TEAL_S, TEAL_F)

    dg.edge(e1, p0, "JSON telemetri sensor", BLUE_S, 3, exit=(1, 0.5), entry=(0, 0.5))
    dg.edge(e2, p0, "Permintaan dashboard", GREEN_S, 3, exit=(0, 0.33), entry=(1, 0.33))
    dg.edge(p0, e2, "Data dashboard &amp; riwayat", GREEN_S, 3, exit=(1, 0.72), entry=(0, 0.72))

    # ---------------- LEVEL 1 ----------------
    dg.vertex("<b>DFD LEVEL 1 — DEKOMPOSISI PROSES P0</b>", 40, 520, 800, 30,
              f"shape=text;align=left;fontSize=18;fontStyle=1;fontColor={BLUE_S};verticalAlign=middle;")
    dg.box("", 40, 555, 2320, 1100, "#DADCE0", "#FAFBFC", bold=False, radius=2)

    E1 = dg.box("<b>E1 · SENSOR NODE</b><br>(Device 1 &amp; Device 2)",
                80, 620, 300, 110, BLUE_S, BLUE_F, font_size=13)
    E2 = dg.box("<b>E2 · PENGGUNA</b><br>Aplikasi Flutter / Web",
                80, 1180, 300, 110, GREEN_S, GREEN_F, font_size=13)

    def proc(num, title, who, x, y, w=370, h=150):
        return dg.ellipse(f"<b>{num}</b><br>{title}<br><br><font style='font-size:10px'>{who}</font>",
                          x, y, w, h, PURPLE_S, PURPLE_F, font_size=13)

    P1 = proc("P1", "AKUISISI &amp; VALIDASI DATA", "Broker Mosquitto<br>+ MQTT Consumer", 490, 600)
    P2 = proc("P2", "PENGOLAHAN ANALITIKA", "Node A · analytics.service", 960, 600)
    P3 = proc("P3", "EVALUASI STATUS HAZARD", "Node A · ingestSmoke", 1430, 600)
    P4 = proc("P4", "PENYIMPANAN LOG", "Node A → PostgreSQL", 490, 930)
    P5 = proc("P5", "PENYAJIAN API", "Node A · REST /api/v1", 960, 930)
    P6 = proc("P6", "BACKUP &amp; RESTORE", "Node C · cron pg_dump", 1430, 930)

    D1 = dg.open_paren("D1 · telemetry_logs", 625, 1500, 330, 26, TEAL_S, TEAL_F)
    D2 = dg.open_paren("D2 · file backup .sql.gz", 1450, 1490, 330, 26, TEAL_S, TEAL_F)

    dg.edge(E1, P1, "JSON mentah<br>(asap, CO, suhu, RH)", BLUE_S, 3, exit=(1, 0.5), entry=(0, 0.5))
    dg.edge(P1, P2, "data tervalidasi", PURPLE_S, 3, exit=(1, 0.5), entry=(0, 0.5))
    dg.edge(P2, P3, "moving avg,<br>rate-of-rise", PURPLE_S, 3, exit=(1, 0.5), entry=(0, 0.5))
    dg.edge(P3, P4, "status final<br>AMAN / WASPADA / BAHAYA", PURPLE_S, 3,
            exit=(0.5, 1), entry=(0.5, 0), points=[(1615, 830), (675, 830)])
    dg.edge(P4, D1, "", TEAL_S, 2, exit=(0.5, 1), entry=(0.5, 0))
    dg.edge(P4, P5, "query history", TEAL_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    dg.edge(P5, E2, "respons JSON (gauge, chart)", GREEN_S, 3,
            exit=(0.35, 1), entry=(1, 0.5), points=[(1090, 1200), (380, 1200)])
    dg.edge(P6, P4, "job harian 02:00 (cron)", ORANGE_S, 2,
            exit=(0.5, 1), entry=(1, 0.85), points=[(1615, 1320), (880, 1320)])
    dg.edge(P6, D2, "dump .sql.gz", TEAL_S, 2, exit=(0.5, 1), entry=(0.5, 0), points=[(1615, 1490)])

    dg.vertex("Keterangan: Kotak persegi = entitas eksternal · Lingkaran = proses · "
              "Balok terbuka (open rectangle) = data store. Tidak ada alur kontrol aktuator.",
              40, 1680, 2100, 26,
              f"shape=text;align=left;fontSize=13;fontColor={MUTED};verticalAlign=middle;")

    return save(dg, "aeroguard_dfd.drawio")


# =============================================================================
# 3. USE CASE (monitoring saja)
# =============================================================================
def build_usecase():
    dg = Diagram("AeroGuard - Use Case Monitoring", 1800, 1200)

    dg.vertex("AEROGUARD IoT — USE CASE DIAGRAM (PEMANTAUAN)",
              40, 20, 1300, 44,
              f"shape=text;align=left;fontSize=26;fontStyle=1;fontColor={INK};verticalAlign=middle;")
    dg.vertex("Fokus fitur pemantauan &amp; pelaporan data sensor (tanpa kontrol aktuator)",
              40, 64, 1400, 30,
              f"shape=text;align=left;fontSize=14;fontColor={MUTED};verticalAlign=middle;")

    dg.group_rect(420, 130, 900, 940, "#9AA0A6", dashed=False)
    dg.vertex("Sistem AeroGuard IoT", 420, 130, 900, 34,
              f"shape=text;align=center;fontSize=15;fontStyle=1;fontColor={MUTED};verticalAlign=middle;")

    actor_style = "shape=umlActor;verticalLabelPosition=bottom;verticalAlign=top;html=1;fontSize=13;fontStyle=1;outlineConnect=0;"
    technician = dg.vertex("Teknisi", 150, 400, 60, 120, actor_style)
    admin = dg.vertex("Admin", 1550, 400, 60, 120, actor_style)
    device = dg.vertex("Sensor Node<br>(MQ-2, MQ-135, DHT22)", 150, 750, 60, 120, actor_style)

    cases = [
        ("Mengirim data telemetri", 520, 200),
        ("Melihat dashboard realtime", 520, 330),
        ("Melihat riwayat &amp; grafik", 520, 460),
        ("Mengekspor data CSV", 520, 590),
        ("Menerima notifikasi bahaya", 520, 720),
        ("Login biometrik", 520, 850),
    ]
    ids = {}
    for label, x, y in cases:
        ids[label] = dg.ellipse(label, x, y, 420, 90, PURPLE_S, PURPLE_F, font_size=13)

    dg.edge(device, ids["Mengirim data telemetri"], "", "#4B5563", 2)
    for label in ["Melihat dashboard realtime", "Melihat riwayat &amp; grafik",
                  "Mengekspor data CSV", "Menerima notifikasi bahaya", "Login biometrik"]:
        dg.edge(technician, ids[label], "", "#4B5563", 2)

    dg.edge(admin, ids["Mengekspor data CSV"], "«include»", "#4B5563", 2, dashed=True)
    dg.edge(admin, ids["Melihat riwayat &amp; grafik"], "«include»", "#4B5563", 2, dashed=True)

    return save(dg, "aeroguard_use_case.drawio")


if __name__ == "__main__":
    build_architecture()
    build_dfd()
    build_usecase()
