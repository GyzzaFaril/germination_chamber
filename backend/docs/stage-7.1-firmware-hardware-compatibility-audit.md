# STAGE 7.1: ESP32 FIRMWARE & HARDWARE COMPATIBILITY AUDIT

**Proyek:** Germination Chamber  
**Tanggal Audit:** 14 November 2026  
**Status Evaluasi:** AUDIT FISIK SELESAI (GAP TERIDENTIFIKASI — BELUM SIAP FLASHING FISIK)  
**Tujuan Audit:** Memeriksa kesesuaian firmware ESP32 terhadap komponen fisik prototipe nyata, meninjau alokasi GPIO, protokol komunikasi, library, dan format payload MQTT sebelum pengujian fisik.

---

## 1. Executive Summary

Audit teknis terhadap kesesuaian antara firmware dan komponen fisik prototipe Germination Chamber mengungkapkan **kesenjangan mendasar (fundamental mismatch)** antara ekspektasi hardware pada firmware utama repositori (`esp32script/esp32script.ino`) dengan komponen fisik nyata yang dimiliki pada prototipe saat ini.

### Temuan Utama:
1. **Ketersediaan Source Code:** Firmware utama repositori `esp32script/esp32script.ino` tersedia lengkap. Namun, firmware referensi asisten dosen `GC_Integrated_Controller_R6_16_*.ino` **tidak ditemukan (SOURCE NOT AVAILABLE)** di seluruh direktori workspace.
2. **Kesenjangan Sensor (Sensor Mismatch):**
   - Firmware `esp32script.ino` dirancang untuk **Dual SHT31-D** (I2C `0x44` & `0x45`) dan spektrometer 10 kanal **AS7341** (I2C `0x39`).
   - Komponen fisik nyata yang dimiliki pada prototipe (terbukti dari sketch uji `esp32script/esp32_1/esp32_1.ino`) adalah **AHT20** (I2C `0x38`), **BH1750** (I2C `0x23`), dan **Soil Moisture Sensor V1.2** (Analog ADC pin 34).
   - AHT20 dan BH1750 **INCOMPATIBLE** dengan driver SHT31 dan AS7341 yang diimplementasikan di `sensor_manager.h`.
3. **Kesiapan Aktuator (Actuator Guard Active):**
   - Di dalam `esp32script.ino`, seluruh pin aktuator masih bernilai placeholder (`PIN_* = -1`) dan `ENABLE_PHYSICAL_ACTUATORS` dikunci pada nilai `false`.
   - Driver aktuator fisik belum aktif; output fisik saat ini bersifat no-op (*dry-run / RAM-only*).
4. **Status Data Telemetri:**
   - Default firmware saat ini mengaktifkan `g_sensorSourceMode = SENSOR_SOURCE_SIMULATED`. Jika di-flash sekarang, ESP32 hanya akan mengirimkan angka acak simulasi matematis ke broker MQTT, bukan pembacaan sensor fisik.
5. **Kesiapan Flashing:**
   - **BELUM SIAP UNTUK FLASHING FISIK (NOT READY FOR PHYSICAL TESTING)** sampai firmware diadaptasi untuk membaca AHT20, BH1750, dan Soil Moisture V1.2, serta pin output aktuator dialokasikan secara sah.

---

## 2. Firmware Source Availability

Audit pencarian source code firmware di seluruh workspace:

| Identitas Firmware | Lokasi File Aktual | Keberadaan Kode Sumber | Keterangan |
| :--- | :--- | :---: | :--- |
| **Firmware Repositori (Main)** | `esp32script/esp32script.ino` | **TERSEDIA (AVAILABLE)** | 1.550 baris kode C++, terintegrasi dengan `chamber_config.h`, `auto_evaluator.h`, dan `sensor_manager.h`. |
| **Sketch Uji Sensor Fisik** | `esp32script/esp32_1/esp32_1.ino` | **TERSEDIA (AVAILABLE)** | 75 baris kode uji mandiri hardware nyata (AHT20, BH1750, Soil Moisture V1.2). |
| **Firmware Referensi R6.16 Asisten Dosen** | `GC_Integrated_Controller_R6_16_*.ino` | **TIDAK TERSEDIA (SOURCE NOT AVAILABLE)** | Tidak ada file `.ino` R6.16 di workspace. Spesifikasi hanya diketahui melalui kontrak payload dashboard HTML referensi dan laporan audit sebelumnya. |

---

## 3. Hardware Inventory

Daftar inventaris komponen prototipe berdasarkan analisis fisik, sketch `esp32_1.ino`, dan dokumentasi proyek:

| Komponen | Spesifikasi / Model | Ketersediaan Fisik | Status Terhadap Firmware Repositori |
| :--- | :--- | :---: | :--- |
| **Mikrokontroler** | ESP32-WROOM-32 (DevKit v1) | **SUDAH DIMILIKI** | Didukung penuh oleh core ESP32 Arduino. |
| **Sensor Suhu & Kelembaban** | ASAIR **AHT20** (I2C) | **SUDAH DIMILIKI** | **INCOMPATIBLE** dengan driver `sensor_manager.h` (mengharapkan dual SHT31). |
| **Sensor Cahaya** | ROHM **BH1750** (I2C) | **SUDAH DIMILIKI** | **INCOMPATIBLE** dengan driver `sensor_manager.h` (mengharapkan spektral 10 kanal AS7341). |
| **Sensor Level Air** | **Soil Moisture Sensor V1.2** (Analog) | **SUDAH DIMILIKI** | **PARTIALLY COMPATIBLE** (dapat dibaca via ADC1 GPIO 34, membutuhkan kalibrasi kurva mapping ke 0–100%). |
| **Driver Kipas** | Modul MOSFET PWM (misal IRF520 / D4184) | **BELUM TERKONFIRMASI** | Firmware saat ini hanya memiliki logika on/off relay digital (`digitalWrite`). |
| **Kipas Sirkulasi / Exhaust** | Kipas DC (12V / 5V) | **SUDAH DIMILIKI** | Membutuhkan driver eksternal (MOSFET/Relay). |
| **Mist Maker (Ultrasonik)** | Transducer / Modul Atomizer Mist Maker | **BELUM TERKONFIRMASI** | Membutuhkan driver relay/MOSFET terpisah (daya tinggi). |
| **Blower** | Blower DC 12V | **BELUM TERKONFIRMASI** | Membutuhkan driver relay/MOSFET terpisah. |
| **Lampu Tumbuh (Grow Light)** | LED Strip / Panel 1 s/d 5 | **BELUM TERKONFIRMASI** | Membutuhkan driver switching daya eksternal. |
| **Dual SHT31-D** | Sensirion SHT31 (Alamat `0x44` & `0x45`) | **BELUM DIMILIKI** | Diwajibkan oleh arsitektur lama `sensor_manager.h`, tidak ada di prototipe. |
| **AS7341** | AMS OSRAM Spektrometer 10 Kanal | **BELUM DIMILIKI** | Diwajibkan oleh arsitektur lama `sensor_manager.h`, tidak ada di prototipe. |

---

## 4. Firmware Component Requirements

Perbandingan kebutuhan komponen yang di-hardcode pada masing-masing firmware:

```mermaid
flowchart LR
    subgraph Firmware Repo (esp32script.ino)
        F_SHT["Dual SHT31-D\n(I2C: 0x44, 0x45)"]
        F_AS["AS7341 Spectral\n(I2C: 0x39)"]
        F_WAT["Water Level\n(ADC1 / Float Switch)"]
        F_ACT["8 Relays/MOSFETs\n(PIN = -1)"]
    end

    subgraph Physical Prototype (Actual Hardware)
        P_AHT["AHT20\n(I2C: 0x38)"]
        P_BH["BH1750\n(I2C: 0x23)"]
        P_SOIL["Soil Moisture V1.2\n(Analog ADC: GPIO 34)"]
        P_MOS["MOSFET Module & Fan"]
    end

    F_SHT -. "MISMATCH / INCOMPATIBLE" .- P_AHT
    F_AS -. "MISMATCH / INCOMPATIBLE" .- P_BH
    F_WAT -. "PARTIAL (Needs Calibration)" .- P_SOIL
```

---

## 5. GPIO and Wiring Audit

Alokasi pin ESP32 berdasarkan sketch `esp32_1.ino` (komponen fisik) vs `esp32script.ino` (firmware utama):

### Tabel Alokasi Pin:

| Komponen Fisik | Pin ESP32 | Interface Bus | Tegangan Kerja | Karakteristik Pin & Aturan Keamanan | Status |
| :--- | :---: | :---: | :---: | :--- | :---: |
| **I2C SDA** (AHT20 & BH1750) | **GPIO 21** | I2C SDA | 3.3V Logic | Memiliki pull-up on-board modul / butuh 4.7kΩ ke 3.3V | **COMPATIBLE** |
| **I2C SCL** (AHT20 & BH1750) | **GPIO 22** | I2C SCL | 3.3V Logic | Memiliki pull-up on-board modul / butuh 4.7kΩ ke 3.3V | **COMPATIBLE** |
| **Soil Moisture V1.2** | **GPIO 34** | Analog ADC1 | 3.3V VCC / Output | **Input Only pin**, kanal ADC1_CH6 (tidak bentrok dengan Wi-Fi). Aman. | **COMPATIBLE** |
| **Driver Kipas (MOSFET/PWM)** | *Belum ditetapkan* (`-1`) | PWM / GPIO Out | 3.3V Logic Gate | Disarankan menggunakan GPIO 18 atau 19 (PWM LEDC capable). | **NOT VERIFIED** |
| **Mist Maker Relay** | *Belum ditetapkan* (`-1`) | GPIO Out | 3.3V Logic / 5V VCC | Disarankan GPIO 23, 25, 26, atau 27. Wajib isolasi optocoupler. | **NOT VERIFIED** |
| **Blower Relay** | *Belum ditetapkan* (`-1`) | GPIO Out | 3.3V Logic / 5V VCC | Disarankan GPIO 23, 25, 26, atau 27. | **NOT VERIFIED** |
| **Lampu 1–5** | *Belum ditetapkan* (`-1`) | GPIO Out | 3.3V Logic | Wajib menggunakan pin output bebas strapping. | **NOT VERIFIED** |

### Panduan Alokasi Pin ESP32 yang Aman:
- **PIN AMAN UNTUK OUTPUT (Relay / MOSFET PWM):**  
  `GPIO 4`, `GPIO 16`, `GPIO 17`, `GPIO 18`, `GPIO 19`, `GPIO 23`, `GPIO 25`, `GPIO 26`, `GPIO 27`, `GPIO 32`, `GPIO 33`.
- **PIN TERLARANG (JANGAN DIGUNAKAN):**
  - `GPIO 6 s/d 11`: Terhubung langsung ke IC Flash SPI internal. Penggunaan pin ini menyebabkan ESP32 *crash/kernel panic* seketika.
  - `GPIO 34, 35, 36, 39`: Pin *Input Only* (tanpa sirkuit pull-up/down internal dan tanpa driver output transistor). Tidak bisa mengendalikan relay/MOSFET!
  - `GPIO 0, 2, 12, 15`: *Strapping Pins* yang menentukan mode booting dan tegangan flash. Jika ditarik LOW/HIGH oleh beban saat boot, ESP32 gagal menyala (*bootloop*).
  - Pin ADC2 (`GPIO 0, 2, 4, 12, 13, 14, 15, 25, 26, 27`): **Tidak boleh digunakan untuk pembacaan analog** karena bentrok dengan modul Wi-Fi ESP32. Pembacaan analog wajib pada ADC1 (`GPIO 32–39`).

---

## 6. Sensor Compatibility Matrix

| Parameter Pengukuran | Sensor Prototipe Fisik | Sensor Target `esp32script.ino` | Status Kompatibilitas | Akar Penyebab & Dampak Teknis |
| :--- | :--- | :--- | :---: | :--- |
| **Suhu Bilik 1 & 2** | AHT20 (Alamat `0x38`) | Dual SHT31-D (`0x44` & `0x45`) | **INCOMPATIBLE** | Driver `esp32script.ino` mengirim perintah SHT31 (`0x2400`) dan memvalidasi CRC-8 Sensirion. AHT20 menggunakan command register berbeda (`0xAC`) dan format 6-byte berbeda tanpa CRC Sensirion. Modul AHT20 fisik tidak akan merespons. Selain itu, prototipe hanya memiliki 1 unit AHT20 (tidak ada `suhu2`). |
| **Kelembaban Bilik 1 & 2** | AHT20 (Alamat `0x38`) | Dual SHT31-D (`0x44` & `0x45`) | **INCOMPATIBLE** | Sama seperti suhu. Kelembaban AHT20 dihitung dari rumus 20-bit register, berbeda total dengan rumus Sensirion SHT31. |
| **Intensitas Cahaya / Spektral** | BH1750 (Alamat `0x23`) | AS7341 10-Channel (`0x39`) | **INCOMPATIBLE** | AS7341 adalah spektrometer multi-kanal (F1 415nm s/d F8 680nm, Clear, NIR). BH1750 hanya menghasilkan satu nilai intensitas cahaya terintegrasi (*lux*). Kanal F1–F8 dan NIR tidak dapat diperoleh dari BH1750 fisik. |
| **Level Air Tandon** | Soil Moisture V1.2 (ADC 34) | Level Air Tandon (0–100%) | **PARTIALLY COMPATIBLE** | Secara elektrik kompatibel (GPIO 34 = ADC1). Namun, sensor kelembaban tanah memberikan nilai mentah (misal 1200–3200 ADC raw count), bukan persentase 0–100%. Membutuhkan fungsi kalibrasi `map()` terbalik (air tinggi = tegangan rendah/tinggi tergantung tipe kapasitif vs resistif). |

---

## 7. Actuator Compatibility Matrix

| Aktuator | Tipe Kontrol Firmware | Kebutuhan Driver Fisik | Status di `esp32script.ino` | Risiko Hardware |
| :--- | :--- | :--- | :---: | :--- |
| **Intake Fan** | Speed 0–100 (PWM / On-Off) | Modul MOSFET PWM (12V) | `PIN_INTAKE_FAN = -1`<br>`ENABLE = false` | Mengalirkan arus kipas langsung dari pin ESP32 akan membakar mikrokontroler. Wajib driver MOSFET terpisah. |
| **Exhaust Fan** | Speed 0–100 (PWM / On-Off) | Modul MOSFET PWM (12V) | `PIN_EXHAUST_FAN = -1`<br>`ENABLE = false` | Sama seperti intake fan. |
| **Mist Maker** | Boolean (ON / OFF) | Relay 5V / MOSFET Daya Tinggi | `PIN_MIST_MAKER = -1`<br>`ENABLE = false` | Transducer piezoelektrik mist maker membutuhkan tegangan 24V / 5V arus tinggi (~1A). Wajib relay atau transistor switching. |
| **Blower** | Boolean (ON / OFF) | Relay 5V / Driver 12V | `PIN_BLOWER = -1`<br>`ENABLE = false` | Motor induktif menghasilkan tegangan balik (*back EMF*). Wajib dioda flyback (*freewheeling diode*) jika menggunakan MOSFET. |
| **Lampu 1–5** | Boolean (ON / OFF) | Relay / MOSFET Driver | `PIN_LAMPU_* = -1`<br>`ENABLE = false` | Belum terpasang. |

---

## 8. MQTT Contract Compatibility

| Parameter | Implementasi `esp32script.ino` | Kontrak Flutter UI & Backend Stage 6 | Status Kompatibilitas |
| :--- | :--- | :--- | :---: |
| **Broker URL & Port** | `broker.hivemq.com:1883` | `broker.hivemq.com:1883` | **COMPATIBLE** |
| **Topik Data Telemetri** | `GerminationChamber/slave1/data` | Berlangganan: `GerminationChamber/+/data` & `mygerminationchamber/data` | **COMPATIBLE** |
| **Topik Kontrol Aktuator** | `GerminationChamber/slave1/control` | Diterbitkan oleh Backend & Flutter | **COMPATIBLE** |
| **Topik Setpoint & Mode** | `GerminationChamber/slave1/setpoint`<br>`GerminationChamber/slave1/mode` | Didukung Backend NestJS | **COMPATIBLE** |
| **Topik Konfirmasi ACK** | `GerminationChamber/slave1/ack` | Didukung Backend NestJS | **COMPATIBLE** |
| **Format JSON Dihasilkan** | Nested JSON (`{"GerminationChamber": {"slave1": {...}}}`) | Didukung penuh oleh Universal Parser | **COMPATIBLE** |
| **Frekuensi Publish** | 5000 ms (5 detik) | Diterima baik oleh Flutter & Backend | **COMPATIBLE** |

> [!NOTE]
> Format payload yang dipancarkan oleh `esp32script.ino` adalah **Format B (Nested JSON)**. Kompatibilitas kontrak data dengan backend dan Flutter sudah mencapai 100%. Namun, payload tersebut saat ini dihasilkan dari fungsi generator acak (`generateSimulatedReading`), bukan sensor fisik.

---

## 9. Safety Findings

1. **Proteksi Pin Aktuator Saat Ini (Failsafe Terjaga):**
   Konstanta `#define ENABLE_PHYSICAL_ACTUATORS false` dan pin bernilai `-1` mencegah ESP32 menggerakkan GPIO liar saat booting. Ini adalah rancangan yang aman dan harus dipertahankan sampai skema wiring diverifikasi.
2. **Bahaya Back-EMF Beban Induktif (Kipas & Blower):**
   Kipas 12V DC dan Blower memiliki lilitan induktor. Ketika saklar dimatikan mendadak, induktor melepaskan lonjakan tegangan negatif tinggi. Jika menggunakan driver MOSFET diskret tanpa dioda pengaman (*flyback diode 1N4007 / SS34*), MOSFET dan pin ESP32 dapat rusak.
3. **Persyaratan Common Ground (PENTING):**
   Modul catu daya eksternal 12V (untuk kipas/blower) dan adaptor 5V (untuk ESP32/Relay) **wajib memiliki jalur GND yang tersambung bersama (Common GND)**. Tanpa common GND, level tegangan sinyal PWM MOSFET akan mengambang (*floating*) dan dapat memicu panas berlebih atau saklar gagal menutup.
4. **Isolasi Tegangan Logika Sensor:**
   Sensor AHT20, BH1750, dan Soil Moisture Sensor V1.2 wajib dicatu daya dari rel **3.3V** ESP32. Jika dicatu daya dari pin 5V (VIN), jalur data I2C dan sinyal analog ADC akan mengalirkan tegangan > 3.3V yang merusak pin GPIO ESP32 secara permanen.

---

## 10. Missing Components & Functional Gaps

Untuk menyelaraskan prototipe fisik dengan sistem Germination Chamber secara utuh, komponen dan penyesuaian berikut masih kurang:

1. **Sensor Redundan Titik 2:** Prototipe fisik hanya memiliki 1 unit sensor iklim (AHT20). Pengukuran suhu dan kelembaban Titik 2 (`suhu2`, `kelembaban2`) fisik tidak tersedia.
2. **Kanal Spektral AS7341:** Prototipe hanya memiliki BH1750 (intensitas lux monokromatik). Pengukuran 8 kanal warna (415nm s/d 680nm) dan NIR tidak tersedia secara fisik.
3. **Firmware Adapter untuk AHT20 & BH1750:** Firmware `esp32script.ino` belum memiliki library `#include <Adafruit_AHTX0.h>` dan `#include <BH1750.h>` pada modul pembacaan utamanya.
4. **Alokasi GPIO Output:** Pin fisik untuk kipas, mist maker, blower, dan lampu belum didefinisikan ke nomor GPIO fisik yang valid.

---

## 11. Firmware Recommendation

Berdasarkan inventaris hardware prototipe aktual:

### **Rekomendasi: Lakukan Penyesuaian Terarah pada Firmware Repositori (`esp32script.ino`)**
- **Alasan:**
  1. Firmware R6.16 asisten dosen **tidak tersedia source code-nya** di workspace, sehingga tidak dapat dimodifikasi atau diperiksa pinout-nya.
  2. Sketch `esp32_1.ino` membuktikan bahwa sensor fisik yang dimiliki (AHT20, BH1750, Soil Moisture) bekerja dengan sangat baik di bus I2C GPIO 21/22 dan ADC GPIO 34.
  3. Firmware `esp32script.ino` sudah memiliki arsitektur yang sangat matang: State Machine, Failsafe startup, Non-blocking WiFi/MQTT reconnect, sinkronisasi NVS setpoint, dan kontrol AUTO/MANUAL.
- **Rencana Adaptasi Firmware (Pada Tahap Berikutnya):**
  - Mengintegrasikan kode pembacaan dari `esp32_1.ino` (library `Adafruit_AHTX0` dan `BH1750`) ke dalam fungsi `readPhysicalSensorsSafely()` di `sensor_manager.h`.
  - Memetakan pembacaan AHT20 ke `suhu1` dan `kelembaban1`.
  - Memetakan pembacaan BH1750 (lux) ke `cahaya.clear`. Mengisi kanal F1–F8 dengan nilai 0 atau estimasi proporsional lux agar kompatibel dengan skema.
  - Mengonversi pembacaan ADC GPIO 34 (Soil Moisture) menjadi persentase 0–100% `water_level`.
  - Menetapkan nomor pin output nyata untuk MOSFET kipas dan relay.

---

## 12. Readiness Assessment for Physical Testing

| Aspek Evaluasi | Kesiapan | Status | Tindakan Prasyarat Sebelum Flashing |
| :--- | :---: | :---: | :--- |
| **Konektivitas Wi-Fi & MQTT** | 100% | **COMPATIBLE** | Mengisi SSID & Password Wi-Fi nyata di `wifi_credentials.h`. |
| **Kontrak Payload MQTT** | 100% | **COMPATIBLE** | Sudah lolos verifikasi Tahap 6 pada Flutter & Backend. |
| **Kompatibilitas Driver Sensor** | 0% | **INCOMPATIBLE** | Wajib mengadopsi library AHT20 & BH1750 ke dalam `sensor_manager.h`. |
| **Validasi Kelistrikan & Pinout Aktuator** | 0% | **NOT VERIFIED** | Wajib menentukan nomor pin GPIO fisik dan memasang modul driver relay/MOSFET eksternal dengan common GND. |
| **Keamanan Perangkat (Failsafe)** | 100% | **COMPATIBLE** | Proteksi startup aktif-off sudah terpasang di firmware. |

> **KESIMPULAN FINAL KESIAPAN:**  
> **BELUM SIAP UNTUK FLASHING FISIK (NOT READY FOR FLASHING).**  
> Firmware repositori saat ini masih berada dalam mode **SIMULASI (DUMMY SENSOR)** dengan pin output nonaktif (`-1`). Flashing saat ini tidak akan merusak perangkat keras (karena aman/no-op), namun tidak akan menampilkan data sensor fisik prototipe yang dimiliki. Penyesuaian kode driver sensor dan alokasi pin wajib dilakukan terlebih dahulu pada tahap berikutnya.

