"""
Diagram FINAL: alur sistem AeroGuard (gaya revisi_1 yang ringkas, bahasa sederhana)
- 2 node ESP32 (sensor & aktuator) -> broker -> backend / aplikasi
- backend -> database, database -> backup 02:00
- riwayat & export lewat backend (dari database), bukan dari MQTT
- alur perintah balik: aplikasi -> broker -> aktuator

Output: docs/diagrams/aeroguard_final.drawio
"""
import os
import xml.dom.minidom as minidom

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "aeroguard_final.drawio")

INK = "#1A1C1E"
LINE = "#5F6368"
BLUE, BLUE_F = "#1B6EF3", "#EAF1FE"
GREEN, GREEN_F = "#147D45", "#E8F5EE"
ORANGE, ORANGE_F = "#B45309", "#FEF3C7"
PURPLE, PURPLE_F = "#6B21A8", "#F3E8FF"
TEAL, TEAL_F = "#0F766E", "#E6FFFA"
GREY, GREY_F = "#6B7280", "#F3F4F6"
RED, RED_F = "#B91C1C", "#FEE2E2"

_cells = []
_n = [0]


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


def nid(p="n"):
    _n[0] += 1
    return f"{p}{_n[0]}"


def box(text, x, y, w, h, stroke=LINE, fill="#FFFFFF", fs=12, dashed=False, radius=8):
    cid = nid()
    st = (f"rounded=1;arcSize={radius};whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
          f"strokeWidth=2;{'dashed=1;' if dashed else ''}fontColor={INK};fontSize={fs};"
          f"fontStyle=1;align=center;verticalAlign=middle;")
    _cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                  f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
    return cid


def title(text, x, y, w=1200, size=12, color=INK, bold=True):
    cid = nid("t")
    st = (f"text;html=1;align=left;verticalAlign=middle;fontSize={size};"
          f"fontStyle={1 if bold else 0};fontColor={color};")
    _cells.append(f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
                  f'<mxGeometry x="{x}" y="{y}" width="{w}" height="30" as="geometry"/></mxCell>')
    return cid


def edge(src, tgt, label="", color=LINE, width=2, dashed=False, exit=None, entry=None, points=None):
    cid = nid("e")
    st = (f"edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;strokeColor={color};strokeWidth={width};"
          f"endArrow=block;endFill=1;endSize=7;fontColor={color};fontSize=11;fontStyle=1;"
          f"labelBackgroundColor=#FFFFFF;{'dashed=1;' if dashed else ''}")
    if exit: st += f"exitX={exit[0]};exitY={exit[1]};exitDx=0;exitDy=0;"
    if entry: st += f"entryX={entry[0]};entryY={entry[1]};entryDx=0;entryDy=0;"
    pts = ""
    if points:
        pts = '<Array as="points">' + "".join(
            f'<mxPoint x="{p[0]}" y="{p[1]}"/>' for p in points) + "</Array>"
    _cells.append(
        f'<mxCell id="{cid}" value="{esc(label)}" style="{st}" edge="1" parent="1" '
        f'source="{src}" target="{tgt}"><mxGeometry relative="1" as="geometry">{pts}</mxGeometry></mxCell>')
    return cid


def main():
    # ---------------- Judul ----------------
    title("AEROGUARD IoT — ALUR SISTEM", 60, 30, 1400, 26)
    title("Dua perangkat mengirim data lewat broker. Broker menyiarkan ke backend dan aplikasi sekaligus. "
          "Riwayat dan ekspor diambil dari database lewat backend.", 60, 68, 1600, 13, "#5F6368", False)

    # ---------------- Perangkat ----------------
    n1 = box(
        "<b>NODE 1 · SENSOR</b><br><font style='font-size:10px'>ESP32 WROOM-32D 38-pin · "
        "<i>masih rencana</i><br>MQ-2 (asap) · MQ-135 (CO) · DHT22<br>LED RGB indikator status<br>"
        "menilai sendiri: AMAN / WASPADA / BAHAYA</font>",
        90, 150, 340, 115, BLUE, BLUE_F)

    n2 = box(
        "<b>NODE 2 · AKTUATOR</b><br><font style='font-size:10px'>ESP32 WROOM-32D 38-pin · "
        "<i>masih rencana</i><br>DHT22 · relay kipas · relay pompa · buzzer<br>"
        "menerima perintah ON / OFF / AUTO</font>",
        90, 315, 340, 115, GREEN, GREEN_F)

    # ---------------- Broker ----------------
    broker = box(
        "<b>BROKER MQTT · MOSQUITTO</b><br>"
        "<font style='font-size:10px'>Node C · 1883 / 8083<br><br>"
        "<b>aeroguard/room/smoke</b> — 2 detik<br>"
        "<b>aeroguard/room/climate</b> — 3 detik<br>"
        "<b>aeroguard/room/control/*</b> — perintah</font>",
        600, 180, 300, 220, ORANGE, ORANGE_F)

    # ---------------- Backend ----------------
    backend = box(
        "<b>BACKEND · NODE A</b><br>"
        "<font style='font-size:10px'>Express.js :3000<br><br>"
        "berlangganan kedua topik<br>menstabilkan nilai → cek kenaikan suhu<br>"
        "mencatat kejadian<br>menyediakan alamat API untuk aplikasi</font>",
        1060, 165, 330, 155, PURPLE, PURPLE_F)

    # ---------------- Database & backup ----------------
    db = box(
        "<b>DATABASE · NODE B</b><br><font style='font-size:10px'>PostgreSQL<br>"
        "telemetry_logs<br>incident_events</font>",
        1060, 380, 330, 105, TEAL, TEAL_F)

    backup = box(
        "<b>BACKUP · NODE C</b><br><font style='font-size:10px'>pg_dump setiap<br>"
        "<b>02.00</b> → file .sql.gz</font>",
        1060, 530, 330, 90, ORANGE, ORANGE_F)

    # ---------------- Aplikasi ----------------
    app = box(
        "<b>APLIKASI / WEB</b><br><font style='font-size:10px'>"
        "<b>Dashboard</b> — data langsung dari broker<br>"
        "<b>Riwayat</b> — minta ke backend<br>"
        "<b>Export CSV</b> — minta ke backend<br>"
        "<b>Tombol aktuator</b> — kirim perintah</font>",
        600, 560, 300, 160, BLUE, BLUE_F)

    # ---------------- Keterangan tengah ----------------
    note_live = box(
        "data <b>langsung</b><br><font style='font-size:9px'>tanpa lewat backend</font>",
        600, 445, 300, 55, BLUE, "#FFFFFF", 10)
    note_hist = box(
        "data <b>riwayat</b><br><font style='font-size:9px'>diambil dari database</font>",
        1060, 610, 330, 55, TEAL, "#FFFFFF", 10)

    # ---------------- Panah ----------------
    edge(n1, broker, "mengirim data<br>+ status", BLUE, 3, exit=(1, 0.5), entry=(0, 0.25))
    edge(n2, broker, "mengirim data<br>iklim", GREEN, 3, exit=(1, 0.5), entry=(0, 0.72))

    edge(broker, backend, "backend menerima<br>(sudah berlangganan)", ORANGE, 3,
         exit=(1, 0.3), entry=(0, 0.35))

    edge(backend, db, "menyimpan data", TEAL, 3, exit=(0.55, 1), entry=(0.5, 0))
    edge(db, backup, "salinan otomatis 02.00", ORANGE, 2, dashed=True,
         exit=(0.5, 1), entry=(0.5, 0))

    # broker -> aplikasi langsung (data live)
    edge(broker, note_live, "", BLUE, 3, dashed=True, exit=(0.5, 1), entry=(0.5, 0))
    edge(note_live, app, "", BLUE, 3, dashed=True, exit=(0.5, 1), entry=(0.5, 0))

    # aplikasi -> backend (riwayat & export) lalu hasil kembali
    edge(app, backend, "minta riwayat / export CSV", PURPLE, 2,
         exit=(0.97, 0), entry=(0.97, 1), points=[(1500, 470), (1500, 150)])
    edge(backend, note_hist, "kirim hasil", TEAL, 2,
         exit=(0.08, 1), entry=(0.5, 0), points=[(1086, 600)])
    edge(note_hist, app, "", TEAL, 2, dashed=True,
         exit=(0.5, 1), entry=(0.75, 1))

    # aplikasi -> broker (perintah aktuator)
    edge(app, broker, "mengirim perintah aktuator", RED, 2, dashed=True,
         exit=(0.03, 0), entry=(0.03, 1), points=[(609, 530)])

    # broker -> node 2 (perintah diterima)
    edge(broker, n2, "perintah diterima", RED, 2, dashed=True,
         exit=(0, 0.85), entry=(1, 0.85))

    # ---------------- Catatan ----------------
    title("Catatan: riwayat TIDAK diambil dari MQTT. MQTT hanya mengirim data saat ini; "
          "riwayat diambil dari database lewat backend.", 90, 760, 1500, 12, "#5F6368", False)
    title("Kedua perangkat masih rencana perakitan. Backend, database, broker, dan aplikasi sudah berjalan di VPS.",
          90, 790, 1500, 12, "#5F6368", False)

    cells = "\n        ".join(_cells)
    xml = f'''<mxfile host="app.diagrams.net" agent="AeroGuard" version="24.0.0" type="device">
  <diagram id="aeroguard-final" name="AeroGuard - Alur Sistem">
    <mxGraphModel dx="1400" dy="900" grid="1" gridSize="10" guides="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="1600" pageHeight="900" math="0" shadow="0">
      <root>
        <mxCell id="0"/>
        <mxCell id="1" parent="0"/>
        {cells}
      </root>
    </mxGraphModel>
  </diagram>
</mxfile>'''

    pretty = minidom.parseString(xml).toprettyxml(indent="  ")
    pretty = "\n".join(l for l in pretty.splitlines() if l.strip())
    open(OUT, "w", encoding="utf-8").write(pretty)
    print("[OK]", OUT)


if __name__ == "__main__":
    main()
