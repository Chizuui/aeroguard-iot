#include "DHT.h"

// Definisi Pin Sensor
#define MQ2_PIN     34
#define MQ135_PIN   35
#define DHTPIN      4
#define DHTTYPE     DHT22

// Definisi Pin LED
#define LED_MERAH   5
#define LED_KUNING  26
#define LED_PUTIH   25

DHT dht(DHTPIN, DHTTYPE);

// Variabel Kalibrasi Otomatis
int baselineMQ2   = 0;
int baselineMQ135 = 0;

// Margin kenaikan ADC dari udara bersih untuk memicu LED
const int OFFSET_WASPADA_MQ2   = 350;  // ~600 + 350 = 950
const int OFFSET_BAHAYA_MQ2    = 1000; // ~600 + 1000 = 1600
const int OFFSET_WASPADA_MQ135 = 300;  // ~345 + 300 = 645
const int OFFSET_BAHAYA_MQ135  = 750;  // ~345 + 750 = 1095

void setup() {
  Serial.begin(115200);
  pinMode(MQ2_PIN, INPUT);
  pinMode(MQ135_PIN, INPUT);
  pinMode(LED_MERAH, OUTPUT);
  pinMode(LED_KUNING, OUTPUT);
  pinMode(LED_PUTIH, OUTPUT);
  
  dht.begin();

  // 1. Tes LED berurutan saat start-up
  digitalWrite(LED_PUTIH, HIGH);  delay(400); digitalWrite(LED_PUTIH, LOW);
  digitalWrite(LED_KUNING, HIGH); delay(400); digitalWrite(LED_KUNING, LOW);
  digitalWrite(LED_MERAH, HIGH);  delay(400); digitalWrite(LED_MERAH, LOW);

  // 2. Fase Warm-Up 15 detik (LED Putih kedip pelan sebagai indikator kalibrasi)
  Serial.println("⏳ Memanaskan sensor (Warm-up 15 detik)...");
  for (int i = 0; i < 15; i++) {
    digitalWrite(LED_PUTIH, HIGH);
    delay(500);
    digitalWrite(LED_PUTIH, LOW);
    delay(500);
  }

  // 3. Ambil rata-rata udara bersih (Auto-Baseline)
  long totalMQ2 = 0;
  long totalMQ135 = 0;
  for (int i = 0; i < 10; i++) {
    totalMQ2 += analogRead(MQ2_PIN);
    totalMQ135 += analogRead(MQ135_PIN);
    delay(100);
  }
  baselineMQ2 = totalMQ2 / 10;
  baselineMQ135 = totalMQ135 / 10;

  Serial.println("✅ Kalibrasi Selesai!");
  Serial.print("   Baseline MQ-2   : "); Serial.println(baselineMQ2);
  Serial.print("   Baseline MQ-135 : "); Serial.println(baselineMQ135);
  Serial.println("=================================================");
}

void loop() {
  // 1. Baca Sensor DHT22
  float kelembaban = dht.readHumidity();
  float suhu = dht.readTemperature();

  // 2. Baca Sensor MQ-2 & MQ-135
  int mq2Raw = analogRead(MQ2_PIN);
  float teganganMQ2 = (mq2Raw / 4095.0) * 3.3;

  int mq135Raw = analogRead(MQ135_PIN);
  float teganganMQ135 = (mq135Raw / 4095.0) * 3.3;

  // Hitung batas dinamis berdasarkan hasil kalibrasi
  int batasWaspadaMQ2   = baselineMQ2 + OFFSET_WASPADA_MQ2;
  int batasBahayaMQ2    = baselineMQ2 + OFFSET_BAHAYA_MQ2;
  int batasWaspadaMQ135 = baselineMQ135 + OFFSET_WASPADA_MQ135;
  int batasBahayaMQ135  = baselineMQ135 + OFFSET_BAHAYA_MQ135;

  // 3. Tampilkan Hasil DHT22
  if (isnan(kelembaban) || isnan(suhu)) {
    Serial.println("⚠️ Gagal membaca data dari sensor DHT22!");
  } else {
    Serial.print("🌡️ Suhu: ");
    Serial.print(suhu, 1);
    Serial.print(" °C | 💧 Kelembaban: ");
    Serial.print(kelembaban, 1);
    Serial.println(" %");
  }

  // 4. Tampilkan Hasil MQ-2
  Serial.print("💨 MQ-2   ADC: ");
  Serial.print(mq2Raw);
  Serial.print(" (");
  Serial.print(teganganMQ2, 2);
  Serial.print(" V) -> ");
  if (mq2Raw > batasBahayaMQ2) Serial.println("🔴 BAHAYA");
  else if (mq2Raw > batasWaspadaMQ2) Serial.println("🟡 WASPADA");
  else Serial.println("⚪ Aman");

  // 5. Tampilkan Hasil MQ-135
  Serial.print("🍃 MQ-135 ADC: ");
  Serial.print(mq135Raw);
  Serial.print(" (");
  Serial.print(teganganMQ135, 2);
  Serial.print(" V) -> ");
  if (mq135Raw > batasBahayaMQ135) Serial.println("🔴 BAHAYA");
  else if (mq135Raw > batasWaspadaMQ135) Serial.println("🟡 WASPADA");
  else Serial.println("⚪ Aman");

  // 6. Kontrol 3 LED Gabungan
  if (mq2Raw > batasBahayaMQ2 || mq135Raw > batasBahayaMQ135) {
    digitalWrite(LED_MERAH, HIGH);
    digitalWrite(LED_KUNING, LOW);
    digitalWrite(LED_PUTIH, LOW);
  } else if (mq2Raw > batasWaspadaMQ2 || mq135Raw > batasWaspadaMQ135) {
    digitalWrite(LED_MERAH, LOW);
    digitalWrite(LED_KUNING, HIGH);
    digitalWrite(LED_PUTIH, LOW);
  } else {
    digitalWrite(LED_MERAH, LOW);
    digitalWrite(LED_KUNING, LOW);
    digitalWrite(LED_PUTIH, HIGH);
  }

  Serial.println("-------------------------------------------------");
  delay(2000); 
}