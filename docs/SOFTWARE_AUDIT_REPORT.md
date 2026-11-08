# Germination Chamber — Software Audit Report

**Tanggal Audit:** 8 November 2026  
**Cakupan Audit:** Seluruh Repository Lokal (`lib/`, `backend/`, `esp32script/`, `database/`, `test/`)  
**Metodologi:** Static Code Analysis, Integration & Unit Test Verification, Runtime Architecture Inspection, Database Schema Validation  
**Prinsip Audit:** Read-only (Tidak ada kode atau skema basis data yang diubah, dimodifikasi, atau direfaktor selama proses audit).

---

## 1. Executive Summary

Audit menyeluruh telah dilakukan terhadap sistem perangkat lunak **Germination Chamber**, mencakup lapisan antarmuka pengguna (**Flutter**), backend API & layanan MQTT (**NestJS**), basis data relasional (**MySQL 8.0**), firmware IoT (**ESP32 / Arduino C++**), dan mesin kendali otomatis (**Automation Engine**).

### Ringkasan Status Komponen
- **Flutter Frontend:** **92% Siap (COMPLETE / PARTIAL)**. Seluruh screen Figma utama telah terimplementasi dengan responsivitas layout desktop/tablet/mobile. Seluruh 213 unit/widget/integration test lolos (`flutter test: 213/213 passed`, `flutter analyze: 0 issues`). Transisi arsitektur dari single chamber hardcoded ke dinamis multi-slave (`slave1`, `slave2`, ...) telah terpasang dengan baik.
- **NestJS Backend:** **88% Siap (COMPLETE / PARTIAL)**. Menggunakan arsitektur modular TypeScript (ESM) dengan koneksi raw query pool `mysql2/promise` dan klien MQTT. Seluruh 142 unit & integration test lolos (`npm test: 142/142 passed`, `npm run build: code 0`). Tersedia endpoint REST API untuk Chambers, Setpoints, Actuators, Monitoring, dan Health.
- **MySQL Database:** **95% Siap (COMPLETE)**. Skema relasional normal 3NF, kunci primer, foreign key dengan `ON UPDATE CASCADE ON DELETE RESTRICT`, time-series index, dan soft-delete terpasang rapi. Empat file migrasi (`001` hingga `004`) telah dieksekusi secara aktual pada instance MySQL lokal (`MySQL80`).
- **MQTT & Komunikasi ESP32:** **80% Siap (PARTIAL)**. Sinkronisasi dua arah untuk Setpoint (`SETPOINT_ACK`) dan Mode Operasi (`MODE_ACK`) dengan monotonic sequence number dan validasi CRC32 flash NVS telah berfungsi sangat baik. Firmware ESP32 memiliki safety guard (default: `ENABLE_PHYSICAL_ACTUATORS = false` dan `SENSOR_SOURCE_SIMULATED`). Namun, topik MQTT pada firmware masih di-hardcode ke `slave1`.
- **Automation Engine:** **50% Siap (ARCHITECTURAL MISMATCH / DORMANT IN BACKEND)**. Terdapat duplikasi logika otomasi:
  1. Pada ESP32 (`auto_evaluator.h`), evaluator dijalankan aktif setiap 5 detik di memori RAM ESP32 saat `operatingMode == MODE_AUTO`.
  2. Pada Backend (`automation-evaluator.service.ts`), service evaluator lengkap dan unit test-nya lolos 100%, **namun layanannya berstatus *orphaned/dormant*** (tidak pernah dipanggil oleh MQTT service, cron job, maupun controller manapun di backend).

---

## 2. Project Structure

Repositori mengusung arsitektur monorepo sederhana yang menggabungkan seluruh komponen ekosistem IoT:

```
germination_chamber/
├── backend/                      # NestJS 12 + TypeScript + MySQL2 + MQTT
│   ├── src/
│   │   ├── actuators/            # Modul kontrol aktuator & mode sync
│   │   ├── automation/           # AutomationEvaluatorService (Dormant)
│   │   ├── chambers/             # Modul manajemen master kabinet
│   │   ├── database/             # Pool connection mysql2 & migration SQL
│   │   ├── health/               # Health check (app, DB connection & query)
│   │   ├── monitoring/           # Telemetri real-time, downsampling & spektral
│   │   ├── mqtt/                 # MQTT client broker ingestion & ACK handler
│   │   ├── setpoints/            # Modul manajemen setpoint & NVS sync
│   │   ├── app.module.ts
│   │   └── main.ts
│   ├── package.json
│   └── tsconfig.json
├── esp32script/                  # Firmware ESP32 C++
│   ├── auto_evaluator.h          # Aturan otomasi mikroklimat edge-device
│   ├── chamber_config.h          # Struktur NVS CRC32 & validasi parameter
│   ├── sensor_manager.h          # Abstraksi sensor simulasi vs hardware aman
│   ├── esp32script.ino           # Firmware utama (1544 baris)
│   └── esp32_1/esp32_1.ino       # Skrip prototipe eksperimental legacy
├── lib/                          # Flutter Application (Dart SDK ^3.10.7)
│   ├── core/                     # Constants, localization, network, responsive, routing, theme
│   ├── features/
│   │   ├── control_setpoint/     # Halaman terpadu Kontrol & Setpoint
│   │   ├── dashboard/            # Ringkasan status, metrik sensor, kartu cahaya
│   │   ├── device_control/       # Halaman legacy kontrol aktuator
│   │   ├── devices/              # State controller master kabinet (DeviceController)
│   │   ├── monitoring/           # Grafik telemetri, tabel pembacaan & spektral
│   │   ├── mqtt/                 # Service MQTT client frontend & parser
│   │   ├── notifications/        # Alarm events & notification bell/panel
│   │   ├── sensor/               # Telemetry repository & data source adapter
│   │   ├── setpoint/             # Halaman legacy setpoint & proteksi unsaved changes
│   │   └── settings/             # Chambers management, appearance, time, lang, sysinfo
│   ├── shared/                   # Widget global (AdaptiveScaffold, AppSidebar, MainShell)
│   └── main.dart
├── test/                         # Unit, Widget, dan Integration Tests
│   ├── actuator_api_service_test.dart
│   ├── chamber_api_service_test.dart
│   ├── chamber_selector_header_test.dart
│   ├── connection_status_sync_test.dart
│   ├── control_setpoint_api_integration_test.dart
│   ├── monitoring_api_service_test.dart
│   ├── mqtt_integration_test.dart
│   ├── setpoint_api_service_test.dart
│   ├── test_auto_evaluator.cpp   # C++ Native Test Evaluator
│   ├── test_chamber_config.cpp   # C++ Native Test Config
│   ├── test_sensor_manager.cpp   # C++ Native Test Sensor
│   └── widget_test.dart          # 213 Widget & regression tests
└── docs/                         # Laporan & dokumentasi audit
```

---

## 3. Flutter Audit

### 3.1 Struktur Folder dan Arsitektur Aplikasi
- **Status:** COMPLETE
- **Bukti:** `lib/core/`, `lib/features/`, `lib/shared/`
- **Temuan:** Mengikuti Feature-First Architecture yang rapi dan modular. Pemisahan tanggung jawab (*Separation of Concerns*) antara data model, services/repositories, widgets, dan screens berjalan konsisten.

### 3.2 Halaman dan Navigasi
- **Status:** COMPLETE
- **Bukti:** `lib/core/routing/app_router.dart`, `lib/core/routing/app_routes.dart`
- **Temuan:** Navigasi berbasis `go_router` dengan `ShellRoute` yang membungkus konten dalam `MainShell` dan `AppSidebar`. Terdapat rute utama:
  - `/` (Dashboard)
  - `/control-setpoint` (Control & Setpoint terpadu)
  - `/monitoring` (Monitoring grafik & log)
  - `/notifications` (Notifikasi & Alarm)
  - `/settings` beserta sub-rutenya (`/chambers`, `/appearance`, `/date-time`, `/language`, `/system-info`)
  - Error page (`NotFoundScreen`) tersedia untuk menangani rute tidak valid.

### 3.3 State Management
- **Status:** COMPLETE
- **Bukti:**
  - `lib/features/devices/services/device_controller.dart`
  - `lib/features/device_control/services/device_control_controller.dart`
  - `lib/features/notifications/services/notification_controller.dart`
  - `lib/features/settings/services/settings_controller.dart`
- **Temuan:** Menggunakan kombinasi Singleton `ChangeNotifier` dan `ValueNotifier` bawaan Flutter (tanpa dependensi eksternal berat seperti Bloc/Riverpod). Komponen UI mendengarkan perubahan state menggunakan `ListenableBuilder` dan `AnimatedBuilder`.

### 3.4 API Integration
- **Status:** COMPLETE
- **Bukti:**
  - `lib/features/devices/services/chamber_api_service.dart`
  - `lib/features/device_control/services/actuator_api_service.dart`
  - `lib/features/setpoint/services/setpoint_api_service.dart`
  - `lib/features/monitoring/services/monitoring_api_service.dart`
- **Temuan:** Seluruh komunikasi HTTP mengembalikan `ApiResult<T>` (`ApiSuccess` atau `ApiFailure`), menangani `SocketException`, `TimeoutException`, dan HTTP error code (400, 404, 409, 500) tanpa crash.

### 3.5 Dashboard dan Monitoring
- **Status:** COMPLETE
- **Bukti:**
  - `lib/features/dashboard/screens/dashboard_screen.dart`
  - `lib/features/monitoring/screens/monitoring_screen.dart`
- **Temuan:**
  - Dashboard menampilkan kartu metrik suhu, kelembaban, level air, status koneksi kabinet, dan kondisi pencahayaan spektral.
  - Monitoring Screen mendukung pergantian rentang agregasi (1H, 6H, 24H, 7D), visualisasi grafik garis kustom (`TelemetryLineChart`), serta tabel riwayat log mentah (`LatestReadingsTableCard`).

### 3.6 Control & Setpoint
- **Status:** COMPLETE
- **Bukti:** `lib/features/control_setpoint/screens/control_setpoint_screen.dart`
- **Temuan:**
  - Menggabungkan pengaturan setpoint dan kontrol aktuator dalam satu halaman terpadu.
  - Memiliki fitur proteksi perubahan belum disimpan (`SetpointProtection`, `DiscardConfirmDialog`), diff parameter yang hanya mengirim field berubah ke backend, interlock manual vs auto, dan stepper row dengan validasi clamping numerik.

### 3.7 Chamber Management
- **Status:** COMPLETE
- **Bukti:** `lib/features/settings/screens/chambers_settings_screen.dart`, `lib/features/devices/services/device_controller.dart`
- **Temuan:**
  - Mendukung penambahan chamber dinamis dengan algoritma *lowest available gap* (`slave1`, `slave2`, dst.).
  - Rename nama tampilan chamber.
  - Soft delete (deaktivasi) dengan proteksi agar tidak menonaktifkan bilik terakhir yang aktif (`activeCount > 1`).
  - Sinkronisasi periodik di latar belakang setiap 10 detik.

### 3.8 Error Handling, Loading, Empty States, dan Dummy Data
- **Status:** PARTIAL
- **Bukti:**
  - `lib/features/sensor/services/telemetry_service.dart` (baris 13-16, 26-30)
  - `lib/features/monitoring/services/monitoring_service.dart`
  - `lib/features/notifications/services/notification_controller.dart`
- **Temuan:**
  - Error state dan loading spinner terpasang lengkap pada seluruh screen.
  - **Ketergantungan Mock:** `TelemetryService` secara default diinisialisasi dengan `MockTelemetryDataSource()`. Pada `main.dart`, `TelemetryService.useMqttDataSource()` dipanggil saat startup, namun jika koneksi MQTT belum menerima payload, sistem masih mempertahankan data fallback mock.
  - `NotificationController` masih menggunakan data statis/dummy in-memory (`AlarmEvent.initialEvents`) dan belum terhubung ke database.

---

## 4. Backend NestJS Audit

### 4.1 Modul, Controller, Service, dan DTO
- **Status:** COMPLETE
- **Bukti:** `backend/src/app.module.ts`, `backend/src/chambers/`, `backend/src/setpoints/`, `backend/src/actuators/`, `backend/src/monitoring/`, `backend/src/mqtt/`, `backend/src/health/`
- **Temuan:** Arsitektur modular NestJS standar dengan Dependency Injection. Controller menangani parsing request dan delegasi ke service. Service mengelola transaksi basis data dan koordinasi MQTT. DTO terdefinisi rapi dengan interface TypeScript.

### 4.2 REST API Endpoints
- **Status:** COMPLETE
- **Daftar Endpoint Aktif:**
  - `GET /health` — Status aplikasi
  - `GET /health/database` — Health check koneksi MySQL (pool ping)
  - `GET /health/database/query` — Verifikasi eksekusi query ringan (`SELECT 1`)
  - `GET /api/chambers` — Mengambil daftar chamber (opsi `?includeInactive=true`)
  - `GET /api/chambers/:slaveKey` — Detail chamber
  - `POST /api/chambers` — Menambah chamber baru (multi-table transaction)
  - `PATCH /api/chambers/:slaveKey` — Update nama kabinet atau status aktif
  - `GET /api/chambers/:slaveKey/setpoints` — Mengambil target setpoint aktif
  - `PATCH /api/chambers/:slaveKey/setpoints` — Update setpoint + publikasi MQTT
  - `GET /api/chambers/:slaveKey/actuators` — Mengambil target perintah & feedback aktual
  - `POST /api/chambers/:slaveKey/actuators` — Mengirim perintah aktuator / mode + publikasi MQTT
  - `GET /api/chambers/:slaveKey/telemetry/latest` — Telemetri terakhir
  - `GET /api/chambers/:slaveKey/telemetry/history` — Histori teragregasi (1h, 6h, 24h, 7d)
  - `GET /api/chambers/:slaveKey/telemetry/readings` — Log mentah sensor terbaru
  - `GET /api/chambers/:slaveKey/spectral/latest` — Pembacaan spektral AS7341 terakhir
  - `GET /api/chambers/:slaveKey/spectral/history` — Histori spektral teragregasi

### 4.3 Validasi dan Error Handling
- **Status:** COMPLETE (Manual Validation)
- **Bukti:**
  - `backend/src/setpoints/setpoints.service.ts` (metode `validateRelationalRules`)
  - `backend/src/actuators/actuators.service.ts` (metode `parseAndValidatePayload`)
  - `backend/src/mqtt/dto/telemetry-payload.dto.ts` (metode `validateTelemetryPayload`)
- **Temuan:** Validasi tidak menggunakan `class-validator`/`ValidationPipe` bawaan NestJS melainkan validasi programatik ketat di dalam service. Menolak field tidak dikenal, memastikan relasi batas bawah $\le$ target $\le$ batas atas, memvalidasi rentang persentase fan (0–100%), dan melempar `BadRequestException` / `NotFoundException` / `ConflictException` sesuai standar HTTP.

### 4.4 Actuator Control & Setpoint Synchronization
- **Status:** COMPLETE
- **Bukti:**
  - `backend/src/setpoints/setpoints.service.ts`
  - `backend/src/actuators/actuators.service.ts`
- **Temuan:**
  - Mengimplementasikan *Two-Way State Synchronization*:
    1. Perubahan setpoint menghasilkan monotonic sequence version baru (`config_version`), mengubah status menjadi `PENDING`, dan mengirim pesan MQTT ke topik `GerminationChamber/:slaveKey/setpoint`.
    2. Saat ESP32 memverifikasi NVS, ia mengirim ACK ke `GerminationChamber/:slaveKey/ack` bertipe `SETPOINT_ACK`. Backend memperbarui status menjadi `IN_SYNC` atau `REJECTED`.
    3. Perubahan mode operasi (`operating_mode`) mengikuti alur serupa dengan `mode_version` dan `MODE_ACK` di topik `GerminationChamber/:slaveKey/mode`.
  - Concurrency Lock: Menggunakan `chamberLocks` berbasis antrean Promise per `slaveKey` untuk mencegah *race condition* saat dua request masuk bersamaan.

### 4.5 MQTT Service & Telemetry Ingestion
- **Status:** COMPLETE
- **Bukti:** `backend/src/mqtt/mqtt.service.ts`
- **Temuan:**
  - MqttService otomatis tersambung ke broker (HiveMQ) saat `onModuleInit`.
  - Berlangganan topik `GerminationChamber/+/data` dan `GerminationChamber/+/ack`.
  - Saat payload telemetri masuk:
    1. Memvalidasi struktur JSON.
    2. Memeriksa keberadaan dan status aktif kabinet di tabel `chambers`.
    3. Menyimpan log sensor ke `chamber_sensor_logs` dan log spektral ke `chamber_spectral_logs`.
    4. Melakukan *upsert* kondisi fisik aktual ke `chamber_actuator_feedback`.
    5. Memperbarui `last_seen_at` pada tabel `chambers`.

---

## 5. MySQL Audit

### 5.1 Struktur Tabel, Primary Key, dan Relasi Foreign Key
- **Status:** COMPLETE
- **Karakteristik Skema:**
  1. `_migrations`: Menyimpan riwayat eksekusi skrip SQL (PK: `id` INT UNSIGNED AUTO_INCREMENT, UNIQUE: `migration_name`).
  2. `chambers`: Master data kabinet (PK: `slave_key` VARCHAR(32), KEY: `is_active`).
  3. `chamber_setpoints`: Parameter target lingkungan (PK: `id`, UNIQUE: `slave_key`, FK: `slave_key` $\rightarrow$ `chambers.slave_key` ON UPDATE CASCADE ON DELETE RESTRICT). Memiliki CHECK constraints untuk validasi rentang.
  4. `chamber_actuator_commands`: Target kontrol yang diminta pengguna (PK: `slave_key`, FK: `slave_key` $\rightarrow$ `chambers.slave_key` ON UPDATE CASCADE ON DELETE RESTRICT).
  5. `chamber_actuator_feedback`: Status fisik aktual yang dilaporkan perangkat (PK: `slave_key`, FK: `slave_key` $\rightarrow$ `chambers.slave_key` ON UPDATE CASCADE ON DELETE RESTRICT).
  6. `chamber_sensor_logs`: Time-series logging data sensor (PK: `id`, FK: `slave_key` $\rightarrow$ `chambers.slave_key` ON UPDATE CASCADE ON DELETE RESTRICT).
  7. `chamber_spectral_logs`: Time-series 10 kanal spektral AS7341 (PK: `id`, FK: `slave_key` $\rightarrow$ `chambers.slave_key` ON UPDATE CASCADE ON DELETE RESTRICT).
  8. `chamber_alarm_logs`: Riwayat alarm insiden (PK: `id` VARCHAR(64), FK: `slave_key` $\rightarrow$ `chambers.slave_key` ON UPDATE CASCADE ON DELETE RESTRICT).

### 5.2 Indeks dan Performa Time-Series
- **Status:** COMPLETE
- **Bukti Indeks:**
  - `chamber_sensor_logs`: `KEY idx_sensor_slave_time (slave_key, recorded_at DESC)`, `KEY idx_sensor_time (recorded_at)`.
  - `chamber_spectral_logs`: `KEY idx_spectral_slave_time (slave_key, recorded_at DESC)`.
  - `chamber_alarm_logs`: `KEY idx_alarm_slave_unread (slave_key, is_read, triggered_at DESC)`.
- **Temuan:** Indeks komposit `(slave_key, recorded_at DESC)` optimal untuk menunjang query agregasi *downsampling* histori (1h/6h/24h/7d) dan pembacaan telemetri terakhir (`ORDER BY id DESC LIMIT 1`).

### 5.3 Riwayat Migrasi SQL
- **Status:** COMPLETE
- **Riwayat Eksekusi:**
  - `001_initial_schema.sql` (Tabel inti, seed data slave1, slave2, slave3)
  - `002_add_last_seen_at_to_chambers.sql` (Kolom timestamp server penerimaan telemetri)
  - `003_add_setpoint_sync_to_chamber_setpoints.sql` (Kolom versioning & status sinkronisasi setpoint)
  - `004_add_mode_sync_to_actuator_commands.sql` (Kolom versioning & status sinkronisasi mode operasi)
- **Status Terverifikasi:** Seluruh 4 migrasi telah tercatat aktif di basis data MySQL lokal.

---

## 6. MQTT dan ESP32 Audit

### 6.1 Topik MQTT dan Format Payload

| Tipe Aliran | Topik MQTT | Format Payload | Keterangan |
| :--- | :--- | :--- | :--- |
| **ESP32 $\rightarrow$ Backend/Flutter** | `GerminationChamber/:slaveKey/data` | JSON Object bertingkat (root `GerminationChamber`, anak `sensor`, `cahaya`, `aktuator`) | Diterbitkan setiap 5 detik |
| **Backend $\rightarrow$ ESP32** | `GerminationChamber/:slaveKey/control` | JSON Flat (`{"mist_maker": bool, "blower": bool, "intakefan": int, "exhaustfan": int, "lampu1..5": bool}`) | Perintah aktuator manual |
| **Backend $\rightarrow$ ESP32** | `GerminationChamber/:slaveKey/setpoint` | JSON Flat parameter setpoint + field `version` | Diterbitkan saat setpoint diubah |
| **Backend $\rightarrow$ ESP32** | `GerminationChamber/:slaveKey/mode` | JSON Flat (`{"mode": "auto"\|"manual", "version": int}`) | Diterbitkan dengan flag `retain=true` |
| **ESP32 $\rightarrow$ Backend** | `GerminationChamber/:slaveKey/ack` | JSON Flat (`{"type": "SETPOINT_ACK"\|"MODE_ACK", "version": int, "accepted": bool, "persistedNvs": bool}`) | Acknowledgment konfirmasi NVS |

### 6.2 Integritas Firmware ESP32 (`esp32script.ino`)
- **Status:** COMPLETE
- **Bukti:** `esp32script/esp32script.ino`, `esp32script/chamber_config.h`, `esp32script/sensor_manager.h`
- **Fitur Utama:**
  1. **Non-blocking Loop:** Pemeliharaan koneksi Wi-Fi dan MQTT menggunakan penghitung waktu `millis()` tanpa fungsi pemblokir `delay()`. Reconnect MQTT menggunakan strategi *exponential backoff* (5 detik hingga 60 detik).
  2. **Atomic NVS Protection:** Penyimpanan konfigurasi di flash ESP32 dilindungi header magic (`0x4743484D`), skema versi, dirty-check (mencegah keausan siklus tulis flash jika data tidak berubah), dan verifikasi *read-back* dengan checksum CRC32.
  3. **Hardware Safety Guard:**
     - `ENABLE_PHYSICAL_ACTUATORS` bernilai `false` secara default (simulasi memori RAM aman).
     - Seluruh pin GPIO diset ke status aman (OFF) saat boot jika driver diaktifkan.
     - Mode sumber sensor default adalah `SENSOR_SOURCE_SIMULATED`.

### 6.3 Temuan Masalah Komunikasi ESP32
- **Topik Hardcoded:** Topik MQTT pada `esp32script.ino` baris 66–84 di-hardcode ke string `"GerminationChamber/slave1/..."`. Apabila pengguna ingin mengoperasikan bilik fisik kedua (`slave2`), kode C++ saat ini belum memiliki mekanisme dinamis untuk memetakan nama topik berdasarkan ID perangkat atau NVS.

---

## 7. Automation Engine Audit

### 7.1 Karakteristik Mesin Otomasi

| Parameter Evaluasi | Implementasi ESP32 (`auto_evaluator.h`) | Implementasi Backend (`automation-evaluator.service.ts`) | Status Keselarasan |
| :--- | :--- | :--- | :--- |
| **Eksekusi Rutin** | **Aktif** di loop firmware setiap 5 detik saat `operatingMode == MODE_AUTO` | **Dormant / Tidak Dipanggil** oleh subscriber MQTT manapun | ⚠️ **MISMATCH** |
| **Bypass Mode Manual** | Mengembalikan status `AUTO_STATUS_BYPASS_MANUAL` | Mengembalikan status `BYPASS_MANUAL` | Selaras |
| **Safety Interlock Air** | `waterLevel < 20%` $\rightarrow$ Mist Maker dipaksa OFF | `waterLevel < 20%` atau `null` $\rightarrow$ Mist Maker dipaksa OFF | Selaras |
| **Histeresis Kelembaban** | Toleransi 2.0% RH (Turn-on saat `< lower - 2%`, Turn-off saat `$\ge$ target + 2%`) | Toleransi 2.0% RH (Turn-on saat `< lower - 2%`, Turn-off saat `$\ge$ target + 2%`) | Selaras |
| **Histeresis Suhu** | Toleransi 0.5°C dengan ambang pelepasan (*release threshold*) | Toleransi 0.5°C dengan ambang pelepasan (*release threshold*) | Selaras |
| **Siklus Pewaktuan (Delay & Cooldown)** | **Didukung stateful:** `blowerDelay` (post-purge sirkulasi kabut) & `mistOff` (cooldown piezoelektrik) | **Tidak didukung:** Evaluator murni bersifat *stateless*, tidak menghitung waktu jeda antar siklus | ⚠️ **MISMATCH** |
| **Status Keputusan** | `APPLY_CHANGES`, `NO_OP`, `HOLD`, `FAILSAFE_*` | `APPLY_CHANGES`, `NO_OP`, `HOLD`, `FAILSAFE_*` | Selaras |
| **Kendali Lampu 1–5** | Manual only (tidak dimanipulasi oleh AUTO) | Manual only (tidak dimanipulasi oleh AUTO) | Selaras |

### 7.2 Analisis Arsitektur Otomasi
Saat ini terdapat ambiguitas arsitektural mengenai siapa yang memegang otoritas pengendalian otomatis:
- **Pendekatan Edge Automation (ESP32):** Logika kendali berada di ESP32. Keunggulannya adalah bilik tetap beroperasi stabil secara otonom meskipun jaringan Wi-Fi atau koneksi backend terputus (*offline-resilient*).
- **Pendekatan Centralized Cloud Automation (Backend):** Logika kendali berada di server NestJS. Keunggulannya adalah beban komputasi ESP32 ringan dan aturan kontrol mudah dimodifikasi tanpa flash firmware ulang.
- **Kondisi Aktual Saat Ini:** Logika telah ditulis di kedua sisi, namun **hanya ESP32 yang mengeksekusinya secara aktif**, sementara service di backend sepenuhnya terisolasi dan pasif.

---

## 8. Testing Results

Seluruh pengujian dijalankan langsung pada repositori lokal:

### 8.1 Flutter Analyze
```
Command: flutter analyze
Result : No issues found! (ran in 111.7s)
Status : PASS (0 errors, 0 warnings, 0 lints)
```

### 8.2 Flutter Test
```
Command: flutter test
Result : 213 tests passed!
Status : PASS
Rincian:
  - actuator_api_service_test.dart: PASS
  - chamber_api_service_test.dart: PASS
  - chamber_selector_header_test.dart: PASS
  - connection_status_sync_test.dart: PASS
  - control_setpoint_api_integration_test.dart: PASS
  - monitoring_api_service_test.dart: PASS
  - mqtt_integration_test.dart: PASS
  - setpoint_api_service_test.dart: PASS
  - widget_test.dart (15 suite regresi responsif, slave dinamis & UI alignment): PASS
```

### 8.3 Backend Vitest (`npm test`)
```
Command: cd backend && npm test
Result : 10 test files passed, 142 tests passed (ran in 28.8s)
Status : PASS
Rincian:
  - mode-sync.integration.spec.ts: 14 passed
  - app.controller.spec.ts: 1 passed
  - health.controller.spec.ts: 6 passed
  - chambers.service.spec.ts: 19 passed
  - mqtt.service.spec.ts: 20 passed
  - actuators.service.spec.ts: 23 passed
  - setpoints.service.spec.ts: 15 passed
  - monitoring.service.spec.ts: 16 passed
  - automation-evaluator.service.spec.ts: 18 passed
  - setpoints-sync.integration.spec.ts: 10 passed
```

### 8.4 Backend Build (`npm run build`)
```
Command: cd backend && npm run build (nest build)
Result : Compilation finished successfully without TypeScript errors
Status : PASS
```

### 8.5 Database Health & Schema Validation
```
Command: Node.js mysql2 direct health check
Result : Connected successfully to MySQL80 (database: germination_chamber)
Tabel Ditemukan:
  - _migrations (4 baris tereksekusi)
  - chambers (slave1: Active, slave2: Active, slave3: Inactive)
  - chamber_setpoints (Tervalidasi)
  - chamber_actuator_commands (Tervalidasi)
  - chamber_actuator_feedback (Tervalidasi)
  - chamber_sensor_logs (Tervalidasi)
  - chamber_spectral_logs (Tervalidasi)
  - chamber_alarm_logs (Tervalidasi)
Status : PASS
```

---

## 9. Bugs and Technical Issues

### Temuan 1: Automation Evaluator Backend Tidak Pernah Dipanggil (Orphaned Service)
- **Status:** BUG / ARCHITECTURAL INCONSISTENCY
- **Lokasi Bukti:** `backend/src/automation/automation-evaluator.service.ts`, `backend/src/mqtt/mqtt.service.ts`
- **Dampak:** Backend menerima telemetri dan menyimpannya ke basis data, namun tidak pernah mengevaluasi apakah aktuator perlu dinyalakan atau dimatikan. Apabila ESP32 mengandalkan backend untuk kontrol otomatis, otomasi tidak akan berjalan.
- **Rekomendasi:** Tentukan pembagian tugas arsitektur (Edge vs Cloud). Jika otomasi berada di server, sambungkan `AutomationEvaluatorService` ke dalam `MqttService.handleIncomingMessage` dan publikasikan perintah aktuator baru jika terdapat perubahan target.
- **Prioritas:** CRITICAL

### Temuan 2: Topik MQTT pada ESP32 Masih Di-Hardcode ke `slave1`
- **Status:** PARTIAL / LIMITATION
- **Lokasi Bukti:** `esp32script/esp32script.ino` (baris 66–84)
- **Dampak:** Perangkat keras fisik ESP32 kedua tidak dapat dipasang sebagai `slave2` tanpa mengubah kode sumber C++ secara manual.
- **Rekomendasi:** Simpan `slaveKey` ke dalam NVS Preferences ESP32 atau bentuk string topik secara dinamis saat inisialisasi boot.
- **Prioritas:** HIGH

### Temuan 3: Ketiadaan Konfigurasi CORS pada Backend NestJS
- **Status:** BUG
- **Lokasi Bukti:** `backend/src/main.ts` (baris 5–9)
- **Dampak:** Panggilan REST API dari Flutter Web atau dashboard berbasis peramban web akan diblokir oleh kebijakan keamanan *Cross-Origin Resource Sharing* (CORS).
- **Rekomendasi:** Tambahkan `app.enableCors()` pada `bootstrap()` di `backend/src/main.ts`.
- **Prioritas:** MEDIUM

### Temuan 4: Backend Tidak Memvalidasi Jumlah Minimal Chamber Aktif
- **Status:** PARTIAL / INCONSISTENCY
- **Lokasi Bukti:** `backend/src/chambers/chambers.service.ts` (metode `updateChamber`, baris 240–246)
- **Dampak:** Di Flutter terdapat aturan bahwa bilik aktif terakhir tidak boleh dinonaktifkan (`deactivateChamberViaApi` mencegah jika `activeCount <= 1`). Namun jika endpoint `PATCH /api/chambers/:slaveKey` dipanggil langsung dari luar, seluruh bilik dapat dinonaktifkan hingga 0 bilik aktif.
- **Rekomendasi:** Tambahkan validasi pada `chambers.service.ts` untuk memastikan minimal ada 1 bilik berstatus `is_active = 1`.
- **Prioritas:** LOW

---

## 10. Missing Features

### 1. Backend Service & API untuk Alarm & Notifikasi
- **Status:** NOT IMPLEMENTED
- **Bukti:** Tabel `chamber_alarm_logs` telah ada di MySQL, namun belum ada Controller atau Service di backend untuk membuat, membaca, atau menandai baca notifikasi alarm.
- **Dampak:** Notifikasi pada Flutter masih sepenuhnya menggunakan data dummy in-memory (`NotificationController`). Insiden fisik (seperti air habis atau suhu overheat) belum memicu pencatatan alarm di server.
- **Prioritas:** HIGH

### 2. Persistensi Pengaturan Lokal pada Flutter
- **Status:** NOT IMPLEMENTED
- **Bukti:** `lib/features/settings/services/settings_controller.dart`, `pubspec.yaml`
- **Dampak:** Preferensi pengguna (ThemeMode, Bahasa, Format Jam, dan Custom Host IP) hilang dan kembali ke default setiap kali aplikasi ditutup dan dibuka kembali.
- **Prioritas:** MEDIUM

### 3. Redundansi Halaman Setpoint & Kontrol Perangkat di Flutter
- **Status:** ARCHITECTURAL DEBT
- **Bukti:**
  - `lib/features/control_setpoint/screens/control_setpoint_screen.dart` (Halaman terpadu baru)
  - `lib/features/device_control/screens/device_control_screen.dart` (Halaman kontrol lama)
  - `lib/features/setpoint/screens/setpoint_screen.dart` (Halaman setpoint lama)
- **Dampak:** Duplikasi kode pemeliharaan. Jika ada perbaikan kontrol atau setpoint, developer harus mengubah dua file berbeda.
- **Prioritas:** MEDIUM

### 4. Strategi Pembersihan Log Telemetri (Data Retention Policy)
- **Status:** NOT IMPLEMENTED
- **Bukti:** `backend/src/database/migrations/001_initial_schema.sql`
- **Dampak:** Pada interval logging 5 detik, tabel `chamber_sensor_logs` dan `chamber_spectral_logs` bertambah sekitar 17.280 baris/hari/chamber. Tanpa job pembersihan berkala (misal menghapus log mentah > 30 hari), ukuran database akan membesar tak terbatas.
- **Prioritas:** LOW

---

## 11. Architecture Mismatches

1. **Edge Automation (ESP32) vs Server Automation (NestJS):**
   - Di ESP32, otomasi berjalan mandiri di loop mikrokontroler dengan `auto_evaluator.h`.
   - Di Backend, terdapat `automation-evaluator.service.ts` yang mengimplementasikan aturan hampir identik tetapi tidak pernah dipanggil.
   - Perlu penegasan desain: Apakah ESP32 adalah *Autonomous Controller* (di mana server hanya mencatat log dan menerima status feedback), ataukah ESP32 adalah *Dumb Actuator Node* (di mana server yang menghitung dan mengirim perintah)?
   - *Rekomendasi:* Tetapkan ESP32 sebagai *Autonomous Controller* utama (agar tahan saat koneksi putus), dan jadikan backend evaluator sebagai mesin verifikasi atau pengambilalihan saat ESP32 meminta rekomendasi komputasi lanjut.

2. **Ketiadaan Sinkronisasi Notifikasi:**
   - Database memiliki skema alarm lengkap, frontend memiliki UI notifikasi lengkap, namun layer penghubung di backend belum dibangun.

---

## 12. Priority Recommendations

Berikut adalah urutan prioritas rekomendasi untuk fase pengembangan selanjutnya:

### Fase 1: Perbaikan Arsitektur & Kestabilan (Paling Kritis)
1. **Penyelarasan Automation Engine:** Putuskan dan dokumentasikan apakah evaluasi otomatis dijalankan di ESP32 atau Backend. Jika backend yang mengendalikan otomasi, sambungkan `AutomationEvaluatorService` ke `MqttService`.
2. **Dinamisasi Topik MQTT ESP32:** Buat generator topik MQTT pada `esp32script.ino` agar membaca `slaveKey` dari konfigurasi NVS sehingga mendukung instalasi multi-chamber secara *plug-and-play*.
3. **Aktivasi CORS di Backend:** Tambahkan `app.enableCors()` di `backend/src/main.ts` untuk memastikan kompatibilitas klien web.

### Fase 2: Penyelesaian Fitur Tertunda (Fitur yang Terputus)
4. **Implementasi Alarm & Notification Module:**
   - Buat `AlarmsModule`, `AlarmsController`, dan `AlarmsService` di NestJS.
   - Buat `AlarmApiService` di Flutter untuk menghubungkan `NotificationController` ke endpoint backend.
   - Tambahkan pembuat alarm otomatis di backend saat telemetri mendeteksi kondisi ekstrim (`waterLevel < 20%` atau `temp > 35°C`).
5. **Persistensi Pengaturan Flutter:** Tambahkan paket `shared_preferences` untuk menyimpan preferensi tema, bahasa, dan konfigurasi IP backend di penyimpanan lokal perangkat.
6. **Konsolidasi Screen Kontrol & Setpoint:** Depresiasi/hapus screen usang (`DeviceControlScreen` dan `SetpointScreen`) dan arahkan seluruh navigasi ke `ControlSetpointScreen` agar basis kode ramping.

### Fase 3: Pemeliharaan & Skalabilitas Jangka Panjang
7. **Pembersihan Log Basis Data (Pruning Cron):** Buat scheduled task (NestJS `@nestjs/schedule` atau MySQL Event) untuk memadatkan atau membersihkan data sensor mentah yang lebih tua dari 30 hari.
8. **Validasi Jumlah Minimum Bilik di Backend:** Pastikan backend menolak deaktivasi bilik jika bilik tersebut adalah satu-satunya bilik yang sedang aktif.

---

## 13. Overall Project Readiness

| Layer | Kesiapan | Catatan |
| :--- | :---: | :--- |
| **Flutter Frontend** | **92%** | Sangat matang, layout responsif teruji di seluruh ukuran layar, lolos 213 test. Tinggal menghubungkan notifikasi ke API dan menambahkan persistensi lokal. |
| **Backend NestJS** | **88%** | API inti dan sinkronisasi dua arah sangat solid. Perlu modul Alarms/Notifications, CORS, dan penentuan trigger otomasi. |
| **MySQL Database** | **95%** | Sangat lengkap, seluruh tabel dan indeks time-series siap produksi. Tinggal menyiapkan skrip pruning data lama. |
| **MQTT & ESP32 Firmware** | **80%** | Sangat aman untuk uji coba software (failsafe terpasang, NVS CRC32 terverifikasi). Perlu dinamisasi slaveKey topik. |
| **Automation Engine** | **50%** | Logika matematis lengkap di kedua sisi, namun backend evaluator masih dalam keadaan *dormant*. |
| **Kesiapan Keseluruhan** | **81%** | **Sangat Baik.** Fondasi inti aplikasi telah terbangun dengan standar kualitas tinggi, minim error, dan siap untuk tahap penyempurnaan integrasi. |

