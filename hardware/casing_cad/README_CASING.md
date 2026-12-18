# Panduan Desain Casing 3D Enclosure AeroGuard

## 1. Parameter Manufaktur (3D Printing)
- **Material**: PETG (disarankan) atau ABS — tahan panas hingga 60 °C di dekat pemanas sensor MQ.
- **Nozzle / layer**: 0.4 mm / 0.2 mm, wall 3 perimeter.
- **Infill**: 30 % Gyroid.
- **Suhu cetak**: PETG 240 °C nozzle, 80 °C bed.

## 2. Dimensi Dasar
| Bagian | Ukuran |
| :--- | :--- |
| Body luar | 140 × 100 × 45 mm |
| Tebal dinding | 2.4 mm |
| Tutup atas | snap-fit + 4 sekrup M3 |
| Mounting PCB | 4× boss M3, pola 72 × 52 mm |

## 3. Fitur Desain
- **Ventilation Slits**: kisi 3 × 25 mm di sekeliling dinding sensor MQ agar gas dan asap berpenetrasi alami tanpa hambatan. Jangan menutupnya dengan filter.
- **Exhaust Duct**: dudukan kipas 40 mm (atau 50 mm) mengarah keluar, dengan plenum 8 mm sebelum grill keluar.
- **Port Output**: lubang USB Type-C (12 × 6 mm) dan DC Barrel Jack (9 mm) di sisi belakang.
- **Indikator**: slot jendela akrilik 3 mm di panel depan untuk RGB LED status.
- **Buzzer**: grill 12 mm di panel depan, di atas LED, agar sirine 105 dB tidak teredam.
- **Service access**: tutup atas dapat dilepas tanpa membongkar PCB.

## 4. Alur Kerja CAD
1. Model body + tutup di Fusion 360 / FreeCAD (parameter `wall=2.4`, `vent_width=3`).
2. Boolean cut grill ventilasi pada sisi samping dan depan.
3. Tambahkan boss sekrup M3 dengan diameter pilot 2.6 mm, kedalaman 8 mm.
4. Export STL (resolusi 0.05 mm) → slicer (Cura/PrusaSlicer).
5. Print uji bagian tutup terlebih dahulu untuk memverifikasi toleransi snap-fit (±0.3 mm).

## 5. Catatan Pemasangan
- Jauhkan kabel 5 V dari jalur analog MQ-2 dan Flame Sensor; gunakan twisted pair + ferrite bead bila perlu.
- Rekatkan sensor DHT22 di dinding luar ruang sensor agar tidak terpengaruh panas heater MQ.
- Beri jarak minimal 10 mm antara PCB dan dinding casing untuk aliran udara.
