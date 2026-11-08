
#include <Wire.h>
#include <Adafruit_AHTX0.h>
#include <BH1750.h>


// Konfigurasi pin
#define SDA_PIN 21
#define SCL_PIN 22
#define SOIL_PIN 34

// Objek sensor
Adafruit_AHTX0 aht;
BH1750 lightMeter;

void setup() {
  Serial.begin(115200);
  delay(1000);

  Wire.begin(SDA_PIN, SCL_PIN);

  Serial.println("GERMINATION CHAMBER");
  Serial.println("Initializing sensors...");

  // Inisialisasi AHT20
  if (!aht.begin()) {
    Serial.println("ERROR: AHT20 tidak ditemukan!");
  } else {
    Serial.println("AHT20: OK");
  }

  // Inisialisasi BH1750
  if (lightMeter.begin(BH1750::CONTINUOUS_HIGH_RES_MODE)) {
    Serial.println("BH1750: OK");
  } else {
    Serial.println("ERROR: BH1750 tidak ditemukan!");
  }

  // ADC ESP32
  analogReadResolution(12);
  analogSetPinAttenuation(SOIL_PIN, ADC_11db);
}

void loop() {
  // Membaca AHT20
  sensors_event_t humidity, temp;
  aht.getEvent(&humidity, &temp);

  // Membaca BH1750
  float lux = lightMeter.readLightLevel();

  // Membaca Soil Moisture
  int soilRaw = analogRead(SOIL_PIN);

  Serial.println("\n========== SENSOR DATA ==========");

  Serial.print("Temperature : ");
  Serial.print(temp.temperature);
  Serial.println(" °C");

  Serial.print("Humidity    : ");
  Serial.print(humidity.relative_humidity);
  Serial.println(" %");

  Serial.print("Light       : ");
  Serial.print(lux);
  Serial.println(" lux");

  Serial.print("Soil Raw    : ");
  Serial.println(soilRaw);

  Serial.println("=================================");

  delay(2000);
}
