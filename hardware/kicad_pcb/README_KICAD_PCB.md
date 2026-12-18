# PCB AeroGuard (KiCad 9.0)

Dua papan single-layer (jalur tembaga di sisi bawah) berformat DevKit: ESP32-DevKitC ditancapkan ke soket header,
sensor dan aktuator dihubungkan lewat soket 2,54 mm.

| Berkas | Isi |
|---|---|
| `aeroguard_device1_sensor.kicad_pcb` | PCB Device 1 (sensor): MQ-2, Flame Sensor, DHT22, 3 LED |
| `aeroguard_device2_actuator.kicad_pcb` | PCB Device 2 (aktuator): modul relay kipas, buzzer |
| `preview_device1.svg` / `.pdf`, `preview_device2.svg` / `.pdf` | Gambar tata letak (tembaga, silkscreen, tepi papan) |

Hasil DRC (`kicad-cli pcb drc`) untuk kedua papan: **0 pelanggaran, 0 pad tidak terhubung, 0 kesalahan footprint**.
Model 3D hanya memakai pustaka standar KiCad.

## Device 1 (sensor)

| Fungsi | Pin ESP32 | Rangkaian |
|---|---|---|
| MQ-2 (AOUT) | GPIO34 (ADC1) | pembagi tegangan R1 10k (seri) + R2 20k (ke GND) |
| Flame Sensor (AO) | GPIO35 (ADC1) | pembagi tegangan R3 10k (seri) + R4 20k (ke GND) |
| DHT22 (data) | GPIO4 | langsung ke soket DHT22 (modul 3-pin) |
| LED merah | GPIO25 | R5 220 Ω |
| LED kuning | GPIO26 | R6 220 Ω |
| LED ketiga (`LED_G`) | GPIO27 | R7 220 Ω |

Pembagi tegangan menurunkan 5 V dari sensor menjadi sekitar 3,3 V (20k / (10k + 20k)) untuk melindungi pin ADC ESP32.
Konektor: `J2` MQ-2 (4 pin), `J3` Flame Sensor (4 pin), `J5` DHT22 (3 pin), `J4` LED (4 pin), catu +5 V dan GND dari pin ESP32.

## Device 2 (aktuator)

| Fungsi | Pin ESP32 |
|---|---|
| Pemicu modul relay kipas (`J2`) | GPIO14 |
| Buzzer sirine (`BZ1`) | GPIO27 |

`J1` memberi catu +5 V dan GND dari papan. Modul relay 1-channel dihubungkan ke soket `J2` (GND, sinyal, +5 V);
kipas disambung ke terminal beban pada modul relay.

## Kesesuaian dengan firmware

Pemetaan pin di atas sama dengan firmware aktif (`hardware/device_1`, `hardware/device_2`).
Catatan:

- Desain ini **tidak memuat resistor pull-up** untuk DHT22. Modul DHT22 3-pin sudah memiliki pull-up bawaan; bila
  memakai sensor DHT22 4-pin mentah, tambahkan pull-up 10k antara data dan +3,3 V.
- LED ketiga bernama `LED_G` di PCB, sedangkan firmware dan laporan menyebutnya LED putih (GPIO27). Pakai LED
  sesuai warna yang diinginkan.
- Berkas skematik (`.kicad_sch`) dan proyek (`.kicad_pro`) tidak disertakan; buka `.kicad_pcb` langsung di PCB Editor.
