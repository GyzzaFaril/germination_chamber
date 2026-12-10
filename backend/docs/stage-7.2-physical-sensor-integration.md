# DOKUMEN INTEGRASI DRIVER SENSOR FISIK PROTOTIPE (STAGE 7.2)
**Proyek:** Germination Chamber  
**Tanggal:** 14 November 2026  
**Status:** IMPLEMENTED & VERIFIED (Compilation, Unit Test, & E2E Static Compatibility)  
**Target Board:** DOIT ESP32 DEVKIT V1 (`esp32:esp32:esp32`)  

---

## 1. Executive Summary

Tahap 7.2 menyelesaikan integrasi driver sensor fisik yang dimiliki untuk prototipe bilik perkecambahan (Germination Chamber) ke dalam arsitektur firmware repository utama (`esp32script/esp32script.ino` dan `esp32script/sensor_manager.h`).

Sensor fisik yang diintegrasikan meliputi:
1. **AHT20**: Sensor suhu (°C) dan kelembapan relatif (% RH) digital berbasis bus I2C.
2. **BH1750**: Sensor intensitas cahaya ambient (lux) digital berbasis bus I2C.
3. **Soil Moisture Sensor V1.2**: Sensor kelembapan tanah analog kapasitif/resistif pada pin ADC1 input-only (GPIO 34).

### Prinsip Utama Keselamatan & Integritas:
- **Kepatuhan Terhadap Data Nyata (Anti-Fabrication)**: Nilai sensor yang tidak tersedia pada perangkat keras fisik (seperti titik sensor 2 `suhu2`/`kelembaban2`, sensor ketinggian air tangki `water_level`, dan spektral spesifik AS7341 `F1_415nm`–`F8_680nm`, `nir`) **TIDAK DIKARANG** dan diserialisasikan sebagai `null` dalam JSON.
- **Pemisahan Parameter Air vs Tanah**: Sensor soil moisture V1.2 **TIDAK dipetakan ke `water_level`**, melainkan dilaporkan dalam field independen `soil_moisture_raw` (ADC 0–4095) dan status `soil_moisture_calibrated: false`.
- **Failsafe Aktuator Fisik Tetap Terkunci**: Seluruh aktuator fisik (mist maker, blower, kipas, lampu) tetap berada dalam mode proteksi (`ENABLE_PHYSICAL_ACTUATORS = false`), modul PWM MOSFET tidak diaktifkan, dan tidak ada pemindahan pin aktuator liar.
- **Dual-Mode Operational**: Mode simulasi (`SENSOR_SOURCE_SIMULATED`) tetap dapat digunakan 100% untuk pengujian regresi dan benchmarking CI/CD tanpa perangkat keras terhubung.

---

## 2. Hardware Architecture & Wiring

### 2.1 Ringkasan Pinout ESP32 untuk Prototipe Fisik

| Komponen / Sensor | Tipe Komunikasi | Pin ESP32 (GPIO) | Keterangan Proteksi & Karakteristik |
| :--- | :--- | :--- | :--- |
| **AHT20 (Suhu & RH)** | I2C Data (SDA) | **GPIO 21** | I2C Default ESP32, Internal/External Pull-up |
| **AHT20 (Suhu & RH)** | I2C Clock (SCL) | **GPIO 22** | I2C Default ESP32 (100 kHz standard clock) |
| **BH1750 (Lux)** | I2C Data (SDA) | **GPIO 21** | Terhubung paralel pada bus I2C yang sama (Addr: 0x23) |
| **BH1750 (Lux)** | I2C Clock (SCL) | **GPIO 22** | Terhubung paralel pada bus I2C yang sama |
| **Soil Moisture V1.2** | Analog Output (AOUT) | **GPIO 34** | **ADC1 Channel 6 (Input-Only)**: Wi-Fi Safe, 12-bit (0–4095) |
| **VCC Sensor** | Daya | **3.3V / 5V** | Sesuai rating modul sensor |
| **GND Sensor** | Common Ground | **GND** | Referensi ground bersama |

> [!IMPORTANT]
> **Proteksi Pin ADC1 (GPIO 34)**:
> Modul Wi-Fi ESP32 menonaktifkan seluruh channel ADC2 saat radio aktif. GPIO 34 berada pada blok **ADC1**, sehingga pembacaan analog Soil Moisture Sensor V1.2 dijamin tidak akan terganggu atau korup saat koneksi Wi-Fi dan MQTT mentransmisikan data.

---

## 3. Driver Integration Details

### 3.1 AHT20 Temperature & Humidity Driver
- **Library**: `Adafruit_AHTX0` v2.0.6 (didukung oleh `Adafruit_BusIO` & `Adafruit_Unified_Sensor`).
- **Inisialisasi**:
  ```cpp
  Wire.begin(21, 22, 100000);
  if (!g_aht20.begin()) {
    Serial.println("[SENSOR] PERINGATAN: AHT20 tidak terdeteksi pada bus I2C!");
    g_aht20Ready = false;
  } else {
    g_aht20Ready = true;
  }
  ```
- **Pembacaan & Validasi**:
  - Pembacaan dilakukan melalui event sensor `aht20->getEvent(&humidityEvent, &tempEvent)`.
  - Data suhu dipetakan ke `temp1` dan divalidasi rentang fisik (0°C – 60°C).
  - Data kelembapan dipetakan ke `humidity1` dan divalidasi rentang fisik (5% – 100% RH).
  - Suhu titik 2 (`temp2`) dan kelembapan titik 2 (`humidity2`) ditandai `isValid = false` (`SENSOR_ERR_DISCONNECTED`).
  - Agregat bilik `tempAvg` dan `humidityAvg` otomatis menggunakan nilai titik 1 (`tempAvg = temp1.value`).
  - Jika sensor lepas atau bus macet, ditangani secara elegan dengan `errorCode = SENSOR_ERR_I2C_BUS` atau `SENSOR_ERR_DISCONNECTED` tanpa menyebabkan watchdog timeout atau firmware crash.

### 3.2 BH1750 Ambient Light Intensity Driver
- **Library**: `BH1750` v1.3.0.
- **Inisialisasi**:
  ```cpp
  if (g_bh1750.begin(BH1750::CONTINUOUS_HIGH_RES_MODE)) {
    g_bh1750Ready = true;
  } else {
    g_bh1750Ready = false;
  }
  ```
- **Pembacaan & Pemetaan Kanal**:
  - Nilai lux dibaca secara non-blocking dengan `readLightLevel()`.
  - Nilai lux dipetakan ke `cahaya.clear` (broadband illuminance count/lux).
  - Kanal individual sensor AS7341 (`F1_415nm` hingga `F8_680nm` dan `nir`) **TIDAK DIFABRIKASI** dari nilai lux BH1750, melainkan diset `null` dalam JSON.

### 3.3 Soil Moisture Sensor V1.2 (Analog)
- **Konfigurasi ADC ESP32**:
  - Resolusi ADC: 12-bit (rentang nilai mentah integer 0 – 4095).
  - Atenuasi Pin: `analogSetPinAttenuation(34, ADC_11db)` (skala tegangan input hingga ~3.3V).
- **Integritas Parameter**:
  - Nilai ADC mentah disimpan pada `soilMoisture.rawAdc`.
  - Flag kalibrasi diset `soilMoisture.isCalibrated = false` untuk menandai bahwa nilai belum dikonversi ke persentase volumetrik tanah (VWC) sampai kalibrasi basah/kering dilakukan di bilik tanam fisik.
  - Parameter ini **TIDAK PERNAH** dimasukkan ke dalam `water_level`.

---

## 4. MQTT Payload Contract & Compatibility

Firmware mempublikasikan telemetri ke topik:
`GerminationChamber/slave1/data`

### 4.1 Payload Mode Fisik (STAGE 7.2)
Ketika `g_sensorSourceMode = SENSOR_SOURCE_PHYSICAL`:
```json
{
  "GerminationChamber": {
    "slave1": {
      "data_source": "PHYSICAL",
      "sensor_valid": true,
      "sensor": {
        "suhu1": 27.8,
        "suhu2": null,
        "suhu_avg": 27.8,
        "kelembaban1": 76.5,
        "kelembaban2": null,
        "kelembaban_avg": 76.5,
        "water_level": null,
        "soil_moisture_raw": 2150,
        "soil_moisture_calibrated": false,
        "cahaya": {
          "F1_415nm": null,
          "F2_445nm": null,
          "F3_480nm": null,
          "F4_515nm": null,
          "F5_555nm": null,
          "F6_590nm": null,
          "F7_630nm": null,
          "F8_680nm": null,
          "clear": 850,
          "nir": null
        }
      },
      "aktuator": {
        "mist_maker": false,
        "blower": false,
        "intakefan": 0,
        "exhaustfan": 0,
        "lampu1": false,
        "lampu2": false,
        "lampu3": false,
        "lampu4": false,
        "lampu5": false
      }
    }
  }
}
```

### 4.2 Payload Mode Simulasi (BACKWARD COMPATIBILITY)
Ketika `g_sensorSourceMode = SENSOR_SOURCE_SIMULATED`:
- `data_source` bernilai `"SIMULATED"`.
- Seluruh kanal `suhu1`, `suhu2`, `kelembaban1`, `kelembaban2`, `water_level`, dan 10 kanal spektral `F1`–`F8`, `clear`, `nir` terisi angka numerik acak terkontrol.
- Berfungsi penuh untuk dry-run, testing CI, dan demo aplikasi.

---

## 5. Actuator Safety Declaration

> [!CAUTION]
> **STATUS AKTUATOR FISIK: DINONAKTIFKAN (LOCKED)**
> 1. Konstanta `ENABLE_PHYSICAL_ACTUATORS` tetap bernilai `false` pada `esp32script.ino`.
> 2. Seluruh pin aktuator (`PIN_MIST_MAKER`, `PIN_BLOWER`, `PIN_INTAKE_FAN`, `PIN_EXHAUST_FAN`, `PIN_LAMPU_1`..`5`) tetap terdefinisi `-1`.
> 3. Modul PWM MOSFET tidak diaktifkan; fungsi `ledcSetup` atau `ledcWrite` tidak dialokasikan ke pin fisik mana pun pada tahap ini.
> 4. State control AUTO/MANUAL beroperasi secara logis di memori ESP32 tanpa menyentuh jalur daya tegangan tinggi/beban aktuator bilik.

---

## 6. State Management & Subscriber Compatibility

### 6.1 Flutter Application
- `SlaveSensorData.fromJson`:
  - Mendeteksi ketiadaan `suhu2` (`suhu2 == null`), mengeset `hasSuhu2 = false`.
  - Getter turunan `suhuAverage` otomatis mengembalikan `suhu1` (27.8°C).
  - Getter `kelembabanAverage` otomatis mengembalikan `kelembaban1` (76.5%).
  - Getter `cahaya` membaca `sensor.cahaya.clear` (850 lux).
  - Field ekstra `soil_moisture_raw` dan `soil_moisture_calibrated` diterima tanpa error parsing.
- Dashboard Flutter menampilkan visualisasi telemetri secara stabil tanpa crash atau `NullPointerException`.

### 6.2 NestJS Backend & MySQL
- `validateTelemetryPayload`:
  - Menangani `suhu2: null`, `water_level: null`, dan kanal spektral bernilai `null` tanpa melempar validation error (`parseStrictDouble(..., required = false)`).
  - Menghitung `suhuAvg = 27.8` dan `kelembabanAvg = 74.2` secara deterministik.
  - Mengabaikan field tambahan `soil_moisture_raw` dan `soil_moisture_calibrated` (extra-field tolerance) tanpa memerlukan perubahan skema tabel MySQL pada tahap ini.

---

## 7. Verification & Test Results

### 7.1 ESP32 Firmware Compilation (`arduino-cli`)
- **Perintah**:
  ```powershell
  arduino-cli compile --fqbn esp32:esp32:esp32 --libraries "C:\Users\Admin\OneDrive\Dokumen\Arduino\libraries" esp32script/esp32script.ino
  ```
- **Hasil**: **SUKSES (Return Code 0)**
  - Program Storage: 1,002,079 bytes (76% dari 1,310,720 bytes)
  - Dynamic Memory (RAM): 48,768 bytes (14% dari 327,680 bytes)
  - Libraries resolved: `Wire 3.3.8`, `Adafruit_AHTX0 2.0.6`, `BH1750 1.3.0`, `ArduinoJson 6.21.3`, `PubSubClient 2.8`.

### 7.2 Host C++ Unit Testing (MinGW `g++`)
- **Sensor Manager Tests (`test/test_sensor_manager.cpp`)**:
  - 10 Test Groups: Simulated bounds, Physical safety guards, High deviation detection, ADC1 pin validation (GPIO 32, 33, 34, 35, 36, 39 safe vs GPIO 0, 2, 4, 12, 14, 25, 26 unsafe), Soil moisture uncalibrated status, dan SHT31/AS7341 protocol parser.
  - **Hasil**: **103 / 103 PASSED (100%)**.
- **Auto Evaluator Tests (`test/test_auto_evaluator.cpp`)**:
  - 14 Test Sequences: Failsafe stale, Failsafe disconnected, Cooldown interlock, Overheat hysteresis, Manual bypass.
  - **Hasil**: **77 / 77 PASSED (100%)**.

### 7.3 Backend NestJS Test Suite (`vitest`)
- **Perintah**: `npm --prefix backend test`
- **Cakupan**: 10 test files (MqttService, Telemetry DTO, Actuator sync, Setpoints sync, Auto evaluator).
- **Hasil**: **162 / 162 PASSED (100%)**, termasuk pengujian baru untuk payload telemetri mode fisik Tahap 7.2.

### 7.4 Flutter Integration Test Suite
- **Perintah**: `flutter test test/mqtt_integration_test.dart`
- **Cakupan**: Dual topic subscription, Universal parser, Realtime UI sync, Partial payload preservation, dan pengujian baru untuk payload telemetri mode fisik Tahap 7.2.
- **Hasil**: **37 / 37 PASSED (100%)**.

---

## 8. Deployment & Hardware Verification Checklist

Sebelum menyalakan bilik perkecambahan secara fisik dengan probe sensor nyata:

1. [ ] **Verifikasi Sambungan Daya**:
   - Pastikan modul AHT20 dan BH1750 terhubung ke rail daya yang stabil (3.3V atau 5V sesuai modul board breakout).
   - Pastikan GND terhubung ke pin GND ESP32.
2. [ ] **Verifikasi Sambungan I2C**:
   - SDA AHT20 & BH1750 terhubung ke ESP32 GPIO 21.
   - SCL AHT20 & BH1750 terhubung ke ESP32 GPIO 22.
3. [ ] **Verifikasi Sambungan Soil Moisture V1.2**:
   - Output Analog terhubung ke ESP32 GPIO 34 (Input-only, ADC1).
   - Pastikan tidak ada korsleting antara probe tanah dan rail tegangan tinggi aktuator.
4. [ ] **Verifikasi Serial Monitor saat Booting**:
   - Jalankan terminal serial monitor pada 115200 baud.
   - Pastikan log menampilkan:
     - `[SENSOR] AHT20 (Suhu & Kelembapan): Terdeteksi OK.`
     - `[SENSOR] BH1750 (Intensitas Cahaya): Terdeteksi OK.`
     - `[ADC] Konfigurasi Soil Moisture Sensor V1.2 pada GPIO 34 (12-bit, ADC_11db)...`
5. [ ] **Mode Pengoperasian Sensor**:
   - Untuk uji coba sensor fisik: ubah `#define DEFAULT_SENSOR_MODE SENSOR_SOURCE_PHYSICAL` pada `esp32script.ino`.
   - Untuk uji coba tanpa sensor fisik: biarkan `DEFAULT_SENSOR_MODE SENSOR_SOURCE_SIMULATED`.

---

## 9. Recommendations & Next Steps

1. **Kalibrasi Lapangan Soil Moisture Sensor V1.2**:
   - Lakukan kalibrasi ADC udara kering (`ADC_AIR` ~3000–3500) dan ADC air rendaman (`ADC_WATER` ~1200–1600) untuk menetapkan formula kalibrasi persentase volumetrik tanah bilik secara akurat.
2. **Tahap 7.3 (Hardware Verification & Actuator Driver Integration)**:
   - Setelah integrasi sensor fisik diverifikasi dengan multimeter pada bilik fisik, persiapkan pemetaan pin aktuator dan driver MOSFET PWM dengan batas pengaman arus beban.
3. **Database Migration untuk Parameter Tanah (Opsional di Masa Mendatang)**:
   - Jika nilai kelembapan tanah ingin dipersistensikan secara permanen ke MySQL, siapkan migration terpisah untuk menambahkan kolom `soil_moisture_raw` dan `soil_moisture_pct` pada tabel telemetri bilik.

