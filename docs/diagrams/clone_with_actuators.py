"""
Kloning diagram arsitektur SIMPLE lalu menambahkan blok AKTUATOR
(pompa pemadam, exhaust fan, sirine/buzzer) beserta jalur perintahnya.

Input : aeroguard_simple_arsitektur.drawio      (tidak diubah)
Output: aeroguard_simple_arsitektur_KLON.drawio (versi dengan aktuator)

Jalankan: python docs/diagrams/clone_with_actuators.py
"""
import os
import re
import xml.dom.minidom as minidom

BASE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(BASE, "aeroguard_simple_arsitektur.drawio")
DST = os.path.join(BASE, "aeroguard_simple_arsitektur_KLON.drawio")

BLUE_S, BLUE_F = "#1B6EF3", "#EAF1FE"
GREEN_S, GREEN_F = "#147D45", "#E8F5EE"
ORANGE_S, ORANGE_F = "#B45309", "#FEF3C7"
PURPLE_S, PURPLE_F = "#6B21A8", "#F3E8FF"
TEAL_S, TEAL_F = "#0F766E", "#E6FFFA"
RED_S, RED_F = "#B91C1C", "#FEE2E2"
GREY_S, GREY_F = "#9AA0A6", "#F1F3F4"
INK, MUTED = "#1A1C1E", "#5F6368"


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


_n = [0]


def nid(prefix="a"):
    _n[0] += 1
    return f"{prefix}{_n[0]}"


def box(text, x, y, w, h, stroke="#4B5563", fill="#FFFFFF", fs=12, dashed=False, radius=6):
    cid = nid()
    st = (f"rounded=1;arcSize={radius};whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
          f"strokeWidth=2;{'dashed=1;' if dashed else ''}fontColor={INK};fontSize={fs};"
          f"fontStyle=1;align=center;verticalAlign=middle;")
    return (f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
            f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>', cid)


def note(text, x, y, w=1500, fs=12, color=MUTED):
    cid = nid()
    st = f"text;html=1;align=left;verticalAlign=middle;fontSize={fs};fontColor={color};"
    return (f'<mxCell id="{cid}" value="{esc(text)}" style="{st}" vertex="1" parent="1">'
            f'<mxGeometry x="{x}" y="{y}" width="{w}" height="30" as="geometry"/></mxCell>', cid)


def edge(src, tgt, label="", color="#4B5563", width=2, dashed=False, exit=None, entry=None):
    cid = nid("e")
    st = (f"edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;strokeColor={color};strokeWidth={width};"
          f"endArrow=block;endFill=1;endSize=7;fontColor={color};fontSize=11;fontStyle=1;"
          f"labelBackgroundColor=#FFFFFF;{'dashed=1;' if dashed else ''}")
    if exit: st += f"exitX={exit[0]};exitY={exit[1]};exitDx=0;exitDy=0;"
    if entry: st += f"entryX={entry[0]};entryY={entry[1]};entryDx=0;entryDy=0;"
    return (f'<mxCell id="{cid}" value="{esc(label)}" style="{st}" edge="1" parent="1" '
            f'source="{src}" target="{tgt}"><mxGeometry relative="1" as="geometry"/></mxCell>')


def main():
    src = open(SRC, encoding="utf-8").read()

    # Kanvas diperbesar + nama diagram dibedakan
    src = src.replace('name="AeroGuard - Arsitektur Ringkas"',
                      'name="AeroGuard - Arsitektur + Aktuator"')
    src = src.replace('pageWidth="1700" pageHeight="980"',
                      'pageWidth="1700" pageHeight="1380"')

    # Ambil id tiap kotak yang sudah ada (urutan = urutan vertex di file)
    cells = re.findall(r'<mxCell id="(n\d+)"[^>]*value="([^"]*)"[^>]*vertex="1"', src)
    ids = [c[0] for c in cells]
    # urutan vertex: judul, subjudul, "PERANGKAT IoT", NODE1, NODE2, BROKER,
    # BACKEND, DATABASE, BACKUP, APLIKASI, RIWAYAT, catatan1, catatan2
    N1, N2, BROKER, BACKEND = ids[3], ids[4], ids[5], ids[6]
    APP = ids[9]

    new_cells = []

    # ---------- Judul blok aktuator ----------
    new_cells.append(note("<b>ALUR PERINTAH AKTUATOR (kontrol), otomatis maupun manual</b>",
                          70, 900, 1500, 14, RED_S)[0])

    # ---------- Kotak logika otomatis di Node 2 ----------
    c, auto = box(
        "<b>LOGIKA OTOMATIS DI NODE 2</b> (firmware)<br>"
        "<font style='font-size:10px'>Subscribe <b>aeroguard/room/smoke</b><br><br>"
        "status <b>BAHAYA</b> → exhaust fan ON + sirine ON<br>"
        "status <b>AMAN</b> → fan OFF, sirine OFF<br>"
        "status <b>WASPADA</b> → tidak mengubah aktuator<br><br>"
        "<i>Fail-safe lokal: koneksi MQTT putus &gt; 15 detik<br>&amp;&amp; suhu &gt; 50 °C → fan ON (mandiri)</i></font>",
        70, 950, 380, 175, RED_S, RED_F, 11)
    new_cells.append(c)

    # ---------- Kotak aktuator ----------
    c, fan = box(
        "<b>EXHAUST FAN</b><br><font style='font-size:10px'>Relay 1-channel · GPIO 5<br>"
        "menyedot asap keluar ruangan</font>",
        560, 960, 300, 60, GREEN_S, "#FFFFFF", 11)
    new_cells.append(c)

    c, pump = box(
        "<b>POMPA PEMADAM (water pump)</b><br><font style='font-size:10px'>Relay 1-channel · GPIO 19<br>"
        "pemicu: status BAHAYA + perintah admin</font>",
        560, 1035, 300, 60, BLUE_S, "#FFFFFF", 11)
    new_cells.append(c)

    c, buzzer = box(
        "<b>SIRINE / ACTIVE BUZZER 5V</b><br><font style='font-size:10px'>GPIO 16 (driver BC547)<br>"
        "menyala saat BAHAYA, bisa dites 3 detik</font>",
        560, 1110, 300, 60, ORANGE_S, "#FFFFFF", 11)
    new_cells.append(c)

    # ---------- Kotak control topic ----------
    c, ctrl_fan = box("<b>aeroguard/room/control/fan</b><br>"
                      "<font style='font-size:10px'>action: ON / OFF / AUTO</font>",
                      950, 960, 300, 60, ORANGE_S, ORANGE_F, 11)
    new_cells.append(c)

    c, ctrl_pump = box("<b>aeroguard/room/control/pump</b><br>"
                       "<font style='font-size:10px'>action: ON / OFF</font>",
                       950, 1035, 300, 60, ORANGE_S, ORANGE_F, 11)
    new_cells.append(c)

    c, ctrl_siren = box("<b>aeroguard/room/control/siren</b><br>"
                        "<font style='font-size:10px'>action: ON / OFF / TEST (duration_sec)</font>",
                        950, 1110, 300, 60, ORANGE_S, ORANGE_F, 11)
    new_cells.append(c)

    # ---------- Sumber perintah: aplikasi admin ----------
    c, admin = box(
        "<b>APLIKASI · MENU PERANGKAT (role admin)</b><br>"
        "<font style='font-size:10px'>tombol Putar Exhaust · Tes Sirine · Pompa<br>"
        "atau lewat REST API backend (POST /api/v1/devices/*)</font>",
        1340, 1000, 340, 110, PURPLE_S, PURPLE_F, 11)
    new_cells.append(c)

    # ---------- Keterangan ----------
    new_cells.append(note(
        "Catatan: panah <b>status BAHAYA</b> dan <b>perintah manual</b> masuk ke firmware Node 2 sebagai "
        "<b>subscriber</b>. Aktuator fisiknya masih rencana perakitan.", 70, 1220, 1600)[0])
    new_cells.append(note(
        "Perintah manual ON/OFF mengaktifkan <i>manual override</i>; action AUTO mengembalikan kontrol "
        "otomatis dari status sensor.", 70, 1255, 1600)[0])

    # ---------- Panah ----------
    new_cells.append(edge(BROKER, auto, "status BAHAYA / AMAN", RED_S, 3,
                          exit=(0.5, 1), entry=(0.5, 0), dashed=True))
    new_cells.append(edge(auto, fan, "", RED_S, 2, exit=(1, 0.25), entry=(0, 0.5)))
    new_cells.append(edge(auto, pump, "", RED_S, 2, exit=(1, 0.55), entry=(0, 0.5)))
    new_cells.append(edge(auto, buzzer, "", RED_S, 2, exit=(1, 0.85), entry=(0, 0.5)))

    new_cells.append(edge(admin, ctrl_fan, "publish perintah", ORANGE_S, 2,
                          exit=(0, 0.2), entry=(1, 0.5)))
    new_cells.append(edge(admin, ctrl_pump, "", ORANGE_S, 2, exit=(0, 0.5), entry=(1, 0.5)))
    new_cells.append(edge(admin, ctrl_siren, "", ORANGE_S, 2, exit=(0, 0.8), entry=(1, 0.5)))

    new_cells.append(edge(ctrl_fan, fan, "override", ORANGE_S, 2, exit=(0, 0.5), entry=(1, 0.5)))
    new_cells.append(edge(ctrl_pump, pump, "", ORANGE_S, 2, exit=(0, 0.5), entry=(1, 0.5)))
    new_cells.append(edge(ctrl_siren, buzzer, "", ORANGE_S, 2, exit=(0, 0.5), entry=(1, 0.5)))

    new_cells.append(edge(APP, admin, "user menekan tombol", PURPLE_S, 2,
                          exit=(1, 0.85), entry=(0.5, 0), dashed=True))
    new_cells.append(edge(BACKEND, ctrl_fan, "REST → publish", ORANGE_S, 2,
                          exit=(0.9, 1), entry=(0.5, 0), dashed=True))

    # Sisipkan sebelum penutup </root>
    insert = "\n        ".join(new_cells)
    out = src.replace("      </root>", f"        {insert}\n      </root>", 1)

    # Validasi XML
    minidom.parseString(out)
    open(DST, "w", encoding="utf-8").write(out)
    print("[OK]", DST)


if __name__ == "__main__":
    main()
