# Panduan Desain & Perakitan PCB Cetak AeroGuard

## 1. Spesifikasi Teknis PCB
- **Dimensi**: 80 mm x 60 mm (Dual Layer FR-4, 1.6 mm, 1 oz copper)
- **Trace Width**:
  - Jalur sinyal (ADC & GPIO): 0.3 mm (12 mil)
  - Jalur catu daya 5 V eksternal & koil relay: 1.8–2.0 mm (70 mil), menahan lonjakan hingga 2 A
- **Clearance**: minimal 0.2 mm antar jalur sinyal, 0.5 mm antara sisi 5 V dan sisi 3.3 V.
- **Ground Plane**: copper pour solid pada top & bottom layer, dihubungkan ke Common GND dengan via 0.6 mm setiap ±8 mm.

## 2. Pemisahan Sirkuit (Isolation)
- Modul relay wajib memakai **optocoupler** (mis. PC817) + transistor driver, bukan langsung dari GPIO.
- Tambahkan dioda flyback **1N4007** paralel terbalik pada koil relay dan **SNUBBER 100 nF** di sisi kontak beban.
- Pasang kapasitor decoupling **470 µF elektrolit + 100 nF keramik** dekat pin VCC sensor MQ untuk meredam ripple pemanas heater.
- Pisahkan jalur GND daya (relay/heater) dan GND sinyal pada satu titik bintang (star ground) di dekat konektor power.

## 3. Blok Konektor
| Blok | Konektor | Keterangan |
| :--- | :--- | :--- |
| Power in | DC Barrel Jack 5.5×2.1 mm | 5 V / 2 A switching |
| ESP32 (Node 1) | 2×15 header female 2.54 mm | DevKit V1, jarak 22.86 mm |
| ESP32 (Node 2) | 2×15 header female 2.54 mm | DevKit V1, idem Node 1 |
| MQ-2 / MQ-135 | 4 pin JST-XH | VCC, GND, AOUT, (DOUT opsional) |
| Relay | 3 pin screw terminal | COM, NO, NC (beban exhaust) |
| Sensor suhu DHT22 | 3 pin JST-XH | VCC, DATA, GND |

## 4. Langkah Layout (KiCad / EasyEDA)
1. Buat skematik sesuai `schematic_pinout.png` pada folder ini.
2. Assign footprint: resistor 0805, kapasitor elektrolit radial 6.3 mm, header 2.54 mm, terminal 5.08 mm.
3. Lakukan **Design Rule Check** dengan clearance 0.2 mm dan trace 0.3 mm sinyal / 1.8 mm daya.
4. Ratakan copper pour GND pada kedua layer, lalu tambahkan silkscreen label pin (MQ2, MQ135, RELAY, BUZZER).
5. Ekspor Gerber (RS-274X) + drill file, kirim ke fabrikasi (JLCPCB/PCBWay, 2 layer, HASL).

## 5. Checklist Sebelum Cetak
- [ ] Lebar trace 5 V ≥ 1.8 mm dan bebas dari jalur ADC.
- [ ] Dioda flyback terpasang pada koil relay.
- [ ] Pembagi tegangan 10k/10k pada AOUT MQ-2 dan MQ-135 (output sensor bisa > 3.3 V).
- [ ] Via stitching GND setiap ≤ 10 mm pada area sensor.
- [ ] Mounting hole 4× M3 (3.2 mm) di empat sudut.
