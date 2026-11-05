"""Generate schematic_pinout.png — run: python generate_schematic.py"""
from PIL import Image, ImageDraw, ImageFont

W, H = 1600, 1250
BG = "#F8F9FA"
CARD = "#FFFFFF"
INK = "#1A1C1E"
MUTED = "#5F6368"
BLUE = "#1B6EF3"
ORANGE = "#E8710A"
GREEN = "#15803D"
RED = "#B3261E"
PURPLE = "#7C3AED"


def font(size, bold=False):
    name = "segoeuib.ttf" if bold else "segoeui.ttf"
    try:
        return ImageFont.truetype(f"C:/Windows/Fonts/{name}", size)
    except OSError:
        return ImageFont.load_default()


img = Image.new("RGB", (W, H), BG)
d = ImageDraw.Draw(img)

d.text((60, 40), "AeroGuard — Skematik Pinout Node 1 & Node 2", font=font(40, True), fill=INK)
d.text((60, 96), "2 × ESP32 DevKit V1  •  MQ-2 / MQ-135 / DHT22 / Relay / Buzzer / RGB LED",
       font=font(22), fill=MUTED)


def box(xy, title, subtitle, color, lines):
    x0, y0, x1, y1 = xy
    d.rounded_rectangle(xy, radius=24, fill=CARD, outline="#DADCE0", width=2)
    d.rounded_rectangle((x0, y0, x0 + 10, y1), radius=5, fill=color)
    d.text((x0 + 34, y0 + 22), title, font=font(26, True), fill=INK)
    d.text((x0 + 34, y0 + 60), subtitle, font=font(18), fill=MUTED)
    y = y0 + 100
    for label, pin, note in lines:
        d.text((x0 + 34, y), label, font=font(19), fill=INK)
        pin_w = d.textlength(pin, font=font(19, True))
        d.text((x1 - 34 - pin_w, y), pin, font=font(19, True), fill=color)
        if note:
            d.text((x0 + 34, y + 24), note, font=font(16), fill=MUTED)
            y += 48
        else:
            y += 34
    return


box((60, 160, 740, 560), "NODE 1 — ESP32 DevKit V1", "Sensor & Hazard Node", BLUE, [
    ("MQ-2  AOUT", "GPIO 34", "ADC1 · pembagi 10k/10k · VCC 5V eksternal"),
    ("MQ-135  AOUT", "GPIO 35", "ADC1 · pembagi 10k/10k · VCC 5V eksternal"),
    ("RGB LED  R", "GPIO 25", "resistor 220 Ω"),
    ("RGB LED  G", "GPIO 26", "resistor 220 Ω"),
    ("RGB LED  B", "GPIO 27", "resistor 220 Ω"),
    ("RGB LED  COM", "GND", "common cathode"),
])

box((820, 160, 1540, 560), "NODE 2 — ESP32 DevKit V1", "Environment & Actuation Node", GREEN, [
    ("DHT22 DATA", "GPIO 4", "pull-up 10 kΩ ke 3V3"),
    ("Relay  IN", "GPIO 5", "modul active-LOW · optocoupler"),
    ("Active Buzzer +", "GPIO 16", "sirine 5 V / 105 dB"),
    ("Relay  VCC", "5V eksternal", "wajib supply 5 V 2 A terpisah"),
    ("Exhaust Fan", "COM–NO relay", "5 V / 12 V sesuai fan"),
])

# Power warning band
d.rounded_rectangle((60, 600, 1540, 712), radius=24, fill="#FEF3C7", outline="#F59E0B", width=2)
d.text((90, 628), "PERINGATAN SUPLAI DAYA", font=font(22, True), fill="#92400E")
d.text((90, 664),
       "Jangan memberi daya heater MQ dan koil relay dari pin 5V USB mikrokontroler. "
       "Gunakan adaptor 5V 2A switching dengan GND bersama.",
       font=font(19), fill="#92400E")

# MCU blocks with pin strips
def mcu(x0, y0, name, pins, color):
    w, h = 300, 380
    d.rounded_rectangle((x0, y0, x0 + w, y0 + h), radius=18, fill=CARD, outline=color, width=3)
    d.text((x0 + 24, y0 + 20), name, font=font(22, True), fill=color)
    for i, (label, gpio) in enumerate(pins):
        y = y0 + 68 + i * 38
        d.text((x0 + 26, y), label, font=font(17), fill=INK)
        tw = d.textlength(gpio, font=font(17, True))
        d.text((x0 + w - 26 - tw, y), gpio, font=font(17, True), fill=MUTED)
        d.line((x0 + 22, y + 26, x0 + w - 22, y + 26), fill="#EEEFF1", width=1)


mcu(60, 760, "ESP32 DevKit V1", [
    ("3V3", "—"), ("GND", "GND"), ("GPIO 34", "A0"), ("GPIO 35", "A1"),
    ("GPIO 25", "D"), ("GPIO 26", "D"), ("GPIO 27", "D"), ("5V in", "5V"),
], BLUE)

mcu(420, 760, "ESP32 DevKit V1 (Node 2)", [
    ("GPIO 16", "buzzer"), ("GPIO 5", "relay"), ("GPIO 4", "dht22"),
    ("3V3", "—"), ("GND", "GND"), ("VIN 5V", "5V"), ("GND", "GND"),
], GREEN)

# Legend
d.rounded_rectangle((780, 760, 1540, 1180), radius=24, fill=CARD, outline="#DADCE0", width=2)
d.text((812, 784), "Kontrak Topik MQTT", font=font(24, True), fill=INK)
topics = [
    ("aeroguard/room/smoke", "publish 2 s · Node 1", BLUE),
    ("aeroguard/room/climate", "publish 3 s · Node 2", GREEN),
    ("aeroguard/room/control/fan", "subscribe · Node 2", PURPLE),
    ("aeroguard/room/control/siren", "subscribe · Node 2", RED),
    ("aeroguard/room/status", "LWT online/offline", ORANGE),
]
y = 840
for t, note, c in topics:
    d.ellipse((812, y + 7, 824, y + 19), fill=c)
    d.text((840, y), t, font=font(18, True), fill=INK)
    d.text((840, y + 22), note, font=font(15), fill=MUTED)
    y += 52

img.save("schematic_pinout.png")
print("schematic_pinout.png written")
