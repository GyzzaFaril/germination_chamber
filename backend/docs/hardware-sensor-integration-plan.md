# Rencana Integrasi Sensor dan Matriks Kompatibilitas Hardware (Tahap 6A)

**Proyek:** Germination Chamber  
**Dokumen:** `backend/docs/hardware-sensor-integration-plan.md`  
**Status:** Audit Kesiapan Hardware & Perencanaan Integrasi Sensor  
**Target Komponen:** Firmware ESP32, Sensor Mikroklimat, Sensor Spektral, Sensor Level Air, Safety Guard  
**Tanggal:** 25 Oktober 2026  
**Auditor:** AI Systems Architect & Embedded IoT Specialist  

---

## 1. Ringkasan Eksekutif & Batasan Keselamatan

Tahap 6A bertujuan mempersiapkan integrasi sensor fisik pada mikrokontroler ESP32 tanpa mengaktifkan output fisik aktuator (relay, motor, blower, humidifier, lampu) maupun membaca pin hardware tanpa konfirmasi skema resmi.

### Batasan Keselamatan Fisik Tahap 6A:
1. **Aktuator Tetap Terkunci (`ENABLE_PHYSICAL_ACTUATORS = false`):**
   - Seluruh pin aktuator (`PIN_MIST_MAKER`, `PIN_BLOWER`, `PIN_INTAKE_FAN`, `PIN_EXHAUST_FAN`, `PIN_LAMPU_1..5`) tetap bernilai `-1`.
   - Tidak ada pin GPIO yang dikonfigurasi sebagai `OUTPUT` atau dialiri arus listrik.
2. **Perlindungan Sensor Fisik Belum Terverifikasi (*Safety Guard*):**
   - Fungsi `readPhysicalSensorsSafely()` diimplementasikan dengan pengawal (*guard*) yang mengembalikan `isValid = false` dan kode kesalahan `SENSOR_ERR_UNVERIFIED_HARDWARE`.
   - Firmware tidak mengakses bus I2C atau pin analog secara acak sebelum model sensor, alamat I2C, dan pemetaan pin diverifikasi oleh pengguna.
3. **Pemisahan Tegas Data Simulasi vs Fisik:**
   - Setiap paket pembacaan sensor diberi label eksplisit `dataSource: SENSOR_SOURCE_SIMULATED` atau `SENSOR_SOURCE_PHYSICAL`.
   - Metadata ini dipublikasikan pada payload MQTT (`slave1.data_source = "SIMULATED"`), mencegah data tiruan disalahartikan sebagai kondisi fisik riil di bilik.
4. **Preservasi Evaluator AUTO:**
   - Evaluator AUTO hanya mengonsumsi data yang valid dan masih segar ($t_{\text{elapsed}} \le 30.000\text{ ms}$).
   - Data fisik yang belum terverifikasi secara otomatis memicu failsafe safe-state (Mist Maker OFF, Blower OFF, Kipas 20%).

---

## 2. Matriks Kompatibilitas Hardware & Sensor

Berdasarkan audit komparatif terhadap kode sumber ([`esp32script/esp32script.ino`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino)), schema database ([`backend/src/database/migrations/001_initial_schema.sql`](file:///c:/Test%20flutter/germination_chamber/backend/src/database/migrations/001_initial_schema.sql)), library Arduino CLI, dan dokumen arsitektur, berikut adalah matriks status setiap komponen sensor:

| Komponen Sensor | Model / IC | Antarmuka Fisik | Pin ESP32 Terkait | Tegangan & Pull-Up | Library Arduino | Rentang Valid & Satuan | Status Verifikasi |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Suhu & Kelembapan Titik 1** | Sensirion **SHT31-D** | I2C (Alamat `0x44` default ADDR=GND) | GPIO 21 (SDA), GPIO 22 (SCL) | 3.3V DC, butuh pull-up 4.7kΩ ke 3.3V | `Adafruit_SHT31` / Wire.h | -40.0 s.d. 125.0 °C; 0.0 s.d. 100.0 % RH | `[DOKUMENTASI]`<br>`[MEMBUTUHKAN KONFIRMASI PENGGUNA]` (Alamat & pin) |
| **Suhu & Kelembapan Titik 2** | Sensirion **SHT31-D** | I2C (Alamat `0x45` ADDR=VCC) | Berbagi bus I2C (GPIO 21/22) | 3.3V DC, pin ADDR dihubungkan ke 3.3V | `Adafruit_SHT31` / Wire.h | -40.0 s.d. 125.0 °C; 0.0 s.d. 100.0 % RH | `[DOKUMENTASI]`<br>`[MEMBUTUHKAN KONFIRMASI PENGGUNA]` (Jumper pin ADDR) |
| **Sensor Spektral (10 Kanal)** | AMS OSRAM **AS7341** | I2C (Alamat tetap `0x39`) | Berbagi bus I2C (GPIO 21/22) | 3.3V DC (modul breakout dengan LDO/regulator) | `Adafruit_AS7341` / Wire.h | 0 s.d. 65535 (Raw ADC counts, Clear & NIR) | `[DOKUMENTASI]`<br>`[MEMBUTUHKAN KONFIRMASI PENGGUNA]` (Breakout model) |
| **Sensor Level Air Reservoir** | *Belum terverifikasi* (Kapasitif / Resistif / Pelampung) | Analog ADC atau Digital GPIO | Belum ditetapkan (`PIN_WATER_LEVEL = -1`) | 3.3V DC (ESP32 ADC maks 3.3V) | Core Arduino `analogRead` | 0 s.d. 100 % (Level tangki reservoir air) | `[MEMBUTUHKAN KONFIRMASI PENGGUNA]` (Model, Pin ADC & Kurva Kalibrasi) |
| **Sensor Kualitas Air 6-in-1** | Modbus RS485 (pH, EC, Sal, TDS, Temp, N) | UART Serial2 via Transceiver RS485 (MAX485 / SP3485) | Belum ada di kode firmware saat ini | 5V / 12V probe eksternal, 3.3V logic level UART | Belum terpasang | pH 0-14, EC 0-20000 uS/cm | `[DOKUMENTASI MASA DEPAN]` (Rencana ekspansi, belum di loop kontrol) |

### Status Audit Library Arduino Terpasang:
- **Terpasang di Sistem:**
  - `esp32:esp32` core versi 3.3.8 (Arduino CLI).
  - `ArduinoJson` versi 7.4.3.
  - `PubSubClient` versi 2.8.
  - `Adafruit BusIO` versi 1.17.4.
  - `Adafruit GFX Library` versi 1.12.4.
- **Belum Terpasang (Perlu diinstal sebelum pengujian sensor fisik):**
  - Driver SHT31: `Adafruit SHT31 Library` belum terpasang.
  - Driver AS7341: `Adafruit AS7341` belum terpasang.

---

## 3. Kontrak Data Pembacaan Sensor (`sensor_manager.h`)

Modul abstraksi [`esp32script/sensor_manager.h`](file:///c:/Test%20flutter/germination_chamber/esp32script/sensor_manager.h) memisahkan akuisisi data sensor dari logika evaluasi kontrol:

### 3.1. Enumerasi & Struktur Data
```cpp
enum SensorDataSource : uint8_t {
  SENSOR_SOURCE_SIMULATED = 0, // Data simulasi aman
  SENSOR_SOURCE_PHYSICAL  = 1  // Data perangkat keras fisik riil
};

enum SensorErrorCode : uint8_t {
  SENSOR_ERR_NONE                = 0, // Pembacaan sehat
  SENSOR_ERR_UNVERIFIED_HARDWARE = 1, // Hardware fisik belum diverifikasi (safety guard)
  SENSOR_ERR_DISCONNECTED        = 2, // Sensor tidak terdeteksi pada bus
  SENSOR_ERR_I2C_BUS             = 3, // Timeout / NACK bus I2C
  SENSOR_ERR_OUT_OF_RANGE        = 4, // Nilai di luar rentang fisik
  SENSOR_ERR_CRC_FAIL            = 5, // Checksum data korup
  SENSOR_ERR_DEVIATION_HIGH      = 6, // Deviasi dual sensor melampaui toleransi
  SENSOR_ERR_STALE               = 7, // Data tidak diperbarui > 30s
  SENSOR_ERR_INVALID_MATH        = 8  // Nilai NaN / tak hingga
};
```

### 3.2. Struktur Paket Lengkap Bilik (`ChamberSensorPackage`)
Setiap paket pengukuran mencakup:
- **Dual SHT31:** `temp1`, `temp2`, `humidity1`, `humidity2` (masing-masing memiliki `value`, `isValid`, dan `errorCode`).
- **Agregasi Bilik:** `tempAvg` dan `humidityAvg` dihitung secara aman. Jika salah satu sensor rusak, sistem otomatis beralih ke sensor redundan yang masih sehat (*graceful degradation*).
- **Reservoir Air:** `waterLevel` (persentase 0-100%).
- **Spektrofotometri:** `spectral` (10 saluran AS7341: `F1_415nm` s.d. `F8_680nm`, `clear`, `nir`).
- **Metadata Keabsahan:** `dataSource`, `isValid`, `overallError`, dan `timestampMs`.

### 3.3. Integrasi ke Evaluator AUTO
Fungsi jembatan (*bridge*):
```cpp
AutoSensorSnapshot bridgeToAutoSnapshot(const ChamberSensorPackage& pkg, uint32_t currentMillis);
```
Menyaring data sensor sehingga evaluator AUTO **hanya** mengeksekusi kontrol jika `pkg.isValid == true` dan usia data belum kedaluwarsa ($t_{\text{elapsed}} \le 30.000\text{ ms}$).

---

## 4. Analisis Risiko Hardware & Checklist Verifikasi Pengguna

Sebelum beralih ke pemasangan fisik (Tahap 6B atau tahap berikutnya), beberapa risiko kritis harus dimitigasi:

### 4.1. Risiko Alamat Bus I2C SHT31 Ganda (Dual Sensor)
- **Risiko:** Breakout board SHT31 di pasaran umumnya memiliki pin `ADDR` yang di-pull down ke GND secara default (alamat `0x44`). Jika kedua sensor dipasang langsung pada bus I2C yang sama, akan terjadi tabrakan alamat (*bus collision / NACK*), menyebabkan kegagalan pembacaan kedua sensor.
- **Mitigasi:** Salah satu modul sensor SHT31 harus dihubungkan pin ADDR-nya ke VCC (3.3V) sehingga merespons pada alamat `0x45`.
- **Status:** `[MEMBUTUHKAN KONFIRMASI PENGGUNA]`.

### 4.2. Risiko Level Tegangan Bus I2C (3.3V vs 5V)
- **Risiko:** Mikrokontroler ESP32 bekerja pada level logika 3.3V dan pin GPIO-nya tidak toleran terhadap tegangan 5V (*not 5V tolerant*). Jika modul sensor dibeli dengan resistor pull-up terhubung ke jalur 5V, pin ESP32 dapat mengalami degradasi atau kerusakan permanen.
- **Mitigasi:** Seluruh sensor I2C (SHT31 dan AS7341) wajib dicatu daya dari rail 3.3V ESP32 dengan resistor pull-up (4.7kΩ) terhubung ke 3.3V.
- **Status:** `[TERVERIFIKASI PADA SPESIFIKASI ESP32]`.

### 4.3. Risiko Pemilihan Pin ADC untuk Sensor Level Air
- **Risiko:** ESP32 memiliki dua blok ADC (ADC1 dan ADC2). Blok **ADC2** (GPIO 0, 2, 4, 12-15, 25-27) digunakan secara internal oleh modul Wi-Fi. Pembacaan `analogRead()` pada ADC2 saat Wi-Fi aktif akan selalu gagal atau menghasilkan nilai korup.
- **Mitigasi:** Pin sensor level air analog **wajib menggunakan ADC1** (GPIO 32, 33, 34, 35, 36, 39).
- **Status:** `[PANDUAN TEKNIS ESP32 / MEMBUTUHKAN KONFIRMASI PENGGUNA UNTUK NOMOR PIN TEPAT]`.

### 4.4. Prosedur Uji Scanner I2C Sebelum Aktivasi Sensor Penuh
Ketika hardware fisik mulai disambungkan pada tahap berikutnya, urutan pengujian aman yang wajib dilakukan adalah:
1. Jalankan utilitas I2C Scanner sederhana untuk mendeteksi keberadaan peranti pada alamat yang diharapkan:
   - `0x39`: AS7341
   - `0x44`: SHT31 Titik 1
   - `0x45`: SHT31 Titik 2
2. Verifikasi tidak ada alamat tidak dikenal atau error transmisi bus.
3. Tetap pertahankan `ENABLE_PHYSICAL_ACTUATORS = false` selama pengujian sensor berlangsung.

---

## 5. Ringkasan Hasil Validasi Perangkat Lunak Tahap 6A

| Komponen Uji | Deskripsi Pengujian | Hasil Aktual |
| :--- | :--- | :---: |
| **C++ Sensor Manager Unit Tests** (`test/test_sensor_manager.cpp`) | 55 test case: validasi pembacaan simulasi, penandaan data source, proteksi safety guard pembacaan fisik, penolakan input out-of-range, NaN, $\pm\infty$, deviasi dual sensor, redundansi fallback, bridge ke auto evaluator snapshot, dan deteksi stale telemetry. | **55 / 55 PASSED (100%)** |
| **C++ Auto Evaluator Unit Tests** (`test/test_auto_evaluator.cpp`) | 77 test case: 14 skenario sekuensial lengkap Tahap 5B. | **77 / 77 PASSED (100%)** |
| **C++ Chamber Config Unit Tests** (`test/test_chamber_config.cpp`) | 59 test case: validasi skema NVS, parsing JSON, verifikasi CRC32. | **59 / 59 PASSED (100%)** |
| **Backend Test Suite (Vitest)** | 142 test case pada 10 file pengujian: MQTT service, mode sync, setpoints sync, telemetry DTO validation, dan automation rules. | **142 / 142 PASSED (100%)** |
| **Kompilasi Firmware ESP32 (Arduino CLI)** | Kompilasi sketch `esp32script/esp32script.ino` yang memuat integrasi `sensor_manager.h`. | **Telah Terverifikasi** |

---

## 6. Integrasi Pembacaan Sensor Fisik secara Bertahap (Tahap 6B)

**Tanggal Penyelesaian:** 25 Oktober 2026  
**Cakupan:** Pemetaan status kesiapan sensor, perancangan adapter fisik berpelindung (*HardwareSensorConfig*), implementasi checksum Sensirion CRC-8, parser saluran AS7341, proteksi pin ADC level air, dan pemisahan pengujian perangkat lunak vs hardware riil.

### 6.1. Status Kesiapan Komponen Sensor & Prasyarat Integrasi

| Komponen Sensor | Status Fungsional Saat Ini | Bagian Simulasi / Mock | Bagian Placeholder / Adapter Guard | Prasyarat Integrasi Hardware yang Belum Terpenuhi |
| :--- | :--- | :--- | :--- | :--- |
| **SHT31-D (Titik 1)** | Driver parser & CRC-8 siap | Generator random matematis | Adapter nonaktif (`readPhysicalSensorsSafely`) | 1. Verifikasi pin SDA & SCL.<br>2. Verifikasi konfirmasi alamat I2C default `0x44`.<br>3. Pemasangan pull-up 4.7kΩ ke 3.3V. |
| **SHT31-D (Titik 2)** | Driver parser & CRC-8 siap | Generator random matematis | Adapter nonaktif (`readPhysicalSensorsSafely`) | 1. Konfirmasi fisik jumper `ADDR` disolder ke VCC (3.3V) $\to$ alamat `0x45`.<br>2. Tanpa jumper, bus I2C akan mengalami tabrakan alamat (*address collision*). |
| **AS7341 (10-Channel)** | Parser 10 saluran ADC siap | Generator random spektral | Adapter nonaktif (`readPhysicalSensorsSafely`) | 1. Verifikasi kesiapan modul breakout (alamat tetap `0x39`).<br>2. Konfirmasi apakah modul memerlukan inisialisasi SMUX khusus.<br>3. Satuan tetap berupa raw ADC count (belum dikalibrasi ke Lux). |
| **Level Air Reservoir** | Logika failsafe interlock siap | Generator persentase (0-100%) | `waterType = UNCONFIGURED`, `waterLevelPin = -1` | 1. Konfirmasi model sensor fisik (float switch digital vs resistif analog vs kapasitif analog).<br>2. Alokasi pin wajib ADC1 (GPIO 32, 33, 34, 35, 36, 39).<br>3. Kurva kalibrasi level 0% s.d. 100%. |

### 6.2. Implementasi Adapter Aman (`HardwareSensorConfig`)

Struktur konfigurasi perangkat keras fisik ditambahkan ke [`esp32script/sensor_manager.h`](file:///c:/Test%20flutter/germination_chamber/esp32script/sensor_manager.h):
```cpp
struct HardwareSensorConfig {
  bool isHardwareConfigVerified;   // Wajib diverifikasi sebelum mengizinkan pembacaan fisik
  int i2cSdaPin;                   // Default: -1 (Belum diverifikasi)
  int i2cSclPin;                   // Default: -1 (Belum diverifikasi)
  uint32_t i2cClockHz;             // Default: 100000 (100 kHz)
  uint8_t sht31Addr1;              // Default: 0x44 (Titik 1)
  uint8_t sht31Addr2;              // Default: 0x45 (Titik 2)
  uint8_t as7341Addr;              // Default: 0x39 (Spektral AS7341)
  int waterLevelPin;               // Default: -1 (Wajib ADC1 jika analog)
  WaterLevelSensorType waterType;  // Tipe sensor air
};
```

**Perilaku Proteksi Runtime:**
1. **Pencegahan Akses Liar:** Jika `isHardwareConfigVerified == false` atau pin I2C bernilai `-1`, fungsi `readPhysicalSensorsSafely` seketika mengembalikan `SENSOR_ERR_UNVERIFIED_HARDWARE` tanpa memicu peripheral chip ESP32.
2. **Proteksi Konflik Wi-Fi pada ADC:** Fungsi `isSafeAdcPin(pin)` memvalidasi pin level air. Jika pengguna menetapkan pin ADC2 (GPIO 0, 2, 4, 12–15, 25–27) yang bertabrakan dengan radio Wi-Fi, adapter otomatis menolak dan menandai `SENSOR_ERR_OUT_OF_RANGE`.
3. **Pemisahan Sumber Data:** Metadata `slave1.data_source` tetap dipublikasikan sebagai `"SIMULATED"` selama sistem berjalan pada generator simulasi. Data simulasi tidak pernah dipalsukan sebagai data fisik.

### 6.3. Sensirion SHT31 Wire Protocol & Checksum CRC-8

Sensirion SHT31 mengembalikan 6 byte: `[Temp_MSB, Temp_LSB, Temp_CRC, Hum_MSB, Hum_LSB, Hum_CRC]`.  
Diimplementasikan algoritma CRC-8 Sensirion deterministik (polinomial $0x31$, inisialisasi $0xFF$) dalam C++:
```cpp
uint8_t calculateSensirionCRC8(const uint8_t* data, size_t len);
bool parseSHT31RawBytes(const uint8_t raw6[6], float& outTemp, float& outHumidity, SensorErrorCode& outError);
```
Rumus konversi fisik:
$$\text{Temp} = -45.0 + 175.0 \times \frac{S_T}{2^{16} - 1}$$
$$\text{RH} = 100.0 \times \frac{S_{RH}}{2^{16} - 1}$$
Jika checksum CRC-8 tidak cocok, pembacaan seketika ditolak dengan kode kesalahan `SENSOR_ERR_CRC_FAIL`.

### 6.4. Pemisahan Tegas Hasil Pengujian Perangkat Lunak vs Uji Hardware Riil

> [!IMPORTANT]
> **Batasan Pengujian:**
> Seluruh unit test C++ (94 test cases pada `test_sensor_manager.cpp`, 77 test cases pada `test_auto_evaluator.cpp`, dan 59 test cases pada `test_chamber_config.cpp`) dijalankan pada lingkungan perangkat lunak murni (*host unit test environment*).  
> **Kompilasi firmware berhasil TIDAK BERARTI sensor fisik telah terpasang atau teruji di dunia nyata.** Sensor fisik nyata belum disambungkan ke mikrokontroler ESP32, dan pin aktuator fisik tetap `ENABLE_PHYSICAL_ACTUATORS = false`.

### 6.5. Langkah Manual Pengguna Sebelum Menghubungkan Hardware Riil

Sebelum pengguna menyambungkan sensor fisik nyata ke board ESP32:
1. **Solder Jumper ADDR pada SHT31 Kedua:** Sambungkan pad ADDR ke 3.3V pada sensor kedua agar merespons pada alamat `0x45`.
2. **Verifikasi Jalur Tegangan 3.3V:** Gunakan multimeter untuk memastikan VCC modul sensor menerima 3.3V dan bukan 5V (GPIO ESP32 tidak toleran terhadap 5V).
3. **Tentukan Model Sensor Level Air:** Pilih antara sensor pelampung digital atau sensor analog ADC1 (GPIO 32, 33, 34, 35, 36, 39).
4. **Instal Library Arduino:** Pasang `Adafruit SHT31 Library` dan `Adafruit AS7341` melalui Arduino Library Manager jika akan menggunakan driver pihak ketiga.
5. **Jalankan I2C Scanner:** Jalankan sketch I2C Scanner untuk memastikan alamat `0x39`, `0x44`, dan `0x45` terdeteksi di bus tanpa tabrakan.

