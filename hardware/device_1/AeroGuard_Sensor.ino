/*
 * AeroGuard — Device 1 (Sensor Node) + Kalibrasi Stabil (Lokal)
 * ==============================================================
 * Board: ESP32 DevKitC V4 (WROOM-32D)
 * Hardware:
 *   MQ-2       -> GPIO 34   (ADC1)
 *   MQ-135     -> GPIO 35   (ADC1)
 *   DHT22      -> GPIO 4
 *   LED merah  -> GPIO 5
 *   LED kuning -> GPIO 26
 *   LED putih  -> GPIO 25
 */

#include "DHT.h"

// ===========================================================================
// 1. DEFINISI PIN HARDWARE
// ===========================================================================
#define MQ2_PIN     34
#define MQ135_PIN   35
#define DHTPIN      4
#define DHTTYPE     DHT22

#define LED_MERAH   5
#define LED_KUNING  26
#define LED_PUTIH   25

// ===========================================================================
// 2. KALIBRASI & THRESHOLD
// ===========================================================================
const int OFFSET_WASPADA_MQ2   = 350;
const int OFFSET_BAHAYA_MQ2    = 1000;
const int OFFSET_WASPADA_MQ135 = 300;
const int OFFSET_BAHAYA_MQ135  = 750;
const int HYSTERESIS           = 40;    // Mencegah LED kedip di batas ambang 

const unsigned long WARMUP_MS  = 20000; // 20 detik warm-up awal
const unsigned long PRINT_MS   = 2000;  // Interval tampil di Serial Monitor
const int FILTER_SAMPLES       = 20;    // Rata-rata 20 sampel (anti-noise)

// ===========================================================================
// 3. STATE & FILTER
// ===========================================================================
DHT dht(DHTPIN, DHTTYPE);

int baselineMQ2   = 0;
int baselineMQ135 = 0;
int currentState  = 0; // 0 = AMAN, 1 = WASPADA, 2 = BAHAYA

struct MovingAverage {
  int buf[FILTER_SAMPLES] = {0};
  int index = 0;
  int filled = 0;

  int push(int value) {
    buf[index] = value;
    if (filled < FILTER_SAMPLES) filled++;
    index = (index + 1) % FILTER_SAMPLES;
    long sum = 0;
    for (int i = 0; i < filled; i++) sum += buf[i];
    return (int)(sum / filled);
  }
};

MovingAverage smokeFilter;
MovingAverage coFilter;

unsigned long lastPrint = 0;

// ===========================================================================
// 4. FUNGSI LED
// ===========================================================================
void setLed(bool merah, bool kuning, bool putih) {
  digitalWrite(LED_MERAH, merah ? HIGH : LOW);
  digitalWrite(LED_KUNING, kuning ? HIGH : LOW);
  digitalWrite(LED_PUTIH, putih ? HIGH : LOW);
}

void ledTest() {
  digitalWrite(LED_PUTIH, HIGH);  delay(400); digitalWrite(LED_PUTIH, LOW);
  digitalWrite(LED_KUNING, HIGH); delay(400); digitalWrite(LED_KUNING, LOW);
  digitalWrite(LED_MERAH, HIGH);  delay(400); digitalWrite(LED_MERAH, LOW);
}

// ===========================================================================
// 5. SETUP
// ===========================================================================
void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\n=== AeroGuard — Monitoring & Kalibrasi Otomatis (Lokal) ===");

  pinMode(MQ2_PIN, INPUT);
  pinMode(MQ135_PIN, INPUT);
  pinMode(LED_MERAH, OUTPUT);
  pinMode(LED_KUNING, OUTPUT);
  pinMode(LED_PUTIH, OUTPUT);
  analogReadResolution(12);

  dht.begin();
  ledTest();

  // --- Fase Warm-up 20 detik (LED putih berkedip pelan) ---
  Serial.println("⏳ Memanaskan sensor (warm-up 20 detik)...");
  unsigned long start = millis();
  unsigned long lastBlink = 0;
  bool blink = false;

  while (millis() - start < WARMUP_MS) {
    if (millis() - lastBlink >= 500) {
      lastBlink = millis();
      blink = !blink;
      digitalWrite(LED_PUTIH, blink ? HIGH : LOW);
    }
    delay(10);
  }
  digitalWrite(LED_PUTIH, LOW);

  // --- Auto-baseline: rata-rata 20 sampel udara bersih ---
  long totalMQ2 = 0;
  long totalMQ135 = 0;
  for (int i = 0; i < 20; i++) {
    int r2 = analogRead(MQ2_PIN);
    int r135 = analogRead(MQ135_PIN);
    totalMQ2 += r2;
    totalMQ135 += r135;
    smokeFilter.push(r2);
    coFilter.push(r135);
    delay(50);
  }
  baselineMQ2   = totalMQ2 / 20;
  baselineMQ135 = totalMQ135 / 20;

  Serial.println("✅ Kalibrasi selesai!");
  Serial.printf("   Baseline MQ-2   : %d  (Waspada > %d | Bahaya > %d)\n",
                baselineMQ2,
                baselineMQ2 + OFFSET_WASPADA_MQ2,
                baselineMQ2 + OFFSET_BAHAYA_MQ2);
  Serial.printf("   Baseline MQ-135 : %d  (Waspada > %d | Bahaya > %d)\n",
                baselineMQ135,
                baselineMQ135 + OFFSET_WASPADA_MQ135,
                baselineMQ135 + OFFSET_BAHAYA_MQ135);
  Serial.println("===========================================================");
}

// ===========================================================================
// 6. LOOP
// ===========================================================================
void loop() {
  // 1. Baca & haluskan nilai ADC kedua sensor gas
  int smoke = smokeFilter.push(analogRead(MQ2_PIN));
  int co    = coFilter.push(analogRead(MQ135_PIN));

  // 2. Hitung ambang batas dari baseline terkunci
  int batasWaspadaMQ2   = baselineMQ2 + OFFSET_WASPADA_MQ2;
  int batasBahayaMQ2    = baselineMQ2 + OFFSET_BAHAYA_MQ2;
  int batasWaspadaMQ135 = baselineMQ135 + OFFSET_WASPADA_MQ135;
  int batasBahayaMQ135  = baselineMQ135 + OFFSET_BAHAYA_MQ135;

  // 3. Evaluasi status dengan histeresis agar LED tidak kedip liar
  if (smoke > batasBahayaMQ2 || co > batasBahayaMQ135) {
    currentState = 2; // BAHAYA
  } else if (currentState == 2 &&
             (smoke > batasBahayaMQ2 - HYSTERESIS || co > batasBahayaMQ135 - HYSTERESIS)) {
    currentState = 2;
  } else if (smoke > batasWaspadaMQ2 || co > batasWaspadaMQ135) {
    currentState = 1; // WASPADA
  } else if (currentState == 1 &&
             (smoke > batasWaspadaMQ2 - HYSTERESIS || co > batasWaspadaMQ135 - HYSTERESIS)) {
    currentState = 1;
  } else {
    currentState = 0; // AMAN
  }

  // 4. Kontrol 3 LED
  if (currentState == 2) {
    setLed(true, false, false);
  } else if (currentState == 1) {
    setLed(false, true, false);
  } else {
    setLed(false, false, true);
  }

  // 5. Tampilkan ke Serial Monitor setiap 2 detik
  if (millis() - lastPrint >= PRINT_MS) {
    lastPrint = millis();

    float suhu = dht.readTemperature();
    float kelembaban = dht.readHumidity();
    float voltMQ2 = (smoke / 4095.0) * 3.3;
    float voltMQ135 = (co / 4095.0) * 3.3;

    if (isnan(suhu) || isnan(kelembaban)) {
      Serial.println("⚠️ Gagal membaca data dari sensor DHT22!");
    } else {
      Serial.printf("🌡️ Suhu: %.1f °C | 💧 Kelembaban: %.1f %%\n", suhu, kelembaban);
    }

    Serial.printf("💨 MQ-2   ADC: %d (%.2f V) [Base: %d] -> %s\n",
                  smoke, voltMQ2, baselineMQ2,
                  (smoke > batasBahayaMQ2) ? "🔴 BAHAYA" :
                  (smoke > batasWaspadaMQ2) ? "🟡 WASPADA" : "⚪ Aman");

    Serial.printf("🍃 MQ-135 ADC: %d (%.2f V) [Base: %d] -> %s\n",
                  co, voltMQ135, baselineMQ135,
                  (co > batasBahayaMQ135) ? "🔴 BAHAYA" :
                  (co > batasWaspadaMQ135) ? "🟡 WASPADA" : "⚪ Aman");

    Serial.println("-----------------------------------------------------------");
  }

  delay(10);
}