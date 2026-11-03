# AeroGuard — Desain & Manufaktur PCB Single Layer (KiCad 9.0)

Dokumentasi resmi perancangan dan perakitan **2 Board PCB Single Layer** untuk proyek **AeroGuard IoT (PBL 2)** menggunakan **KiCad 9.0.7**.

Folder ini berisi 2 file desain papan sirkuit cetak (*Printed Circuit Board*) terpisah:
1. **Device 1 (Sensor & Hazard Node):** `aeroguard_device1_sensor_single_layer.kicad_pcb`
2. **Device 2 (Actuator & Mitigation Node):** `aeroguard_device2_actuator_single_layer.kicad_pcb`

---

## 1. Spesifikasi Teknis Manufaktur PCB

| Parameter | Nilai / Spesifikasi | Keterangan |
| :--- | :--- | :--- |
| **Tipe Lapisan** | **Single Layer (1 Lapis Tembaga)** | Jalur tembaga pada sisi bawah (**Bottom Copper / B.Cu**). |
| **Material Substrat** | FR-4 Standard (Ketebalan 1.6 mm) | Tahan panas dari elemen pemanas sensor MQ. |
| **Ketebalan Tembaga** | 1 oz (35 µm) | Mampu menahan beban arus hingga 2 A. |
| **Dimensi Board** | **85.0 mm x 60.0 mm** | Disesuaikan presisi dengan ukuran **Kotak Hitam Casing (Enclosure)**. |
| **Lebar Jalur Power (VCC & GND)** | **1.5 mm – 2.0 mm (60 – 80 mil)** | Jalur daya 5V dari Adaptor & Koil Relay. |
| **Lebar Jalur Sinyal** | **0.4 mm – 0.6 mm (16 – 24 mil)** | Jalur ADC sensor analog & GPIO digital. |
| **Mounting Holes** | 4 x Lubang M3 (Diameter 3.2 mm) | Terletak di tiap sudut (offset 4 mm dari tepi). |

---

## 2. Alokasi Komponen Bill of Materials (BOM)

Kedua perangkat ditenagai oleh **Adaptor 5V 4A** melalui **Kabel DC Cabang 5V** ke masing-masing soket DC Jack betina di board.

### A. Device 1: Sensor & Hazard Node (Plafon Ruangan)
File: `aeroguard_device1_sensor_single_layer.kicad_pcb`

| No | Komponen | Referensi | Fungsi & Keterangan Rangkaian |
| :---: | :--- | :---: | :--- |
| 1 | **ESP32 DevKit V1 (ESP-WROOM-32)** | `U1_ESP32` | Mikrokontroler utama 30-Pin dipasang pada socket female header. |
| 2 | **Sensor Gas & Asap MQ-2** | `J_MQ2` | Header 4-Pin: VCC (5V), GND, DO, AO (ke ADC GPIO 1). |
| 3 | **Sensor Kualitas Udara & CO MQ-135** | `J_MQ135` | Header 4-Pin: VCC (5V), GND, DO, AO (ke ADC GPIO 2). |
| 4 | **Sensor Suhu & Kelembapan DHT22** | `J_DHT22` | Header 3-Pin: VCC (3.3V), Data (GPIO 15), GND. |
| 5 | **Resistor Pembagi Tegangan 10K & 20K** | `R_DIV_MQ2`, `R_DIV_MQ135` | Menurunkan tegangan output analog sensor (5V) agar aman masuk ADC ESP32 (maks 3.3V). |
| 6 | **Resistor 10K Ohm (Pull-up)** | `R_PULL_DHT` | Resistor pull-up jalur data sensor DHT22 ke 3.3V. |
| 7 | **3x LED Indikator Status** | `D_LEDS` | LED Merah (Bahaya), Kuning (Waspada), Biru (Aman). |
| 8 | **3x Resistor 220 Ohm** | `R_LEDS` | Pembatas arus pengaman LED indikator (GPIO 6, 7, 5). |
| 9 | **Soket DC Jack Betina 5.5 x 2.1 mm** | `J_DC` | Port input tegangan 5V dari kabel cabang adaptor. |
| 10 | **Sekring PTC Reset Otomatis 1.5A** | `F1` | Pengaman proteksi arus berlebih (*overcurrent protection*). |
| 11 | **Kapasitor Elco 100uF 25V** | `C_ELCO` | Peredam lonjakan arus saat pemanas sensor MQ aktif. |
| 12 | **Kapasitor Keramik 100nF 50V** | `C_CERAMIC` | Filter noise frekuensi tinggi pada rail daya ESP32. |

---

### B. Device 2: Actuator & Mitigation Node (Dinding Ventilasi)
File: `aeroguard_device2_actuator_single_layer.kicad_pcb`

| No | Komponen | Referensi | Fungsi & Keterangan Rangkaian |
| :---: | :--- | :---: | :--- |
| 1 | **ESP32 DevKit V1 (ESP-WROOM-32)** | `U1_ESP32` | Mikrokontroler penerima perintah dan pengendali aktuator. |
| 2 | **Sensor Suhu & Kelembapan DHT22** | `J_DHT22` | Sensor pemantau suhu udara lingkungan ventilasi (GPIO 15). |
| 3 | **Resistor 10K Ohm (Pull-up)** | `R_PULL_DHT` | Resistor pull-up jalur data DHT22. |
| 4 | **Relay 1-Channel Kipas (Cooling Fan)** | `J_RELAY_FAN` | Modul relay pengendali Kipas Exhaust (GPIO 18 / LED Merah). |
| 5 | **Terminal Output Kipas Cooling** | `J_FAN_OUT` | Terminal blok kabel menuju Fan Cooling 5V. |
| 6 | **Relay 1-Channel Pompa Pemadam** | `J_RELAY_PUMP` | Modul relay pengendali Pompa Air (GPIO 19 / LED Biru). |
| 7 | **Terminal Output Pompa Air** | `J_PUMP_OUT` | Terminal blok kabel menuju Pompa Pemadam 5V. |
| 8 | **Active Buzzer 5V** | `J_BUZZER_5V` | Sirine peringatan evakuasi kebakaran (105 dB). |
| 9 | **Transistor NPN BC547** | `Q_BC547` | Driver penguat arus untuk menggerakkan buzzer dari GPIO 4. |
| 10 | **Resistor 10K / 1K Ohm (Basis)** | `R_BASE_BUZZER` | Pembatas arus basis transistor BC547. |
| 11 | **Soket DC Jack Betina 5.5 x 2.1 mm** | `J_DC` | Port input tegangan 5V dari kabel cabang adaptor. |
| 12 | **Sekring PTC Reset Otomatis 1.5A** | `F1` | Proteksi arus dari beban induktif motor kipas & relay. |
| 13 | **Kapasitor Elco 100uF 25V** | `C_ELCO` | Stabilisator tegangan saat koil relay aktif bersamaan. |
| 14 | **Kapasitor Keramik 100nF 50V** | `C_CERAMIC` | Peredam EMF balik dari motor dan relay. |

---

## 3. Cara Membuka & Mengedit di KiCad 9.0

1. Buka aplikasi **KiCad 9.0** di laptop kamu (`C:\Program Files\KiCad\9.0\bin\kicad.exe`).
2. Masuk ke **PCB Editor**.
3. Klik menu **File $\rightarrow$ Open...**
4. Pilih file yang ingin dibuka:
   - `hardware/kicad_pcb/aeroguard_device1_sensor_single_layer.kicad_pcb` (Untuk Device 1)
   - `hardware/kicad_pcb/aeroguard_device2_actuator_single_layer.kicad_pcb` (Untuk Device 2)
5. **Melihat dalam Tampilan 3D:**
   Tekan tombol shortcut **`Alt + 3`** (atau menu *View $\rightarrow$ 3D Viewer*). Kamu akan melihat bentuk fisik PCB lengkap dengan soket header, lubang baut, dan teks silkscreen!

---

## 4. Panduan Ekspor untuk Cetak PCB Pabrik / Jasa Cetak

Saat mengirim file ke jasa cetak PCB lokal (JLCPCB, PCBWay, atau jasa cetak lokal):
1. Di KiCad PCB Editor, klik **File $\rightarrow$ Fabrication Outputs $\rightarrow$ Gerbers (.gbr)...**
2. Centang layer:
   - `B.Cu` (Bottom Copper — Jalur Tembaga)
   - `B.Mask` (Bottom Solder Mask)
   - `F.SilkS` (Top Silkscreen — Posisi Komponen)
   - `Edge.Cuts` (Batas Potong PCB)
3. Klik **Plot**, lalu klik **Generate Drill Files (.drl)**.
4. Kompres folder hasil plot menjadi satu file `.zip` $\rightarrow$ siap diserahkan ke jasa cetak PCB.
