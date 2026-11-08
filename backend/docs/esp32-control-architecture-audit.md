# Audit Arsitektur Germination Chamber: ESP32 sebagai Pengendali Utama

**Proyek:** Germination Chamber  
**Dokumen:** `backend/docs/esp32-control-architecture-audit.md`  
**Status:** Laporan Audit Arsitektur & Analisis Kesiapan Migrasi  
**Target Komponen:** Firmware ESP32, Backend NestJS, Database MySQL, Frontend Flutter, Protokol MQTT  
**Tanggal:** 25 Oktober 2026  
**Auditor:** AI Systems Architect & Embedded IoT Specialist  

---

## 1. Ringkasan Eksekutif & Batasan Ruang Lingkup

Audit ini mengevaluasi arsitektur perangkat lunak dan firmware proyek Germination Chamber untuk mempersiapkan pergeseran paradigma arsitektur kontrol: **menjadikan mikrokontroler ESP32 sebagai satu-satunya pengendali utama (*primary autonomous edge controller*) untuk mode AUTO/MANUAL dan aktuator fisik.**

### Batasan Audit & Keselamatan Fisik:
1. **Tanpa Modifikasi Kode/Konfigurasi:** Audit bersifat inspeksi murni (*read-only*) terhadap *source code* aktual.
2. **Tanpa Aktivasi GPIO Fisik:** `ENABLE_PHYSICAL_ACTUATORS = false` tetap dipertahankan. Tidak ada pin GPIO yang dialiri arus atau dipicu.
3. **Tanpa Asumsi Spesifikasi Belum Terbukti:** Memisahkan fakta yang diverifikasi langsung dari kode sumber terhadap asumsi atau pekerjaan mendatang (Machine Learning/Decision Tree, Cloud AWS, dan sensor 6 parameter RS485 air).
4. **Preservasi Fungsionalitas:** Seluruh tabel database MySQL, REST API NestJS, dan antarmuka Flutter yang sudah berjalan harus tetap dipertahankan (*backward-compatible*).

---

## 2. Pemetaan Arsitektur Aktual (Berdasarkan Kode Sumber)

### 2.1. Alur Data Sensor (ESP32 $\to$ MQTT $\to$ NestJS $\to$ MySQL $\to$ Flutter)

```mermaid
sequenceDiagram
    autonumber
    participant ESP as ESP32 (Firmware)
    participant Broker as HiveMQ Broker
    participant Nest as Backend NestJS
    participant DB as MySQL Database
    participant App as Flutter App

    loop Setiap 5 Detik (interval = 5000ms)
        ESP->>ESP: Generate Dummy SHT31, AS7341, Water Level (esp32script.ino:638-780)
        ESP->>ESP: Susun JSON Nested (esp32script.ino:696-818)
        ESP->>Broker: Publish QoS 0 ke GerminationChamber/slave1/data (esp32script.ino:837)
    end

    Broker->>Nest: Deliver ke Subscriber GerminationChamber/+/data (mqtt.service.ts:172)
    Note over Nest: Validasi Schema & DB Check (telemetry-payload.dto.ts & mqtt.service.ts:227-252)
    Nest->>DB: INSERT chamber_sensor_logs (mqtt.service.ts:259)
    Nest->>DB: INSERT chamber_spectral_logs (mqtt.service.ts:279)
    Nest->>DB: INSERT/UPDATE chamber_actuator_feedback (mqtt.service.ts:302)
    Nest->>DB: UPDATE chambers.last_seen_at (mqtt.service.ts:335)

    Broker->>App: Deliver ke Subscriber GerminationChamber/# (mqtt_service.dart:176)
    App->>App: MqttPayloadParser.parse(payload) (mqtt_service.dart:209)
    App->>App: DeviceController.updateFromRoot(root) (device_controller.dart)
    App->>App: Render UI Dashboard Realtime (telemetry_service.dart)

    opt Polling Histori & Status Berkala
        App->>Nest: GET /api/chambers/:slaveKey/telemetry/latest (monitoring_api_service.dart:20)
        Nest->>DB: SELECT latest log FROM chamber_sensor_logs (monitoring.service.ts:167)
        Nest-->>App: Return LatestTelemetryDto JSON
    end
```

#### Bukti Kode Sumber:
1. **ESP32 Generate & Publish:**
   - File: [`esp32script/esp32script.ino:625-842`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L625-L842)
   - Data disimulasikan menggunakan fungsi `random(...)` untuk `suhu1`, `suhu2`, `kelembaban1`, `kelembaban2`, `waterLevel`, dan spektral `F1..F8`, `clear`, `nir`.
   - Topik hardcoded: [`const char* topic_data = "GerminationChamber/slave1/data";`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L50-L51).
   - Menggunakan library `PubSubClient`, dipublish tanpa flag retain pada interval 5000 ms.
2. **Backend Ingestion & Validasi:**
   - File: [`backend/src/mqtt/mqtt.service.ts:165-351`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts#L165-L351)
   - Backend mendengarkan topik wildcard `GerminationChamber/+/data` dengan QoS 1.
   - Payload divalidasi via [`validateTelemetryPayload()`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/dto/telemetry-payload.dto.ts#L52). Format `slaveKey` diverifikasi dengan regex `/^slave[1-9]\d*$/`.
   - Data disimpan ke dalam 3 tabel transaksi database: [`chamber_sensor_logs`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts#L259), [`chamber_spectral_logs`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts#L279), dan [`chamber_actuator_feedback`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts#L302).
3. **Flutter Realtime Ingestion:**
   - File: [`lib/features/mqtt/services/mqtt_service.dart:95-217`](file:///c:/Test%20flutter/germination_chamber/lib/features/mqtt/services/mqtt_service.dart#L95-L217)
   - Flutter terhubung langsung ke broker HiveMQ dan men-subscribe topik wildcard `GerminationChamber/#`.
   - Payload diparse secara lokal menggunakan [`MqttPayloadParser.parse()`](file:///c:/Test%20flutter/germination_chamber/lib/features/mqtt/services/mqtt_payload_parser.dart#L12) dan memperbarui state memori via [`DeviceController.instance.updateFromRoot()`](file:///c:/Test%20flutter/germination_chamber/lib/features/devices/services/device_controller.dart).

---

### 2.2. Alur Setpoint (Flutter $\to$ Backend $\to$ Gap ke ESP32)

```mermaid
sequenceDiagram
    autonumber
    participant User as Pengguna di Flutter
    participant Screen as ControlSetpointScreen
    participant API as SetpointApiService
    participant Nest as SetpointsService (NestJS)
    participant DB as MySQL (chamber_setpoints)
    participant Broker as HiveMQ Broker
    participant ESP as ESP32 (Firmware)

    User->>Screen: Ubah Parameter Setpoint (Target Suhu, RH, Fan, dsb.)
    User->>Screen: Klik "Simpan Perubahan" (_saveChanges)
    Screen->>API: updateSetpoints(slaveKey, UpdateSetpointDto)
    API->>Nest: HTTP PATCH /api/chambers/:slaveKey/setpoints
    Nest->>Nest: Validasi boundary & konsistensi (lower <= target <= upper)
    Nest->>DB: UPDATE chamber_setpoints SET ... (setpoints.service.ts:246)
    DB-->>Nest: Updated OK
    Nest-->>API: 200 OK + SetpointResponseDto
    API-->>Screen: Tampilkan SnackBar "Setpoint berhasil disimpan"

    Note over Nest,ESP: ⚠️ KRITIS: ALUR TERPUTUS DI SINI!
    Nest-xBroker: TIDAK ADA publikasi MQTT ke ESP32!
    Broker-xESP: ESP32 TIDAK MENERIMA setpoint apa pun!
```

#### Bukti Kode Sumber:
1. **Frontend Setpoint Submission:**
   - File: [`lib/features/control_setpoint/screens/control_setpoint_screen.dart:42-73`](file:///c:/Test%20flutter/germination_chamber/lib/features/control_setpoint/screens/control_setpoint_screen.dart#L42-L73) dan [`lib/features/setpoint/services/setpoint_api_service.dart:88-140`](file:///c:/Test%20flutter/germination_chamber/lib/features/setpoint/services/setpoint_api_service.dart#L88-L140).
   - Perubahan hanya dikirim untuk field yang dimodifikasi (*partial update*) menggunakan HTTP `PATCH /api/chambers/:slaveKey/setpoints`.
2. **Backend Setpoint Storage:**
   - File: [`backend/src/setpoints/setpoints.service.ts:84-258`](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.service.ts#L84-L258).
   - Validasi ketat diterapkan pada konsistensi rentang batas bawah, target, dan batas atas. Data berhasil diperbarui di tabel MySQL `chamber_setpoints`.
3. **Temuan Kritis - Sinkronisasi ke ESP32 Nihil:**
   - `SetpointsService` sama sekali tidak menginjeksi `MqttService`.
   - Tidak ada pemanggilan fungsi publish MQTT saat setpoint diperbarui.
   - Firmware ESP32 ([`esp32script/esp32script.ino`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino)) tidak memiliki topik langganan setpoint, tidak memiliki variabel setpoint, dan tidak memiliki penyimpanan non-volatile (NVS / EEPROM).

---

### 2.3. Alur Kontrol Manual & Loopback Feedback

```mermaid
sequenceDiagram
    autonumber
    participant User as Pengguna di Flutter
    participant Ctrl as DeviceControlController
    participant Nest as ActuatorsService (NestJS)
    participant DB as MySQL Database
    participant Broker as HiveMQ Broker
    participant ESP as ESP32 (Firmware)

    User->>Ctrl: Tekan Toggle Sakelar / Slider Kipas
    Ctrl->>Ctrl: Optimistic UI Update (device_control_controller.dart:126)
    Ctrl->>Nest: HTTP POST /api/chambers/:slaveKey/actuators (actuator_api_service.dart:73)
    
    Nest->>Nest: Validasi DTO & Mapping (actuators.service.ts:193)
    Nest->>DB: INSERT/UPDATE chamber_actuator_commands (Desired Command)
    
    alt Payload Fisik Tersedia (mist_maker, blower, fan, lampu)
        Nest->>Broker: Publish QoS 1 ke GerminationChamber/{slaveKey}/control
        Broker-->>Nest: Publish Acknowledged (PUBACK)
        Nest-->>Ctrl: 200 OK (published = true)
        
        Broker->>ESP: Deliver ke Topic GerminationChamber/slave1/control
        ESP->>ESP: parseAndValidateControlMessage() (esp32script.ino:170)
        ESP->>ESP: updateActuatorTargets() -> update variabel memori (esp32script.ino:318)
        opt Jika ENABLE_PHYSICAL_ACTUATORS == true
            ESP->>ESP: applyPhysicalOutputs() -> digitalWrite() ke GPIO (esp32script.ino:333)
        end
    else Hanya Pembaruan Mode (operating_mode = auto/manual)
        Note over Nest: ⚠️ mqttPayload KOSONG! Mode TIDAK dikirim ke ESP32!
        Nest-->>Ctrl: 200 OK (published = true, hanya tersimpan di DB)
    end

    loop Siklus Telemetri Berikutnya (maksimal 5 detik)
        ESP->>Broker: Publish GerminationChamber/slave1/data dengan blok aktuator
        Broker->>Nest: Deliver Telemetri
        Nest->>DB: UPDATE chamber_actuator_feedback (Physical Feedback)
        Broker->>Ctrl: Deliver Telemetri via MqttService Flutter
        Ctrl->>Ctrl: Update Feedback State di UI (mistMakerFeedback, blowerFeedback, dst.)
    end
```

#### Bukti Kode Sumber:
1. **Frontend Request & Optimistic Update:**
   - File: [`lib/features/device_control/services/device_control_controller.dart:116-159`](file:///c:/Test%20flutter/germination_chamber/lib/features/device_control/services/device_control_controller.dart#L116-L159).
   - UI menerapkan state sementara (*optimistic update*). Jika request HTTP gagal, state di-*rollback* ke nilai sebelumnya.
2. **Penyimpanan Desired Command & Publikasi MQTT:**
   - File: [`backend/src/actuators/actuators.service.ts:177-253`](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts#L177-L253).
   - Nilai kontrol disimpan di tabel `chamber_actuator_commands`.
   - Topik pengiriman: `GerminationChamber/${slaveKey}/control`.
   - **Celah:** Pada baris 230-233, jika yang diubah hanya `operatingMode`, `mqttPayload` bernilai kosong `{}` sehingga tidak ada pesan MQTT yang dikirim ke ESP32. ESP32 tidak pernah tahu apakah mode bilik adalah AUTO atau MANUAL.
3. **Penerimaan & Eksekusi di ESP32:**
   - File: [`esp32script/esp32script.ino:427-469`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L427-L469).
   - Pesan diterima di `mqttCallback`, divalidasi dengan `parseAndValidateControlMessage`.
   - `ENABLE_PHYSICAL_ACTUATORS` saat ini bernilai `false` (baris 81) dan pin GPIO diisi `-1` (baris 90-98).
4. **Karakteristik Feedback Aktual:**
   - File: [`esp32script/esp32script.ino:786-818`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L786-L818).
   - Status yang dilaporkan balik oleh ESP32 di blok `aktuator` hanyalah pencerminan (*echo*) variabel memori RAM, bukan pembacaan arus relay, loopback GPIO, atau sensor limit switch fisik.

---

## 3. Analisis Protokol MQTT & Struktur Payload Aktual

### 3.1. Daftar Topik Aktual
| Arah Komunikasi | Topik Aktual | Format Payload | Handler Kode Sumber | QoS | Retain |
|---|---|---|---|---|---|
| **ESP32 $\to$ HiveMQ $\to$ NestJS/Flutter** | `GerminationChamber/{slaveKey}/data` | Nested JSON Object | `esp32script.ino:837`<br>`mqtt.service.ts:172`<br>`mqtt_service.dart:176` | Pub: QoS 0 (ESP32)<br>Sub: QoS 1 (NestJS) | `false` |
| **NestJS $\to$ HiveMQ $\to$ ESP32** | `GerminationChamber/{slaveKey}/control` | Flat JSON Object | `actuators.service.ts:212`<br>`esp32script.ino:514` | Pub: QoS 1 (NestJS)<br>Sub: QoS 0 (ESP32) | `false` |

### 3.2. Struktur Payload Aktual

#### A. Payload Telemetri (`GerminationChamber/{slaveKey}/data`)
```json
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {
        "suhu1": 24.5,
        "suhu2": 25.1,
        "kelembaban1": 82.3,
        "kelembaban2": 84.0,
        "water_level": 78,
        "cahaya": {
          "F1_415nm": 1200, "F2_445nm": 2100, "F3_480nm": 3400, "F4_515nm": 4500,
          "F5_555nm": 6200, "F6_590nm": 5800, "F7_630nm": 4100, "F8_680nm": 3200,
          "clear": 15400, "nir": 950
        }
      },
      "aktuator": {
        "mist_maker": false,
        "blower": false,
        "intakefan": 60,
        "exhaustfan": 50,
        "lampu1": false, "lampu2": false, "lampu3": false, "lampu4": false, "lampu5": false
      }
    }
  }
}
```
*Evaluasi Efisiensi:* Struktur 4 tingkat nesting (`GerminationChamber` $\to$ `slave1` $\to$ `sensor` $\to$ `cahaya`) menghabiskan memori RAM buffer ESP32 (~1.6 KB) dan memperlambat serialisasi ArduinoJson.

#### B. Payload Kontrol Aktuator (`GerminationChamber/{slaveKey}/control`)
```json
{
  "mist_maker": true,
  "blower": true,
  "intakefan": 80,
  "exhaustfan": 60,
  "lampu1": true
}
```
*Evaluasi Keamanan:* Parser ESP32 ([`esp32script.ino:197-212`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L197-L212)) menerapkan *strict reject* jika terdapat key asing di luar daftar aktuator yang disetujui. Namun, payload tidak menyertakan `timestamp`, `commandId`, atau `sequenceNumber`.

### 3.3. Penanganan Pesan Gagal, Duplikat & Identitas Chamber
1. **Deduplikasi Pesan:** Belum ada mekanisme deduplikasi. Pesan yang dipublish ulang akibat retransmisi jaringan akan dieksekusi berkali-kali secara membabi buta oleh ESP32.
2. **Ketiadaan Acknowledgment Langsung:** NestJS menganggap perintah berhasil jika broker menerima publish (QoS 1 PUBACK dari broker), namun tidak ada konfirmasi apakah ESP32 sedang online dan telah mengeksekusi perintah tersebut.
3. **Hardcoded Slave Key pada Firmware:** Firmware ESP32 mengikat string `"slave1"` secara statis pada kode C++ ([`esp32script.ino:51, 55, 712`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L51)). Firmware yang sama tidak dapat diflash ke modul ESP32 chamber 2 tanpa mengedit kode sumber secara manual.

---

## 4. Lokasi Logika AUTO/MANUAL: Kondisi Aktual vs Arsitektur Target

### 4.1. Kondisi Aktual (Fakta Kode)
- **Firmware ESP32:** Berperan murni sebagai *dumb I/O actuator receiver*. Firmware sama sekali tidak memiliki logika mandiri, tidak mengetahui ambang batas setpoint, dan tidak mengevaluasi sensor terhadap aktuator.
- **Backend NestJS:** Menyimpan mode operasi di database dan telah memiliki pustaka evaluator deterministik terisolasi ([`AutomationEvaluatorService`](file:///c:/Test%20flutter/germination_chamber/backend/src/automation/automation-evaluator.service.ts)), namun evaluator ini belum terhubung ke scheduler atau MQTT runtime.

### 4.2. Arsitektur Target (ESP32 sebagai Pengendali Utama)
Dalam arsitektur target, seluruh *closed-loop control* dipindahkan ke ESP32 agar sistem tahan terhadap putusnya koneksi jaringan (*fault-tolerant & edge autonomous*).

```
+-----------------------------------------------------------------------------------+
|                              FLUTTER APPLICATION                                  |
|  - UI Monitoring Telemetri Realtime & Histori                                     |
|  - Konfigurasi Setpoint & Ambang Batas                                            |
|  - Sakelar Kontrol Override Manual & Pemilihan Mode AUTO/MANUAL                   |
+-----------------------------------------------------------------------------------+
                                   │  ▲  HTTP REST API & Direct Realtime MQTT Listener
                                   ▼  │
+-----------------------------------------------------------------------------------+
|                              BACKEND NESTJS                                       |
|  - Data Logger Historis (MySQL chamber_sensor_logs & spectral_logs)               |
|  - Sinkronisasi Setpoint ke MQTT Broker (Topic: GerminationChamber/{slave}/setpoint)|
|  - Forwarding Kontrol Manual (Topic: GerminationChamber/{slave}/control)          |
|  - Audit Log Keputusan & Event History                                            |
+-----------------------------------------------------------------------------------+
                                   │  ▲  MQTT Protocol (HiveMQ / Mosquitto)
                                   ▼  │
+===================================================================================+
|                          ESP32 AUTONOMOUS CONTROLLER                              |
|  [Hardware Drivers]          [Non-Volatile Storage]     [Control Core]             |
|  - Wire / SHT31 Physical     - NVS / Preferences API    - AUTO Evaluation Engine   |
|  - AS7341 Spectral Physical  - Saved Setpoints (Local)  - Hysteresis Temp & RH     |
|  - Analog Water Sensor       - Saved Operating Mode     - Dry-Run Safety Lock      |
|  - PWM / Relay GPIO Drivers  - Slave Key Identity       - Sensor Stale Failsafe    |
|                                                         - Non-blocking Loop Engine |
+===================================================================================+
```

---

## 5. Gap Analysis: Kondisi Aktual vs Target Pengendali Utama

| Fitur / Komponen | Kondisi Aktual di Kode | Target Arsitektur Pengendali Utama | Status Gap |
|---|---|---|---|
| **Driver Sensor Fisik** | Menggunakan simulator `random(...)` ([`esp32script.ino:641-690`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L641-L690)). Driver I2C Wire/SHT31/AS7341 belum ada. | Driver I2C non-blocking dengan deteksi sensor unplugged/corrupt. | 🔴 **Belum Ada** |
| **Penyimpanan Setpoint Lokal** | Tidak ada kode NVS/Preferences/EEPROM pada firmware. | Penyimpanan setpoint lengkap di Flash NVS ESP32 via library `Preferences.h`. | 🔴 **Belum Ada** |
| **Topik Sinkronisasi Setpoint** | Tidak ada publikasi setpoint via MQTT dari NestJS. | Penambahan topik `GerminationChamber/{slaveKey}/setpoint` (QoS 1, retain: true). | 🔴 **Belum Ada** |
| **Logika AUTO di Firmware** | Nol. Firmware hanya mengeksekusi kontrol manual dari MQTT. | State-machine AUTO lokal di ESP32 mengevaluasi pembacaan sensor terhadap setpoint NVS. | 🔴 **Belum Ada** |
| **Histeresis Mikroklimat di Firmware** | Histeresis hanya ada di NestJS `AutomationEvaluatorService`. | Deadband histeresis suhu ($\pm 0.5^\circ\text{C}$) & RH ($\pm 2.0\%$) berjalan di ESP32. | 🔴 **Belum Ada** |
| **Interlock Proteksi Kering (Dry-Run)** | Logika hanya di NestJS evaluator; firmware tidak mengecek level air saat menyalakan mist maker. | Interlock keras (*hard interlock*) di firmware: Mist Maker mati otomatis jika level air < 20% atau sensor air disconnect. | 🔴 **Belum Ada** |
| **Offline Autonomy & Non-blocking Network** | Firmware menggunakan blocking `while (!mqttClient.connected()) delay(3000)` ([`esp32script.ino:477-542`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L477-L542)). Loop membeku saat internet putus. | Loop kontrol mandiri berbasis non-blocking timer (`millis()`). Reconnect jaringan di latar belakang tanpa menghentikan kontrol mikroklimat. | 🔴 **Celah Bahaya Kritis** |
| **Konfigurabilitas Slave Key** | String hardcoded `"slave1"` pada kode sumber ESP32. | Konfigurasi slaveKey dinamis tersimpan di NVS (misal via Bluetooth BLE setup atau serial provisioning). | 🟡 **Perlu Refactoring** |
| **Feedback Kondisi Aktuator** | Memantulkan variabel memori RAM ESP32. | Loopback monitoring pin GPIO / sensor arus / relay feedback state. | 🟡 **Tersimulasi Memori** |
| **Hardware Watchdog Timer (WDT)** | Tidak ada pengaktifan WDT pada firmware. | Task WDT / Hardware WDT aktif (reset otomatis jika firmware mengalami deadlock/freeze). | 🔴 **Belum Ada** |

---

## 6. Analisis Ketahanan Offline & Risiko Keselamatan

### 6.1. Temuan Kritis: Mengapa Firmware Aktual Berbahaya Saat Koneksi Putus?
Pada baris 595-618 [`esp32script/esp32script.ino`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L595-L618):
```cpp
if (WiFi.status() != WL_CONNECTED) {
  connectWiFi(); // Blocking loop: while (WiFi.status() != WL_CONNECTED) { delay(500); }
}
if (!mqttClient.connected()) {
  connectMQTT(); // Blocking loop: while (!mqttClient.connected()) { delay(3000); }
}
```
**Skenario Bahaya Nyata Jika Aktuator Fisik Aktif:**
1. Bilik sedang menjalankan Mist Maker untuk menaikkan kelembaban.
2. Router WiFi atau koneksi broker MQTT terputus.
3. ESP32 langsung masuk ke dalam fungsi `connectWiFi()` / `connectMQTT()`, dan loop eksekusi utama **berhenti total**.
4. Pembacaan level air dan sensor kelembaban tidak lagi dievaluasi.
5. Transduser ultrasonik Mist Maker **tetap menyala tanpa pengawas**, air tangki habis menguap, transduser mengalami pemanasan berlebih (*thermal runaway* / terbakar).

### 6.2. Persyaratan Desain Arsitektur Baru untuk Offline Autonomy
1. **Loop Kontrol Terpisah dari Loop Jaringan:**
   Loop evaluasi keselamatan fisik (sensor $\to$ setpoint $\to$ aktuator) harus dieksekusi setiap detik menggunakan timer `millis()` independen, atau menggunakan FreeRTOS Core 1 terpisah dari Core 0 (WiFi/MQTT stack).
2. **Reconnection Non-blocking:**
   Pemeriksaan WiFi dan MQTT tidak boleh menggunakan perulangan `while (!connected) delay(...)`. Harus menggunakan *state machine* dengan interval pengecekan berkala (misal mencoba reconnect setiap 10 detik tanpa memblokir CPU).
3. **Penyimpanan Lokal Persisten:**
   Saat ESP32 reboot di tengah hilangnya koneksi, firmware harus membaca setpoint dan status mode terakhir dari Flash NVS, lalu langsung memulai siklus kontrol otomatis yang aman tanpa menunggu koneksi MQTT tersambung.

---

## 7. Rencana Perubahan Bertahap & Berurutan (Migration Roadmap)

Migrasi menuju ESP32 sebagai pengendali utama harus dilakukan secara bertahap dengan urutan dependensi ketat agar sistem tidak pernah berada dalam kondisi *broken*:

```mermaid
graph TD
    Phase1[Fase 1: Standarisasi Protokol MQTT & Penambahan Topik Setpoint]
    Phase2[Fase 2: Perbaikan Arsitektur Jaringan Firmware ESP32 Non-blocking]
    Phase3[Fase 3: Implementasi NVS Storage & Parser Setpoint di ESP32]
    Phase4[Fase 4: Porting Logika Deterministik AUTO ke Firmware C++]
    Phase5[Fase 5: Sinkronisasi Backend NestJS & Logging Audit Otomatisasi]
    Phase6[Fase 6: Pengujian Integrasi Bertahap & Verifikasi Hardware Fisik]

    Phase1 --> Phase2
    Phase2 --> Phase3
    Phase3 --> Phase4
    Phase4 --> Phase5
    Phase5 --> Phase6
```

### Rincian Tahapan Implementasi:

#### Tahap 1: Ekstensi Protokol MQTT & Kontrak Data
- **Topik Baru:**
  - `GerminationChamber/{slaveKey}/setpoint`: NestJS mem-publish konfigurasi setpoint ke ESP32 (QoS 1, `retain: true` agar saat ESP32 online langsung menerima setpoint terakhir).
  - `GerminationChamber/{slaveKey}/mode`: Sinkronisasi mode operasi (`operatingMode`: `auto` / `manual`) ke ESP32.
  - `GerminationChamber/{slaveKey}/status`: Laporan status internal ESP32 (status jaringan, uptime, status interlock, failsafe mode).
- **Format Payload Setpoint:**
  JSON ringkas memuat `temp_target`, `temp_lower`, `temp_upper`, `humidity_target`, `humidity_lower`, `humidity_upper`, `intake_fan`, `exhaust_fan`, `blower_delay`, `mist_off`.

#### Tahap 2: Refactoring Firmware ESP32 Menjadi Non-blocking
- Mengganti perulangan blocking `while (!connected)` dengan state-machine reconnect non-blocking.
- Mengaktifkan Task Watchdog Timer (WDT) dengan batas waktu 8 detik untuk mencegah firmware hang.
- Memastikan eksekusi kontrol aktuator tetap berjalan normal meski WiFi/MQTT terputus total.

#### Tahap 3: Implementasi Penyimpanan Lokal (NVS / Preferences)
- Menggunakan library resmi ESP32 `#include <Preferences.h>`.
- Menyimpan namespace `"chamber_cfg"`:
  - `slave_key` (string, misal `"slave1"`)
  - `operating_mode` (uint8_t: 0 = manual, 1 = auto)
  - `temp_setpoint`, `temp_lower`, `temp_upper` (float)
  - `humidity_setpoint`, `humidity_lower`, `humidity_upper` (uint8_t)
  - `intake_fan_default`, `exhaust_fan_default` (uint8_t)
- Membaca NVS saat fungsi `setup()`. Jika NVS kosong, gunakan nilai fallback konservatif yang aman.

#### Tahap 4: Porting Logika Evaluator AUTO ke Firmware C++
- Mengadaptasi aturan deterministik dari [`backend/src/automation/automation-evaluator.service.ts`](file:///c:/Test%20flutter/germination_chamber/backend/src/automation/automation-evaluator.service.ts) ke dalam fungsi C++ `evaluateMicroclimateControl()` di ESP32:
  - Prioritas Failsafe (sensor disconnect, water level < 20%).
  - Histeresis suhu & kelembaban.
  - Sinkronisasi Mist Maker dan Blower.
  - Mode override manual per aktuator.
- Evaluasi dijalankan setiap 1.000 ms pada loop utama.

#### Tahap 5: Pembaruan Backend NestJS
- Memperbarui [`SetpointsService.updateSetpoints()`](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.service.ts#L84): Setelah berhasil update ke MySQL, publish payload setpoint baru ke broker MQTT dengan topik `GerminationChamber/{slaveKey}/setpoint`.
- Memperbarui [`ActuatorsService.updateActuators()`](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts#L177): Saat user mengubah `operatingMode`, publish pesan mode ke topik `GerminationChamber/{slaveKey}/mode`.
- Backend beralih peran dari evaluator aktif menjadi *supervisory watcher* (mencatat telemetri, mendeteksi alarm jika ESP32 offline, dan memverifikasi kesesuaian feedback).

#### Tahap 6: Integrasi UI Flutter
- Aplikasi Flutter tetap menggunakan API REST yang sudah ada (tidak ada breaking change pada halaman `ControlSetpointScreen` atau `DashboardScreen`).
- Menambahkan indikator status sinkronisasi setpoint hardware (apakah setpoint di UI sudah tersinkronisasi ke Flash ESP32).

---

## 8. Strategi Pengujian & Mitigasi Risiko

### 8.1. Matrix Pengujian Bertahap
1. **Pengujian Virtual / Memory Mock (Sebelum Pin Fisik Aktif):**
   - Menguji parser JSON setpoint baru dan NVS read/write di ESP32 tanpa menyalakan pin fisik.
   - Menguji simulasi hilangnya jaringan MQTT dengan mematikan koneksi broker; verifikasi bahwa ESP32 tetap mengevaluasi mikroklimat internal dan tidak freeze.
2. **Pengujian Idempotensi & Anti-Flapping:**
   - Menguji nilai sensor pada batas deadband histeresis (misal suhu berosilasi di sekitar 30.5°C) untuk memastikan relay tidak berbunyi cetak-cetek (*relay chattering*).
3. **Pengujian Failsafe Kekeringan Air:**
   - Menstimulasikan `waterLevel < 20%`; pastikan perintah Mist Maker langsung dipaksa OFF dalam waktu < 500 ms tanpa mempedulikan seberapa rendah nilai kelembaban udara.

### 8.2. Rambu Keselamatan Perangkat Keras
> [!CAUTION]
> **Peringatan Kritis untuk Pengaktifan Aktuator Fisik di Masa Mendatang:**
> 1. Jangan mengubah `ENABLE_PHYSICAL_ACTUATORS` menjadi `true` sebelum verifikasi multimeter dan skema perkabelan relay dilakukan.
> 2. Kipas DC berkecepatan variabel (0–100%) tidak boleh dihubungkan ke relay kontak mekanis; kipas PWM memerlukan sirkuit driver MOSFET dengan frekuensi LEDC ESP32 yang terkalibrasi.
> 3. Mist maker ultrasonik wajib memiliki proteksi sakelar pelampung mekanis seri (*float switch hardware interlock*) di jalur daya VCC sebagai pengaman ganda jika terjadi kegagalan software mikrokontroler.

---

## 9. Kesimpulan Audit

1. **Kelayakan Arsitektur:** Arsitektur target dengan ESP32 sebagai pengendali utama adalah langkah teknis yang **sangat tepat dan sesuai standar industri IoT/Greenhouse Automation**. Sistem kontrol mikroklimat tidak boleh bergantung pada kestabilan internet atau server cloud/backend.
2. **Kondisi Kode Saat Ini:** ESP32 saat ini masih berupa simulator pasif. Seluruh fondasi REST API backend, skema database MySQL, dan UI Flutter telah siap serta terstruktur dengan rapi untuk mendukung transisi ini tanpa perlu merombak antarmuka pengguna.
3. **Rekomendasi Utama:** Melanjutkan pengembangan firmware ESP32 untuk mengimplementasikan *non-blocking state machine*, penyimpanan NVS, dan porting aturan deterministik dari backend ke mikrokontroler sesuai roadmap yang telah disusun.

---

## 10. Implementasi Tahap 1: Refactor Reconnect ESP32 Menjadi Non-Blocking

### 10.1. Ringkasan Perubahan
- **File Dimodifikasi:** [`esp32script/esp32script.ino`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino)
- **Fokus:** Menghapus seluruh loop blocking `while()` dan `delay()` pada proses inisialisasi dan reconnect jaringan, menggantikannya dengan state machine non-blocking berbasis `millis()`.

### 10.2. Perbandingan Perilaku Sebelum vs Sesudah
| Aspek | Sebelum Refactoring | Sesudah Refactoring (Tahap 1) |
|---|---|---|
| **Wi-Fi Connection Loop** | Blocking: `while (WiFi.status() != WL_CONNECTED) { delay(500); }` | Non-blocking via `maintainWiFiConnection(millis())`. Menjaga state dan hanya mencoba `WiFi.begin()` jika terputus dengan interval retry minimal 10 detik. |
| **MQTT Connection Loop** | Blocking: `while (!mqttClient.connected()) { ... delay(3000); }` | Non-blocking via `maintainMQTTConnection(millis())` dengan **Exponential Backoff** (awal 5 detik, berganda hingga maksimal 60 detik). |
| **Perilaku Startup (`setup()`)** | Menunggu Wi-Fi dan MQTT terhubung secara blocking sebelum `setup()` selesai. Jika broker/AP mati, firmware freeze di `setup()`. | Failsafe pin aktuator tetap dijalankan pertama kali. Inisiasi koneksi dilakukan asinkron, dan `setup()` langsung selesai ke `loop()` dalam ~1 detik. |
| **Kemandirian Loop Sensor** | Terhenti total jika Wi-Fi atau MQTT terputus karena terperangkap di dalam `while`. | Loop sensor (interval 5000ms) dan cetak serial monitor **tetap berjalan terus menerus** tanpa terpengaruh status jaringan. |
| **Telemetry Publish Saat Offline** | Memanggil `mqttClient.publish()` tanpa guard pengecekan status koneksi. | Diproteksi dengan pengecekan `mqttClient.connected()`. Jika offline, publish dilewati secara aman (`STATUS : PUBLISH DILEWATI (MQTT TIDAK TERHUBUNG)`). |
| **MQTT Client Loop** | Dipanggil setelah melewati blok reconnect blocking. | `mqttClient.loop()` dipanggil secara rutin pada setiap iterasi `loop()` saat koneksi MQTT aktif. |
| **Watchdog Timer** | Belum ada. | Tidak ditambahkan sesuai batasan tahap 1 (menghindari penambahan WDT tanpa audit kompatibilitas mendalam). |
| **Konfigurasi Aktuator** | `ENABLE_PHYSICAL_ACTUATORS = false` | Tetap `ENABLE_PHYSICAL_ACTUATORS = false`, seluruh pin GPIO `-1`. |

### 10.3. Pengujian dan Batasan
- **Verifikasi Kompilasi:** Firmware berhasil dikompilasi menggunakan core ESP32 (`esp32:esp32:esp32`) dan library `PubSubClient` serta `ArduinoJson`.
- **Keterbatasan Pengujian Fisik:** Pengujian kehilangan sinyal Wi-Fi fisik dan pemulihan broker di perangkat keras riil **belum diuji secara fisik** (*unverified on physical hardware*) karena perangkat keras ESP32 saat ini tidak tersambung ke workstation pengujian. Verifikasi dilakukan sepenuhnya pada level logika software dan validasi kompilasi.

---

## 11. Implementasi Tahap 2: Struktur Konfigurasi dan NVS ESP32

### 11.1. Ringkasan Perubahan
- **File Baru:**
  - [`esp32script/chamber_config.h`](file:///c:/Test%20flutter/germination_chamber/esp32script/chamber_config.h): Header portabel C++ mendefinisikan struct `ChamberConfig`, konstanta limit fisik, default eksplisit, validasi relasional batas bawah/target/atas, dirty-checking, dan utilitas CRC32 IEEE 802.3.
  - [`esp32script/test_config.cpp`](file:///c:/Test%20flutter/germination_chamber/esp32script/test_config.cpp): Test suite unit native (31 assertions) menguji seluruh kasus batas validasi parameter, relasional, schema mismatch, identitas chamber, integritas checksum, dirty-check, dan proteksi rollback atomik.
- **File Dimodifikasi:**
  - [`esp32script/esp32script.ino`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino): Mengintegrasikan `<Preferences.h>` dan `chamber_config.h`, menambahkan implementasi NVS load/save/update, logging diagnostik Serial, serta memanggil inisialisasi NVS dan self-test saat `setup()`.

### 11.2. Struktur Parameter dan Batasan Validasi
| Parameter | Tipe Data | Rentang Valid | Relasional / Dependensi | Nilai Default Fallback |
|---|---|---|---|---|
| `magic` | `uint32_t` | `0x4743484D` ("GCHM") | Wajib cocok persis | `0x4743484D` |
| `schemaVersion` | `uint16_t` | `1` | Wajib sesuai versi aktif | `1` |
| `status` | `uint8_t` | `0` (UNCONFIRMED), `1` (CONFIRMED) | Menandai status persetujuan konfigurasi | `0` (`DEFAULT_UNCONFIRMED`) |
| `operatingMode` | `uint8_t` | `0` (MANUAL), `1` (AUTO) | Mode operasi sistem | `0` (`MODE_MANUAL`) |
| `slaveKey` | `char[16]` | Diawali `"slave"`, panjang $\ge$ 5 | Identitas unik chamber | `"slave1"` |
| `tempSetpoint` | `float` | 0.0 - 50.0 °C | `tempLower <= tempSetpoint <= tempUpper` | 28.0 °C |
| `tempLower` | `float` | 0.0 - 50.0 °C | Batas bawah suhu | 26.0 °C |
| `tempUpper` | `float` | 0.0 - 50.0 °C | Batas atas suhu | 30.0 °C |
| `humiditySetpoint` | `float` | 0.0 - 100.0 % | `humidityLower <= humiditySetpoint <= humidityUpper` | 85.0 % |
| `humidityLower` | `float` | 0.0 - 100.0 % | Batas bawah kelembaban | 80.0 % |
| `humidityUpper` | `float` | 0.0 - 100.0 % | Batas atas kelembaban | 90.0 % |
| `lightSetpoint` | `uint32_t` | 0 - 20.000 Lux/count | `lightLower <= lightSetpoint <= lightUpper` | 7.000 |
| `lightLower` | `uint32_t` | 0 - 20.000 Lux/count | Batas bawah cahaya | 6.000 |
| `lightUpper` | `uint32_t` | 0 - 20.000 Lux/count | Batas atas cahaya | 8.000 |
| `intakeFanSpeed` | `uint8_t` | 0 - 100 % | Kecepatan kipas intake | 60 % |
| `exhaustFanSpeed` | `uint8_t` | 0 - 100 % | Kecepatan kipas exhaust | 50 % |
| `blowerDelay` | `uint16_t` | 0 - 3.600 detik | Waktu tunda blower | 60 detik |
| `mistOff` | `uint16_t` | 0 - 3.600 detik | Waktu henti mist maker | 50 detik |
| `checksum` | `uint32_t` | CRC32 valid | Menjamin integritas data dari kerusakan flash | Terhitung otomatis |

### 11.3. Penanganan Kegagalan & Proteksi Flash
1. **Penanganan NVS Kosong:** Jika flash belum pernah ditulisi atau kunci `"config"` tidak ditemukan, firmware secara eksplisit memuat `getDefaultChamberConfig()`, menetapkan status `DEFAULT_UNCONFIRMED`, dan menampilkan peringatan bahwa parameter ini belum disetujui untuk tanaman nyata.
2. **Proteksi Rollback Atomik:** Ketika kandidat konfigurasi baru tidak valid atau parsial, fungsi `updateChamberConfig()` menolak pembaruan, membatalkan penulisan flash, dan mempertahankan konfigurasi valid terakhir (`activeChamberConfig`) tanpa distorsi.
3. **Pencegahan Penulisan Berulang (Wear Leveling):** Fungsi `isConfigEqual()` membandingkan seluruh parameter fungsional kandidat terhadap konfigurasi aktif. Jika identik, penulisan ke NVS flash dilewati.
4. **Verifikasi Read-Back:** Setelah penulisan blob ke NVS, firmware membaca kembali data dari flash dan memverifikasi checksum CRC32 untuk memastikan tidak terjadi kegagalan hardware flash.

### 11.4. Hasil Pengujian & Batasan
- **Pengujian Unit Native (Host MinGW G++):** 31 / 31 test case pada `test_config.cpp` lulus (*all passed*), memverifikasi validasi rentang fisik, relasional, magic header, skema, dirty check, dan simulasi rollback.
- **Verifikasi Kompilasi ESP32:** Kompilasi biner `esp32script` sukses menggunakan `arduino-cli`.
- **Keterbatasan Pengujian Fisik:** Siklus read/write pada chip Flash ESP32 fisik belum diuji secara perangkat keras karena modul fisik tidak tersambung langsung.

---

## 12. Implementasi Tahap 3: Sinkronisasi Setpoint NestJS ke ESP32 melalui MQTT

### 12.1. Ringkasan Perubahan
- **Firmware ESP32:**
  - [`esp32script/chamber_config.h`](file:///c:/Test%20flutter/germination_chamber/esp32script/chamber_config.h):
    - Mengintegrasikan fungsi deserialisasi dan validasi payload MQTT setpoint `parseAndValidateSetpointPayload()`.
    - Mendukung struktur payload JSON terstruktur (grup: `temp`, `humidity`, `light`, `ventilation`, `timing`) serta fallback format flat.
    - Melakukan validasi monotonic versioning (menolak payload versi lama/stale).
    - Menolak konfigurasi parsial, chamber mismatch, dan relasi batas yang bertentangan.
  - [`esp32script/esp32script.ino`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino):
    - Menambahkan definisi topik MQTT: `GerminationChamber/slave1/setpoint` dan `GerminationChamber/slave1/ack`.
    - Mendaftarkan subscription `topic_setpoint` pada `maintainMQTTConnection()` saat koneksi aktif.
    - Mengimplementasikan pengiriman respons konfirmasi `sendSetpointAck(version, accepted, persistedNvs, errorReason)`.
    - Memperbarui `mqttCallback()` untuk membedakan pesan setpoint dan kontrol aktuator, menjalankan validasi atomik, menyimpan ke NVS flash, dan mengirimkan ACK hasil evaluasi.
- **Backend NestJS:**
  - [`backend/src/setpoints/dto/setpoint.dto.ts`](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/dto/setpoint.dto.ts):
    - Menambahkan tipe status sinkronisasi: `SetpointSyncStatus` (`IN_SYNC`, `PENDING`, `REJECTED`, `FAILED`, `DEFAULT_UNCONFIRMED`, `UNKNOWN`).
    - Menambahkan interface `SetpointMqttPayload` (struktur payload MQTT lengkap 13 parameter + metadata versi monotonik).
    - Menambahkan interface `SetpointAckDto` untuk menangkap pengakuan dari ESP32.
    - Menambahkan field opsional `syncStatus`, `activeVersion`, `acknowledgedVersion`, dan `syncErrorReason` pada `SetpointResponseDto`.
  - [`backend/src/setpoints/setpoints.module.ts`](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.module.ts):
    - Mengimpor `MqttModule` untuk menginjeksikan `MqttService` ke dalam `SetpointsService`.
  - [`backend/src/mqtt/mqtt.service.ts`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts):
    - Menambahkan parameter `retain = false` pada fungsi `publish()` (default false, dapat diatur true untuk konfigurasi retain broker).
    - Menambahkan registrasi handler terdesentralisasi `registerAckHandler(type, handler)`.
    - Mendaftarkan subscription otomatis topik `GerminationChamber/+/ack`.
    - Mengimplementasikan `handleIncomingAck(slaveKey, payload)` untuk validasi integritas topik/slaveKey dan meneruskan ke handler yang sesuai.
  - [`backend/src/setpoints/setpoints.service.ts`](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.service.ts):
    - Mengimplementasikan lifecycle `OnModuleInit` untuk mendaftarkan callback `SETPOINT_ACK`.
    - Menyimpan in-memory state sinkronisasi per chamber (`syncStates`).
    - Menghitung monotonic versioning yang stabil: $\max(\text{epochSeconds}, \text{activeVersion} + 1)$.
    - Mempublikasikan seluruh 13 parameter aktif ke `GerminationChamber/{slaveKey}/setpoint` (QoS 1, `retain: true`).
    - Menangani status `FAILED` jika publikasi broker gagal tanpa berasumsi ESP32 telah menerima setpoint.
    - Menangani pesan ACK secara idempoten: mengabaikan stale ACK (versi lama), memperbarui status menjadi `IN_SYNC` jika diterima atau `REJECTED` jika ditolak.
    - Memetakan status sinkronisasi pada endpoint `getSetpoints()` dan `updateSetpoints()` tanpa merusak format DTO Flutter yang sudah ada.

### 12.2. Format Payload Kontrak MQTT
1. **Topik Publikasi Konfigurasi (Backend $\to$ ESP32):**
   - **Topik:** `GerminationChamber/{slaveKey}/setpoint`
   - **QoS:** 1, **Retain:** `true`
   - **Payload JSON:**
     ```json
     {
       "version": 1792907409,
       "timestamp": 1792907409,
       "slaveKey": "slave1",
       "temp": { "target": 28.5, "lower": 26.0, "upper": 30.0 },
       "humidity": { "target": 87.0, "lower": 80.0, "upper": 90.0 },
       "light": { "target": 7000, "lower": 6000, "upper": 8000 },
       "ventilation": { "intakeFanSpeed": 60, "exhaustFanSpeed": 50 },
       "timing": { "blowerDelay": 60, "mistOff": 50 }
     }
     ```
2. **Topik Acknowledgment (ESP32 $\to$ Backend):**
   - **Topik:** `GerminationChamber/{slaveKey}/ack`
   - **QoS:** 1, **Retain:** `false`
   - **Payload JSON (Sukses):**
     ```json
     {
       "slaveKey": "slave1",
       "type": "SETPOINT_ACK",
       "version": 1792907409,
       "accepted": true,
       "persistedNvs": true,
       "timestamp": 4210
     }
     ```
   - **Payload JSON (Ditolak):**
     ```json
     {
       "slaveKey": "slave1",
       "type": "SETPOINT_ACK",
       "version": 1792907409,
       "accepted": false,
       "persistedNvs": false,
       "errorReason": "tempLower (29.50) > tempSetpoint (28.00)",
       "timestamp": 4215
     }
     ```

### 12.3. Mekanisme Versi Monotonik dan Status Sinkronisasi
1. **Pembangkitan Versi:**
   - Dihitung saat `updateSetpoints()` berhasil menyimpan data ke MySQL:
     $$\text{version} = \max(\lfloor\text{Date.now()} / 1000\rfloor, (\text{previousVersion} \lor 0) + 1)$$
   - Menjamin urutan bilangan bulat selalu bertambah (*strictly monotonically increasing*) meskipun pembaruan HTTP PATCH terjadi berturut-turut dalam milidetik yang sama.
2. **Status Sinkronisasi yang Diekspos ke Flutter:**
   - `DEFAULT_UNCONFIRMED`: Startup awal ketika setpoint belum pernah disinkronkan melalui MQTT.
   - `PENDING`: Konfigurasi telah disimpan di MySQL dan dikirim ke MQTT broker, sedang menunggu ACK dari ESP32.
   - `IN_SYNC`: ESP32 berhasil memvalidasi payload dan menyimpannya ke flash NVS.
   - `REJECTED`: ESP32 menolak konfigurasi (misal nilai di luar rentang firmware atau korup flash).
   - `FAILED`: Backend gagal mempublikasikan pesan ke MQTT broker (misal broker disconnect/timeout).
3. **Idempotensi & Proteksi Stale ACK:**
   - Jika ESP32 mengirim ACK untuk versi yang lebih lama daripada versi target yang sedang ditunggu backend ($\text{ack.version} < \text{currentSync.activeVersion}$), backend mencatat peringatan dan mengabaikan ACK tersebut tanpa mengubah status menjadi `IN_SYNC`.
   - Penerimaan ACK duplikat untuk versi yang sama diproses secara idempoten tanpa menimbulkan error.

### 12.4. Hasil Pengujian Aktual
- **Unit Test C++ (MinGW G++):** 39 / 39 test case lulus (*all passed*), termasuk 8 test baru untuk validasi payload setpoint JSON, proteksi versi kedaluwarsa, penolakan payload parsial, dan boundary checks.
- **Unit Test Backend (Vitest):** 117 / 117 test case lulus (*all passed* di 8 test file), termasuk 14 test di `setpoints.service.spec.ts` dan 20 test di `mqtt.service.spec.ts`.
- **Kompilasi Firmware ESP32 (Arduino-CLI):** Biner `esp32script.ino` berhasil dikompilasi tanpa error (`Sketch uses 946963 bytes, Global variables use 46936 bytes`).
- **Keterbatasan Pengujian Fisik:**
  - Jaringan MQTT fisik end-to-end antara ESP32 riil dan server HiveMQ publik belum diuji secara hardware langsung (*unverified on physical hardware*) karena perangkat keras ESP32 saat ini tidak tersambung ke workstation pengujian. Pengujian dilakukan secara menyeluruh menggunakan mock broker lokal, deserializer test, dan unit testing.

---

## 13. Tahap 3.1: Audit & Hardening Sinkronisasi Setpoint MQTT

### 13.1. Temuan Audit dan Solusi Hardening
1. **Ketahanan Versi & Status Terhadap Backend Restart (Migration 003):**
   - *Temuan:* Pada Tahap 3 awal, `syncStates` disimpan dalam `Map` di memori. Jika backend restart, status kembali ke `DEFAULT_UNCONFIRMED` dan counter versi lokal hilang.
   - *Perbaikan:* Menerapkan migrasi database [`003_add_setpoint_sync_to_chamber_setpoints.sql`](file:///c:/Test%20flutter/germination_chamber/backend/src/database/migrations/003_add_setpoint_sync_to_chamber_setpoints.sql) yang menambahkan kolom `config_version`, `ack_version`, `sync_status`, `sync_error`, dan `sync_requested_at` pada tabel `chamber_setpoints`. Sumber kebenaran versi dan status kini berada persisten di MySQL.
2. **Pencegahan Race Condition Pembaruan Bersamaan (*Concurrent PATCH*):**
   - *Temuan:* Dua permintaan PATCH bersamaan dapat membaca versi lama secara paralel dan menghasilkan versi duplikat.
   - *Perbaikan:* Menambahkan per-chamber lock queue (`withChamberLock`) di `SetpointsService`. Permintaan kedua diserialisasi dan membaca versi yang telah diperbarui oleh permintaan pertama, menjamin versi monotonik strictly increasing.
3. **Pembedaan Status & Mekanisme ACK Timeout:**
   - *Temuan:* Ketiadaan ACK dari ESP32 yang offline menyebabkan status tertahan di `PENDING` tanpa batas.
   - *Perbaikan:* Menambahkan status `TIMEOUT` pada `SetpointSyncStatus`. Metode `getSetpoints()` membandingkan `now - sync_requested_at > ackTimeoutMs` (default 10 detik). Jika melewati batas waktu, status secara persisten diperbarui menjadi `TIMEOUT`.
4. **Idempotensi & Penanganan Konflik Versi Sama pada Firmware:**
   - *Temuan:* Firmware belum membedakan paket berulang yang identik vs paket yang memiliki versi sama namun memuat parameter berbeda.
   - *Perbaikan:* Pada `parseAndValidateSetpointPayload()` di `chamber_config.h`, jika `incomingVersion == activeVersion`:
     - Jika seluruh parameter identik: Diizinkan secara idempoten (penulisan flash NVS dilewati oleh dirty-check).
     - Jika parameter berbeda: Ditolak dengan alasan `Konflik versi: v{version} sudah aktif dengan parameter berbeda`.
5. **Validasi Strict Non-Finite & Buffer Size:**
   - *Backend:* Menolak angka non-finite (`Infinity`, `-Infinity`, `NaN`) dengan `BadRequestException`.
   - *Firmware:* Menambahkan pengecekan `std::isnan()` dan `std::isinf()` serta pembatasan ukuran payload maksimal 2048 bytes.

### 13.2. Verifikasi 10 Skenario Pengujian Integrasi
Pengujian integrasi lokal pada [`setpoints-sync.integration.spec.ts`](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints-sync.integration.spec.ts) memverifikasi 10 skenario:
1. `PATCH` $\to$ DB $\to$ MQTT publish $\to$ ESP32 receive $\to$ NVS save $\to$ ACK $\to$ backend `IN_SYNC`.
2. ESP32 menolak konfigurasi tidak valid $\to$ backend `REJECTED` dengan alasan spesifik.
3. Broker gagal publish $\to$ backend `FAILED` persisten.
4. ESP32 tidak mengirim ACK sampai batas waktu $\to$ backend beralih ke `TIMEOUT`.
5. Backend restart saat `PENDING` $\to$ status pulih utuh dari database tanpa reset.
6. Dua `PATCH` paralel $\to$ diserialisasi, versi monotonik bertambah $v_2 > v_1$.
7. ACK lama (stale) tiba setelah versi baru aktif $\to$ diabaikan tanpa mengubah status aktif.
8. ESP32 yang baru boot menerima pesan retained lama $\to$ ditolak dengan "Versi kedaluwarsa".
9. Kegagalan NVS flash di ESP32 $\to$ ditolak, backend `REJECTED`.
10. Konfigurasi identik dikirim ulang $\to$ diproses idempoten, penulisan flash dilewati.

### 13.3. Hasil Pengujian Aktual
- **Unit Test C++ (MinGW G++):** 43 / 43 test case lulus (*all passed*).
- **Test Suite Backend (Vitest):** 128 / 128 test case lulus (*all passed* di 9 test suite).
- **Kompilasi Firmware ESP32 (Arduino-CLI):** Kompilasi biner `esp32script.ino` sukses (947.647 bytes / 72% program storage, 46.936 bytes dynamic memory).

---

## 14. Implementasi Tahap 4: Sinkronisasi Mode AUTO/MANUAL Flutter, NestJS, dan ESP32

Tahap 4 mengimplementasikan sinkronisasi dua arah untuk mode operasi (`MANUAL` dan `AUTO`) antara antarmuka Flutter, API NestJS, basis data MySQL, dan firmware ESP32 dengan prinsip ketahanan jaringan, monotonic versioning, dan pemisahan kontrol fisik.

### 14.1. Arsitektur Sinkronisasi Mode Operasi

```mermaid
sequenceDiagram
    autonumber
    actor User as Pengguna (Flutter)
    participant Nest as Backend NestJS
    participant DB as MySQL Database
    participant Broker as MQTT Broker
    participant ESP as Firmware ESP32 (NVS)

    User->>Nest: PATCH /actuators/:chamberKey (operating_mode: "AUTO")
    activate Nest
    Nest->>DB: Mutex Lock Chamber & Fetch State
    Nest->>Nest: Bump mode_version = max(now_sec, prev_ver + 1)
    Nest->>DB: UPDATE chamber_actuator_commands (mode_sync_status = "PENDING")
    Nest->>Broker: Publish GerminationChamber/{slaveKey}/mode (QoS 1, retain: true)
    Nest-->>User: 200 OK (mode: AUTO, mode_sync_status: PENDING, mode_version)
    deactivate Nest

    Broker->>ESP: Incoming MQTT payload on topic_mode
    activate ESP
    ESP->>ESP: parseAndValidateModePayload()
    alt Validasi Berhasil
        ESP->>ESP: Atomically write to NVS (mode & modeVersion)
        ESP->>Broker: Publish GerminationChamber/{slaveKey}/ack (type: MODE_ACK, accepted: true, persistedNvs: true)
    else Validasi Gagal / Stale
        ESP->>Broker: Publish GerminationChamber/{slaveKey}/ack (type: MODE_ACK, accepted: false, errorReason)
    end
    deactivate ESP

    Broker->>Nest: Incoming ACK on GerminationChamber/{slaveKey}/ack
    activate Nest
    Nest->>DB: Mutex Lock Chamber & Fetch State
    alt ACK Version == mode_version & accepted == true
        Nest->>DB: UPDATE (mode_sync_status = "IN_SYNC", mode_ack_version = version)
    else ACK Version == mode_version & accepted == false
        Nest->>DB: UPDATE (mode_sync_status = "REJECTED", mode_sync_error = reason)
    else ACK Version < mode_version
        Nest->>Nest: Ignore stale ACK
    end
    deactivate Nest

    User->>Nest: Polling / Refresh GET /actuators/:chamberKey
    Nest-->>User: State with mode_sync_status (IN_SYNC / REJECTED / TIMEOUT)
```

### 14.2. Detail Komponen & Database

1. **Database Schema (Migration `004_add_mode_sync_to_actuator_commands.sql`):**
   - Menambahkan kolom berikut pada tabel `chamber_actuator_commands`:
     - `mode_version INT UNSIGNED NOT NULL DEFAULT 1`: Versi monotonic konfigurasi mode.
     - `mode_ack_version INT UNSIGNED NULL`: Versi terakhir yang dikonfirmasi oleh ESP32.
     - `mode_sync_status VARCHAR(32) NOT NULL DEFAULT 'DEFAULT_UNCONFIRMED'`: Status siklus sinkronisasi (`DEFAULT_UNCONFIRMED`, `PENDING`, `IN_SYNC`, `REJECTED`, `FAILED`, `TIMEOUT`).
     - `mode_sync_error VARCHAR(255) NULL`: Alasan penolakan jika status `REJECTED` atau `FAILED`.
     - `mode_sync_requested_at DATETIME(3) NULL`: Penanda waktu pengiriman perintah untuk evaluasi timeout dinamis.

2. **Backend NestJS (`backend/src/actuators/`):**
   - Mutex per-chamber (`withChamberLock`) mencegah race condition jika ada request paralel.
   - Peningkatan versi monotonic: `Math.max(Math.floor(Date.now() / 1000), currentVersion + 1)`.
   - Registrasi handler `'MODE_ACK'` pada `MqttService.registerAckHandler()`.
   - Penanganan idempotensi: Pesan ACK dengan versi yang sama diproses secara idempoten; ACK kadaluwarsa (stale ACK) diabaikan tanpa merusak status terkini.
   - Timeout recovery: Jika ESP32 tidak merespons dalam waktu `ackTimeoutMs` (default 5.000 ms), `getActuators()` secara otomatis mengubah status menjadi `TIMEOUT`.
   - Pemulihan saat backend restart: Semua field persisten di MySQL sehingga setelah restart, status langsung dibaca utuh dari tabel.

3. **Firmware ESP32 (`esp32script/`):**
   - Penambahan `modeVersion` pada struct `ChamberConfig` di `chamber_config.h`.
   - Fungsi validasi `parseAndValidateModePayload()` memvalidasi:
     - Ukuran payload JSON (<= 1024 bytes).
     - Kesesuaian `slaveKey`.
     - Validitas string mode (`"auto"` atau `"manual"`, case-insensitive).
     - Monotonic versioning ($version \ge current\_version$).
     - Idempotency check: jika versi sama dan mode sama, diterima tanpa menulis flash ulang (wear leveling).
     - Same-version conflict check: jika versi sama namun mode berbeda, ditolak.
   - NVS Flash atomic storage: Menyimpan `operatingMode` dan `modeVersion` terpadu dengan CRC32.
   - `sendModeAck()` mengirimkan payload `MODE_ACK` ke topic `GerminationChamber/{slaveKey}/ack` dengan field `slaveKey`, `type: "MODE_ACK"`, `version`, `mode`, `accepted`, `persistedNvs`, dan `errorReason`.
   - **Isolasi Kontrol Fisik:** `ENABLE_PHYSICAL_ACTUATORS` tetap bernilai `false`, tidak ada GPIO yang diaktifkan, dan mode `AUTO` saat ini hanya disimpan tanpa menjalankan loop aktuasi otomatis.

4. **Frontend Flutter (`lib/features/device_control/`):**
   - Model `ActuatorCommandsModel` dan `DeviceControlState` diperluas dengan `modeSyncStatus`, `modeVersion`, `modeAckVersion`, `modeSyncError`, dan `confirmedOperatingMode`.
   - Widget `OperatingModeSelector` dilengkapi badge sinkronisasi visual:
     - `IN_SYNC` (Hijau): Mode sinkron dengan ESP32.
     - `PENDING` (Kuning): Sedang mengirim dan menunggu konfirmasi ESP32.
     - `REJECTED` (Merah): Perintah ditolak ESP32 (menampilkan pesan error).
     - `TIMEOUT` (Oranye): ESP32 tidak merespons batas waktu.
     - `FAILED` (Merah): Gagal publish ke broker.
     - `DEFAULT_UNCONFIRMED` (Abu-abu): Belum terkonfirmasi.
   - Header `DeviceControlScreen` menyertakan chip status terpisah: "Mode ESP32: [AUTO/MANUAL/BELUM TERKONFIRMASI]" untuk membedakan mode yang diminta pengguna dengan mode aktual di ESP32.

### 14.3. Hasil Pengujian Verifikasi (14 Skenario Tahap 4)

Semua 14 skenario uji wajib Tahap 4 telah diuji dan lulus:
1. **Perubahan MANUAL ke AUTO:** Diterbitkan ke topic `.../mode`, status `PENDING`, diterima ESP32, ACK diterima, status `IN_SYNC`.
2. **Perubahan AUTO ke MANUAL:** Validasi mode `"manual"`, NVS diupdate, ACK diterima, status `IN_SYNC`.
3. **Payload mode tidak valid:** Mode `"TURBO"` ditolak ESP32 dengan error `"Mode tidak valid: TURBO"`, status backend `REJECTED`.
4. **Versi lama (stale version):** Versi lebih kecil dari versi aktif ditolak ESP32 dengan error `"Versi mode kedaluwarsa"`.
5. **Versi sama dengan payload identik:** Diterima secara idempoten oleh ESP32 tanpa redundant write NVS, ACK `accepted: true, persistedNvs: true`.
6. **Versi sama dengan mode berbeda:** Ditolak ESP32 dengan error `"Konflik versi: versi sama tetapi mode berbeda"`.
7. **ACK salah chamber:** ACK dengan slaveKey chamber lain diabaikan oleh backend chamber aktif.
8. **ACK lama setelah permintaan baru:** Versi $v_1$ yang datang terlambat setelah permintaan $v_2$ diabaikan, status $v_2$ tetap terjaga.
9. **Broker gagal publish:** Jika publish MQTT melempar error, transaksi DB dicatat sebagai `FAILED` dengan pesan error persisten.
10. **ESP32 tidak mengirim ACK hingga timeout:** Setelah timeout 5000ms tercapai, query status mengubah `PENDING` menjadi `TIMEOUT`.
11. **Backend restart:** In-memory state dimuat kembali dari MySQL dengan status, versi, dan error utuh.
12. **ESP32 reboot:** Fungsi NVS memulihkan `operatingMode` dan `modeVersion` tersimpan dari NVS tanpa bergantung pada koneksi awal.
13. **Kegagalan penyimpanan persisten (simulasi NVS fail):** ESP32 melaporkan `persistedNvs: false` dan `accepted: false`, backend mencatat `REJECTED`.
14. **Reconnect MQTT & penerimaan mode terbaru:** ESP32 subscribe ulang ke `topic_mode` saat reconnect dan memproses pesan retained terbaru secara non-blocking.

---

## 15. Implementasi Tahap 5A: Evaluator AUTO pada ESP32 dalam Mode Dry-Run

Tahap 5A mengimplementasikan mesin keputusan kontrol mikroklimat lokal deterministik pada firmware ESP32 dalam mode **Dry-Run murni** tanpa mengaktifkan GPIO atau driver fisik aktuator.

### 15.1. Prinsip Desain & Alur Evaluasi

ESP32 bertindak sebagai pengambil keputusan kontrol mikroklimat lokal *real-time*. Seluruh aturan kontrol diisolasi dalam modul C++ mandiri `esp32script/auto_evaluator.h` yang bebas efek samping (*pure functional / RAM-only*), dapat diuji pada compiler native (MinGW GCC), dan siap dikompilasi pada toolchain ESP32.

```mermaid
flowchart TD
    Start([Sampling Sensor / Loop Periodik]) --> CheckMode{Operating Mode == AUTO?}
    CheckMode -- Tidak (MANUAL) --> Bypass[BYPASS_MANUAL: Pertahankan Status Manual & Bypass Evaluasi]
    CheckMode -- Ya (AUTO) --> CheckConfirmed{Status Setpoint == CONFIRMED?}

    CheckConfirmed -- Tidak / Unconfirmed --> FailsafeCfg[FAILSAFE: Matikan Mist Maker & Blower, Kipas 20%]
    CheckConfirmed -- Ya --> CheckSensorHealth{Sensor Valid, Fresh, dan Finite?}

    CheckSensorHealth -- Tidak / Stale / NaN --> FailsafeSensor[FAILSAFE: Matikan Mist Maker & Blower, Kipas 20%]
    CheckSensorHealth -- Ya --> CheckWater{Water Level >= 20%?}

    CheckWater -- Rendah (<20%) --> LowWater[FAILSAFE_LOW_WATER: Mist Maker Dipaksa OFF, Blower Purge/OFF]
    CheckWater -- Cukup (>=20%) --> EvalHumidity[Evaluasi Kelembapan Mikroklimat]

    LowWater --> EvalThermal[Evaluasi Suhu & Kipas]
    EvalHumidity --> EvalThermal

    EvalThermal --> AssembleDecision[Rakit Keputusan Aktuator RAM Saja]
    AssembleDecision --> DryRunGate{ENABLE_PHYSICAL_ACTUATORS?}
    DryRunGate -- false --> RamLog[Simulasi Memori RAM: Tidak Ada GPIO / Pin Tetap Aman]
```

### 15.2. Aturan Kontrol yang Diterapkan & Asal Nilai Ambang

Aturan kontrol yang diterapkan merujuk 100% pada spesifikasi deterministik kanonik di `backend/docs/automation-rules-specification.md` dan modul NestJS `backend/src/automation/`:

1. **Histeresis & Ambang Batas:**
   - **Toleransi Suhu ($H_{\text{temp}}$):** $0.5^\circ\text{C}$ (Mencegah flapping kipas di sekitar ambang termal).
   - **Toleransi Kelembaban ($H_{\text{rh}}$):** $2.0\% \text{ RH}$ (Mencegah osilasi sakelar mist maker).
   - **Batas Kritis Air Rendah:** $< 20\%$ (Melindungi transduser piezoelektrik ultrasonik dari kerusakan *dry-run*).
   - **Batas Waktu Telemetri Kedaluwarsa (*Stale Timeout*):** $30.000\text{ ms}$ ($30\text{ detik}$).
   - **Rentang Fisik Valid:** Suhu $0.0^\circ\text{C} - 60.0^\circ\text{C}$; Kelembapan $0.0\% - 100.0\% \text{ RH}$; Air $0\% - 100\%$.

2. **Logika Humidifier & Blower Sirkulasi:**
   - **Kondisi ON:** $\text{RH}_{\text{avg}} < (\text{humidityLower} - H_{\text{rh}})$. Syarat: $\text{waterLevel} \ge 20\%$ dan lolos masa cooldown $\text{mistOff}$.
   - **Kondisi OFF:** $\text{RH}_{\text{avg}} \ge (\text{humiditySetpoint} + H_{\text{rh}})$.
   - **Deadband:** $[(\text{humidityLower} - H_{\text{rh}}), (\text{humiditySetpoint} + H_{\text{rh}}))$. Status aktif dipertahankan (`HOLD`).
   - **Cooldown Mist Off (`mistOff`):** Setelah mist maker dimatikan, mist maker tidak dapat dinyalakan kembali sebelum durasi istirahat `mistOff` detik terpenuhi.
   - **Post-Purge Blower (`blowerDelay`):** Ketika mist maker dimatikan, blower tetap berputar selama `blowerDelay` detik untuk membersihkan sisa kabut di saluran sirkulasi.

3. **Logika Kipas Termal (Intake & Exhaust):**
   - **Overheat:** $\text{Suhu}_{\text{avg}} > (\text{tempUpper} + H_{\text{temp}}) \implies \text{Intake} = 100\%, \text{Exhaust} = 100\%$.
   - **Undercool:** $\text{Suhu}_{\text{avg}} < (\text{tempLower} - H_{\text{temp}}) \implies \text{Intake} = 20\%, \text{Exhaust} = 20\%$.
   - **Normal:** Rentang normal $\implies \text{Intake} = \text{setpoint.intakeFanSpeed}, \text{Exhaust} = \text{setpoint.exhaustFanSpeed}$.

4. **Lampu Tumbuh (Lampu 1 .. 5):**
   - Selalu berstatus **Manual Only**. Evaluator AUTO mempertahankan status manual pengguna tanpa mengubahnya.

### 15.3. Perilaku pada Kondisi Gagal (Failsafe Matrix)

| Kondisi Gagal / Anomali | Status Evaluator | Aksi Aktuator RAM (Failsafe Safe-State) | Alasan Teknis |
| :--- | :--- | :--- | :--- |
| **Sensor Rusak / `isValid == false`** | `AUTO_STATUS_FAILSAFE_INVALID_DATA` | Mist: OFF, Blower: OFF, Kipas: 20%, Lampu: manual | Mencegah runaway aktuator akibat hilangnya pembacaan. |
| **Telemetri Kedaluwarsa (> 30s)** | `AUTO_STATUS_FAILSAFE_STALE` | Mist: OFF, Blower: OFF, Kipas: 20%, Lampu: manual | Data macet; humidifier dimatikan agar tidak banjir kabut. |
| **Nilai Non-Finite (NaN / Inf)** | `AUTO_STATUS_FAILSAFE_INVALID_DATA` | Mist: OFF, Blower: OFF, Kipas: 20%, Lampu: manual | Proteksi crash matematika pada perbandingan floating-point. |
| **Suhu / Kelembapan Out-of-Bounds** | `AUTO_STATUS_FAILSAFE_INVALID_DATA` | Mist: OFF, Blower: OFF, Kipas: 20%, Lampu: manual | Sensor shorted/open circuit terdeteksi dari nilai fisik mustahil. |
| **Level Air Rendah (< 20%)** | `AUTO_STATUS_FAILSAFE_LOW_WATER` | Mist: OFF, Blower: Purge/OFF, Kipas: normal | Proteksi piezoelektrik dari kerusakan terbakar tanpa air. |
| **Setpoint Belum Dikonfirmasi** | `AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG` | Mist: OFF, Blower: OFF, Kipas: 20%, Lampu: manual | Mencegah loop berjalan dengan nilai default acak. |
| **Konfigurasi Korup / Bounds Inverted** | `AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG` | Mist: OFF, Blower: OFF, Kipas: 20%, Lampu: manual | Menolak setpoint tidak konsisten (misal lower > upper). |
| **MQTT Terputus (Offline)** | Otonomi Lokal Aktif (Default) | Tetap mengendalikan parameter berbasis NVS lokal | Benih tetap terlindungi selama setpoint NVS valid & sensor fresh. |
| **Mode MANUAL Aktif** | `AUTO_STATUS_BYPASS_MANUAL` | Diatur 100% oleh perintah manual pengguna | Evaluator AUTO tidak pernah menimpa mode MANUAL diam-diam. |

### 15.4. Hasil Pengujian Aktual

1. **Unit Test C++ Evaluator AUTO (`test/test_auto_evaluator.cpp`):**
   - **64 / 64 Test Case Lulus (100% Pass)**.
   - Mencakup seluruh 12 skenario wajib: suhu di bawah/dalam/atas rentang, kelembapan di bawah/dalam/atas rentang, histeresis deadband, sensor invalid/stale, proteksi air rendah, setpoint unconfirmed, konfigurasi korup, mode manual bypass, transisi AUTO $\leftrightarrow$ MANUAL, timing blower delay & mist off, dan input ekstrem (NaN, $\pm\infty$, level air negatif/out-of-range).
2. **Unit Test Konfigurasi & Parsing Payload (`test/test_chamber_config.cpp`):**
   - **59 / 59 Test Case Lulus (100% Pass)**.
3. **Test Suite Backend NestJS (Vitest):**
   - **142 / 142 Test Case Lulus di 10 test suite (100% Pass)**.
4. **Analisis Statis Frontend Flutter:**
   - `flutter analyze lib/features/device_control`: **0 issues found**.
5. **Kompilasi Firmware ESP32 (Arduino CLI):**
   - **Kompilasi Berhasil (Exit status 0)**.
   - Program Storage: 955.415 bytes (72%).
   - Dynamic Memory: 47.096 bytes (14%).

### 15.5. Aturan yang Masih Memerlukan Keputusan (Open Decisions)

1. **Rasio Diferensial Kipas Intake vs Exhaust:**
   - Saat ini kipas berputar seimbang sesuai setpoint masing-masing. Perlu keputusan peneliti apakah bilik memerlukan tekanan positif atau tekanan negatif (misalnya exhaust 10% lebih tinggi dari intake untuk mencegah kontaminasi spora ke luar bilik).
2. **Karakteristik Sensor Analog Level Air Fisik:**
   - Ambang 20% saat ini disimulasikan secara linear. Pada hardware nyata dengan sensor pelampung (*float switch*) atau kapasitif, kurva kalibrasi level air perlu diselaraskan.
3. **Otomatisasi Fotoperiode Lampu:**
   - Lampu saat ini berstatus **Manual Only**. Jika di masa mendatang lampu akan diotomatiskan, perlu disepakati apakah menggunakan jadwal waktu RTC (*photoperiod timer*, mis. 16 jam terang / 8 jam gelap) atau sensor intensitas cahaya spektral AS7341.

### 15.6. Batasan Dry-Run dan Hal yang Belum Diuji pada Hardware Nyata

1. `ENABLE_PHYSICAL_ACTUATORS` tetap bernilai `false` (pin GPIO `-1`), tidak ada pin relay atau transistor yang dialiri arus listrik.
2. Driver sensor SHT31, AS7341, dan sensor level air fisik belum diaktifkan (menggunakan data sampling telemetri matematika).
3. Karakteristik inrush current, percikan kontak relay, dan kestabilan catu daya 5V/12V saat aktuator berganti status belum dapat diuji tanpa perangkat keras fisik terpasang.

---

## 16. Validasi Skenario dan State Machine Evaluator AUTO (Tahap 5B)

**Tanggal Penyelesaian:** 25 Oktober 2026  
**Cakupan:** Pengujian deterministik berbasis rangkaian kejadian (*multi-step sequential event series*), analisis state machine, audit timer unsigned rollover, penanganan failsafe, dan penyelarasan evaluator backend dengan firmware ESP32.

### 16.1. Audit & Penemuan Masalah State Machine & Timer

Sebelum menambahkan pengujian rangkaian panjang, dilakukan audit komparatif mendalam antara `esp32script/auto_evaluator.h`, `esp32script/esp32script.ino`, dan `backend/src/automation/automation-evaluator.service.ts`. Ditemukan dua isu fundamental yang berhasil diperbaiki:

1. **Kelemahan Penanganan Rollover Unsigned `millis()`:**
   - **Isu:** Pada implementasi awal, terdapat pengecekan berupa `if (currentMillis >= state.mistTurnedOffAt)` sebelum menghitung durasi selisih waktu. Ketika `millis()` melampaui $2^{32} - 1$ (~49,71 hari) dan berputar kembali ke `0`, kondisi tersebut bernilai `false`, menyebabkan logika cooldown mist dan purge blower menganggap durasi belum terpenuhi atau reset prematur.
   - **Solusi:** Menghilangkan seluruh pengawal perbandingan langsung dan mengandalkan sifat modular dari aritmetika unsigned 32-bit standar C/C++: `(uint32_t)(currentMillis - lastTimestamp) < durationMs`. Dengan pendekatan ini, operasi `(uint32_t)(0x00000005 - 0xFFFFFFF0) = 21` bekerja secara konsisten melintasi titik rollover.

2. **Pencegahan Flapping Kipas Termal (*Anti-Flapping Release Threshold*):**
   - **Isu:** Pada kontrol kipas berjenjang awal, kipas beralih ke 100% ketika $T > \text{tempUpper} + H_{\text{temp}}$ dan langsung kembali ke setpoint ketika $T \le \text{tempUpper} + H_{\text{temp}}$. Jika suhu berfluktuasi di batas atas (misalnya naik-turun antara 30,5°C dan 30,6°C), kipas akan terus-menerus melompat antara kecepatan normal dan 100% (chattering/flapping).
   - **Solusi:** Diimplementasikan histeresis asimetris pelepasan (*release threshold*):
     - Kipas masuk status Overheat (100%) ketika $T > \text{tempUpper} + H_{\text{temp}}$ (misal 30,5°C).
     - Kipas keluar dari Overheat (kembali ke normal) hanya jika suhu turun hingga $T \le \text{tempUpper}$ (misal 30,0°C).
     - Di antara 30,0°C dan 30,5°C, status overheat dipertahankan (*hold*), memberikan deadband anti-flapping selebar 0,5°C.
     - Logika simetris diterapkan untuk kondisi Undercool ($T < \text{tempLower} - H_{\text{temp}}$ memicu 20%, dan hanya lepas kembali jika $T \ge \text{tempLower}$).

---

### 16.2. Penyelarasan Aturan Backend (`AutomationEvaluatorService`) dan Firmware C++

| Parameter / Fitur | Firmware ESP32 C++ (`auto_evaluator.h`) | Backend NestJS (`automation-evaluator.service.ts`) | Status Penyelarasan | Catatan Teknis / Alasan |
| :--- | :--- | :--- | :--- | :--- |
| **Ambang Overheat Kipas** | $T > \text{tempUpper} + H_{\text{temp}}$ | $T > \text{tempUpper} + H_{\text{temp}}$ | **Identik** | Memicu intake & exhaust fan 100%. |
| **Pelepasan Overheat Kipas** | $T \le \text{tempUpper}$ | $T \le \text{tempUpper}$ | **Identik** | Diselaraskan di Tahap 5B untuk mencegah flapping. |
| **Ambang Undercool Kipas** | $T < \text{tempLower} - H_{\text{temp}}$ | $T < \text{tempLower} - H_{\text{temp}}$ | **Identik** | Menurunkan intake & exhaust fan ke minimum 20%. |
| **Pelepasan Undercool Kipas** | $T \ge \text{tempLower}$ | $T \ge \text{tempLower}$ | **Identik** | Diselaraskan di Tahap 5B. |
| **Ambang Aktivasi Mist** | $\text{RH} < \text{humidityLower} - H_{\text{rh}}$ | $\text{RH} < \text{humidityLower} - H_{\text{rh}}$ | **Identik** | Syarat: air $\ge 20\%$ & lolos cooldown mist off. |
| **Ambang Pelepasan Mist** | $\text{RH} \ge \text{humiditySetpoint} + H_{\text{rh}}$ | $\text{RH} \ge \text{humiditySetpoint} + H_{\text{rh}}$ | **Identik** | Mematikan mist maker saat target kelembapan tercapai. |
| **Deadband Kelembapan** | Rentang $[\text{Lower} - H, \text{Setpoint} + H)$ | Rentang $[\text{Lower} - H, \text{Setpoint} + H)$ | **Identik** | Status mist maker dipertahankan (`HOLD`). |
| **Post-Purge Blower** | Blower tetap ON selama `blowerDelay` detik | Blower tetap ON selama `blowerDelay` detik | **Identik** | Membersihkan sisa kabut di saluran udara. |
| **Cooldown Mist Off** | Mist ditolak jika $\Delta t < \text{mistOff}$ detik | Mist ditolak jika $\Delta t < \text{mistOff}$ detik | **Identik** | Mencegah siklus pendek (*short-cycling*) pada piezoelektrik. |
| **Proteksi Sensor Invalid** | Failsafe safe-state seketika | Warning / Failsafe safe-state | **Identik** | Mist OFF, blower OFF, kipas 20%. |
| **Telemetri Kedaluwarsa** | Batas 30.000 ms lokal | Batas 30.000 ms dari timestamp | **Identik** | Safe-state jika telemetri macet. |
| **Otonomi Diskonfigurasi NVS** | Mempertahankan kontrol lokal jika MQTT terputus | Menandai perangkat offline | **Perbedaan yang disengaja** | ESP32 menjaga otonomi biologis bilik tanpa ketergantungan cloud. |

---

### 16.3. Rangkuman Validasi 14 Skenario Rangkaian Kejadian

Pengujian sekuensial deterministik dirancang dengan multi-langkah (*step-by-step assertions*) di `test/test_auto_evaluator.cpp`:

1. **Skenario 1 — Suhu Naik Melewati Batas Atas, Kipas Merespons, Lalu Suhu Turun Melewati Ambang Pelepasan:**
   - Langkah 1.1 (Normal 27,5°C): Kipas normal 60%.
   - Langkah 1.2 (Suhu 30,2°C, di dalam toleransi histeresis 30,5°C): Kipas tetap 60%.
   - Langkah 1.3 (Suhu 30,6°C, melampaui 30,5°C): Kipas melonjak ke 100% (Overheat).
   - Langkah 1.4 (Suhu turun ke 30,2°C, masih di atas 30,0°C): Kipas tetap tertahan di 100% (*hysteresis hold*).
   - Langkah 1.5 (Suhu turun ke 29,8°C, di bawah batas pelepasan 30,0°C): Kipas kembali ke setpoint normal 60%.
2. **Skenario 2 — Suhu Berfluktuasi di Sekitar Batas Tanpa Flapping:**
   - 8 langkah osilasi bolak-balik antara 30,2°C dan 30,4°C. Terbukti kipas tidak pernah beralih ke 100% sebelum 30,5°C, dan sekali masuk overheat, tidak lepas hingga turun melewati 30,0°C.
3. **Skenario 3 — Kelembapan Turun Memicu Mist Maker, Lalu Mencapai Batas Berhenti:**
   - Langkah 3.1 (RH 75%): Mist OFF, Blower OFF.
   - Langkah 3.2 (RH 68%, di bawah 70% - 1% = 69%): Mist ON, Blower ON.
   - Langkah 3.3 (RH 75%, di zona deadband): Mist tetap ON (*hold*), Blower ON.
   - Langkah 3.4 (RH 81,5%, melampaui 80% + 1% = 81%): Mist dimatikan (OFF), Blower masuk fase post-purge (tetap ON).
4. **Skenario 4 — Level Air Turun Ketika Mist Maker Aktif:**
   - Langkah 4.1: Air 50%, Mist aktif.
   - Langkah 4.2: Air turun ke 15% (< 20%). Mist seketika diputus (`isMistMakerOn = false`), status berubah menjadi `AUTO_STATUS_FAILSAFE_LOW_WATER`.
5. **Skenario 5 — Mist Maker Berhenti dan Blower Menjalankan Post-Purge:**
   - Langkah 5.1 (t = 10s): Mist dimatikan karena RH tercapai. Blower tetap ON.
   - Langkah 5.2 (t = 20s, selisih 10s < durasi delay 15s): Blower tetap ON.
   - Langkah 5.3 (t = 26s, selisih 16s > 15s): Blower otomatis dimatikan (OFF).
6. **Skenario 6 — Timer Mist-Off Mencegah Aktivasi Ulang Prematur:**
   - Langkah 6.1 (t = 100s): Mist mati.
   - Langkah 6.2 (t = 110s, RH anjlok ke 60%, selisih 10s < mistOff 30s): Mist maker ditolak menyala (`isMistMakerOn = false`), Blower tetap OFF.
   - Langkah 6.3 (t = 135s, selisih 35s > 30s): Mist maker diizinkan aktif kembali.
7. **Skenario 7 — Sensor Menjadi Tidak Valid Saat Kontrol Sedang Berjalan:**
   - Kontrol aktif normal, tiba-tiba `isValid = false`. Seluruh aktuator langsung jatuh ke failsafe safe-state (Mist: OFF, Blower: OFF, Kipas: 20%).
8. **Skenario 8 — Telemetri Menjadi Kedaluwarsa (> 30s), Lalu Pulih Kembali:**
   - Langkah 8.1: Telemetri segar (t = 10s), kontrol aktif.
   - Langkah 8.2: Waktu bergerak ke t = 45s (stale 35s > 30s). Status seketika menjadi `AUTO_STATUS_FAILSAFE_STALE` dan aktuator safe-state.
   - Langkah 8.3: Telemetri baru tiba di t = 46s. Sistem langsung pulih (*auto-recovery*) ke status `AUTO_STATUS_OK` dan kontrol normal berlanjut.
9. **Skenario 9 — Setpoint Berubah Saat AUTO Aktif:**
   - Dinamika perubahan setpoint online: batas atas diturunkan dari 30°C ke 27°C secara runtime. Evaluator langsung menyesuaikan komputasi termal dengan setpoint baru tanpa perlu reboot.
10. **Skenario 10 — Konfigurasi Kehilangan Status Terkonfirmasi:**
    - Flag konfigurasi diubah menjadi unconfirmed (`isConfirmed = false`). Evaluator seketika menolak eksekusi dan masuk ke status `AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG`.
11. **Skenario 11 — Mode AUTO Berpindah ke MANUAL Saat Aktuator Target Sedang ON:**
    - Mist maker sedang aktif di AUTO. Ketika mode diubah ke `MODE_MANUAL`, evaluator AUTO menghasilkan status `AUTO_STATUS_BYPASS_MANUAL` dan mempertahankan nilai target manual tanpa menimpanya.
12. **Skenario 12 — Mode MANUAL Berpindah ke AUTO:**
    - Perangkat berada di MANUAL dengan aktuator mati. Ketika beralih ke `MODE_AUTO`, evaluator langsung mengambil alih evaluasi sensor dan mengaktifkan mist maker sesuai kebutuhan mikroklimat.
13. **Skenario 13 — Waktu Berpindah Melintasi Batas Nilai `millis()` (Rollover 32-bit):**
    - Simulasi waktu pada titik ekstrem `0xFFFFFFE0` (4.294.967.264 ms) melompat ke `0x00000020` (32 ms).
    - Terbukti perhitungan durasi selisih waktu unsigned tetap akurat (selisih 64 ms), post-purge blower berjalan mulus tanpa interupsi, dan cooldown mist-off tidak terganggu.
14. **Skenario 14 — MQTT Terputus dan Tersambung Kembali Saat AUTO Aktif:**
    - Status koneksi MQTT berubah menjadi `false`. Evaluator tetap menjalankan otonomi regulasi mikroklimat bilik dengan status `AUTO_STATUS_OK_OFFLINE`. Ketika MQTT pulih, evaluasi berlanjut normal.

---

### 16.4. Hasil Eksekusi Pengujian

1. **Unit Test C++ Evaluator Lengkap (`test/test_auto_evaluator.cpp`):**
   - **77 / 77 Test Case LULUS (100% Pass)**.
   - Terdiri dari 63 test case Tahap 5A dan 14 skenario komprehensif multi-langkah Tahap 5B.
2. **Unit Test Konfigurasi & Schema NVS C++ (`test/test_chamber_config.cpp`):**
   - **59 / 59 Test Case LULUS (100% Pass)**.
3. **Backend NestJS Test Suite (Vitest):**
   - **142 / 142 Test Case LULUS di 10 test files (100% Pass)**.
4. **Verifikasi Kompilasi Firmware ESP32 (Arduino CLI):**
   - **Kompilasi Sukses (Exit status 0)**.
   - Program Storage: 956.191 bytes (72% dari batas 1.310.720 bytes).
   - Dynamic Memory: 47.096 bytes (14% dari batas 327.680 bytes).

---

### 16.5. Verifikasi Keselamatan dan Integritas Sistem

1. **Integritas Failsafe Tanpa Kontradiksi:**
   - Tidak ada skenario di mana Mist Maker dapat aktif saat air rendah ($< 20\%$), sensor tidak valid, telemetri kedaluwarsa, atau konfigurasi belum terkonfirmasi.
   - Seluruh kegagalan sensor, telemetri, dan setpoint menghasilkan state aman (*failsafe safe-state*) yang konsisten: Humidifier OFF, Blower OFF, Kipas termal diturunkan ke 20% minimum.
2. **Independensi Evaluator dari Aktuator Fisik:**
   - Keputusan aktuator yang dihasilkan evaluator semata-mata merupakan struktur memori RAM target (`ActuatorDecision`).
   - `ENABLE_PHYSICAL_ACTUATORS = false` tetap dikunci pada `esp32script.ino`. Tidak ada pin GPIO yang dikonfigurasi sebagai output aktif.
   - Status target evaluator tidak pernah diasumsikan sebagai konfirmasi bahwa aktuator fisik telah bergerak. Konfirmasi fisik kelak memerlukan sensor feedback/telemetri fisik (Tahap 6).
3. **Perlindungan Mode Manual:**
   - Evaluator AUTO secara tegas menghormati mode MANUAL melalui bypass deterministik tanpa side-effect pada state internal.

---

## 17. Audit Kesiapan Hardware dan Perencanaan Integrasi Sensor ESP32 (Tahap 6A)

**Tanggal Penyelesaian:** 25 Oktober 2026  
**Cakupan:** Audit komponen hardware fisik sensor, perancangan modul abstraksi sensor (`sensor_manager.h`), penandaan tegas sumber data simulasi vs fisik, pencegahan eksekusi GPIO/I2C liar (*hardware safety guard*), dan unit test kegagalan/fault sensor.

### 17.1. Hasil Audit Sensor & Pustaka (Library)

1. **Sensor Mikroklimat Udara (SHT31-D Dual Sensor):**
   - **Komponen:** Sensirion SHT31-D (I2C).
   - **Status:** Tercatat pada dokumentasi dan payload (`suhu1`, `suhu2`, `kelembaban1`, `kelembaban2`).
   - **Isu Kritis:** Kedua sensor berada pada bus I2C yang sama. Jika kedua breakout menggunakan alamat default `0x44`, akan terjadi bentrokan alamat. Salah satu modul harus dipasang jumper `ADDR` ke 3.3V untuk mengubah alamatnya menjadi `0x45`.
   - **Status Library:** Library `Adafruit_SHT31` belum terpasang di sistem (`[TERVERIFIKASI TIDAK TERPASANG]`).

2. **Sensor Spektrofotometri (AS7341 10-Channel):**
   - **Komponen:** AMS OSRAM AS7341 (I2C alamat `0x39`).
   - **Status:** Menghasilkan 10 saluran spektral (`F1_415nm` s.d. `F8_680nm`, `clear`, `nir`).
   - **Karakteristik Data:** Nilai merupakan raw ADC count (bukan Lux terkalibrasi).
   - **Status Library:** Library `Adafruit_AS7341` belum terpasang di sistem (`[TERVERIFIKASI TIDAK TERPASANG]`).

3. **Sensor Level Air Reservoir:**
   - **Komponen:** Model hardware fisik belum terverifikasi (apakah pelampung, resistif, atau kapasitif).
   - **Pin:** Belum ada pin ADC yang dialokasikan di firmware.
   - **Batas Kritis:** Jika menggunakan ADC, wajib menggunakan pin **ADC1** (GPIO 32–39) karena blok ADC2 bentrok dengan modul Wi-Fi internal ESP32.

### 17.2. Implementasi Abstraksi Sensor (`esp32script/sensor_manager.h`)

Modul abstraksi mengisolasi akuisisi sensor dari evaluator kontrol:
- **Pembedaan Sumber Data:** Flag eksplisit `SensorDataSource` (`SENSOR_SOURCE_SIMULATED` vs `SENSOR_SOURCE_PHYSICAL`).
- **Safety Guard Mode Fisik:** Fungsi `readPhysicalSensorsSafely()` mengembalikan `isValid = false` dan `overallError = SENSOR_ERR_UNVERIFIED_HARDWARE` tanpa mengakses bus I2C/GPIO sebelum wiring diverifikasi.
- **Pemeriksaan Deviasi Dual Sensor:** Menghitung deviasi $\Delta T = |T_1 - T_2|$ dan $\Delta \text{RH} = |\text{RH}_1 - \text{RH}_2|$. Jika melebihi ambang batas (5°C / 15% RH), sistem menandai `SENSOR_ERR_DEVIATION_HIGH`.
- **Redundansi Sensor:** Jika salah satu sensor SHT31 rusak/out-of-range, sistem tetap memanfaatkan sensor kedua yang sehat untuk menghitung rata-rata (*graceful degradation*).
- **Bridge ke Auto Evaluator:** Menyaring data sehingga evaluator AUTO hanya beroperasi jika data berstatus valid dan segar ($t_{\text{elapsed}} \le 30.000\text{ ms}$).

### 17.3. Hasil Pengujian Tahap 6A

1. **Unit Test C++ Sensor Manager (`test/test_sensor_manager.cpp`):**
   - **55 / 55 Test Case LULUS (100% Pass)**.
   - Menguji validasi simulasi, tagging data source, proteksi hardware unverified, batas numerik/matematika (out of range, NaN, $\pm\infty$), deviasi dual sensor, fallback redundan, bridge snapshot, dan deteksi stale telemetry.
2. **Unit Test C++ Auto Evaluator (`test/test_auto_evaluator.cpp`):**
   - **77 / 77 Test Case LULUS (100% Pass)**.
3. **Unit Test C++ Chamber Config (`test/test_chamber_config.cpp`):**
   - **59 / 59 Test Case LULUS (100% Pass)**.
4. **Backend NestJS Vitest Test Suite:**
   - **142 / 142 Test Case LULUS (100% Pass)** di 10 test file.

---

## 18. Integrasi Pembacaan Sensor Fisik secara Bertahap (Tahap 6B)

**Tanggal Penyelesaian:** 25 Oktober 2026  
**Cakupan:** Verifikasi prasyarat integrasi hardware, arsitektur adapter fisik berpelindung (`HardwareSensorConfig`), implementasi algoritma Sensirion CRC-8 checksum, parser saluran spektral AS7341, proteksi pemilihan pin ADC1 untuk sensor air, dan pengujian unit testing C++ berbasis mock register & payload byte.

### 18.1. Status Kesiapan Komponen & Prasyarat Integrasi

1. **SHT31-D Titik 1 & Titik 2:**
   - **Driver & Protokol:** Fungsi `parseSHT31RawBytes` mengimplementasikan kalkulasi polinomial CRC-8 Sensirion ($0x31$, init $0xFF$).
   - **Prasyarat Hardware:** Salah satu modul wajib disolder pin `ADDR` ke 3.3V (alamat `0x45`), modul lainnya tetap `0x44`. Kedua modul memerlukan pull-up 4.7kΩ ke rail 3.3V.
2. **AS7341 10-Channel:**
   - **Driver & Protokol:** Fungsi `parseAS7341RawChannels` memetakan saluran `F1`–`F8`, `clear`, dan `nir` secara deterministik ke dalam struktur `SpectralReading`.
   - **Prasyarat Hardware:** Alamat I2C tetap `0x39`. Modul breakout harus dicatu 3.3V.
3. **Sensor Level Air Reservoir:**
   - **Adapter Guard:** Pengawal `isSafeAdcPin()` memvalidasi pin level air. Penggunaan pin ADC2 (GPIO 0, 2, 4, 12–15, 25–27) ditolak seketika karena modul Wi-Fi ESP32 memonopoli kontrol ADC2, mencegah nilai korup atau crash. Pin aman yang diizinkan hanya blok ADC1 (GPIO 32, 33, 34, 35, 36, 39).
   - **Status Model:** Masih menunggu konfirmasi fisik dari pengguna (pelampung switch vs resistif vs kapasitif).

### 18.2. Hasil Pengujian Aktual Tahap 6B

1. **Unit Test C++ Sensor Manager (`test/test_sensor_manager.cpp`):**
   - **94 / 94 Test Case LULUS (100% Pass)**.
   - Penambahan 39 test case baru:
     - Verifikasi algoritma Sensirion CRC-8 dengan test vector Sensirion `0xBEEF` $\to$ `0x92`.
     - Validasi frame mentah SHT31, konversi suhu dan kelembapan fisik, serta penolakan byte CRC yang korup (`SENSOR_ERR_CRC_FAIL`).
     - Pemetaan 10 saluran spektral AS7341.
     - Proteksi blok ADC1 vs ADC2 pada mikrokontroler ESP32.
     - Pengujian transisi status adapter `getDefaultHardwareSensorConfig()`.
2. **Unit Test C++ Auto Evaluator (`test/test_auto_evaluator.cpp`):**
   - **77 / 77 Test Case LULUS (100% Pass)**.
3. **Unit Test C++ Chamber Config NVS (`test/test_chamber_config.cpp`):**
   - **59 / 59 Test Case LULUS (100% Pass)**.
4. **Backend NestJS Vitest Test Suite:**
   - **142 / 142 Test Case LULUS (100% Pass)**.
5. **Analisis Statis Frontend Flutter:**
   - **0 issues found (Clean)**.
6. **Kompilasi Firmware ESP32:**
   - **Kompilasi Berhasil (Exit status 0)**.

> [!CAUTION]
> **Pemisahan Pengujian Perangkat Lunak vs Fisik:**
> Seluruh pengujian di atas dijalankan pada layer abstraksi dan host test environment. Sensor fisik belum terpasang pada board fisik. Nilai `ENABLE_PHYSICAL_ACTUATORS = false` tetap dikunci pada firmware.



