"""
Generator PCB KiCad 9.0 (.kicad_pcb) untuk 2 Device AeroGuard IoT:
Spesifikasi Teknis:
- SINGLE LAYER PCB (Tembaga Bawah: B.Cu, Komponen Atas: F.SilkS)
- Komponen Lengkap Sesuai Daftar:
  1. ESP32 DevKit V1 (ESP-WROOM-32 30-Pin)
  2. MQ-135 Gas Sensor
  3. DHT22 Sensor Suhu & Kelembapan
  4. Relay 1-Channel (Kipas Cooling) & Relay Tambahan Pompa
  5. Fan Cooling Output Header
  6. Resistor Pembagi Tegangan 10K & 20K
  7. Kapasitor Filter 100uF 25V (Elco) & 100nF 50V (Keramik)
  8. Soket DC Jack Betina 5.5 x 2.1 mm
  9. Sekring PTC Reset Otomatis 1.5A
  10. PCB Single Layer Ukuran Pas Kotak Hitam (85 mm x 60 mm)
  12. MQ-2 Asap/LPG Sensor
  13. Buzzer 5V Aktif
  14. Resistor 10K (Pull-up & Basis)
  15. Resistor 220 Ohm (LED Indikator)
  16. Transistor NPN BC547 (Driver Penguat Buzzer)
  17. Catu Daya Adaptor 5V 4A via Jack DC + Kabel Cabang
"""
import pcbnew
import os
import sys

def create_pad(footprint, number, x_mm, y_mm, drill_mm=1.0, size_mm=1.9):
    pad = pcbnew.PAD(footprint)
    pad.SetNumber(str(number))
    pad.SetShape(pcbnew.PAD_SHAPE_CIRCLE)
    pad.SetAttribute(pcbnew.PAD_ATTRIB_PTH)
    pad.SetSize(pcbnew.VECTOR2I(pcbnew.FromMM(size_mm), pcbnew.FromMM(size_mm)))
    pad.SetDrillSize(pcbnew.VECTOR2I(pcbnew.FromMM(drill_mm), pcbnew.FromMM(drill_mm)))
    pad.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm), pcbnew.FromMM(y_mm)))
    pad.SetLayerSet(pad.PTHMask())
    footprint.Add(pad)
    return pad

def add_header(board, ref, value, pin_count, x_mm, y_mm, labels=None, horizontal=False):
    fp = pcbnew.FOOTPRINT(board)
    fp.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm), pcbnew.FromMM(y_mm)))
    fp.SetReference(ref)
    fp.SetValue(value)

    pitch = 2.54
    for i in range(pin_count):
        px = x_mm + (i * pitch if horizontal else 0)
        py = y_mm + (0 if horizontal else i * pitch)
        create_pad(fp, i + 1, px, py, drill_mm=1.0, size_mm=1.9)

        if labels and i < len(labels):
            lbl = pcbnew.PCB_TEXT(board)
            lbl.SetLayer(pcbnew.F_SilkS)
            lbl.SetText(labels[i])
            lx = px + (0 if horizontal else 2.6)
            ly = py + (2.6 if horizontal else 0)
            lbl.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(lx), pcbnew.FromMM(ly)))
            lbl.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(0.8), pcbnew.FromMM(0.8)))
            board.Add(lbl)

    board.Add(fp)
    return fp

def add_esp32_devkit(board, ref, x_mm, y_mm):
    # Socket 2 baris x 15 pin untuk ESP32 DevKit V1 (WROOM-32)
    # Jarak antar baris pin = 25.4 mm (1000 mil)
    row_pitch = 25.4
    pin_pitch = 2.54
    fp = pcbnew.FOOTPRINT(board)
    fp.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm), pcbnew.FromMM(y_mm)))
    fp.SetReference(ref)
    fp.SetValue("ESP32_DevKit_WROOM32")

    # Baris Kiri (Pin 1 s/d 15: 3V3, EN, GPIO, GND, VIN)
    for i in range(15):
        create_pad(fp, i + 1, x_mm, y_mm + i * pin_pitch, drill_mm=1.0, size_mm=1.9)

    # Baris Kanan (Pin 16 s/d 30: GPIO, GND, TX, RX)
    for i in range(15):
        create_pad(fp, i + 16, x_mm + row_pitch, y_mm + i * pin_pitch, drill_mm=1.0, size_mm=1.9)

    # Garis outline silkscreen fisik modul ESP32
    rect = pcbnew.PCB_SHAPE(board)
    rect.SetShape(pcbnew.SHAPE_T_RECT)
    rect.SetLayer(pcbnew.F_SilkS)
    rect.SetStart(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm - 2.5), pcbnew.FromMM(y_mm - 3.5)))
    rect.SetEnd(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm + row_pitch + 2.5), pcbnew.FromMM(y_mm + 14 * pin_pitch + 3.5)))
    rect.SetWidth(pcbnew.FromMM(0.2))
    board.Add(rect)

    lbl_ant = pcbnew.PCB_TEXT(board)
    lbl_ant.SetLayer(pcbnew.F_SilkS)
    lbl_ant.SetText("[PCB ANTENNA]")
    lbl_ant.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm + row_pitch/2), pcbnew.FromMM(y_mm - 6.0)))
    lbl_ant.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.0), pcbnew.FromMM(1.0)))
    lbl_ant.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(lbl_ant)

    board.Add(fp)

def add_mounting_holes(board, x0, y0, w, h):
    # Lubang baut M3 (3.2 mm) presisi untuk kotak hitam casing
    for mx, my in [(x0 + 4, y0 + 4), (x0 + w - 4, y0 + 4), (x0 + w - 4, y0 + h - 4), (x0 + 4, y0 + h - 4)]:
        fp = pcbnew.FOOTPRINT(board)
        fp.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(mx), pcbnew.FromMM(my)))
        pad = pcbnew.PAD(fp)
        pad.SetNumber("1")
        pad.SetShape(pcbnew.PAD_SHAPE_CIRCLE)
        pad.SetAttribute(pcbnew.PAD_ATTRIB_NPTH)
        pad.SetSize(pcbnew.VECTOR2I(pcbnew.FromMM(3.2), pcbnew.FromMM(3.2)))
        pad.SetDrillSize(pcbnew.VECTOR2I(pcbnew.FromMM(3.2), pcbnew.FromMM(3.2)))
        pad.SetLayerSet(pad.PTHMask())
        fp.Add(pad)
        board.Add(fp)

def build_single_layer_board(output_path, title, subtitle, device_type):
    print(f"Building KiCad PCB: {output_path}...")
    board = pcbnew.BOARD()

    # Dimensi Pas Kotak Hitam: 85 mm x 60 mm (Single Layer FR-4 1.6mm)
    w_mm = 85.0
    h_mm = 60.0
    x0 = 100.0
    y0 = 100.0

    # 1. Garis Potong PCB (Edge.Cuts Layer)
    pts = [(x0, y0), (x0 + w_mm, y0), (x0 + w_mm, y0 + h_mm), (x0, y0 + h_mm), (x0, y0)]
    for i in range(len(pts) - 1):
        seg = pcbnew.PCB_SHAPE(board)
        seg.SetShape(pcbnew.SHAPE_T_SEGMENT)
        seg.SetLayer(pcbnew.Edge_Cuts)
        seg.SetStart(pcbnew.VECTOR2I(pcbnew.FromMM(pts[i][0]), pcbnew.FromMM(pts[i][1])))
        seg.SetEnd(pcbnew.VECTOR2I(pcbnew.FromMM(pts[i+1][0]), pcbnew.FromMM(pts[i+1][1])))
        seg.SetWidth(pcbnew.FromMM(0.2))
        board.Add(seg)

    # 2. Silkscreen Label Identitas Board
    t1 = pcbnew.PCB_TEXT(board)
    t1.SetLayer(pcbnew.F_SilkS)
    t1.SetText(title)
    t1.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x0 + w_mm/2), pcbnew.FromMM(y0 + 5.0)))
    t1.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.8), pcbnew.FromMM(1.8)))
    t1.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(t1)

    t2 = pcbnew.PCB_TEXT(board)
    t2.SetLayer(pcbnew.F_SilkS)
    t2.SetText(subtitle)
    t2.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x0 + w_mm/2), pcbnew.FromMM(y0 + 8.5)))
    t2.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.1), pcbnew.FromMM(1.1)))
    t2.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(t2)

    t_layer = pcbnew.PCB_TEXT(board)
    t_layer.SetLayer(pcbnew.F_SilkS)
    t_layer.SetText("SINGLE LAYER FR-4 | COPPER TRACK: B.Cu | COMPONENT: TOP")
    t_layer.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x0 + w_mm/2), pcbnew.FromMM(y0 + 56.5)))
    t_layer.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.0), pcbnew.FromMM(1.0)))
    t_layer.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(t_layer)

    add_mounting_holes(board, x0, y0, w_mm, h_mm)

    # === SECTION DAYA (POWER SECTION KEDUA BOARD) ===
    # Soket DC Jack 5.5 x 2.1 mm (Input Adaptor 5V 4A via Kabel Cabang)
    add_header(board, "J_DC", "DC_JACK_5.5x2.1mm", 2, x0 + 8.0, y0 + 15.0, ["+5V_IN", "GND"])
    # Sekring Otomatis PTC 1.5 Ampere (Proteksi Arus Lebih)
    add_header(board, "F1", "PTC_Fuse_1.5A", 2, x0 + 16.0, y0 + 15.0, ["IN", "OUT"], horizontal=True)
    # Kapasitor Elco 100uF 25V (Stabilisator Lonjakan Daya Heater Sensor & Koil Relay)
    add_header(board, "C_ELCO", "Cap_100uF_25V", 2, x0 + 26.0, y0 + 15.0, ["+", "-"], horizontal=True)
    # Kapasitor Keramik 100nF 50V (Filter Noise Frekuensi Tinggi)
    add_header(board, "C_CERAMIC", "Cap_100nF_50V", 2, x0 + 34.0, y0 + 15.0, ["1", "2"], horizontal=True)

    # ESP32 WROOM-32 DevKit V1 Socket ditengah board (Posisi simetris)
    add_esp32_devkit(board, "U1_ESP32", x0 + 28.0, y0 + 14.0)

    if device_type == "device1":
        # =====================================================================
        # DEVICE 1: SENSOR & HAZARD NODE (Plafon Ruangan)
        # =====================================================================
        # 1. Sensor MQ-2 (Asap & Gas LPG)
        add_header(board, "J_MQ2", "Sensor_MQ2_Gas", 4, x0 + 8.0, y0 + 26.0, ["VCC(5V)", "GND", "DO", "AO"])
        # Resistor Pembagi Tegangan MQ-2 (10K & 20K) agar output analog 5V aman untuk ADC 3.3V ESP32
        add_header(board, "R_DIV_MQ2", "Divider_10K_20K", 2, x0 + 20.0, y0 + 30.0, ["R10K", "R20K"])

        # 2. Sensor MQ-135 (Karbon Monoksida & Kualitas Udara)
        add_header(board, "J_MQ135", "Sensor_MQ135_CO", 4, x0 + 8.0, y0 + 41.0, ["VCC(5V)", "GND", "DO", "AO"])
        # Resistor Pembagi Tegangan MQ-135 (10K & 20K)
        add_header(board, "R_DIV_MQ135", "Divider_10K_20K", 2, x0 + 20.0, y0 + 45.0, ["R10K", "R20K"])

        # 3. Sensor DHT22 (Suhu & Kelembapan Plafon)
        add_header(board, "J_DHT22", "Sensor_DHT22_Climate", 3, x0 + 66.0, y0 + 16.0, ["VCC(3V3)", "DATA", "GND"])
        # Resistor Pull-up Data DHT22 10K Ohm
        add_header(board, "R_PULL_DHT", "Resistor_10K_Pullup", 2, x0 + 76.0, y0 + 16.0, ["1", "2"])

        # 4. Tiga LED Indikator Status Terpisah (Merah, Kuning, Biru) + 3 Resistor 220 Ohm
        add_header(board, "D_LEDS", "Status_LED_3x", 4, x0 + 66.0, y0 + 28.0, ["LED_R(Bahaya)", "LED_Y(Waspada)", "LED_B(Aman)", "GND"])
        add_header(board, "R_LEDS", "Resistor_220R_3x", 3, x0 + 76.0, y0 + 28.0, ["R220", "R220", "R220"])

    elif device_type == "device2":
        # =====================================================================
        # DEVICE 2: ACTUATOR & MITIGATION NODE (Dinding Ventilasi)
        # =====================================================================
        # 1. Sensor DHT22 (Suhu & Kelembapan Lingkungan Kerja Kipas)
        add_header(board, "J_DHT22", "Sensor_DHT22_Climate", 3, x0 + 8.0, y0 + 28.0, ["VCC(3V3)", "DATA", "GND"])
        # Resistor Pull-up DHT22 10K Ohm
        add_header(board, "R_PULL_DHT", "Resistor_10K_Pullup", 2, x0 + 18.0, y0 + 28.0, ["1", "2"])

        # 2. Relay 1-Channel Kipas Exhaust Cooling (Output Terminal Kipas Cooling)
        add_header(board, "J_RELAY_FAN", "Relay_1Ch_Fan_Cooling", 3, x0 + 64.0, y0 + 16.0, ["VCC(5V)", "IN_FAN", "GND"])
        add_header(board, "J_FAN_OUT", "Terminal_Fan_Cooling", 2, x0 + 76.0, y0 + 16.0, ["FAN+", "FAN-"])

        # 3. Relay Output Pompa Air Pemadam (Relay Tambahan)
        add_header(board, "J_RELAY_PUMP", "Relay_1Ch_Water_Pump", 3, x0 + 64.0, y0 + 28.0, ["VCC(5V)", "IN_PUMP", "GND"])
        add_header(board, "J_PUMP_OUT", "Terminal_Water_Pump", 2, x0 + 76.0, y0 + 28.0, ["PUMP+", "PUMP-"])

        # 4. Rangkaian Penguat Driver Sirine: Buzzer 5V + Transistor NPN BC547 + Resistor Basis 10K
        add_header(board, "Q_BC547", "Transistor_NPN_BC547", 3, x0 + 64.0, y0 + 40.0, ["C(Collector)", "B(Base)", "E(Emitter)"])
        add_header(board, "R_BASE_BUZZER", "Resistor_10K_Base", 2, x0 + 76.0, y0 + 40.0, ["R10K", "GPIO4"])
        add_header(board, "J_BUZZER_5V", "Buzzer_5V_Active", 2, x0 + 64.0, y0 + 49.0, ["+5V", "COLLECTOR"])

    pcbnew.SaveBoard(output_path, board)
    print(f"Berhasil dibuat: {output_path}")

if __name__ == "__main__":
    out_dir = "hardware/kicad_pcb"
    os.makedirs(out_dir, exist_ok=True)
    dev1_pcb = os.path.join(out_dir, "aeroguard_device1_sensor_single_layer.kicad_pcb")
    dev2_pcb = os.path.join(out_dir, "aeroguard_device2_actuator_single_layer.kicad_pcb")

    build_single_layer_board(dev1_pcb, "AeroGuard Device 1 — Sensor Node", "Single Layer | ESP32 + MQ-2 + MQ-135 + DHT22", "device1")
    build_single_layer_board(dev2_pcb, "AeroGuard Device 2 — Actuator Node", "Single Layer | ESP32 + Relay Fan + Pump + BC547", "device2")
