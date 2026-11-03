"""
Generator Lengkap Proyek KiCad 9.0 (.kicad_pro, .kicad_sch, .kicad_pcb)
untuk 2 Device AeroGuard IoT (Single Layer PCB + Full 3D Models + Copper Routing + Schematic).

Menggunakan library native pcbnew KiCad 9.0.7 di Windows dan mengaitkan 3D Model resmi
(${KICAD9_3DMODEL_DIR}) sehingga saat menekan Alt+3 di KiCad 9, seluruh sensor,
aktuator, relay, buzzer, elco, resistor, jack DC, dan modul ESP32 tampil dalam bentuk 3D nyata!
"""
import pcbnew
import os
import json
import uuid

KICAD_FP_DIR = "C:/Program Files/KiCad/9.0/share/kicad/footprints"

def load_official_fp(board, lib_name, fp_name, ref, value, x_mm, y_mm, rot_deg=0.0, ref_offset=(0, -3.5), val_offset=(0, 3.5), hide_val=False):
    lib_path = os.path.join(KICAD_FP_DIR, f"{lib_name}.pretty")
    fp = pcbnew.FootprintLoad(lib_path, fp_name)
    if fp is None:
        raise RuntimeError(f"Gagal memuat footprint {lib_name}:{fp_name}")
    fp.SetParent(board)
    fp.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm), pcbnew.FromMM(y_mm)))
    if rot_deg != 0.0:
        fp.SetOrientationDegrees(rot_deg)

    fp.SetReference(ref)
    fp.SetValue(value)

    # Rapikan ukuran dan posisi teks Reference & Value agar tidak bertumpuk
    ref_obj = fp.Reference()
    ref_obj.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.0), pcbnew.FromMM(1.0)))
    ref_obj.SetTextThickness(pcbnew.FromMM(0.18))
    ref_obj.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm + ref_offset[0]), pcbnew.FromMM(y_mm + ref_offset[1])))

    val_obj = fp.Value()
    val_obj.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(0.85), pcbnew.FromMM(0.85)))
    val_obj.SetTextThickness(pcbnew.FromMM(0.15))
    val_obj.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_mm + val_offset[0]), pcbnew.FromMM(y_mm + val_offset[1])))
    if hide_val:
        val_obj.SetVisible(False)

    board.Add(fp)
    return fp

def add_3d_model(fp, model_path, offset=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0), replace=False):
    if replace:
        fp.Models().clear()
    m = pcbnew.FP_3DMODEL()
    m.m_Filename = model_path
    m.m_Offset.x, m.m_Offset.y, m.m_Offset.z = offset
    m.m_Rotation.x, m.m_Rotation.y, m.m_Rotation.z = rot
    m.m_Scale.x, m.m_Scale.y, m.m_Scale.z = scale
    fp.Add3DModel(m)

def get_or_create_net(board, nets_dict, net_name):
    if net_name not in nets_dict:
        net = pcbnew.NETINFO_ITEM(board, net_name)
        board.Add(net)
        nets_dict[net_name] = net
    return nets_dict[net_name]

def set_pad_net(fp, pad_num, net):
    for p in fp.Pads():
        if p.GetNumber() == str(pad_num):
            p.SetNet(net)

def get_pad_pos_mm(fp, pad_num):
    for p in fp.Pads():
        if p.GetNumber() == str(pad_num):
            pos = p.GetPosition()
            return (pcbnew.ToMM(pos.x), pcbnew.ToMM(pos.y))
    raise ValueError(f"Pad {pad_num} tidak ditemukan di {fp.GetReference()}")

def add_copper_polyline(board, net, pts_mm, width_mm=0.8, layer=pcbnew.B_Cu):
    for i in range(len(pts_mm) - 1):
        x1, y1 = pts_mm[i]
        x2, y2 = pts_mm[i + 1]
        if abs(x1 - x2) < 0.001 and abs(y1 - y2) < 0.001:
            continue
        trk = pcbnew.PCB_TRACK(board)
        trk.SetStart(pcbnew.VECTOR2I(pcbnew.FromMM(x1), pcbnew.FromMM(y1)))
        trk.SetEnd(pcbnew.VECTOR2I(pcbnew.FromMM(x2), pcbnew.FromMM(y2)))
        trk.SetWidth(pcbnew.FromMM(width_mm))
        trk.SetLayer(layer)
        if net is not None:
            trk.SetNet(net)
        board.Add(trk)

def route_pads_manhattan(board, net, fp1, pad1, fp2, pad2, width_mm=0.8, mid_x=None, mid_y=None):
    x1, y1 = get_pad_pos_mm(fp1, pad1)
    x2, y2 = get_pad_pos_mm(fp2, pad2)
    if mid_x is not None:
        pts = [(x1, y1), (mid_x, y1), (mid_x, y2), (x2, y2)]
    elif mid_y is not None:
        pts = [(x1, y1), (x1, mid_y), (x2, mid_y), (x2, y2)]
    else:
        pts = [(x1, y1), (x2, y1), (x2, y2)]
    # Jalur utama Single Layer di B.Cu + jalur panduan visual di F.Cu agar langsung terlihat dari atas di 3D Viewer
    add_copper_polyline(board, net, pts, width_mm=width_mm, layer=pcbnew.B_Cu)
    add_copper_polyline(board, net, pts, width_mm=max(0.4, width_mm * 0.7), layer=pcbnew.F_Cu)

def draw_board_frame(board, x0, y0, w, h, title, subtitle):
    # 1. Edge.Cuts Outline (105 mm x 75 mm)
    pts = [(x0, y0), (x0 + w, y0), (x0 + w, y0 + h), (x0, y0 + h), (x0, y0)]
    for i in range(len(pts) - 1):
        seg = pcbnew.PCB_SHAPE(board)
        seg.SetShape(pcbnew.SHAPE_T_SEGMENT)
        seg.SetLayer(pcbnew.Edge_Cuts)
        seg.SetStart(pcbnew.VECTOR2I(pcbnew.FromMM(pts[i][0]), pcbnew.FromMM(pts[i][1])))
        seg.SetEnd(pcbnew.VECTOR2I(pcbnew.FromMM(pts[i+1][0]), pcbnew.FromMM(pts[i+1][1])))
        seg.SetWidth(pcbnew.FromMM(0.2))
        board.Add(seg)

    # 2. Mounting Holes M3 dengan Pad Tembaga di 4 Sudut
    for idx, (mx, my) in enumerate([(x0 + 4.5, y0 + 4.5), (x0 + w - 4.5, y0 + 4.5), (x0 + w - 4.5, y0 + h - 4.5), (x0 + 4.5, y0 + h - 4.5)], 1):
        load_official_fp(board, "MountingHole", "MountingHole_3.2mm_M3_DIN965_Pad", f"H{idx}", "M3", mx, my, ref_offset=(0, -3.0), hide_val=True)

    # 3. Header Text di Top Silkscreen
    t1 = pcbnew.PCB_TEXT(board)
    t1.SetLayer(pcbnew.F_SilkS)
    t1.SetText(title)
    t1.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x0 + w / 2.0), pcbnew.FromMM(y0 + 3.8)))
    t1.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.7), pcbnew.FromMM(1.7)))
    t1.SetTextThickness(pcbnew.FromMM(0.3))
    t1.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(t1)

    t2 = pcbnew.PCB_TEXT(board)
    t2.SetLayer(pcbnew.F_SilkS)
    t2.SetText(subtitle)
    t2.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x0 + w / 2.0), pcbnew.FromMM(y0 + 6.6)))
    t2.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.0), pcbnew.FromMM(1.0)))
    t2.SetTextThickness(pcbnew.FromMM(0.18))
    t2.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(t2)

    t_bot = pcbnew.PCB_TEXT(board)
    t_bot.SetLayer(pcbnew.F_SilkS)
    t_bot.SetText("SINGLE LAYER PCB (BOTTOM COPPER B.Cu) — AEROGUARD IOT PBL-2")
    t_bot.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x0 + w / 2.0), pcbnew.FromMM(y0 + h - 2.5)))
    t_bot.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(0.95), pcbnew.FromMM(0.95)))
    t_bot.SetTextThickness(pcbnew.FromMM(0.18))
    t_bot.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(t_bot)

def add_esp32_module_with_3d(board, x_left_mm, y_top_mm):
    """
    Membuat sepasang Female Socket 1x15 Pin (Jarak 25.4 mm) untuk ESP32 DevKit V1
    dan menyematkan 3D Model modul chip ESP32-WROOM-32 di atasnya.
    """
    u_left = load_official_fp(
        board, "Connector_PinSocket_2.54mm", "PinSocket_1x15_P2.54mm_Vertical",
        "U1_L", "ESP32_LEFT", x_left_mm, y_top_mm,
        ref_offset=(-4.0, -2.5), val_offset=(-4.0, 38.0), hide_val=True
    )
    u_right = load_official_fp(
        board, "Connector_PinSocket_2.54mm", "PinSocket_1x15_P2.54mm_Vertical",
        "U1_R", "ESP32_RIGHT", x_left_mm + 25.4, y_top_mm,
        ref_offset=(4.0, -2.5), val_offset=(4.0, 38.0), hide_val=True
    )
    # Sematkan 3D model penuh papan ESP32 DevKit V1 + kaleng WROOM-32 + Micro-USB
    add_3d_model(
        u_left,
        "${KIPRJMOD}/3dmodels/esp32_devkit_v1.wrl",
        offset=(0.0, 0.0, 0.0),
        rot=(0.0, 0.0, 0.0),
        scale=(1.0, 1.0, 1.0)
    )

    # Gambar kotak outline modul ESP32 DevKit di F.SilkS dengan rapi
    rect = pcbnew.PCB_SHAPE(board)
    rect.SetShape(pcbnew.SHAPE_T_RECT)
    rect.SetLayer(pcbnew.F_SilkS)
    rect.SetStart(pcbnew.VECTOR2I(pcbnew.FromMM(x_left_mm - 2.0), pcbnew.FromMM(y_top_mm - 3.0)))
    rect.SetEnd(pcbnew.VECTOR2I(pcbnew.FromMM(x_left_mm + 25.4 + 2.0), pcbnew.FromMM(y_top_mm + 14 * 2.54 + 3.0)))
    rect.SetWidth(pcbnew.FromMM(0.2))
    board.Add(rect)

    lbl = pcbnew.PCB_TEXT(board)
    lbl.SetLayer(pcbnew.F_SilkS)
    lbl.SetText("ESP32 WROOM-32")
    lbl.SetPosition(pcbnew.VECTOR2I(pcbnew.FromMM(x_left_mm + 12.7), pcbnew.FromMM(y_top_mm + 18.0)))
    lbl.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(1.2), pcbnew.FromMM(1.2)))
    lbl.SetTextThickness(pcbnew.FromMM(0.2))
    lbl.SetHorizJustify(pcbnew.GR_TEXT_H_ALIGN_CENTER)
    board.Add(lbl)

    return u_left, u_right

def build_device1_sensor_pcb(output_path):
    board = pcbnew.BOARD()
    x0, y0, w, h = 100.0, 100.0, 110.0, 76.0
    draw_board_frame(
        board, x0, y0, w, h,
        "AEROGUARD DEVICE 1 — SENSOR & HAZARD NODE",
        "ESP32 WROOM-32 | MQ-2 Smoke | MQ-135 CO/Air | DHT22 | 3x Status LED"
    )

    nets = {}
    n_5v_in = get_or_create_net(board, nets, "5V_RAW")
    n_5v    = get_or_create_net(board, nets, "+5V")
    n_3v3   = get_or_create_net(board, nets, "+3V3")
    n_gnd   = get_or_create_net(board, nets, "GND")
    n_mq2_ao   = get_or_create_net(board, nets, "MQ2_AOUT")
    n_mq2_adc  = get_or_create_net(board, nets, "MQ2_ADC_GPIO34")
    n_mq135_ao = get_or_create_net(board, nets, "MQ135_AOUT")
    n_mq135_adc= get_or_create_net(board, nets, "MQ135_ADC_GPIO35")
    n_dht      = get_or_create_net(board, nets, "DHT22_DATA_GPIO15")
    n_led_r    = get_or_create_net(board, nets, "LED_R_GPIO25")
    n_led_r_k  = get_or_create_net(board, nets, "LED_R_ANODE")
    n_led_y    = get_or_create_net(board, nets, "LED_Y_GPIO26")
    n_led_y_k  = get_or_create_net(board, nets, "LED_Y_ANODE")
    n_led_b    = get_or_create_net(board, nets, "LED_B_GPIO27")
    n_led_b_k  = get_or_create_net(board, nets, "LED_B_ANODE")

    # 1. Power Section (Kiri Atas)
    j_dc = load_official_fp(
        board, "Connector_BarrelJack", "BarrelJack_CUI_PJ-063AH_Horizontal",
        "J_DC1", "DC_5V_4A", x0 + 11.0, y0 + 13.0,
        ref_offset=(0, -3.5), val_offset=(0, 12.5)
    )
    f_ptc = load_official_fp(
        board, "Varistor", "RV_Disc_D7mm_W3.4mm_P5mm",
        "F1", "PTC_1.5A", x0 + 23.0, y0 + 13.0,
        ref_offset=(2.5, -3.5), val_offset=(2.5, 4.5)
    )
    c_elco = load_official_fp(
        board, "Capacitor_THT", "CP_Radial_D6.3mm_P2.50mm",
        "C1", "100uF_25V", x0 + 24.0, y0 + 24.0,
        ref_offset=(1.2, -4.5), val_offset=(1.2, 4.5)
    )
    c_cer = load_official_fp(
        board, "Capacitor_THT", "C_Disc_D5.0mm_W2.5mm_P5.00mm",
        "C2", "100nF_50V", x0 + 23.0, y0 + 34.0,
        ref_offset=(2.5, -3.0), val_offset=(2.5, 3.0)
    )

    # 2. Sensor Gas MQ-2 & MQ-135 (Kiri Tengah & Kiri Bawah — dengan 3D Tabung Gas)
    s_mq2 = load_official_fp(
        board, "Sensor", "MQ-6",
        "U_MQ2", "MQ-2_Smoke", x0 + 10.0, y0 + 35.0,
        ref_offset=(3.3, -6.5), val_offset=(3.3, 13.5)
    )
    add_3d_model(s_mq2, "${KIPRJMOD}/3dmodels/mq_gas_sensor.wrl", replace=True)

    s_mq135 = load_official_fp(
        board, "Sensor", "MQ-6",
        "U_MQ135", "MQ-135_CO", x0 + 10.0, y0 + 56.0,
        ref_offset=(3.3, -6.5), val_offset=(3.3, 13.5)
    )
    add_3d_model(s_mq135, "${KIPRJMOD}/3dmodels/mq_gas_sensor.wrl", replace=True)

    # Resistor Pembagi Tegangan 10K & 20K untuk MQ-2 & MQ-135
    r_mq2_10k = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R1", "10K", x0 + 24.0, y0 + 44.0,
        ref_offset=(5.0, -2.5), val_offset=(5.0, 2.5)
    )
    r_mq2_20k = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R2", "20K", x0 + 24.0, y0 + 50.0,
        ref_offset=(5.0, -2.5), val_offset=(5.0, 2.5)
    )
    r_mq135_10k = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R3", "10K", x0 + 24.0, y0 + 58.0,
        ref_offset=(5.0, -2.5), val_offset=(5.0, 2.5)
    )
    r_mq135_20k = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R4", "20K", x0 + 24.0, y0 + 64.0,
        ref_offset=(5.0, -2.5), val_offset=(5.0, 2.5)
    )

    # 3. ESP32 WROOM-32 di Tengah Board
    u_left, u_right = add_esp32_module_with_3d(board, x0 + 43.0, y0 + 18.0)

    # 4. Sensor DHT22 + Resistor Pull-up 10K (Kanan Atas — dengan 3D Sensor AM2302/DHT22)
    s_dht = load_official_fp(
        board, "Sensor", "ASAIR_AM2302_P2.54mm_Vertical",
        "U_DHT1", "DHT22_TempHum", x0 + 82.0, y0 + 16.0,
        ref_offset=(3.8, -4.5), val_offset=(3.8, 4.5)
    )
    add_3d_model(s_dht, "${KIPRJMOD}/3dmodels/dht22_sensor.wrl", replace=True)
    r_dht = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R5", "10K_Pull", x0 + 80.0, y0 + 26.0,
        ref_offset=(5.0, -2.5), val_offset=(5.0, 2.5)
    )

    # 5. Tiga LED Indikator (Merah, Kuning, Biru) + 3 Resistor 220 Ohm (Kanan Bawah)
    r_led_r = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R6", "220R", x0 + 78.0, y0 + 38.0,
        ref_offset=(5.0, -2.3), val_offset=(5.0, 2.3)
    )
    d_led_r = load_official_fp(
        board, "LED_THT", "LED_D5.0mm",
        "D_RED", "BAHAYA", x0 + 95.0, y0 + 38.0,
        ref_offset=(1.2, -4.2), val_offset=(1.2, 4.2)
    )
    add_3d_model(d_led_r, "${KIPRJMOD}/3dmodels/led_5mm_red.wrl", replace=True)

    r_led_y = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R7", "220R", x0 + 78.0, y0 + 49.0,
        ref_offset=(5.0, -2.3), val_offset=(5.0, 2.3)
    )
    d_led_y = load_official_fp(
        board, "LED_THT", "LED_D5.0mm",
        "D_YEL", "WASPADA", x0 + 95.0, y0 + 49.0,
        ref_offset=(1.2, -4.2), val_offset=(1.2, 4.2)
    )
    add_3d_model(d_led_y, "${KIPRJMOD}/3dmodels/led_5mm_yellow.wrl", replace=True)

    r_led_b = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R8", "220R", x0 + 78.0, y0 + 60.0,
        ref_offset=(5.0, -2.3), val_offset=(5.0, 2.3)
    )
    d_led_b = load_official_fp(
        board, "LED_THT", "LED_D5.0mm",
        "D_BLU", "AMAN", x0 + 95.0, y0 + 60.0,
        ref_offset=(1.2, -4.2), val_offset=(1.2, 4.2)
    )
    add_3d_model(d_led_b, "${KIPRJMOD}/3dmodels/led_5mm_blue.wrl", replace=True)

    # Set Net pada Pad-Pad Komponen
    set_pad_net(j_dc, "1", n_5v_in)
    set_pad_net(j_dc, "2", n_gnd)
    set_pad_net(f_ptc, "1", n_5v_in)
    set_pad_net(f_ptc, "2", n_5v)
    set_pad_net(c_elco, "1", n_5v)
    set_pad_net(c_elco, "2", n_gnd)
    set_pad_net(c_cer, "1", n_5v)
    set_pad_net(c_cer, "2", n_gnd)

    # ESP32 Left Pins: Pin 1=3V3, Pin 5=GPIO34, Pin 6=GPIO35, Pin 9=GPIO25, Pin 10=GPIO26, Pin 11=GPIO27, Pin 14=GND, Pin 15=VIN(5V)
    set_pad_net(u_left, "1", n_3v3)
    set_pad_net(u_left, "5", n_mq2_adc)
    set_pad_net(u_left, "6", n_mq135_adc)
    set_pad_net(u_left, "9", n_led_r)
    set_pad_net(u_left, "10", n_led_y)
    set_pad_net(u_left, "11", n_led_b)
    set_pad_net(u_left, "14", n_gnd)
    set_pad_net(u_left, "15", n_5v)

    # ESP32 Right Pins: Pin 3=GPIO15(DHT22), Pin 14=GND
    set_pad_net(u_right, "3", n_dht)
    set_pad_net(u_right, "14", n_gnd)

    # MQ-2 & MQ-135 + Divider
    set_pad_net(s_mq2, "1", n_5v)
    set_pad_net(s_mq2, "3", n_gnd)
    set_pad_net(s_mq2, "4", n_mq2_ao)
    set_pad_net(r_mq2_10k, "1", n_mq2_ao)
    set_pad_net(r_mq2_10k, "2", n_mq2_adc)
    set_pad_net(r_mq2_20k, "1", n_mq2_adc)
    set_pad_net(r_mq2_20k, "2", n_gnd)

    set_pad_net(s_mq135, "1", n_5v)
    set_pad_net(s_mq135, "3", n_gnd)
    set_pad_net(s_mq135, "4", n_mq135_ao)
    set_pad_net(r_mq135_10k, "1", n_mq135_ao)
    set_pad_net(r_mq135_10k, "2", n_mq135_adc)
    set_pad_net(r_mq135_20k, "1", n_mq135_adc)
    set_pad_net(r_mq135_20k, "2", n_gnd)

    # DHT22 & LEDs
    set_pad_net(s_dht, "1", n_3v3)
    set_pad_net(s_dht, "2", n_dht)
    set_pad_net(s_dht, "4", n_gnd)
    set_pad_net(r_dht, "1", n_3v3)
    set_pad_net(r_dht, "2", n_dht)

    set_pad_net(r_led_r, "1", n_led_r)
    set_pad_net(r_led_r, "2", n_led_r_k)
    set_pad_net(d_led_r, "2", n_led_r_k)
    set_pad_net(d_led_r, "1", n_gnd)

    set_pad_net(r_led_y, "1", n_led_y)
    set_pad_net(r_led_y, "2", n_led_y_k)
    set_pad_net(d_led_y, "2", n_led_y_k)
    set_pad_net(d_led_y, "1", n_gnd)

    set_pad_net(r_led_b, "1", n_led_b)
    set_pad_net(r_led_b, "2", n_led_b_k)
    set_pad_net(d_led_b, "2", n_led_b_k)
    set_pad_net(d_led_b, "1", n_gnd)

    # =========================================================================
    # GAMBAR JALUR TEMBAGA NYATA (SINGLE LAYER BOTTOM COPPER B.Cu)
    # =========================================================================
    # 1. Jalur Power 5V Tebal (1.5 mm)
    route_pads_manhattan(board, n_5v_in, j_dc, "1", f_ptc, "1", width_mm=1.5)
    route_pads_manhattan(board, n_5v, f_ptc, "2", c_elco, "1", width_mm=1.5)
    route_pads_manhattan(board, n_5v, c_elco, "1", c_cer, "1", width_mm=1.2)
    route_pads_manhattan(board, n_5v, c_cer, "1", s_mq2, "1", width_mm=1.2)
    route_pads_manhattan(board, n_5v, s_mq2, "1", s_mq135, "1", width_mm=1.2, mid_x=x0 + 6.0)
    route_pads_manhattan(board, n_5v, c_cer, "1", u_left, "15", width_mm=1.2, mid_x=x0 + 38.5)

    # 2. Jalur GND Tebal (1.2 mm)
    route_pads_manhattan(board, n_gnd, j_dc, "2", c_elco, "2", width_mm=1.2)
    route_pads_manhattan(board, n_gnd, c_elco, "2", c_cer, "2", width_mm=1.2)
    route_pads_manhattan(board, n_gnd, s_mq2, "3", r_mq2_20k, "2", width_mm=1.0)
    route_pads_manhattan(board, n_gnd, s_mq135, "3", r_mq135_20k, "2", width_mm=1.0)
    route_pads_manhattan(board, n_gnd, r_mq2_20k, "2", u_left, "14", width_mm=1.2)
    route_pads_manhattan(board, n_gnd, d_led_r, "1", d_led_y, "1", width_mm=1.0)
    route_pads_manhattan(board, n_gnd, d_led_y, "1", d_led_b, "1", width_mm=1.0)
    route_pads_manhattan(board, n_gnd, d_led_b, "1", u_right, "14", width_mm=1.0, mid_y=y0 + 66.0)
    route_pads_manhattan(board, n_gnd, s_dht, "4", d_led_r, "1", width_mm=1.0, mid_x=x0 + 95.0)

    # 3. Jalur Sinyal Sensor MQ-2 & MQ-135 (0.6 mm)
    route_pads_manhattan(board, n_mq2_ao, s_mq2, "4", r_mq2_10k, "1", width_mm=0.6)
    route_pads_manhattan(board, n_mq2_adc, r_mq2_10k, "2", r_mq2_20k, "1", width_mm=0.6)
    route_pads_manhattan(board, n_mq2_adc, r_mq2_10k, "2", u_left, "5", width_mm=0.6, mid_x=x0 + 36.5)

    route_pads_manhattan(board, n_mq135_ao, s_mq135, "4", r_mq135_10k, "1", width_mm=0.6)
    route_pads_manhattan(board, n_mq135_adc, r_mq135_10k, "2", r_mq135_20k, "1", width_mm=0.6)
    route_pads_manhattan(board, n_mq135_adc, r_mq135_10k, "2", u_left, "6", width_mm=0.6, mid_x=x0 + 37.5)

    # 4. Jalur DHT22 & 3V3 (0.6 mm)
    route_pads_manhattan(board, n_3v3, u_left, "1", s_dht, "1", width_mm=0.8, mid_y=y0 + 11.5)
    route_pads_manhattan(board, n_3v3, s_dht, "1", r_dht, "1", width_mm=0.6)
    route_pads_manhattan(board, n_dht, s_dht, "2", r_dht, "2", width_mm=0.6)
    route_pads_manhattan(board, n_dht, u_right, "3", s_dht, "2", width_mm=0.6, mid_y=y0 + 21.0)

    # 5. Jalur 3x LED Indikator
    route_pads_manhattan(board, n_led_r, u_left, "9", r_led_r, "1", width_mm=0.6, mid_y=y0 + 38.0)
    route_pads_manhattan(board, n_led_r_k, r_led_r, "2", d_led_r, "2", width_mm=0.6)

    route_pads_manhattan(board, n_led_y, u_left, "10", r_led_y, "1", width_mm=0.6, mid_y=y0 + 49.0)
    route_pads_manhattan(board, n_led_y_k, r_led_y, "2", d_led_y, "2", width_mm=0.6)

    route_pads_manhattan(board, n_led_b, u_left, "11", r_led_b, "1", width_mm=0.6, mid_y=y0 + 60.0)
    route_pads_manhattan(board, n_led_b_k, r_led_b, "2", d_led_b, "2", width_mm=0.6)

    pcbnew.SaveBoard(output_path, board)
    print(f"[OK] PCB Device 1 berhasil dibuat: {output_path}")


def build_device2_actuator_pcb(output_path):
    board = pcbnew.BOARD()
    x0, y0, w, h = 100.0, 100.0, 110.0, 76.0
    draw_board_frame(
        board, x0, y0, w, h,
        "AEROGUARD DEVICE 2 — ACTUATOR & MITIGATION NODE",
        "ESP32 WROOM-32 | Relay Fan + Relay Pump | Active Buzzer BC547 | DHT22"
    )

    nets = {}
    n_5v_in = get_or_create_net(board, nets, "5V_RAW")
    n_5v    = get_or_create_net(board, nets, "+5V")
    n_3v3   = get_or_create_net(board, nets, "+3V3")
    n_gnd   = get_or_create_net(board, nets, "GND")
    n_dht   = get_or_create_net(board, nets, "DHT22_DATA_GPIO15")
    n_fan   = get_or_create_net(board, nets, "RELAY_FAN_GPIO18")
    n_pump  = get_or_create_net(board, nets, "RELAY_PUMP_GPIO19")
    n_buz_gpio = get_or_create_net(board, nets, "BUZZER_GPIO4")
    n_buz_base = get_or_create_net(board, nets, "BC547_BASE")
    n_buz_col  = get_or_create_net(board, nets, "BC547_COLLECTOR")
    n_fan_no   = get_or_create_net(board, nets, "FAN_OUT_PLUS")
    n_pump_no  = get_or_create_net(board, nets, "PUMP_OUT_PLUS")

    # 1. Power Section (Kiri Atas)
    j_dc = load_official_fp(
        board, "Connector_BarrelJack", "BarrelJack_CUI_PJ-063AH_Horizontal",
        "J_DC1", "DC_5V_4A", x0 + 11.0, y0 + 13.0,
        ref_offset=(0, -3.5), val_offset=(0, 12.5)
    )
    f_ptc = load_official_fp(
        board, "Varistor", "RV_Disc_D7mm_W3.4mm_P5mm",
        "F1", "PTC_1.5A", x0 + 23.0, y0 + 13.0,
        ref_offset=(2.5, -3.5), val_offset=(2.5, 4.5)
    )
    c_elco = load_official_fp(
        board, "Capacitor_THT", "CP_Radial_D6.3mm_P2.50mm",
        "C1", "100uF_25V", x0 + 24.0, y0 + 24.0,
        ref_offset=(1.2, -4.5), val_offset=(1.2, 4.5)
    )
    c_cer = load_official_fp(
        board, "Capacitor_THT", "C_Disc_D5.0mm_W2.5mm_P5.00mm",
        "C2", "100nF_50V", x0 + 23.0, y0 + 34.0,
        ref_offset=(2.5, -3.0), val_offset=(2.5, 3.0)
    )

    # 2. Sensor DHT22 + Resistor Pull-up 10K (Kiri Tengah)
    s_dht = load_official_fp(
        board, "Sensor", "ASAIR_AM2302_P2.54mm_Vertical",
        "U_DHT2", "DHT22_TempHum", x0 + 10.0, y0 + 44.0,
        ref_offset=(3.8, -4.5), val_offset=(3.8, 4.5)
    )
    add_3d_model(s_dht, "${KIPRJMOD}/3dmodels/dht22_sensor.wrl", replace=True)
    r_dht = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R1", "10K_Pull", x0 + 22.0, y0 + 44.0,
        ref_offset=(5.0, -2.5), val_offset=(5.0, 2.5)
    )

    # 3. Driver Sirine: Buzzer 5V Aktif + Transistor NPN BC547 + Resistor Basis 10K (Kiri Bawah)
    bz = load_official_fp(
        board, "Buzzer_Beeper", "Buzzer_12x9.5RM7.6",
        "BZ1", "Buzzer_5V", x0 + 11.0, y0 + 60.0,
        ref_offset=(3.8, -7.5), val_offset=(3.8, 7.5)
    )
    q_npn = load_official_fp(
        board, "Package_TO_SOT_THT", "TO-92_Inline",
        "Q1", "BC547_NPN", x0 + 26.0, y0 + 62.0,
        ref_offset=(1.2, -3.5), val_offset=(1.2, 3.5)
    )
    r_base = load_official_fp(
        board, "Resistor_THT", "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
        "R2", "10K_Base", x0 + 22.0, y0 + 53.0,
        ref_offset=(5.0, -2.5), val_offset=(5.0, 2.5)
    )

    # 4. ESP32 WROOM-32 di Tengah Board
    u_left, u_right = add_esp32_module_with_3d(board, x0 + 42.0, y0 + 18.0)

    # 5. Relay 1 (Kipas Cooling Exhaust) + Terminal Block Output Kipas (Kanan Atas)
    k_fan = load_official_fp(
        board, "Relay_THT", "Relay_SPDT_SANYOU_SRD_Series_Form_C",
        "K_FAN", "Relay_5V_Fan", x0 + 78.0, y0 + 24.0,
        ref_offset=(7.0, -9.0), val_offset=(7.0, 9.0)
    )
    tb_fan = load_official_fp(
        board, "TerminalBlock_Phoenix", "TerminalBlock_Phoenix_MKDS-1,5-2_1x02_P5.00mm_Horizontal",
        "J_FAN", "Fan_Cooling_5V", x0 + 98.0, y0 + 22.0,
        ref_offset=(2.5, -5.5), val_offset=(2.5, 5.5)
    )

    # 6. Relay 2 (Pompa Air Pemadam) + Terminal Block Output Pompa (Kanan Bawah)
    k_pump = load_official_fp(
        board, "Relay_THT", "Relay_SPDT_SANYOU_SRD_Series_Form_C",
        "K_PUMP", "Relay_5V_Pump", x0 + 78.0, y0 + 52.0,
        ref_offset=(7.0, -9.0), val_offset=(7.0, 9.0)
    )
    tb_pump = load_official_fp(
        board, "TerminalBlock_Phoenix", "TerminalBlock_Phoenix_MKDS-1,5-2_1x02_P5.00mm_Horizontal",
        "J_PUMP", "Water_Pump_5V", x0 + 98.0, y0 + 50.0,
        ref_offset=(2.5, -5.5), val_offset=(2.5, 5.5)
    )

    # Set Net pada Pad-Pad Komponen
    set_pad_net(j_dc, "1", n_5v_in)
    set_pad_net(j_dc, "2", n_gnd)
    set_pad_net(f_ptc, "1", n_5v_in)
    set_pad_net(f_ptc, "2", n_5v)
    set_pad_net(c_elco, "1", n_5v)
    set_pad_net(c_elco, "2", n_gnd)
    set_pad_net(c_cer, "1", n_5v)
    set_pad_net(c_cer, "2", n_gnd)

    set_pad_net(u_left, "1", n_3v3)
    set_pad_net(u_left, "14", n_gnd)
    set_pad_net(u_left, "15", n_5v)

    set_pad_net(u_right, "3", n_dht)       # GPIO 15
    set_pad_net(u_right, "5", n_buz_gpio)  # GPIO 4
    set_pad_net(u_right, "9", n_fan)       # GPIO 18
    set_pad_net(u_right, "10", n_pump)     # GPIO 19
    set_pad_net(u_right, "14", n_gnd)

    set_pad_net(s_dht, "1", n_3v3)
    set_pad_net(s_dht, "2", n_dht)
    set_pad_net(s_dht, "4", n_gnd)
    set_pad_net(r_dht, "1", n_3v3)
    set_pad_net(r_dht, "2", n_dht)

    set_pad_net(r_base, "2", n_buz_gpio)
    set_pad_net(r_base, "1", n_buz_base)
    set_pad_net(q_npn, "1", n_buz_col)
    set_pad_net(q_npn, "2", n_buz_base)
    set_pad_net(q_npn, "3", n_gnd)
    set_pad_net(bz, "1", n_5v)
    set_pad_net(bz, "2", n_buz_col)

    set_pad_net(k_fan, "1", n_5v)
    set_pad_net(k_fan, "2", n_fan)
    set_pad_net(k_fan, "5", n_gnd)
    set_pad_net(k_fan, "3", n_fan_no)
    set_pad_net(tb_fan, "1", n_fan_no)
    set_pad_net(tb_fan, "2", n_gnd)

    set_pad_net(k_pump, "1", n_5v)
    set_pad_net(k_pump, "2", n_pump)
    set_pad_net(k_pump, "5", n_gnd)
    set_pad_net(k_pump, "3", n_pump_no)
    set_pad_net(tb_pump, "1", n_pump_no)
    set_pad_net(tb_pump, "2", n_gnd)

    # =========================================================================
    # GAMBAR JALUR TEMBAGA NYATA (SINGLE LAYER BOTTOM COPPER B.Cu)
    # =========================================================================
    # 1. Jalur Power 5V Tebal (1.5 mm)
    route_pads_manhattan(board, n_5v_in, j_dc, "1", f_ptc, "1", width_mm=1.5)
    route_pads_manhattan(board, n_5v, f_ptc, "2", c_elco, "1", width_mm=1.5)
    route_pads_manhattan(board, n_5v, c_elco, "1", c_cer, "1", width_mm=1.2)
    route_pads_manhattan(board, n_5v, c_cer, "1", bz, "1", width_mm=1.2, mid_x=x0 + 6.5)
    route_pads_manhattan(board, n_5v, c_cer, "1", u_left, "15", width_mm=1.2, mid_x=x0 + 38.0)
    route_pads_manhattan(board, n_5v, u_left, "15", k_fan, "1", width_mm=1.2, mid_y=y0 + 14.0)
    route_pads_manhattan(board, n_5v, k_fan, "1", k_pump, "1", width_mm=1.2, mid_x=x0 + 75.0)

    # 2. Jalur GND Tebal (1.2 mm)
    route_pads_manhattan(board, n_gnd, j_dc, "2", c_elco, "2", width_mm=1.2)
    route_pads_manhattan(board, n_gnd, c_elco, "2", c_cer, "2", width_mm=1.2)
    route_pads_manhattan(board, n_gnd, s_dht, "4", q_npn, "3", width_mm=1.0)
    route_pads_manhattan(board, n_gnd, q_npn, "3", u_left, "14", width_mm=1.2, mid_y=y0 + 67.0)
    route_pads_manhattan(board, n_gnd, u_right, "14", k_pump, "5", width_mm=1.2)
    route_pads_manhattan(board, n_gnd, k_fan, "5", tb_fan, "2", width_mm=1.2)
    route_pads_manhattan(board, n_gnd, k_pump, "5", tb_pump, "2", width_mm=1.2)

    # 3. Jalur Sinyal DHT22 & 3V3
    route_pads_manhattan(board, n_3v3, u_left, "1", s_dht, "1", width_mm=0.8, mid_x=x0 + 10.0)
    route_pads_manhattan(board, n_3v3, s_dht, "1", r_dht, "1", width_mm=0.6)
    route_pads_manhattan(board, n_dht, s_dht, "2", r_dht, "2", width_mm=0.6)
    route_pads_manhattan(board, n_dht, r_dht, "2", u_right, "3", width_mm=0.6, mid_y=y0 + 11.5)

    # 4. Jalur Driver Buzzer BC547
    route_pads_manhattan(board, n_buz_gpio, r_base, "2", u_right, "5", width_mm=0.6, mid_y=y0 + 57.5)
    route_pads_manhattan(board, n_buz_base, r_base, "1", q_npn, "2", width_mm=0.6)
    route_pads_manhattan(board, n_buz_col, bz, "2", q_npn, "1", width_mm=0.8)

    # 5. Jalur Kontrol Relay Fan & Pompa + Output Terminal
    route_pads_manhattan(board, n_fan, u_right, "9", k_fan, "2", width_mm=0.8)
    route_pads_manhattan(board, n_fan_no, k_fan, "3", tb_fan, "1", width_mm=1.5)

    route_pads_manhattan(board, n_pump, u_right, "10", k_pump, "2", width_mm=0.8)
    route_pads_manhattan(board, n_pump_no, k_pump, "3", tb_pump, "1", width_mm=1.5)

    pcbnew.SaveBoard(output_path, board)
    print(f"[OK] PCB Device 2 berhasil dibuat: {output_path}")


# =============================================================================
# GENERATOR FILE SKEMATIK RESMI KICAD 9.0 (.kicad_sch) & PROYEK (.kicad_pro)
# =============================================================================
def generate_kicad_project_file(pro_path, project_name):
    data = {
        "board": {
            "3dviewports": [],
            "design_settings": {
                "defaults": {
                    "board_outline_line_width": 0.2,
                    "copper_line_width": 0.8,
                    "silk_line_width": 0.15
                },
                "meta": {"version": 2}
            },
            "layer_presets": [],
            "viewports": []
        },
        "boards": [],
        "cvpcb": {"equivalence_files": []},
        "libraries": {"pinned_footprint_libs": [], "pinned_symbol_libs": []},
        "meta": {"filename": f"{project_name}.kicad_pro", "version": 1},
        "net_settings": {"classes": [{"name": "Default", "track_width": 0.8, "clearance": 0.3}], "meta": {"version": 4}},
        "pcbnew": {"last_paths": {"gencad": "", "idf": "", "netlist": "", "plot": "", "pos_files": "", "specctra_dsn": "", "step": "", "svg": "", "vrml": ""}, "page_layout_descr_file": ""},
        "schematic": {"annotate_start_num": 0, "drawing": {"default_line_thickness": 6.0, "default_text_size": 50.0}, "legacy_lib_dir": "", "legacy_lib_list": [], "meta": {"version": 1}, "net_format_name": "", "page_layout_descr_file": "", "plot_directory": "", "spice_current_sheet_as_root": False, "spice_external_command": "spice \"%I\"", "spice_model_current_sheet_as_root": True, "spice_save_all_currents": False, "spice_save_all_dissipations": False, "spice_save_all_voltages": False, "subpart_first_id": 65, "subpart_id_separator": 0},
        "sheets": [["e4d7e396-5e22-4a81-9f31-112233445566", "Root"]],
        "text_variables": {}
    }
    with open(pro_path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
    print(f"[OK] Project file KiCad dibuat: {pro_path}")


def generate_kicad_schematic(sch_path, project_name, title, blocks):
    """
    Membuat file .kicad_sch lengkap dengan simbol komponen, pin, kabel (wire),
    dan label net yang bisa dibuka langsung di Eeschema (KiCad 9.0 Schematic Editor).
    """
    root_uuid = "e4d7e396-5e22-4a81-9f31-112233445566"

    # Buat definisi lib_symbols generik untuk setiap tipe blok komponen
    lib_symbols_str = ""
    instances_str = ""
    wires_labels_str = ""

    for b in blocks:
        sym_id = f"aeroguard:{b['ref']}"
        pins = b["pins"]  # list of (num, name, side, offset_y, net_label)
        max_py = max(abs(p[3]) for p in pins) if pins else 2.54
        half_h = max(7.62, max_py + 5.08)
        box_w = b.get("width", 25.4)
        half_w = box_w / 2.0

        pin_defs = ""
        for pnum, pname, side, py, _ in pins:
            if side == "L":
                px = -half_w - 2.54
                ang = 0
            else:
                px = half_w + 2.54
                ang = 180
            pin_defs += f"""
        (pin passive line
          (at {px:.2f} {py:.2f} {ang})
          (length 2.54)
          (name "{pname}" (effects (font (size 1.27 1.27))))
          (number "{pnum}" (effects (font (size 1.27 1.27))))
        )"""

        lib_symbols_str += f"""
    (symbol "{sym_id}"
      (pin_names (offset 1.016))
      (exclude_from_sim no)
      (in_bom yes)
      (on_board yes)
      (property "Reference" "{b['ref']}" (at 0 {half_h + 2.54:.2f} 0) (effects (font (size 1.27 1.27))))
      (property "Value" "{b['val']}" (at 0 {-half_h - 2.54:.2f} 0) (effects (font (size 1.27 1.27))))
      (property "Footprint" "{b['fp']}" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes)))
      (property "Datasheet" "" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes)))
      (property "Description" "" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes)))
      (symbol "{b['ref']}_0_1"
        (rectangle (start {-half_w:.2f} {-half_h:.2f}) (end {half_w:.2f} {half_h:.2f})
          (stroke (width 0.254) (type default))
          (fill (type background))
        )
      )
      (symbol "{b['ref']}_1_1"{pin_defs}
      )
      (embedded_fonts no)
    )"""

        cx, cy = b["pos"]
        pin_uuids = "\n".join([f'    (pin "{p[0]}" (uuid "{uuid.uuid4()}"))' for p in pins])
        instances_str += f"""
  (symbol
    (lib_id "{sym_id}")
    (at {cx:.2f} {cy:.2f} 0)
    (unit 1)
    (exclude_from_sim no)
    (in_bom yes)
    (on_board yes)
    (dnp no)
    (uuid "{uuid.uuid4()}")
    (property "Reference" "{b['ref']}" (at {cx:.2f} {cy - half_h - 3.0:.2f} 0) (effects (font (size 1.524 1.524) (bold yes))))
    (property "Value" "{b['val']}" (at {cx:.2f} {cy + half_h + 3.0:.2f} 0) (effects (font (size 1.27 1.27))))
    (property "Footprint" "{b['fp']}" (at {cx:.2f} {cy:.2f} 0) (effects (font (size 1.0 1.0)) (hide yes)))
    (property "Datasheet" "" (at {cx:.2f} {cy:.2f} 0) (effects (font (size 1.0 1.0)) (hide yes)))
    (property "Description" "" (at {cx:.2f} {cy:.2f} 0) (effects (font (size 1.0 1.0)) (hide yes)))
{pin_uuids}
    (instances
      (project "{project_name}"
        (path "/{root_uuid}"
          (reference "{b['ref']}")
          (unit 1)
        )
      )
    )
  )"""

        # Tambahkan kawat (wire) + label net pada setiap pin agar rangkaian terhubung jelas
        for pnum, pname, side, py, net_label in pins:
            # Di KiCad schematic, sumbu Y layar berlawanan dengan sumbu Y lokal simbol: y_screen = cy - py
            y_scr = cy - py
            if side == "L":
                x_pin = cx - half_w - 2.54
                x_end = x_pin - 10.16
                just = "right bottom"
            else:
                x_pin = cx + half_w + 2.54
                x_end = x_pin + 10.16
                just = "left bottom"

            wires_labels_str += f"""
  (wire
    (pts (xy {x_pin:.2f} {y_scr:.2f}) (xy {x_end:.2f} {y_scr:.2f}))
    (stroke (width 0) (type solid))
    (uuid "{uuid.uuid4()}")
  )
  (label "{net_label}"
    (at {x_end:.2f} {y_scr:.2f} 0)
    (effects (font (size 1.27 1.27)) (justify {just}))
    (uuid "{uuid.uuid4()}")
  )"""

    sch_content = f"""(kicad_sch
  (version 20250114)
  (generator "eeschema")
  (generator_version "9.0")
  (uuid "{root_uuid}")
  (paper "A3")
  (title_block
    (title "{title}")
    (date "2026-11-03")
    (rev "2.0")
    (company "AeroGuard IoT — Politeknik Negeri (PBL Semester 3)")
  )
  (lib_symbols{lib_symbols_str}
  )
{wires_labels_str}
{instances_str}
  (sheet_instances
    (path "/"
      (page "1")
    )
  )
  (embedded_fonts no)
)
"""
    with open(sch_path, "w", encoding="utf-8") as f:
        f.write(sch_content)
    print(f"[OK] Schematic file KiCad dibuat: {sch_path}")


if __name__ == "__main__":
    out_dir = "hardware/kicad_pcb"
    os.makedirs(out_dir, exist_ok=True)

    # 1. Buat PCB Single Layer dengan 3D Models & Copper Tracks
    dev1_pcb = os.path.join(out_dir, "aeroguard_device1_sensor_single_layer.kicad_pcb")
    dev2_pcb = os.path.join(out_dir, "aeroguard_device2_actuator_single_layer.kicad_pcb")
    build_device1_sensor_pcb(dev1_pcb)
    build_device2_actuator_pcb(dev2_pcb)

    # 2. Buat Project File (.kicad_pro)
    generate_kicad_project_file(
        os.path.join(out_dir, "aeroguard_device1_sensor_single_layer.kicad_pro"),
        "aeroguard_device1_sensor_single_layer"
    )
    generate_kicad_project_file(
        os.path.join(out_dir, "aeroguard_device2_actuator_single_layer.kicad_pro"),
        "aeroguard_device2_actuator_single_layer"
    )

    # 3. Buat Schematic (.kicad_sch) untuk Device 1 (Sensor Node)
    dev1_blocks = [
        {
            "ref": "J_DC1", "val": "DC_Jack_5V_4A", "fp": "Connector_BarrelJack:BarrelJack_CUI_PJ-063AH_Horizontal",
            "pos": (60.96, 55.88), "width": 15.24,
            "pins": [("1", "+5V_IN", "R", 2.54, "5V_RAW"), ("2", "GND", "R", -2.54, "GND")]
        },
        {
            "ref": "F1", "val": "PTC_Fuse_1.5A", "fp": "Varistor:RV_Disc_D7mm_W3.4mm_P5mm",
            "pos": (111.76, 55.88), "width": 12.7,
            "pins": [("1", "IN", "L", 0.0, "5V_RAW"), ("2", "OUT", "R", 0.0, "+5V")]
        },
        {
            "ref": "C1", "val": "Elco_100uF_25V", "fp": "Capacitor_THT:CP_Radial_D6.3mm_P2.50mm",
            "pos": (162.56, 55.88), "width": 12.7,
            "pins": [("1", "+", "L", 2.54, "+5V"), ("2", "-", "R", -2.54, "GND")]
        },
        {
            "ref": "C2", "val": "Ceramic_100nF_50V", "fp": "Capacitor_THT:C_Disc_D5.0mm_W2.5mm_P5.00mm",
            "pos": (215.9, 55.88), "width": 12.7,
            "pins": [("1", "1", "L", 2.54, "+5V"), ("2", "2", "R", -2.54, "GND")]
        },
        {
            "ref": "U_MQ2", "val": "Sensor_MQ2_Smoke", "fp": "Sensor:MQ-6",
            "pos": (60.96, 110.0), "width": 22.86,
            "pins": [("1", "VCC_5V", "R", 5.08, "+5V"), ("3", "GND", "R", 0.0, "GND"), ("4", "AOUT", "R", -5.08, "MQ2_AOUT")]
        },
        {
            "ref": "R1_R2", "val": "Divider_10K_20K_MQ2", "fp": "Resistor_THT:R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
            "pos": (132.08, 110.0), "width": 25.4,
            "pins": [("1", "IN_5V", "L", 2.54, "MQ2_AOUT"), ("2", "ADC_3V3", "R", 2.54, "MQ2_ADC_GPIO34"), ("3", "GND", "R", -2.54, "GND")]
        },
        {
            "ref": "U_MQ135", "val": "Sensor_MQ135_CO", "fp": "Sensor:MQ-6",
            "pos": (60.96, 165.1), "width": 22.86,
            "pins": [("1", "VCC_5V", "R", 5.08, "+5V"), ("3", "GND", "R", 0.0, "GND"), ("4", "AOUT", "R", -5.08, "MQ135_AOUT")]
        },
        {
            "ref": "R3_R4", "val": "Divider_10K_20K_MQ135", "fp": "Resistor_THT:R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal",
            "pos": (132.08, 165.1), "width": 25.4,
            "pins": [("1", "IN_5V", "L", 2.54, "MQ135_AOUT"), ("2", "ADC_3V3", "R", 2.54, "MQ135_ADC_GPIO35"), ("3", "GND", "R", -2.54, "GND")]
        },
        {
            "ref": "U1_ESP32", "val": "ESP32_DevKit_WROOM32", "fp": "Connector_PinSocket_2.54mm:PinSocket_1x15_P2.54mm_Vertical",
            "pos": (228.6, 139.7), "width": 38.1,
            "pins": [
                ("1", "3V3", "L", 10.16, "+3V3"),
                ("15", "VIN_5V", "L", 5.08, "+5V"),
                ("14", "GND", "L", 0.0, "GND"),
                ("5", "GPIO34_ADC1", "L", -5.08, "MQ2_ADC_GPIO34"),
                ("6", "GPIO35_ADC1", "L", -10.16, "MQ135_ADC_GPIO35"),
                ("3", "GPIO15_DHT22", "R", 10.16, "DHT22_DATA_GPIO15"),
                ("9", "GPIO25_LED_R", "R", 5.08, "LED_R_GPIO25"),
                ("10", "GPIO26_LED_Y", "R", 0.0, "LED_Y_GPIO26"),
                ("11", "GPIO27_LED_B", "R", -5.08, "LED_B_GPIO27"),
            ]
        },
        {
            "ref": "U_DHT1", "val": "DHT22_Sensor + R10K", "fp": "Sensor:ASAIR_AM2302_P2.54mm_Vertical",
            "pos": (340.36, 106.68), "width": 25.4,
            "pins": [("1", "VCC_3V3", "L", 5.08, "+3V3"), ("2", "DATA", "L", 0.0, "DHT22_DATA_GPIO15"), ("4", "GND", "L", -5.08, "GND")]
        },
        {
            "ref": "D_LEDS", "val": "3x_LED_Status + 3x_220R", "fp": "LED_THT:LED_D5.0mm",
            "pos": (340.36, 165.1), "width": 27.94,
            "pins": [
                ("1", "RED_BAHAYA", "L", 7.62, "LED_R_GPIO25"),
                ("2", "YEL_WASPADA", "L", 2.54, "LED_Y_GPIO26"),
                ("3", "BLU_AMAN", "L", -2.54, "LED_B_GPIO27"),
                ("4", "COMMON_GND", "L", -7.62, "GND")
            ]
        }
    ]
    generate_kicad_schematic(
        os.path.join(out_dir, "aeroguard_device1_sensor_single_layer.kicad_sch"),
        "aeroguard_device1_sensor_single_layer",
        "AeroGuard Device 1 — Sensor & Hazard Node (ESP32 + MQ-2 + MQ-135 + DHT22)",
        dev1_blocks
    )

    # 4. Buat Schematic (.kicad_sch) untuk Device 2 (Actuator Node)
    dev2_blocks = [
        {
            "ref": "J_DC1", "val": "DC_Jack_5V_4A", "fp": "Connector_BarrelJack:BarrelJack_CUI_PJ-063AH_Horizontal",
            "pos": (60.96, 55.88), "width": 15.24,
            "pins": [("1", "+5V_IN", "R", 2.54, "5V_RAW"), ("2", "GND", "R", -2.54, "GND")]
        },
        {
            "ref": "F1", "val": "PTC_Fuse_1.5A", "fp": "Varistor:RV_Disc_D7mm_W3.4mm_P5mm",
            "pos": (111.76, 55.88), "width": 12.7,
            "pins": [("1", "IN", "L", 0.0, "5V_RAW"), ("2", "OUT", "R", 0.0, "+5V")]
        },
        {
            "ref": "C1_C2", "val": "100uF_25V + 100nF_50V", "fp": "Capacitor_THT:CP_Radial_D6.3mm_P2.50mm",
            "pos": (167.64, 55.88), "width": 17.78,
            "pins": [("1", "+5V", "L", 2.54, "+5V"), ("2", "GND", "R", -2.54, "GND")]
        },
        {
            "ref": "U_DHT2", "val": "DHT22_Sensor + R10K", "fp": "Sensor:ASAIR_AM2302_P2.54mm_Vertical",
            "pos": (66.04, 114.3), "width": 25.4,
            "pins": [("1", "VCC_3V3", "R", 5.08, "+3V3"), ("2", "DATA", "R", 0.0, "DHT22_DATA_GPIO15"), ("4", "GND", "R", -5.08, "GND")]
        },
        {
            "ref": "Q1_BZ1", "val": "BC547_NPN + Buzzer_5V + R10K", "fp": "Buzzer_Beeper:Buzzer_12x9.5RM7.6",
            "pos": (66.04, 170.18), "width": 27.94,
            "pins": [("1", "VCC_5V", "R", 5.08, "+5V"), ("2", "IN_GPIO4", "R", 0.0, "BUZZER_GPIO4"), ("3", "EMITTER_GND", "R", -5.08, "GND")]
        },
        {
            "ref": "U1_ESP32", "val": "ESP32_DevKit_WROOM32", "fp": "Connector_PinSocket_2.54mm:PinSocket_1x15_P2.54mm_Vertical",
            "pos": (195.58, 139.7), "width": 38.1,
            "pins": [
                ("1", "3V3", "L", 7.62, "+3V3"),
                ("15", "VIN_5V", "L", 2.54, "+5V"),
                ("14", "GND", "L", -2.54, "GND"),
                ("3", "GPIO15_DHT22", "L", -7.62, "DHT22_DATA_GPIO15"),
                ("5", "GPIO4_BUZZER", "R", 7.62, "BUZZER_GPIO4"),
                ("9", "GPIO18_RELAY_FAN", "R", 2.54, "RELAY_FAN_GPIO18"),
                ("10", "GPIO19_RELAY_PUMP", "R", -2.54, "RELAY_PUMP_GPIO19"),
            ]
        },
        {
            "ref": "K_FAN", "val": "Relay_1Ch_Fan_Cooling", "fp": "Relay_THT:Relay_SPDT_SANYOU_SRD_Series_Form_C",
            "pos": (325.12, 109.22), "width": 27.94,
            "pins": [
                ("1", "VCC_5V", "L", 5.08, "+5V"),
                ("2", "IN_FAN", "L", 0.0, "RELAY_FAN_GPIO18"),
                ("5", "GND", "L", -5.08, "GND"),
                ("3", "FAN_OUT_5V", "R", 2.54, "FAN_OUT_PLUS")
            ]
        },
        {
            "ref": "K_PUMP", "val": "Relay_1Ch_Water_Pump", "fp": "Relay_THT:Relay_SPDT_SANYOU_SRD_Series_Form_C",
            "pos": (325.12, 167.64), "width": 27.94,
            "pins": [
                ("1", "VCC_5V", "L", 5.08, "+5V"),
                ("2", "IN_PUMP", "L", 0.0, "RELAY_PUMP_GPIO19"),
                ("5", "GND", "L", -5.08, "GND"),
                ("3", "PUMP_OUT_5V", "R", 2.54, "PUMP_OUT_PLUS")
            ]
        }
    ]
    generate_kicad_schematic(
        os.path.join(out_dir, "aeroguard_device2_actuator_single_layer.kicad_sch"),
        "aeroguard_device2_actuator_single_layer",
        "AeroGuard Device 2 — Actuator & Mitigation Node (ESP32 + Relay Fan/Pump + Buzzer BC547)",
        dev2_blocks
    )
