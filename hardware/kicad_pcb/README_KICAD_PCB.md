# AeroGuard IoT — Desain Skematik & PCB Single Layer (KiCad 9.0 + Full 3D Models)

Dokumentasi resmi perancangan **Skematik (`.kicad_sch`)**, **Project (`.kicad_pro`)**, dan **Layout PCB Single Layer (`.kicad_pcb`)** lengkap dengan **Model 3D Komponen Nyata** serta **Jalur Tembaga (Copper Tracks)** untuk kedua perangkat **AeroGuard IoT**.

---

## 1. Daftar File Proyek di Folder `hardware/kicad_pcb/`

| Kategori | File Device 1 (Sensor & Hazard Node) | File Device 2 (Actuator & Mitigation Node) |
| :--- | :--- | :--- |
| **Project KiCad 9.0** | `aeroguard_device1_sensor_single_layer.kicad_pro` | `aeroguard_device2_actuator_single_layer.kicad_pro` |
| **Skematik (`.kicad_sch`)** | `aeroguard_device1_sensor_single_layer.kicad_sch` | `aeroguard_device2_actuator_single_layer.kicad_sch` |
| **Layout PCB (`.kicad_pcb`)** | `aeroguard_device1_sensor_single_layer.kicad_pcb` | `aeroguard_device2_actuator_single_layer.kicad_pcb` |
| **Dokumen Skematik PDF** | `schematic_device1.pdf` | `schematic_device2.pdf` |
| **Preview Render 3D Atas** | `preview_device1_top.png` | `preview_device2_top.png` |
| **Preview Render 3D Bawah** | `preview_device1_bottom.png` | `preview_device2_bottom.png` |
| **Model 3D VRML Custom** | `3dmodels/*.wrl` (MQ-2, MQ-135, DHT22, ESP32 DevKit V1, LED Merah/Kuning/Biru) | `3dmodels/*.wrl` |

---

## 2. Keunggulan Desain Baru (Full 3D + Copper Tracks + Schematic)

1. **Bentuk 3D Komponen Asli (Bukan Sekadar Lubang Bulat):**
   - **ESP32 DevKit V1 (WROOM-32):** Tampil lengkap dengan papan modul hitam di atas soket 2x15 pin, perisai kaleng RF perak, antena PCB emas, konektor Micro-USB, serta tombol `EN` & `BOOT`.
   - **Sensor Gas MQ-2 & MQ-135:** Tampil dengan bentuk tabung silinder jaring stainless steel perak dan dudukan plastik hitam.
   - **Sensor Suhu & Kelembapan DHT22 (AM2302):** Tampil dengan bodi putih khas DHT22 lengkap dengan kisi-kisi ventilasi depan.
   - **Relay 1-Channel (Kipas & Pompa):** Tampil dengan kotak relay biru Songle SRD-05VDC-SL-C dan terminal blok sekrup hijau.
   - **Komponen Pasif & Semikonduktor:** Kapasitor Elco biru 100µF 25V, Kapasitor Keramik 100nF 50V, PTC Fuse 1.5A cakram biru, Resistor gelang warna 10K/20K/220Ω, Transistor NPN BC547 TO-92 hitam, Active Buzzer 5V silinder hitam, Soket DC Jack 5.5x2.1mm, dan 3 LED 5mm berwarna **Merah**, **Kuning**, dan **Biru**.
2. **Jalur Tembaga (Copper Routing) Rapi & Terhubung:**
   - Seluruh pin komponen sudah memiliki *Netlist* (`+5V`, `+3V3`, `GND`, `MQ2_ADC_GPIO34`, `MQ135_ADC_GPIO35`, `DHT22_DATA_GPIO15`, `RELAY_FAN_GPIO18`, `RELAY_PUMP_GPIO19`, `BUZZER_GPIO4`, dll.).
   - Jalur daya (`+5V` & `GND`) dirancang ekstra tebal (**1.2 mm – 1.5 mm**) untuk menahan arus pemanas sensor MQ dan koil relay.
   - Jalur sinyal sensor dan kontrol dirancang rapi (**0.6 mm – 0.8 mm**) dengan sudut belokan Manhattan yang bersih tanpa tumpang tindih teks.
3. **Dilengkapi File Skematik Resmi KiCad 9.0 (`.kicad_sch`) + PDF:**
   - Bisa dibuka langsung melalui **KiCad Schematic Editor (Eeschema)** maupun dicetak dari file `schematic_device1.pdf` dan `schematic_device2.pdf`.

---

## 3. Cara Membuka Skematik, PCB, dan 3D Viewer di KiCad 9.0

1. Buka aplikasi **KiCad 9.0** di Windows.
2. Klik **File $\rightarrow$ Open Project...** lalu pilih:
   - `hardware/kicad_pcb/aeroguard_device1_sensor_single_layer.kicad_pro` *(untuk Device 1)*
   - `hardware/kicad_pcb/aeroguard_device2_actuator_single_layer.kicad_pro` *(untuk Device 2)*
3. **Membuka Skematik:** Klik ikon **Schematic Editor** (atau buka file `.kicad_sch`).
4. **Membuka Layout PCB & Jalur Tembaga:** Klik ikon **PCB Editor** (atau buka file `.kicad_pcb`).
   - Jika file PCB tadi sudah telanjur terbuka di KiCad, cukup klik **File $\rightarrow$ Revert** (atau tutup lalu buka ulang) agar perubahan 3D dan jalur terbaru langsung termuat.
5. **Membuka 3D Viewer:** Di dalam PCB Editor, tekan **`Alt + 3`** (atau menu **View $\rightarrow$ 3D Viewer**). Putar board menggunakan klik-tahan *scroll wheel* mouse untuk melihat komponen 3D di sisi atas dan jalur tembaga di sisi bawah.

## Catatan kesesuaian dengan firmware (baca sebelum fabrikasi/rakit ulang)

Nama net pada berkas KiCad di folder ini berasal dari rancangan awal dan **tidak seluruhnya sama**
dengan pemetaan pin firmware yang aktif (`hardware/device_1`, `hardware/device_2`):

| Fungsi | Nama net di KiCad | Pin firmware aktif |
|---|---|---|
| Sensor asap MQ-2 | `MQ2_ADC_GPIO34` | GPIO34 |
| Sensor ke-2 Device 1 | `MQ135_ADC_GPIO35` (sensor MQ-135 lama) | GPIO35 = **Flame Sensor** (MQ-135 sudah tidak dipakai) |
| DHT22 | `DHT22_DATA_GPIO15` | GPIO4 |
| LED merah / kuning / putih | `LED_R/Y/B_GPIO25/26/27` | GPIO25 / 26 / 27 |
| Relay kipas (Device 2) | lihat berkas Device 2 | GPIO14 |
| Buzzer (Device 2) | lihat berkas Device 2 | GPIO27 |

Pemetaan pin yang berlaku adalah yang tertulis di firmware. Samakan berkas KiCad dengan papan fisik
yang dirakit sebelum dipakai sebagai acuan.
