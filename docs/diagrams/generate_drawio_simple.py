"""
Generator versi SIMPLIFIED model desain AeroGuard (draw.io XML).
Output:
  1. docs/diagrams/aeroguard_simple_arsitektur.drawio  -> arsitektur ringkas (1 alur, to the point)
  2. docs/diagrams/aeroguard_simple_dfd.drawio         -> DFD Level 0 & 1 versi ringkas
Catatan: seluruh bagian perangkat ESP32 ditandai "MASIH RENCANA".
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
INK, MUTED = "#1A1C1E", "#5F6368"
LINE = "#4B5563"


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

    def box(self, text, x, y, w, h, stroke=LINE, fill="#FFFFFF", fs=12, bold=True, align="center",
            dashed=False, radius=6):
        cid = self._id()
        st = (f"rounded=1;arcSize={radius};whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
              f"strokeWidth=2;{'dashed=1;' if dashed else ''}fontColor={INK};fontSize={fs};"
              f"fontStyle={1 if bold else 0};align={align};verticalAlign=middle;")
        self.cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
        return cid

    def title(self, text, x, y, size=22, color=INK):
        cid = self._id()
        st = (f"text;html=1;align=left;verticalAlign=middle;fontSize={size};fontStyle=1;fontColor={color};")
        self.cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="900" height="34" as="geometry"/></mxCell>')
        return cid

    def ellipse(self, text, x, y, w, h, stroke=PURPLE_S, fill=PURPLE_F, fs=13):
        cid = self._id()
        st = (f"ellipse;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};strokeWidth=3;"
              f"fontColor={stroke};fontSize={fs};fontStyle=1;align=center;verticalAlign=middle;")
        self.cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
        return cid

    def store(self, text, x, y, w, h):
        cid = self._id()
        st = (f"shape=partialRectangle;left=1;right=0;top=0;bottom=0;html=1;whiteSpace=wrap;"
              f"fillColor={TEAL_F};strokeColor={TEAL_S};strokeWidth=2;fontColor={TEAL_S};fontSize=12;"
              f"fontStyle=1;align=center;verticalAlign=middle;")
        self.cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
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
# 1. ARSITEKTUR RINGKAS
# =============================================================================
def simple_arsitektur():
    d = D("AeroGuard - Arsitektur Ringkas", 1600, 900)

    d.title("AEROGUARD IoT — ARSITEKTUR RINGKAS", 60, 30)
    d.title("Alur data sensor. Bagian perangkat ESP32 masih rencana.", 60, 66, 13, MUTED)

    # Rencana device
    d1 = d.box("<b>DEVICE SENSOR</b><br><font style='font-size:10px'>ESP32 + MQ-2 + MQ-135 + DHT22<br>"
               "<i>(MASIH RENCANA)</i></font>", 80, 220, 300, 130, BLUE_S, BLUE_F, align="center")
    d2 = d.box("<b>DEVICE IKLIM</b><br><font style='font-size:10px'>ESP32 + DHT22<br>"
               "<i>(MASIH RENCANA)</i></font>", 620, 220, 260, 130, GREEN_S, GREEN_F)

    # Broker
    broker = d.box("<b>BROKER MQTT</b><br><font style='font-size:10px'>Mosquitto · topik:<br>"
                   "aeroguard/room/smoke<br>aeroguard/room/climate</font>", 80, 470, 300, 120, ORANGE_S, ORANGE_F)

    # Backend
    backend = d.box("<b>BACKEND · NODE A</b><br><font style='font-size:10px'>Node.js :3000<br>"
                    "subscribe MQTT → validasi → analitik<br>(moving average, rate-of-rise)<br>"
                    "→ tentukan status AMAN/WASPADA/BAHAYA</font>", 620, 450, 300, 160, PURPLE_S, PURPLE_F)

    # DB
    db = d.box("<b>DATABASE</b><br><font style='font-size:10px'>PostgreSQL Node B<br>"
               "tabel telemetry_logs</font>", 1100, 470, 280, 120, TEAL_S, TEAL_F)

    # Client
    app = d.box("<b>APLIKASI FLUTTER</b><br><font style='font-size:10px'>HTTP GET REST API<br>"
                "gauge + grafik riwayat</font>", 620, 720, 300, 110, BLUE_S, BLUE_F)

    d.edge(d1, broker, "publish JSON<br>tiap 2 detik", BLUE_S, 2, exit=(0.5, 1), entry=(0.3, 0))
    d.edge(d2, broker, "publish JSON<br>tiap 3 detik", GREEN_S, 2, exit=(0.1, 1), entry=(0.85, 0))
    d.edge(broker, backend, "consume", ORANGE_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(backend, db, "simpan log", TEAL_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(backend, app, "REST JSON", PURPLE_S, 2, exit=(0.5, 1), entry=(0.5, 0))

    d.title("Rencana perangkat: ESP32 DevKit + sensor MQ-2, MQ-135, DHT22 (belum dirakit).", 80, 830, 12, MUTED)
    return save(d, "aeroguard_simple_arsitektur.drawio")


# =============================================================================
# 2. DFD RINGKAS
# =============================================================================
def simple_dfd():
    d = D("AeroGuard - DFD Ringkas", 1500, 950)

    d.title("AEROGUARD IoT — DFD RINGKAS", 60, 30)
    d.title("Level 0 (konteks) dan Level 1 (proses utama). Tanpa aktuator.", 60, 66, 13, MUTED)

    # --- Level 0 ---
    d.title("LEVEL 0", 60, 120, 16, BLUE_S)
    e1 = d.box("<b>E1</b><br>DEVICE SENSOR<br><font style='font-size:10px'><i>(masih rencana)</i></font>",
               80, 200, 260, 110, BLUE_S, BLUE_F)
    p0 = d.ellipse("<b>P0</b><br>SISTEM PEMANTAUAN<br>KUALITAS UDARA", 500, 180, 340, 150)
    e2 = d.box("<b>E2</b><br>PENGGUNA<br><font style='font-size:10px'>Teknisi / Admin</font>",
               990, 200, 260, 110, GREEN_S, GREEN_F)
    s1 = d.store("D1 · telemetry_logs", 1140, 190, 200, 28)

    d.edge(e1, p0, "data sensor", BLUE_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(e2, p0, "minta dashboard", GREEN_S, 2, exit=(0, 0.4), entry=(1, 0.4))
    d.edge(p0, e2, "data & riwayat", GREEN_S, 2, exit=(1, 0.75), entry=(0, 0.75))

    # --- Level 1 ---
    d.title("LEVEL 1", 60, 400, 16, BLUE_S)
    E1 = d.box("<b>E1</b> DEVICE SENSOR<br><font style='font-size:10px'><i>(masih rencana)</i></font>",
               80, 520, 240, 90, BLUE_S, BLUE_F)
    P1 = d.ellipse("<b>P1</b><br>Terima &amp; validasi data", 430, 495, 260, 110, PURPLE_S, PURPLE_F, 12)
    P2 = d.ellipse("<b>P2</b><br>Analitik + status hazard", 800, 495, 260, 110, PURPLE_S, PURPLE_F, 12)
    P3 = d.ellipse("<b>P3</b><br>Simpan log", 430, 720, 260, 100, PURPLE_S, PURPLE_F, 12)
    P4 = d.ellipse("<b>P4</b><br>Sajikan REST API", 800, 720, 260, 100, PURPLE_S, PURPLE_F, 12)
    E2 = d.box("<b>E2</b> APLIKASI<br>FLUTTER", 1180, 720, 220, 90, GREEN_S, GREEN_F)
    DS = d.store("D1 · telemetry_logs", 700, 880, 260, 28)

    d.edge(E1, P1, "JSON sensor", BLUE_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(P1, P2, "data valid", PURPLE_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(P2, P3, "status final", PURPLE_S, 2, exit=(0.4, 1), entry=(0.5, 0))
    d.edge(P3, P4, "history", TEAL_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(P4, E2, "JSON response", GREEN_S, 2, exit=(1, 0.5), entry=(0, 0.5))
    d.edge(P3, DS, "", TEAL_S, 2, exit=(0.5, 1), entry=(0.5, 0))
    return save(d, "aeroguard_simple_dfd.drawio")


if __name__ == "__main__":
    simple_arsitektur()
    simple_dfd()
