"""
Generator 3D Models (.wrl VRML 2.0) untuk Komponen AeroGuard IoT di KiCad 9.0:
1. mq_gas_sensor.wrl: Tabung sensor gas MQ-2 / MQ-135 (alas hitam + jaring stainless steel perak)
2. dht22_sensor.wrl: Bodi putih sensor suhu & kelembapan DHT22 / AM2302 dengan kisi ventilasi
3. esp32_devkit_v1.wrl: Papan PCB hitam ESP32 DevKit V1 + kaleng logam WROOM-32 + konektor Micro-USB

Catatan Skala VRML KiCad: 1 unit VRML = 2.54 mm (0.1 inch).
"""
import os
import math

MM_TO_WRL = 1.0 / 2.54  # 1 mm = 0.393700787 unit VRML

def box_ifs(cx_mm, cy_mm, cz_mm, sx_mm, sy_mm, sz_mm):
    hx = (sx_mm * MM_TO_WRL) / 2.0
    hy = (sy_mm * MM_TO_WRL) / 2.0
    hz = (sz_mm * MM_TO_WRL) / 2.0
    cx = cx_mm * MM_TO_WRL
    cy = cy_mm * MM_TO_WRL
    cz = cz_mm * MM_TO_WRL

    pts = [
        (cx - hx, cy - hy, cz - hz),
        (cx + hx, cy - hy, cz - hz),
        (cx + hx, cy + hy, cz - hz),
        (cx - hx, cy + hy, cz - hz),
        (cx - hx, cy - hy, cz + hz),
        (cx + hx, cy - hy, cz + hz),
        (cx + hx, cy + hy, cz + hz),
        (cx - hx, cy + hy, cz + hz),
    ]
    faces = [
        (0, 2, 1), (0, 3, 2),  # bottom
        (4, 5, 6), (4, 6, 7),  # top
        (0, 1, 5), (0, 5, 4),  # front
        (1, 2, 6), (1, 6, 5),  # right
        (2, 3, 7), (2, 7, 6),  # back
        (3, 0, 4), (3, 4, 7),  # left
    ]
    coord_str = ", ".join(f"{x:.4f} {y:.4f} {z:.4f}" for x, y, z in pts)
    idx_str = ", ".join(f"{a},{b},{c},-1" for a, b, c in faces)
    return f"""IndexedFaceSet {{
        creaseAngle 0.5
        coordIndex [ {idx_str} ]
        coord Coordinate {{ point [ {coord_str} ] }}
    }}"""

def cylinder_z_ifs(cx_mm, cy_mm, z0_mm, z1_mm, r_mm, segs=24):
    cx = cx_mm * MM_TO_WRL
    cy = cy_mm * MM_TO_WRL
    z0 = z0_mm * MM_TO_WRL
    z1 = z1_mm * MM_TO_WRL
    r = r_mm * MM_TO_WRL

    pts = []
    # bottom ring: 0..segs-1, top ring: segs..2*segs-1, bottom center: 2*segs, top center: 2*segs+1
    for z in (z0, z1):
        for i in range(segs):
            ang = 2.0 * math.pi * i / segs
            pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang), z))
    pts.append((cx, cy, z0))
    pts.append((cx, cy, z1))

    b_center = 2 * segs
    t_center = 2 * segs + 1
    faces = []
    for i in range(segs):
        ni = (i + 1) % segs
        # side quad
        faces.append((i, ni, segs + ni))
        faces.append((i, segs + ni, segs + i))
        # bottom cap
        faces.append((b_center, ni, i))
        # top cap
        faces.append((t_center, segs + i, segs + ni))

    coord_str = ", ".join(f"{x:.4f} {y:.4f} {z:.4f}" for x, y, z in pts)
    idx_str = ", ".join(f"{a},{b},{c},-1" for a, b, c in faces)
    return f"""IndexedFaceSet {{
        creaseAngle 0.8
        coordIndex [ {idx_str} ]
        coord Coordinate {{ point [ {coord_str} ] }}
    }}"""

def make_shape(geom_str, diffuse_rgb, specular_rgb=(0.4, 0.4, 0.4), shininess=0.4):
    r, g, b = diffuse_rgb
    sr, sg, sb = specular_rgb
    return f"""Shape {{
    appearance Appearance {{
        material Material {{
            ambientIntensity 0.35
            diffuseColor {r:.3f} {g:.3f} {b:.3f}
            specularColor {sr:.3f} {sg:.3f} {sb:.3f}
            shininess {shininess:.2f}
        }}
    }}
    geometry {geom_str}
}}\n"""

def generate_mq_sensor_wrl(path):
    # Pada footprint Sensor:MQ-6, titik tengah lingkaran sensor berada di X=+3.36 mm, Y=-3.36 mm (di VRML Y terbalik terhadap KiCad PCB Y)
    cx, cy = 3.36, -3.36
    wrl = "#VRML V2.0 utf8\n# AeroGuard MQ-2 / MQ-135 3D Gas Sensor Model\n"
    # 1. Base plastik hitam (diameter 19mm -> r=9.5mm, Z=0.5..5.5mm)
    wrl += make_shape(cylinder_z_ifs(cx, cy, 0.5, 5.5, 9.4, 28), (0.14, 0.14, 0.16), (0.2, 0.2, 0.2), 0.25)
    # 2. Cincin klem logam bawah (r=8.6mm, Z=5.5..8.0mm)
    wrl += make_shape(cylinder_z_ifs(cx, cy, 5.5, 8.0, 8.6, 28), (0.76, 0.78, 0.80), (0.85, 0.85, 0.85), 0.7)
    # 3. Tabung jaring stainless steel (r=8.2mm, Z=8.0..16.5mm)
    wrl += make_shape(cylinder_z_ifs(cx, cy, 8.0, 16.5, 8.2, 28), (0.62, 0.65, 0.68), (0.75, 0.75, 0.75), 0.55)
    # 4. Ring aksen atas merah/oranye sensor gas (r=6.2mm, Z=16.5..16.9mm)
    wrl += make_shape(cylinder_z_ifs(cx, cy, 16.5, 16.9, 6.2, 24), (0.22, 0.24, 0.26), (0.6, 0.6, 0.6), 0.5)
    with open(path, "w", encoding="utf-8") as f:
        f.write(wrl)

def generate_dht22_wrl(path):
    # Pada footprint ASAIR_AM2302_P2.54mm_Vertical, pin 1..4 ada di X = 0, 2.54, 5.08, 7.62 mm (Tengah X = 3.81 mm, Y = 0)
    cx, cy = 3.81, 0.0
    wrl = "#VRML V2.0 utf8\n# AeroGuard DHT22 / AM2302 3D Sensor Model\n"
    # 1. Kaki pin logam 4 buah (Z=0..3.5mm)
    for px in (0.0, 2.54, 5.08, 7.62):
        wrl += make_shape(box_ifs(px, cy, 1.8, 0.6, 0.6, 3.6), (0.80, 0.80, 0.78), (0.8, 0.8, 0.8), 0.7)
    # 2. Bodi utama putih DHT22 (Lebar 15.0mm, Tebal 7.5mm, Tinggi Z=3.0..22.0mm -> tengah Z=12.5mm)
    wrl += make_shape(box_ifs(cx, cy, 12.5, 15.0, 7.5, 19.0), (0.93, 0.94, 0.95), (0.35, 0.35, 0.35), 0.3)
    # 3. Tab kuping baut atas DHT22 (Lebar 11.0mm, Tebal 2.0mm, Tinggi Z=22.0..26.5mm)
    wrl += make_shape(box_ifs(cx, cy + 2.0, 24.0, 11.0, 2.2, 4.5), (0.90, 0.91, 0.92), (0.3, 0.3, 0.3), 0.3)
    # 4. Kisi-kisi grid hitam ventilasi sensor di bagian depan (4 garis kisi)
    for gz in (8.5, 11.5, 14.5, 17.5):
        wrl += make_shape(box_ifs(cx, cy - 3.6, gz, 11.5, 0.6, 1.2), (0.20, 0.22, 0.25), (0.1, 0.1, 0.1), 0.1)
    # 5. Indikator biru sensor di tengah depan
    wrl += make_shape(box_ifs(cx, cy - 3.65, 5.5, 8.0, 0.5, 2.0), (0.12, 0.48, 0.85), (0.3, 0.3, 0.3), 0.4)
    with open(path, "w", encoding="utf-8") as f:
        f.write(wrl)

def generate_esp32_devkit_wrl(path):
    # Dipasang pada U1_L (Pin 1 di 0,0; Pin 15 di 0,-35.56 VRML; baris kanan di X=+25.4mm)
    # Maka pusat papan ESP32 DevKit berada di X = +12.7 mm, Y = -17.78 mm, di atas pin socket Z = 8.5 mm
    cx, cy = 12.7, -17.78
    wrl = "#VRML V2.0 utf8\n# AeroGuard ESP32 DevKit V1 Complete Board 3D Model\n"
    # 1. PCB Hitam Doff ESP32 DevKit V1 (Lebar 28.0mm, Panjang 51.0mm, Tebal 1.6mm pada Z=9.3mm)
    wrl += make_shape(box_ifs(cx, cy, 9.3, 28.0, 51.0, 1.6), (0.12, 0.13, 0.15), (0.25, 0.25, 0.25), 0.35)
    # 2. Kaleng Perisai RF Perak ESP-WROOM-32 (Lebar 18.0mm, Panjang 19.5mm, Tinggi 3.2mm di Z=11.7mm)
    wrl += make_shape(box_ifs(cx, cy + 5.5, 11.7, 18.0, 19.5, 3.2), (0.78, 0.80, 0.82), (0.9, 0.9, 0.9), 0.75)
    # 3. Area Antena PCB Hitam/Emas di ujung atas (Y = cy + 19.5mm)
    wrl += make_shape(box_ifs(cx, cy + 19.5, 10.3, 18.0, 6.5, 0.8), (0.08, 0.08, 0.09), (0.2, 0.2, 0.2), 0.2)
    wrl += make_shape(box_ifs(cx, cy + 20.0, 10.8, 13.0, 3.2, 0.3), (0.85, 0.68, 0.20), (0.8, 0.7, 0.2), 0.6)
    # 4. Konektor Micro-USB Perak di ujung bawah (Y = cy - 23.0mm)
    wrl += make_shape(box_ifs(cx, cy - 23.0, 11.2, 7.8, 6.0, 2.6), (0.75, 0.77, 0.80), (0.85, 0.85, 0.85), 0.7)
    # 5. Chip CP2102 UART & Regulator AMS1117 Hitam
    wrl += make_shape(box_ifs(cx - 4.5, cy - 11.0, 10.6, 5.0, 5.0, 1.0), (0.08, 0.08, 0.09), (0.2, 0.2, 0.2), 0.2)
    wrl += make_shape(box_ifs(cx + 5.5, cy - 11.0, 10.8, 6.5, 3.5, 1.4), (0.08, 0.08, 0.09), (0.2, 0.2, 0.2), 0.2)
    # 6. Dua Tombol Taktil EN & BOOT di kiri-kanan bawah
    wrl += make_shape(box_ifs(cx - 8.5, cy - 19.5, 10.8, 3.5, 4.5, 1.5), (0.82, 0.82, 0.84), (0.6, 0.6, 0.6), 0.5)
    wrl += make_shape(box_ifs(cx + 8.5, cy - 19.5, 10.8, 3.5, 4.5, 1.5), (0.82, 0.82, 0.84), (0.6, 0.6, 0.6), 0.5)
    # 7. LED Power Merah Kecil di atas board ESP32
    wrl += make_shape(box_ifs(cx - 2.0, cy - 17.5, 10.5, 1.6, 0.8, 0.8), (0.90, 0.15, 0.15), (0.5, 0.2, 0.2), 0.5)
    with open(path, "w", encoding="utf-8") as f:
        f.write(wrl)

def generate_led_colored_wrl(path, rgb_color):
    # LED 5mm THT: Pin 1 di (0,0), Pin 2 di (2.54, 0) -> Tengah kubah LED di X=1.27mm, Y=0
    cx, cy = 1.27, 0.0
    wrl = "#VRML V2.0 utf8\n# AeroGuard 5mm Colored LED 3D Model\n"
    for px in (0.0, 2.54):
        wrl += make_shape(box_ifs(px, cy, 1.5, 0.5, 0.5, 3.0), (0.80, 0.80, 0.78), (0.8, 0.8, 0.8), 0.7)
    wrl += make_shape(cylinder_z_ifs(cx, cy, 2.5, 4.0, 2.9, 24), rgb_color, (0.8, 0.8, 0.8), 0.8)
    wrl += make_shape(cylinder_z_ifs(cx, cy, 4.0, 10.5, 2.5, 24), rgb_color, (0.9, 0.9, 0.9), 0.85)
    with open(path, "w", encoding="utf-8") as f:
        f.write(wrl)

if __name__ == "__main__":
    model_dir = "hardware/kicad_pcb/3dmodels"
    os.makedirs(model_dir, exist_ok=True)
    generate_mq_sensor_wrl(os.path.join(model_dir, "mq_gas_sensor.wrl"))
    generate_dht22_wrl(os.path.join(model_dir, "dht22_sensor.wrl"))
    generate_esp32_devkit_wrl(os.path.join(model_dir, "esp32_devkit_v1.wrl"))
    generate_led_colored_wrl(os.path.join(model_dir, "led_5mm_red.wrl"), (0.92, 0.10, 0.10))
    generate_led_colored_wrl(os.path.join(model_dir, "led_5mm_yellow.wrl"), (0.95, 0.78, 0.05))
    generate_led_colored_wrl(os.path.join(model_dir, "led_5mm_blue.wrl"), (0.10, 0.45, 0.95))
    print("[OK] Semua file 3D model VRML (.wrl) berhasil dibuat di:", model_dir)
