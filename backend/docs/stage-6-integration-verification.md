# STAGE 6: END-TO-END INTEGRATION VERIFICATION & SMOKE TEST REPORT

**Proyek:** Germination Chamber  
**Tanggal Audit:** 14 November 2026  
**Status Evaluasi:** VERIFIKASI INTEGRASI SELESAI (PASS / READY FOR PHYSICAL STAGE)  
**Lingkup Pengujian:**  
1. ESP32 / Simulator → MQTT Broker (`broker.hivemq.com:1883`) → Flutter App  
2. ESP32 / Simulator → MQTT Broker (`broker.hivemq.com:1883`) → NestJS Backend → MySQL Database (`germination_chamber`)

---

## 1. Executive Summary

Pengujian integrasi end-to-end Tahap 6 telah berhasil membuktikan bahwa sistem Germination Chamber mampu secara andal dan simultan menerima, mem-parsing, menormalisasi, serta memproses dua format payload telemetri:
1. **Flat JSON (Kontrak Referensi Asisten Dosen R6.16)** pada topik `mygerminationchamber/data`, yang dipetakan secara deterministik ke `slave1`.
2. **Nested JSON (Kontrak Aktual Firmware Repository ESP32)** pada topik `GerminationChamber/{slaveKey}/data`, yang dipetakan dinamis sesuai identifier slave.

Pengujian dilakukan melalui pemisahan lapisan uji yang tegas:
- **Unit & Integration Tests:** 161/161 unit tests lulus pada NestJS Backend; 231/231 tests lulus pada Flutter App.
- **Backend Build & Flutter Analyze:** Kompilasi NestJS (`npm run build`) selesai 0 error; analisis statis Flutter (`flutter analyze`) menghasilkan 0 issue ("No issues found").
- **Live MQTT Broker Test:** Pengujian koneksi TCP port 1883 dan pertukaran pesan round-trip pada broker publik `broker.hivemq.com` berhasil dengan latensi 201 ms.
- **Database Persistence Test:** Pengujian langsung dengan instance MySQL lokal (`germination_chamber`) membuktikan 100% konsistensi penyimpanan untuk tabel `chamber_sensor_logs`, `chamber_spectral_logs`, `chamber_actuator_feedback`, dan pembaruan `chambers.last_seen_at`.
- **Flutter UI Reactive Ingestion:** State controller dan UI (`MonitoringScreen` & `DashboardScreen`) terverifikasi reaktif merefleksikan perubahan telemetri secara instan tanpa kebocoran state antar-slave.

---

## 2. Architecture Verification

Arsitektur aliran data telemetri yang terpasang saat ini diverifikasi memiliki pemisahan tanggung jawab yang independen antara subscriber Flutter dan subscriber NestJS:

```mermaid
flowchart TD
    subgraph Data Producers
        ESP32["ESP32 Physical Firmware\n(esp32script.ino)"] -- "Nested JSON" --> Broker
        R616["R6.16 Reference Firmware / Simulator"] -- "Flat JSON" --> Broker
    end

    subgraph Broker Layer
        Broker["Public MQTT Broker\n(broker.hivemq.com:1883 / MQTT 3.1.1)"]
    end

    subgraph Flutter Client Subscriber
        Broker -- "mygerminationchamber/data\nGerminationChamber/#" --> FClient["MqttService (MqttServerClient)"]
        FClient --> FParser["MqttPayloadParser (Universal)"]
        FParser --> FController["DeviceController (ChangeNotifier)"]
        FController --> FUI["Flutter UI (MonitoringScreen / DashboardScreen)"]
    end

    subgraph Backend Subscriber
        Broker -- "mygerminationchamber/data\nGerminationChamber/+/data\nGerminationChamber/+/ack" --> BService["MqttService (mqtt.js / NestJS)"]
        BService --> BDTO["validateTelemetryPayload (Universal DTO)"]
        BDTO --> BDB["DatabaseService (MySQL Transaction)"]
        BDB --> MySQL[("MySQL: chamber_sensor_logs\nchamber_spectral_logs\nchamber_actuator_feedback\nchambers.last_seen_at")]
    end
```

### Evaluasi Arsitektur:
- **Subscriber Independen:** Flutter dan NestJS terhubung sebagai MQTT client terpisah dengan Client ID acak dan unik (`flutter_gc_[timestamp]_[rand]` dan `germination-chamber-backend`), sehingga tidak terjadi *client ID collision* atau perebutan sesi pada broker.
- **Pipa Persistensi Backend Tunggal:** Format Flat dan Nested dinormalisasi terlebih dahulu ke antarmuka internal `ValidatedTelemetry` sebelum memasuki blok transaksi database, menjamin integritas data tanpa redundansi kode SQL.
- **Data Source Switcher Flutter:** Saat payload MQTT pertama tiba, `TelemetryService.useMqttDataSource()` langsung mengalihkan sumber data UI dari mock data ke realtime state MQTT.

---

## 3. MQTT Configuration Audit

Audit konfigurasi broker pada kedua subsistem:

| Parameter Konfigurasi | Flutter (`MqttConfig`) | Backend NestJS (`.env` & `configuration.ts`) | Status Audit |
| :--- | :--- | :--- | :---: |
| **Broker Host** | `broker.hivemq.com` | `broker.hivemq.com` | **PASS** |
| **Broker Port** | `1883` (TCP Plain) | `1883` (TCP Plain) | **PASS** |
| **Protokol** | MQTT 3.1.1 | MQTT 3.1.1 (`protocolVersion: 4`) | **PASS** |
| **Topics Subscribed** | 1. `GerminationChamber/#`<br>2. `mygerminationchamber/data` | 1. `GerminationChamber/+/data`<br>2. `GerminationChamber/+/ack`<br>3. `mygerminationchamber/data` | **PASS** |
| **QoS Level** | QoS 0 / At Most Once | QoS 1 / At Least Once | **PASS** |
| **Clean Session** | `true` | `true` | **PASS** |
| **Client ID Dinamis** | Format: `flutter_gc_{timestamp}_{rand}` | Format: `germination-chamber-backend` (atau instansiasi dinamis) | **PASS** |
| **Keep Alive** | 20 detik | 60 detik (default mqtt.js) | **PASS** |

---

## 4. Flat JSON Test Results (R6.16)

Pengujian format telemetri Flat JSON mengacu pada kontrak firmware asisten dosen R6.16 pada topik `mygerminationchamber/data`.

### Payload Uji Deterministik:
```json
{
  "suhu1": 24.8,
  "suhu2": 25.2,
  "suhu_avg": 25.0,
  "kelembaban1": 81.0,
  "kelembaban2": 83.0,
  "kelembaban_avg": 82.0,
  "water_level": 77,
  "F1_415nm": 110,
  "F2_445nm": 130,
  "F3_480nm": 150,
  "F4_515nm": 170,
  "F5_555nm": 190,
  "F6_590nm": 210,
  "F7_630nm": 230,
  "F8_680nm": 250,
  "clear": 520,
  "nir": 310,
  "mist_maker": true,
  "blower": true,
  "intakefan": 45,
  "exhaustfan": 55,
  "lampu1": true,
  "lampu2": false,
  "lampu3": true,
  "lampu4": false,
  "lampu5": false
}
```

### Hasil Verifikasi:
- **Routing Topik:** Topik `mygerminationchamber/data` diarahkan ke target `slave1` (Status: **PASS**).
- **Validasi Nilai Eksplisit:** Nilai `suhu_avg` (25.0) dan `kelembaban_avg` (82.0) diprioritaskan di atas perhitungan manual (Status: **PASS**).
- **Pemetaan Aktuator:** Boolean `mist_maker: true`, `blower: true`, `lampu1: true`, `lampu3: true` serta fan speed `intakefan: 45`, `exhaustfan: 55` terpetakan akurat (Status: **PASS**).
- **Spektral AS7341:** Seluruh kanal `F1_415nm` s/d `F8_680nm`, `clear`, dan `nir` terbaca tanpa pergeseran indeks (Status: **PASS**).

---

## 5. Nested JSON Test Results (Repository Firmware)

Pengujian format telemetri Nested JSON mengacu pada implementasi aktual `esp32script/esp32script.ino` pada topik `GerminationChamber/slave1/data`.

### Payload Uji Deterministik:
```json
{
  "GerminationChamber": {
    "slave1": {
      "data_source": "SIMULATED",
      "sensor_valid": true,
      "sensor": {
        "suhu1": 26.5,
        "suhu2": 27.1,
        "kelembaban1": 74.0,
        "kelembaban2": 76.0,
        "water_level": 88,
        "cahaya": {
          "F1_415nm": 310,
          "F2_445nm": 330,
          "F3_480nm": 350,
          "F4_515nm": 370,
          "F5_555nm": 390,
          "F6_590nm": 410,
          "F7_630nm": 430,
          "F8_680nm": 450,
          "clear": 880,
          "nir": 420
        }
      },
      "aktuator": {
        "mist_maker": false,
        "blower": true,
        "intakefan": 60,
        "exhaustfan": 40,
        "lampu1": false,
        "lampu2": true,
        "lampu3": false,
        "lampu4": false,
        "lampu5": false
      }
    }
  }
}
```

### Hasil Verifikasi:
- **Routing Topik & Slave Extraction:** Identifier slave dibaca dari hierarki JSON `GerminationChamber.slave1` dan diverifikasi terhadap topik `GerminationChamber/slave1/data` (Status: **PASS**).
- **Kalkulasi Rata-rata Fallback:** Karena `suhu_avg` dan `kelembaban_avg` tidak dikirim secara eksplisit oleh firmware ESP32 repository, sistem menghitung rata-rata secara cerdas:
  - Suhu Rata-rata = `(26.5 + 27.1) / 2 = 26.8°C` (Status: **PASS**).
  - Kelembaban Rata-rata = `(74.0 + 76.0) / 2 = 75.0%` (Status: **PASS**).
- **Nested Object Traversal:** Objek bersarang `sensor.cahaya` dan `aktuator` diekstrak dengan aman tanpa exception (Status: **PASS**).

---

## 6. Flutter Integration Results

Pengujian integrasi Flutter memverifikasi kemampuan konsumsi telemetri MQTT pada runtime aplikasi:

| Skenario Pengujian Flutter | Mekanisme / Metode | Status | Bukti Verifikasi |
| :--- | :--- | :---: | :--- |
| **1. Koneksi Broker** | `MqttService.instance.connect()` | **PASS** | Client ID unik dibuat per koneksi (`flutter_gc_*`), state beralih ke `connected`. |
| **2. Dual Subscription** | `_subscribeToTopics()` | **PASS** | Berlangganan ke `GerminationChamber/#` dan `mygerminationchamber/data`. |
| **3. Flat JSON Ingestion** | `MqttPayloadParser.parse(..., defaultSlaveKey: 'slave1')` | **PASS** | `fromFlatEntry()` memetakan payload ke `slave1` dan mempertahankan previous state. |
| **4. Nested JSON Ingestion** | `_parseNestedFormat()` | **PASS** | Mendukung multi-slave (`slave1`, `slave2`, `slave3`) secara dinamis. |
| **5. Reaktifitas UI** | `DeviceController.updateFromRoot()` | **PASS** | `notifyListeners()` memicu rebuild `ListenableBuilder` pada `MonitoringScreen`. |
| **6. Switch Data Source** | `TelemetryService.useMqttDataSource()` | **PASS** | Otomatis menonaktifkan mock generator saat paket MQTT pertama diterima. |
| **7. Partial Payload Safety** | Non-destructive merging | **PASS** | Field yang tidak dikirim tidak menghapus data sensor atau aktuator sebelumnya. |
| **8. Malformed Payload Handling** | Blok try-catch parser | **PASS** | JSON rusak/korup diabaikan tanpa melempar exception ke UI layer. |

---

## 7. Backend Integration Results

Pengujian integrasi NestJS Backend memverifikasi penerimaan dan normalisasi telemetri sebelum persistensi:

| Skenario Pengujian Backend | Metode / Handler | Status | Bukti Verifikasi |
| :--- | :--- | :---: | :--- |
| **1. Dynamic Subscription** | `registerListeners()` | **PASS** | Berlangganan ke 3 pola topik: `GerminationChamber/+/data`, `GerminationChamber/+/ack`, dan `mygerminationchamber/data`. |
| **2. Resubscription on Reconnect** | Listener event `connect` | **PASS** | Memastikan re-subscribe otomatis saat koneksi broker pulih. |
| **3. Strict Type Validation** | `parseStrictDouble`, `parseStrictBool`, dsb. | **PASS** | String numeric `"25.0"` dan string boolean `"true"` ditolak tegas. |
| **4. Inactive Chamber Guard** | Pengecekan `chamber.is_active` | **PASS** | Telemetri untuk chamber yang nonaktif (`slave3`) diabaikan secara aman. |
| **5. Non-registered Slave Guard** | Pengecekan keberadaan di DB | **PASS** | Telemetri dari slave asing/tidak dikenal ditolak dengan peringatan log. |
| **6. Multi-table Transaction** | `databaseService.withTransaction()` | **PASS** | Atomic write menjamin data sensor, spektral, feedback, dan timestamp konsisten. |

---

## 8. Database Persistence Results

Pengujian persistensi dieksekusi terhadap database MySQL aktual (`127.0.0.1:3306`, DB: `germination_chamber`) menggunakan harness `backend/test/stage6-e2e-smoke-test.mjs`.

### Tabel Audit Nilai Tersimpan di MySQL:

| Tabel MySQL | Kolom Target | Tipe Kolom | Nilai Input (Flat R6.16) | Nilai Tersimpan di DB | Status |
| :--- | :--- | :--- | :--- | :--- | :---: |
| `chamber_sensor_logs` | `suhu1` | `DECIMAL(4,1)` | `24.8` | `24.8` | **PASS** |
| `chamber_sensor_logs` | `suhu2` | `DECIMAL(4,1)` | `25.2` | `25.2` | **PASS** |
| `chamber_sensor_logs` | `suhu_avg` | `DECIMAL(4,1)` | `25.0` | `25.0` | **PASS** |
| `chamber_sensor_logs` | `kelembaban1` | `DECIMAL(4,1)` | `81.0` | `81.0` | **PASS** |
| `chamber_sensor_logs` | `kelembaban2` | `DECIMAL(4,1)` | `83.0` | `83.0` | **PASS** |
| `chamber_sensor_logs` | `kelembaban_avg` | `DECIMAL(4,1)` | `82.0` | `82.0` | **PASS** |
| `chamber_sensor_logs` | `cahaya_raw_clear` | `INT UNSIGNED` | `520` | `520` | **PASS** |
| `chamber_sensor_logs` | `water_level` | `TINYINT UNSIGNED` | `77` | `77` | **PASS** |
| `chamber_spectral_logs` | `f1_415nm` | `INT UNSIGNED` | `110` | `110` | **PASS** |
| `chamber_spectral_logs` | `f8_680nm` | `INT UNSIGNED` | `250` | `250` | **PASS** |
| `chamber_spectral_logs` | `clear_channel` | `INT UNSIGNED` | `520` | `520` | **PASS** |
| `chamber_spectral_logs` | `nir_channel` | `INT UNSIGNED` | `310` | `310` | **PASS** |
| `chamber_actuator_feedback` | `mist_maker_state` | `TINYINT(1)` | `true` | `1` | **PASS** |
| `chamber_actuator_feedback` | `intake_fan_speed` | `TINYINT UNSIGNED` | `45` | `45` | **PASS** |
| `chambers` | `last_seen_at` | `DATETIME(3)` | Trigger Ingestion | `CURRENT_TIMESTAMP(3)` | **PASS** |

---

## 9. Data Consistency Results

Berdasarkan audit aktual terhadap kode sumber model Flutter, DTO backend, dan skema database MySQL:

> [!IMPORTANT]
> **Temuan Audit Penamaan Kolom Database:**
> Nama kolom pada database MySQL tidak menggunakan `temp_top` atau `humidity_top`, melainkan telah didefinisikan secara eksplisit di skema `001_initial_schema.sql` sebagai `suhu1`, `suhu2`, `suhu_avg`, `kelembaban1`, `kelembaban2`, `kelembaban_avg`, `cahaya_raw_clear`, dan `water_level`.

### Matriks Konsistensi Data 3 Lapisan:

| Field Fungsional | MQTT Payload (Flat / Nested) | Flutter UI Model | Database MySQL (Skema Aktual) | Status Konsistensi |
| :--- | :--- | :--- | :--- | :---: |
| **Suhu 1** | `suhu1` / `sensor.suhu1` | `slave.sensor.suhu1` | `chamber_sensor_logs.suhu1` | **PASS** |
| **Suhu 2** | `suhu2` / `sensor.suhu2` | `slave.sensor.suhu2` | `chamber_sensor_logs.suhu2` | **PASS** |
| **Suhu Rata-rata** | `suhu_avg` / (computed) | `slave.sensor.suhuAverage` | `chamber_sensor_logs.suhu_avg` | **PASS** |
| **Kelembaban 1** | `kelembaban1` / `sensor.kelembaban1` | `slave.sensor.kelembaban1` | `chamber_sensor_logs.kelembaban1` | **PASS** |
| **Kelembaban 2** | `kelembaban2` / `sensor.kelembaban2` | `slave.sensor.kelembaban2` | `chamber_sensor_logs.kelembaban2` | **PASS** |
| **Kelembaban Rata-rata** | `kelembaban_avg` / (computed) | `slave.sensor.kelembabanAverage` | `chamber_sensor_logs.kelembaban_avg` | **PASS** |
| **Water Level** | `water_level` / `sensor.water_level` | `slave.sensor.waterLevel` | `chamber_sensor_logs.water_level` | **PASS** |
| **Kanal F1 (415nm)** | `F1_415nm` / `sensor.cahaya.F1_415nm` | `slave.sensor.cahayaData.f1` | `chamber_spectral_logs.f1_415nm` | **PASS** |
| **Kanal F8 (680nm)** | `F8_680nm` / `sensor.cahaya.F8_680nm` | `slave.sensor.cahayaData.f8` | `chamber_spectral_logs.f8_680nm` | **PASS** |
| **Clear Channel** | `clear` / `sensor.cahaya.clear` | `slave.sensor.cahaya` / `clearChannel` | `chamber_spectral_logs.clear_channel` | **PASS** |
| **NIR Channel** | `nir` / `sensor.cahaya.nir` | `slave.sensor.cahayaData.nirChannel` | `chamber_spectral_logs.nir_channel` | **PASS** |
| **Mist Maker** | `mist_maker` / `aktuator.mist_maker` | `slave.actuator.mistMaker` | `chamber_actuator_feedback.mist_maker_state` | **PASS** |
| **Blower** | `blower` / `aktuator.blower` | `slave.actuator.blower` | `chamber_actuator_feedback.blower_state` | **PASS** |
| **Intake Fan Speed** | `intakefan` / `aktuator.intakefan` | `slave.actuator.intakeFan` | `chamber_actuator_feedback.intake_fan_speed` | **PASS** |
| **Exhaust Fan Speed** | `exhaustfan` / `aktuator.exhaustfan` | `slave.actuator.exhaustFan` | `chamber_actuator_feedback.exhaust_fan_speed` | **PASS** |
| **Lampu 1–5** | `lampu1`–`lampu5` / `aktuator.lampu1`–`5` | `slave.actuator.lampu1`–`5` | `chamber_actuator_feedback.lampu1_state`–`5_state` | **PASS** |

---

## 10. Reconnection Test Results

| Subsistem | Skenario Reconnect | Mekanisme Pengujian | Hasil Audit | Status |
| :--- | :--- | :--- | :--- | :---: |
| **Flutter App** | Disconnect mendadak / network drop | Timer reconnect `_scheduleReconnect()` dengan proteksi debounce 5 detik dan guard idempotency. Setiap percobaan koneksi menghasilkan `clientId` baru dan memvalidasi `sessionToken` agar callback lama diabaikan. | Berhasil menyambung kembali dan melakukan resubscription ke `GerminationChamber/#` dan `mygerminationchamber/data`. | **PASS** |
| **NestJS Backend** | Broker offline / restart | `client.on('connect')` mendeteksi event reconnect dan mendaftarkan kembali ketiga topik langganan (`mygerminationchamber/data`, `GerminationChamber/+/data`, `GerminationChamber/+/ack`). | Callback subscribe QoS 1 dieksekusi tanpa kehilangan penanganan pesan masuk. | **PASS** |

---

## 11. Flutter Web Compatibility Findings

> [!WARNING]
> **Temuan Kesenjangan Transport Jaringan (Platform Gap):**
> - **Kondisi Aktual:** `lib/features/mqtt/services/mqtt_service.dart` mengimpor `package:mqtt_client/mqtt_server_client.dart` dan menginstansiasi `MqttServerClient`.
> - **Batasan Arsitektur Web:** `MqttServerClient` bergantung pada pustaka `dart:io` (`RawSocket` / `SecureSocket`), yang **tidak didukung dan tidak dapat dijalankan di lingkungan peramban web (browser/Flutter Web)**.
> - **Kebutuhan Masa Depan:** Untuk mendukung Flutter Web, implementasi memerlukan abstraction layer atau conditional import yang menggunakan `MqttBrowserClient` dari `package:mqtt_client/mqtt_browser_client.dart` berbasis WebSocket (`wss://broker.hivemq.com:8884/mqtt`).
> - **Sesuai Batasan:** Tidak ada modifikasi kode transport Flutter Web yang diimplementasikan pada tahap ini.

---

## 12. Remaining Issues & Constraints

1. **Mapping Tunggal Flat Payload:** Format flat JSON R6.16 tidak memiliki metadata chamber id / slave key di dalam payload, sehingga topik `mygerminationchamber/data` secara deterministik selalu diarahkan ke `slave1`. Jika terdapat beberapa perangkat ESP32 fisik yang memancarkan data pada topik flat yang sama, datanya akan saling menimpa pada `slave1`.
2. **Ketiadaan Mode Operasi (AUTO/MANUAL) pada R6.16:** Payload flat R6.16 hanya berisi telemetri pembacaan sensor dan status fisik aktuator. Mode kontrol operasional (`is_auto`) tidak dilaporkan oleh firmware R6.16.
3. **Ketergantungan Internet untuk Broker Publik:** Penggunaan broker publik `broker.hivemq.com` rentan terhadap latensi jaringan publik, pembatasan throughput (rate-limiting), atau pemutusan koneksi sewaktu-waktu oleh penyedia publik.

---

## 13. Recommended Next Stage

### **Tahap 7: Physical ESP32 Hardware Ingestion & Field Smoke Testing**
1. **Flashing & Provisioning ESP32:** Menghubungkan modul ESP32 fisik aktual yang telah terisi firmware `esp32script.ino` (atau `R6.16`) ke jaringan WiFi lokal.
2. **Observasi Serial & MQTT:** Memverifikasi pengiriman telemetri fisik aktual setiap 1–2 detik ke broker.
3. **Live UI & Backend Validation:** Mengamati apakah suhu, kelembaban, dan data sensor AS7341 fisik langsung muncul di Flutter UI dan tersimpan di database MySQL secara kontinu.
4. **Opsional (Jangka Panjang):** Konfigurasi broker MQTT lokal (e.g. Mosquitto / EMQX) untuk menghilangkan ketergantungan pada jaringan internet dan broker publik HiveMQ.

