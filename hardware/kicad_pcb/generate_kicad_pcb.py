"""
Script Generator Board KiCad 9 (.kicad_pcb) untuk AeroGuard IoT.
Menggunakan library native pcbnew milik KiCad 9.0.7 di Windows.
"""
import pcbnew
import os
import sys

def create_aeroguard_board(output_path):
    print("Membuat board KiCad baru...")
    board = pcbnew.BOARD()

    # 1. Tentukan Ukuran Board (80mm x 60mm) pada Edge.Cuts
    w_mm = 80.0
    h_mm = 60.0
    x0_mm = 100.0
    y0_mm = 100.0

    # Sudut-sudut outline (Edge.Cuts)
    points = [
        (x0_mm, y0_mm),
        (x0_mm + w_mm, y0_mm),
        (x0_mm + w_mm, y0_mm + h_mm),
        (x0_mm, y0_mm + h_mm),
        (x0_mm, y0_mm)
    ]

    edge_layer = pcbnew.Edge_Cuts
    for i in range(len(points) - 1):
        seg = pcbnew.PCB_SHAPE(board)
        seg.SetShape(pcbnew.SHAPE_T_SEGMENT)
        seg.SetLayer(edge_layer)
        seg.SetStart(pcbnew.VECTOR2I(pcbnew.FromMM(points[i][0]), pcbnew.FromMM(points[i][1])))
        seg.SetEnd(pcbnew.VECTOR2I(pcbnew.FromMM(points[i+1][0]), pcbnew.FromMM(points[i+1][1])))
        seg.SetWidth(pcbnew.FromMM(0.15))
        board.Add(seg)

    # 2. Tambahkan Teks Silkscreen F.SilkS
    title_text = pcbnew.PCB_TEXT(board)
    title_text.SetLayer(pcbnew.F_SilkS)
    title_text.SetText("AeroGuard IoT — Dual Node Shield (PBL 2)")
    title_text.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x0_mm + w_mm/2), pcbnew.FromMM(y0_mm + 5.0)))
    title_text.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.8), pcbnew.FromMM(1.8)))
    title_text.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(title_text)

    sub_text = pcbnew.PCB_TEXT(board)
    sub_text.SetLayer(pcbnew.F_SilkS)
    sub_text.SetText("Node 1: ESP32-S3 | Node 2: Actuator & Relay")
    sub_text.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x0_mm + w_mm/2), pcbnew.FromMM(y0_mm + 9.0)))
    sub_text.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.2), pcbnew.FromMM(1.2)))
    sub_text.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(sub_text)
    # 3. Setup Layout Komponen
    # 4. Tambahkan Konektor Pin Header untuk Komponen
    def add_connector(name, pin_count, x_mm, y_mm, labels):
        fp = pcbnew.FOOTPRINT(board)
        fp.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm), pcbnew.FromMM(y_mm)))
        fp.SetReference(name)
        fp.SetValue(f"Header_{pin_count}Pin")
        
        # Buat pad THT
        for i in range(pin_count):
            pad = pcbnew.PAD(fp)
            pad.SetNumber(str(i + 1))
            pad.SetShape(pcbnew.PAD_SHAPE_CIRCLE)
            pad.SetAttribute(pcbnew.PAD_ATTRIB_PTH)
            pad.SetSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.7), pcbnew.FromMM(1.7)))
            pad.SetDrillSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.0), pcbnew.FromMM(1.0)))
            # Spacing standar 2.54mm (0.1 inch)
            pad.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm), pcbnew.FromMM(y_mm + i * 2.54)))
            pad.SetLayerSet(pad.PTHMask())
            fp.Add(pad)
            
            # Text label silkscreen di sebelah pad
            lbl = pcbnew.PCB_TEXT(board)
            lbl.SetLayer(pcbnew.F_SilkS)
            lbl.SetText(labels[i])
            lbl.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm + 3.0), pcbnew.FromMM(y_mm + i * 2.54)))
            lbl.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(0.9), pcbnew.FromMM(0.9)))
            board.Add(lbl)

        board.Add(fp)
        return fp

    # Terminal Catu Daya Utama 5V External
    add_connector("J_PWR", 2, x0_mm + 8.0, y0_mm + 18.0, ["+5V_EXT", "GND"])

    # Header Sensor Gas MQ-2
    add_connector("J_MQ2", 3, x0_mm + 8.0, y0_mm + 30.0, ["+5V", "GND", "MQ2_ADC"])

    # Header Sensor Gas MQ-135
    add_connector("J_MQ135", 3, x0_mm + 8.0, y0_mm + 45.0, ["+5V", "GND", "MQ135_ADC"])

    # Header Sensor Suhu & Kelembapan DHT22
    add_connector("J_DHT", 3, x0_mm + 32.0, y0_mm + 45.0, ["+3V3", "DATA", "GND"])

    # Header Aktuator Relay Kipas Exhaust (Merah)
    add_connector("J_FAN", 3, x0_mm + 65.0, y0_mm + 18.0, ["+5V", "FAN_IN", "GND"])

    # Header Aktuator Relay Pompa Pemadam (Biru)
    add_connector("J_PUMP", 3, x0_mm + 65.0, y0_mm + 30.0, ["+5V", "PUMP_IN", "GND"])

    # Header Active Buzzer Sirine
    add_connector("J_BUZZER", 2, x0_mm + 65.0, y0_mm + 45.0, ["BUZZER+", "GND"])

    # 4 Mounting Holes (M3 - 3.2mm) di tiap sudut
    for mx, my in [(x0_mm + 4.0, y0_mm + 4.0),
                   (x0_mm + w_mm - 4.0, y0_mm + 4.0),
                   (x0_mm + w_mm - 4.0, y0_mm + h_mm - 4.0),
                   (x0_mm + 4.0, y0_mm + h_mm - 4.0)]:
        hole = pcbnew.FOOTPRINT(board)
        hole.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(mx), pcbnew.FromMM(my)))
        pad = pcbnew.PAD(hole)
        pad.SetNumber("1")
        pad.SetShape(pcbnew.PAD_SHAPE_CIRCLE)
        pad.SetAttribute(pcbnew.PAD_ATTRIB_NPTH)
        pad.SetSize(pcbnew.VECTOR2I(pcbnew.FromMM(3.2), pcbnew.FromMM(3.2)))
        pad.SetDrillSize(pcbnew.VECTOR2I(pcbnew.FromMM(3.2), pcbnew.FromMM(3.2)))
        pad.SetLayerSet(pad.PTHMask())
        hole.Add(pad)
        board.Add(hole)

    # Simpan ke file .kicad_pcb resmi
    pcbnew.SaveBoard(output_path, board)
    print(f"SUKSES! Board tersimpan di: {output_path}")

if __name__ == "__main__":
    if len(sys.argv) > 1:
        path = sys.argv[1]
    else:
        path = "aeroguard_shield.kicad_pcb"
    create_aeroguard_board(path)
