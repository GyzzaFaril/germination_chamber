# Laporan Audit Menyeluruh Software: Proyek Germination Chamber
## Audit Berdasarkan Kondisi Kode Aktual (Software-Only)
**Status Dokumen:** FINAL AUDIT REPORT  
**Versi:** 1.0  
**Tanggal Audit:** 19 Oktober 2026  
**Auditor:** Software Architecture & Quality Engineering Agent  
**Ruang Lingkup:** Frontend Flutter, Backend NestJS, Database MySQL, REST API, MQTT Ingestion, Firmware Simulasi ESP32, Dashboard, Monitoring, Setpoint, Device Control, Manajemen Chamber, serta Evaluasi Status AUTO/MANUAL.

---

## 1. Ringkasan Kondisi Proyek

Audit teknis independen dilakukan terhadap seluruh basis kode proyek Germination Chamber untuk memverifikasi kesesuaian antara implementasi kode aktual dengan spesifikasi sistem. Audit berfokus pada software lokal tanpa mengubah kode runtime, database, firmware, atau konfigurasi sistem.

### Ringkasan Eksekutif Hasil Audit:
1. **Fondasi Backend & Database:** Sangat solid dan stabil. Layanan inti NestJS ([ActuatorsService](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts), [SetpointsService](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.service.ts), [MonitoringService](file:///c:/Test%20flutter/germination_chamber/backend/src/monitoring/monitoring.service.ts), [ChambersService](file:///c:/Test%20flutter/germination_chamber/backend/src/chambers/chambers.service.ts), dan [MqttService](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts)) telah terintegrasi dengan connection pool MySQL (`mysql2/promise`) dengan skema terindeks dan aman terhadap SQL injection.
2. **Konektivitas Frontend:** Flutter UI telah terhubung dengan REST API backend untuk pengambilan setpoint, update setpoint (PATCH diferensial), pengiriman target aktuator, pemuatan histori grafik sensor downsampled, pembacaan tabel riwayat, dan sinkronisasi master chamber aktif.
3. **Status Perangkat Keras & Firmware:** Berada dalam **Mode Simulasi 100%**. Berkas [esp32script/esp32script.ino](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino) menghasilkan data sensor dummy berbasis fungsi sinus/random matematika dan flag `ENABLE_PHYSICAL_ACTUATORS = false` (seluruh pin GPIO fisik dimatikan/bernilai `-1`).
4. **Logika Otomatisasi (AUTO vs MANUAL):** **Belum Aktif secara Otonom**. Status `AUTO` saat ini murni berupa **nilai konfigurasi tersimpan** pada tabel `chamber_actuator_commands` dan state UI. Backend belum mengevaluasi telemetri sensor terhadap setpoint secara otomatis untuk menggerakkan aktuator. Dokumen perancangan teknis engine telah selesai disusun di [automation-engine-design.md](file:///c:/Test%20flutter/germination_chamber/backend/docs/automation-engine-design.md).
5. **Sensor Kualitas Air (RS485):** Enam parameter air (Water Humidity, Water Temp, ORP, EC, pH, Turbidity) **belum diimplementasikan sama sekali** di firmware maupun backend DTO/database.
6. **Machine Learning & Cloud:** Belum ada model inferensi atau deployment cloud yang aktif; seluruh sistem berjalan di lingkungan pengembang lokal (*localhost*).

---

## 2. Arsitektur Aktual & Aliran Data End-to-End

### 2.1 Diagram Aliran Data Aktual

```mermaid
flowchart TD
    subgraph ESP32 ["ESP32 Firmware (esp32script.ino)"]
        DummySensors["Generator Dummy Sensor Udara\n(suhu1,2, kelembaban1,2, AS7341, water_level)"]
        DummyActuators["Simulasi Memori Target Aktuator\n(ENABLE_PHYSICAL_ACTUATORS = false)"]
    end

    subgraph MQTTBroker ["MQTT Broker (broker.hivemq.com:1883)"]
        TopicData["GerminationChamber/:slaveKey/data"]
        TopicControl["GerminationChamber/:slaveKey/control"]
    end

    subgraph Backend ["Backend NestJS (localhost:3000)"]
        MqttSub["MqttService.handleIncomingMessage()"]
        MqttPub["MqttService.publish()"]
        ActController["ActuatorsController & Service"]
        SetController["SetpointsController & Service"]
        MonController["MonitoringController & Service"]
        ChamController["ChambersController & Service"]
    end

    subgraph MySQL ["MySQL Database (localhost:3306)"]
        TblChambers[("chambers")]
        TblSetpoints[("chamber_setpoints")]
        TblCommands[("chamber_actuator_commands")]
        TblFeedback[("chamber_actuator_feedback")]
        TblSensors[("chamber_sensor_logs")]
        TblSpectral[("chamber_spectral_logs")]
        TblAlarms[("chamber_alarm_logs")]
    end

    subgraph Flutter ["Frontend Flutter UI"]
        UI_Dash["DashboardScreen (Telemetry + Cards)"]
        UI_Ctrl["ControlSetpointScreen (Setpoint + Controls)"]
        UI_Mon["MonitoringScreen (Charts + Readings)"]
        UI_DevCtrl["DeviceControlScreen (Refactored Route)"]
        UI_Settings["ChambersSettingsScreen"]
        FlutterMqtt["MqttService (Client Sub Realtime)"]
    end

    %% Data Telemetry Flow
    DummySensors -->|Setiap 5 Detik| TopicData
    TopicData -->|Ingestion| MqttSub
    TopicData -.->|Realtime Stream| FlutterMqtt
    FlutterMqtt --> UI_Dash

    MqttSub -->|Multi-table Transaction| MySQL
    MqttSub -.-> TblSensors
    MqttSub -.-> TblSpectral
    MqttSub -.-> TblFeedback
    MqttSub -.-> TblChambers

    %% Rest API Read Flows
    MySQL <--> MonController
    MonController -->|JSON Response| UI_Dash
    MonController -->|JSON Response| UI_Mon

    MySQL <--> SetController
    SetController <-->|GET / PATCH Setpoints| UI_Ctrl

    MySQL <--> ChamController
    ChamController <-->|GET / POST / PATCH Chambers| UI_Settings

    %% Control Flow
    UI_Ctrl -->|POST Actuator Target| ActController
    UI_DevCtrl -->|POST Actuator Target| ActController
    ActController -->|1. Simpan Desired State| TblCommands
    ActController -->|2. Terbitkan Kontrol| MqttPub
    MqttPub --> TopicControl
    TopicControl --> DummyActuators
```

### 2.2 Uraian Aliran Data:
1. **Jalur Telemetri Masuk:** ESP32 menerbitkan JSON setiap 5 detik ke `GerminationChamber/:slaveKey/data`. Backend NestJS memvalidasi skema payload melalui [validateTelemetryPayload](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/dto/telemetry-payload.dto.ts), lalu menyimpan data ke tabel `chamber_sensor_logs`, `chamber_spectral_logs`, dan memperbarui `chamber_actuator_feedback` serta `last_seen_at` pada tabel `chambers`.
2. **Jalur Tampilan UI:** Flutter mengambil telemetri terkini melalui `GET /api/chambers/:slaveKey/telemetry/latest` dan histori grafik via `GET /api/chambers/:slaveKey/telemetry/history?range=...`. Flutter juga memiliki client MQTT mandiri untuk mendengarkan perubahan seketika.
3. **Jalur Pengendalian Aktuator:** Pengguna menekan tombol sakelar di Flutter $\rightarrow$ HTTP `POST /api/chambers/:slaveKey/actuators` $\rightarrow$ [ActuatorsService](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts) menyimpan ke `chamber_actuator_commands` $\rightarrow$ Menerbitkan pesan ke `GerminationChamber/:slaveKey/control` $\rightarrow$ ESP32 menerima payload dan memperbarui memori target (tanpa GPIO fisik).

---

## 3. Matriks Status Setiap Fitur Sistem

Klasifikasi status:
- **BERFUNGSI:** Terintegrasi penuh dari UI hingga backend dan database, teruji dengan test suite.
- **SIMULASI:** Berjalan secara fungsional di software, namun menggunakan data tiruan (dummy generator / mock state / firmware memori aman).
- **PARSIAL:** Sebagian modul tersedia, tetapi integrasi end-to-end belum tuntas.
- **BELUM TERSEDIA:** Belum ada kode implementasi pada basis kode.
- **BELUM TERVERIFIKASI:** Membutuhkan pengujian integrasi hardware nyata.

| Fitur / Modul | Komponen Terlibat | Status | Bukti Kode & Verifikasi | Catatan Audit |
| :--- | :--- | :---: | :--- | :--- |
| **Dashboard (Sensor Real-Time)** | `DashboardScreen`, `MonitoringApiService`, `chamber_sensor_logs` | **BERFUNGSI** (Data Backend) / **SIMULASI** (Sumber Fisik) | [dashboard_screen.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/dashboard/screens/dashboard_screen.dart#L68-L100)<br>[monitoring.service.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/monitoring/monitoring.service.ts#L48-L80) | UI memuat data sensor mutakhir dari database melalui REST API backend. Nilai sensor berasal dari simulasi matematika ESP32. |
| **Monitoring (Grafik & Tren Waktu)** | `MonitoringScreen`, `MonitoringApiService`, downsampling SQL | **BERFUNGSI** | [monitoring_screen.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/monitoring/screens/monitoring_screen.dart#L125-L150)<br>[monitoring.service.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/monitoring/monitoring.service.ts#L100-L200) | Filter `1H`, `6H`, `24H`, `7D` berhasil mengambil data teragregasi dari MySQL dengan interval waktu dinamis. |
| **Tabel Pembacaan Sensor Terbaru** | `LatestReadingsTableCard`, `MonitoringApiService` | **BERFUNGSI** | `GET /api/chambers/:slaveKey/telemetry/readings?limit=20` | Menampilkan 20 baris log sensor mutakhir langsung dari MySQL. |
| **Kontrol Manual Aktuator** | `ControlSetpointScreen`, `ActuatorApiService`, `ActuatorsService` | **BERFUNGSI** (Software) / **SIMULASI** (Hardware) | [control_setpoint_screen.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/control_setpoint/screens/control_setpoint_screen.dart#L1325-L1410)<br>[actuators.service.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts#L170-L250) | Berhasil mengubah target di MySQL dan menerbitkan payload ke MQTT. Firmware hanya mencatat di memori serial (`ENABLE_PHYSICAL_ACTUATORS = false`). |
| **Pembersihan Route Lama (`/device-control`)** | `DeviceControlScreen`, `DeviceControlController` | **BERFUNGSI** | [device_control_screen.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/device_control/screens/device_control_screen.dart#L40-L100) | State lokal dummy telah dibongkar total dan diikat ke singleton controller terpusat yang sama dengan halaman utama. |
| **Pembedaan Status Aktuator (4 Tingkat)** | `actuator_integration_status_panel`, delivery banner | **BERFUNGSI** | [control_setpoint_screen.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/control_setpoint/screens/control_setpoint_screen.dart#L1250-L1310) | UI membedakan secara tegas: Perintah Tersimpan, Broker MQTT Terpublikasi, Telemetri ESP32 Diterima, dan Status Fisik Simulasi. |
| **Setpoint Lingkungan & Batas Toleransi** | `ControlSetpointScreen`, `SetpointApiService`, `SetpointsService` | **BERFUNGSI** | [setpoints.service.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.service.ts#L80-L160)<br>[control_setpoint_api_integration_test.dart](file:///c:/Test%20flutter/germination_chamber/test/control_setpoint_api_integration_test.dart) | Nilai tersimpan di `chamber_setpoints`. Validasi konsistensi `lower <= target <= upper` aktif di backend dan UI. Mendukung PATCH parsial. |
| **Manajemen Multi-Chamber** | `DeviceController`, `ChambersSettingsScreen`, `ChambersService` | **BERFUNGSI** | [chambers.service.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/chambers/chambers.service.ts#L40-L120)<br>[chamber_api_service_test.dart](file:///c:/Test%20flutter/germination_chamber/test/chamber_api_service_test.dart) | Penambahan, penggantian nama, dan penonaktifan kabinet (soft delete) tersimpan di MySQL. Pergantian chamber mengisolasi state dengan sempurna. |
| **Deteksi Status Keterhubungan (Online/Offline)** | `chambers.last_seen_at`, `DeviceController` | **BERFUNGSI** | [chambers.service.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/chambers/chambers.service.ts#L65-L80) | Sinkronisasi memetakan `online` jika `lastSeenAt < 60 detik`, `offline` jika lebih lama, atau `inactive` jika dinonaktifkan. |
| **Mode AUTO Otomatisasi (Closed-Loop Engine)** | Background Evaluator / Decision Dispatcher | 🔴 **BELUM TERSEDIA** | [automation-engine-design.md](file:///c:/Test%20flutter/germination_chamber/backend/docs/automation-engine-design.md) | Mode AUTO saat ini baru berupa status konfigurasi string (`'auto'`). Belum ada kode runtime yang mengevaluasi sensor vs setpoint untuk mengendalikan aktuator. |
| **Sensor Kualitas Air RS485 (6 Parameter)** | Water Humidity, Temp, ORP, EC, pH, Turbidity | 🔴 **BELUM TERSEDIA** | [architecture-alignment.md](file:///c:/Test%20flutter/germination_chamber/backend/docs/architecture-alignment.md) | Belum ada kode pembacaan RS485 pada firmware, DTO backend, maupun tabel di database. |
| **Machine Learning / Decision Tree** | Pipeline Data Prep, Dataset, Model Training | 🔴 **BELUM TERSEDIA** | [architecture-alignment.md](file:///c:/Test%20flutter/germination_chamber/backend/docs/architecture-alignment.md) | Dikerjakan terpisah oleh tim ML. Belum ada model terhubung. |
| **Cloud Server / AWS Deployment** | ECS, RDS, Secrets Manager, Cloud MQTT | 🔴 **BELUM TERSEDIA** | Dokumen perancangan cloud fase berikutnya. | Sistem saat ini berjalan sepenuhnya di lingkungan lokal. |

---

## 4. Temuan Audit Berdasarkan Tingkat Prioritas

### 4.1 Temuan Tingkat Kritis (Critical Priority)
- **K1: Logika Otomatisasi AUTO Belum Berjalan di Runtime (Status Tanpa Aksi)**
  - *Fakta Kode:* Di tabel `chamber_actuator_commands`, kolom `operating_mode`, `mist_maker_mode`, dsb. bernilai `'auto'`. Namun pada backend NestJS tidak ditemukan service/worker yang mengevaluasi sensor secara periodik atau reaktif untuk memicu aksi aktuator otomatis.
  - *Dampak:* Pengguna mengira sistem sedang mengatur suhu dan kelembapan secara mandiri, padahal aktuator tetap dalam status diam jika tidak ditekan manual.
  - *Rekomendasi:* Implementasikan `AutomationModule` sesuai dokumen perancangan [automation-engine-design.md](file:///c:/Test%20flutter/germination_chamber/backend/docs/automation-engine-design.md).

### 4.2 Temuan Tingkat Tinggi (High Priority)
- **T1: Ketiadaan Parameter Sensor Air RS485 pada DTO dan Database**
  - *Fakta Kode:* Berdasarkan arsitektur target, terdapat 6 parameter sensor air RS485 (Water Humidity, Water Temp, ORP, EC, pH, Turbidity). Namun di backend [telemetry-payload.dto.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/dto/telemetry-payload.dto.ts) dan tabel `chamber_sensor_logs`, kolom-kolom ini belum ada.
  - *Dampak:* Telemetri yang masuk saat probe RS485 dipasang kelak akan ditolak oleh validator payload jika skema belum diperluas.
  - *Rekomendasi:* Siapkan migrasi penambahan tabel `chamber_water_quality_logs` setelah tim hardware mengonfirmasi register Modbus.
- **T2: Broker MQTT Publik Tanpa Enkripsi & Otentikasi**
  - *Fakta Kode:* Konfigurasi default di [backend/.env](file:///c:/Test%20flutter/germination_chamber/backend/.env) dan ESP32 mengarah ke `broker.hivemq.com:1883` tanpa otentikasi username/password dan menggunakan plain TCP tanpa TLS.
  - *Dampak:* Paket telemetri dan payload kontrol dapat diintip atau diinjeksi oleh pihak luar di jaringan internet publik.
  - *Rekomendasi:* Beralih ke broker lokal terisolasi (misal Eclipse Mosquitto via Docker) atau HiveMQ Cloud privat bertoken.

### 4.3 Temuan Tingkat Sedang (Medium Priority)
- **S1: Dualisme Koneksi MQTT antara Flutter dan Backend**
  - *Fakta Kode:* Flutter menginisialisasi [MqttService.instance.connect()](file:///c:/Test%20flutter/germination_chamber/lib/main.dart#L22) ke broker publik secara langsung, sementara backend juga terhubung ke broker yang sama.
  - *Dampak:* Klien frontend dan backend bersaing memproses telemetri. Jika client ID bentrok pada broker publik, koneksi salah satu klien akan terputus (*kicked out*).
  - *Rekomendasi:* Arahkan frontend untuk mengonsumsi telemetri utama via WebSocket backend atau REST API caching, atau pastikan Client ID Flutter selalu memiliki suffix acak unik UUID.
- **S2: Ketiadaan Tabel Riwayat Audit Keputusan Kontrol Otomatis**
  - *Fakta Kode:* Tabel `chamber_actuator_commands` menggunakan pola *single-row per chamber* (`PRIMARY KEY (slave_key)`). Riwayat mengapa suatu aktuator diubah oleh sistem tidak tercatat historisnya.
  - *Dampak:* Tidak ada jejak audit (*audit trail*) jika terjadi anomali mikroklimat atau aktuator menyala pada waktu yang tidak tepat.
  - *Rekomendasi:* Tambahkan tabel `chamber_automation_logs` saat `AutomationModule` dibangun.

### 4.4 Temuan Tingkat Rendah (Low Priority)
- **R1: Inkonsistensi Default Mock vs Backend pada Aplikasi Baru Terbuka**
  - *Fakta Kode:* Di [telemetry_service.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/sensor/services/telemetry_service.dart#L13-L16), repository default diinisialisasi dengan `MockTelemetryDataSource()`. Repository baru dialihkan ke `MqttTelemetryDataSource` saat data REST pertama diterima.
  - *Dampak:* Selama beberapa milidetik sebelum panggilan API selesai, UI berpotensi menampilkan angka mock bawaan (28.1°C) sesaat jika jaringan lambat.
  - *Rekomendasi:* Inisialisasi awal dengan state kosong / loading (`ChamberTelemetry.empty`) alih-alih data mock statis.

---

## 5. Bukti Audit Kode & Validasi Teknis

| Objek Audit | Lokasi Berkas / Baris Kode | Bukti Implementasi / Temuan Nyata |
| :--- | :--- | :--- |
| **Failsafe Hardware Firmware** | [esp32script/esp32script.ino:L132-L136](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L132-L136) | `if (!ENABLE_PHYSICAL_ACTUATORS) { Serial.println("Mode: SIMULASI MEMORI..."); return; }` $\rightarrow$ Bukti bahwa pin relay fisik tidak digerakkan sama sekali. |
| **Interval Telemetri Firmware** | [esp32script/esp32script.ino:L75-L77](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L75-L77) | `const unsigned long interval = 5000;` $\rightarrow$ Bukti bahwa telemetri dikirim per **5 detik**, bukan 1 detik. |
| **Validasi Setpoint Konsistensi** | [setpoints.service.ts:L165-L185](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.service.ts#L165-L185) | `if (candidate.tempLower > candidate.tempSetpoint \|\| candidate.tempSetpoint > candidate.tempUpper) { throw new BadRequestException(...); }` $\rightarrow$ Bukti validasi boundary aktif. |
| **Isolasi Mutex Kontrol per Chamber** | [actuators.service.ts:L130-L142](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts#L130-L142) | Seluruh query `chamber_actuator_commands` menggunakan klausa `WHERE slave_key = ?` $\rightarrow$ Bukti isolasi data antar-chamber terjamin. |
| **Pembersihan Route `/device-control`** | [device_control_screen.dart:L85-L120](file:///c:/Test%20flutter/germination_chamber/lib/features/device_control/screens/device_control_screen.dart#L85-L120) | Tidak ada lagi variabel lokal dummy `_mistMakerOn`. Layanan diikat langsung ke `DeviceControlController.instance.getStateForSlave(slaveKey)`. |
| **Downsampling Query Riwayat** | [monitoring.service.ts:L115-L155](file:///c:/Test%20flutter/germination_chamber/backend/src/monitoring/monitoring.service.ts#L115-L155) | Query SQL menggunakan `FLOOR(UNIX_TIMESTAMP(recorded_at) / ?) * ?` untuk agregasi titik waktu grafik secara efisien. |

---

## 6. Analisis Risiko Integrasi Sistem

### 6.1 Risiko Frontend $\leftrightarrow$ Backend
- **Risiko Rollback UI:** Jika backend mati atau terjadi `SocketException`, Flutter UI telah memiliki mekanisme rollback otomatis pada toggle aktuator (`setMistMaker`, `setBlower`, dsb.) dan menampilkan banner error merah. Mekanisme ini terbukti lulus pada pengujian unit integrasi.
- **Risiko Unsaved Changes Setpoint:** Jika pengguna mengubah nilai stepper dan berpindah chamber tanpa menekan *Apply Changes*, [SetpointProtection](file:///c:/Test%20flutter/germination_chamber/lib/features/setpoint/services/setpoint_protection.dart) menampilkan dialog konfirmasi navigasi untuk mencegah data hilang.

### 6.2 Risiko Backend $\leftrightarrow$ Database MySQL
- **Risiko Beban Time-Series (1 Hz vs 5s):** Meskipun tabel `chamber_sensor_logs` dirancang untuk frekuensi 1 Hz, firmware saat ini mengirim data per 5 detik (0.2 Hz). Indeks gabungan `(slave_key, recorded_at DESC)` terbukti sangat cepat saat melayani query downsampling riwayat grafik.
- **Integritas Relasi:** Seluruh tabel operasional menerapkan `FOREIGN KEY (slave_key) REFERENCES chambers(slave_key)` dengan aturan `ON UPDATE CASCADE ON DELETE RESTRICT`. Kabinet aktif tidak dapat terhapus jika masih memiliki riwayat log.

### 6.3 Risiko Backend $\leftrightarrow$ MQTT Broker $\leftrightarrow$ ESP32
- **Kondisi Offline Broker:** Jika broker HiveMQ tidak terhubung, [MqttService.publish](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts#L114-L155) mengembalikan `false` setelah timeout 5000 ms. Backend tetap menyimpan target perintah ke MySQL sebagai *desired state* dan mengembalikan respon HTTP sukses dengan flag `published: false` serta pesan peringatan yang ramah ke UI.
- **Diskrepansi Perintah vs Fisik:** Karena aktuator fisik belum aktif, feedback telemetri dari ESP32 mencerminkan nilai simulasi memori. Backend dan Flutter membedakan status ini dengan jelas sehingga tidak terjadi salah tafsir di pihak pengguna.

---

## 7. Evaluasi Khusus: Mode AUTO vs MANUAL

Audit menguji secara spesifik alur kendali otomatis:
1. **Apakah AUTO membaca telemetri secara berkala?**  
   👉 **TIDAK.** Tidak ada worker/subscriber di backend yang meneruskan telemetri ke evaluator otomatisasi.
2. **Apakah AUTO membaca setpoint?**  
   👉 **TIDAK.** Pembacaan setpoint saat ini hanya terjadi atas permintaan HTTP request dari Flutter UI.
3. **Apakah AUTO mengevaluasi kondisi sensor terhadap ambang batas?**  
   👉 **TIDAK.** Belum ada fungsi logika perbandingan suhu/kelembaban yang aktif di runtime backend.
4. **Apakah AUTO menghasilkan keputusan pengendalian?**  
   👉 **TIDAK.** Kolom `operating_mode = 'auto'` hanya berfungsi sebagai flag statis di database.
5. **Apakah AUTO mengirim perintah ke aktuator?**  
   👉 **TIDAK.** Perintah ke aktuator saat ini 100% dipicu oleh penekanan tombol manual oleh pengguna di UI Flutter.

> [!NOTE]
> **Kesimpulan AUTO:** Otomatisasi mikroklimat masih berada pada tahap **perancangan spesifikasi teknis**. Tidak ada logika otomatisasi yang berjalan diam-diam tanpa sepengetahuan pengguna.

---

## 8. Hasil Pengujian Aktual (Test Suite Verification)

Seluruh pengujian dijalankan langsung pada sistem tanpa memodifikasi data operasional:

### 8.1 Backend NestJS Unit Tests (Vitest)
Perintah yang dijalankan:
```bash
npm test
```
Hasil Aktual:
```text
Test Files  7 passed (7)
Tests       92 passed (92)
Duration    32.16s

Rincian file uji yang lulus:
✓ src/app.controller.spec.ts (1 test)
✓ src/health/health.controller.spec.ts (6 tests)
✓ src/actuators/actuators.service.spec.ts (23 tests)
✓ src/monitoring/monitoring.service.spec.ts (16 tests)
✓ src/mqtt/mqtt.service.spec.ts (17 tests)
✓ src/chambers/chambers.service.spec.ts (19 tests)
✓ src/setpoints/setpoints.service.spec.ts (10 tests)
```
Status: **100% LULUS (92/92 passed, 0 failed)**.

### 8.2 Flutter Static Analysis (`flutter analyze`)
Perintah yang dijalankan:
```bash
flutter analyze
```
Hasil Aktual:
```text
Analyzing germination_chamber...
No issues found! (ran in 98.3s)
```
Status: **100% BERSIH (0 issues found, 0 errors, 0 warnings)**.

### 8.3 Flutter Unit & Integration Tests
Perintah yang dijalankan:
```bash
flutter test test/actuator_api_service_test.dart test/control_setpoint_api_integration_test.dart test/chamber_api_service_test.dart test/monitoring_api_service_test.dart test/setpoint_api_service_test.dart
```
Hasil Aktual:
```text
All tests passed! (51 tests passed)
Durasi: 11.0s
```
Status: **100% LULUS (51/51 passed, 0 failed)**.

### 8.4 Flutter Widget Tests (Device Control & Setpoint)
Perintah yang dijalankan:
```bash
flutter test test/widget_test.dart --name "Verifikasi Device-Scoped Device Control"
flutter test test/widget_test.dart --name "Setpoint"
```
Hasil Aktual:
```text
Verifikasi Device-Scoped Device Control (TEST 1 - TEST 15) -> 15 passed
Verifikasi Halaman Setpoint & Layout Responsif -> 42 passed
Total Widget Tests Terverifikasi: 57 passed
```
Status: **100% LULUS (Layout responsif bebas RenderFlex overflow pada desktop 1920x1080 hingga mobile 375x812)**.

---

## 9. Daftar Pekerjaan yang Disarankan Berdasarkan Prioritas

Berikut adalah urutan roadmap pengembangan yang direkomendasikan:

```
[Prioritas 1: Kritis] ──► Implementasi Automation Engine (Rule-based closed-loop di NestJS)
           │
[Prioritas 2: Tinggi] ──► Integrasi Probe Sensor Air RS485 (Firmware & Skema Database)
           │
[Prioritas 3: Tinggi] ──► Migrasi Broker MQTT ke Broker Lokal / Privat Terenkripsi TLS
           │
[Prioritas 4: Sedang] ──► Tabel Audit Trail Riwayat Keputusan Otomatisasi
           │
[Prioritas 5: Rendah] ──► Integrasi Model Machine Learning Decision Tree (Setelah Siap)
```

1. **Prioritas 1 (Kritis):**
   - Mengimplementasikan `automation-evaluator.service.ts` berbasis aturan murni (*pure functions*) untuk mengevaluasi parameter mikroklimat terhadap setpoint dengan histeresis dan safety interlock (air habis $\rightarrow$ mist maker wajib mati).
   - Menghubungkan event telemetri `MqttService` ke `AutomationService` agar mode AUTO benar-benar mengendalikan aktuator.
2. **Prioritas 2 (Tinggi):**
   - Menambahkan parser Modbus RTU RS485 pada firmware ESP32 untuk 6 parameter kualitas air setelah modul hardware tersedia.
   - Menambahkan tabel `chamber_water_quality_logs` di database dan memperluas validator DTO di backend.
3. **Prioritas 3 (Tinggi):**
   - Menyiapkan instance broker MQTT lokal bertoken (misal Mosquitto via Docker) untuk pengembangan harian agar terisolasi dari broker publik `broker.hivemq.com`.
4. **Prioritas 4 (Sedang):**
   - Menerapkan tabel `chamber_automation_logs` untuk mencatat audit trail setiap kali sistem otomatis mengubah kecepatan kipas atau sakelar mist maker.
5. **Prioritas 5 (Rendah):**
   - Membangun adapter antarmuka Machine Learning Decision Tree setelah tim ML menyerahkan model dan kontrak fiturnya.

---

## 10. Daftar Hal yang Membutuhkan Konfirmasi Sebelum Implementasi

Sebelum tahap implementasi otomatisasi atau sensor air dimulai, poin-poin berikut wajib dikonfirmasi dengan pemangku kepentingan terkait:

1. **Tim Hardware / Kelistrikan:**
   - [ ] Datasheet modul RS485 Modbus RTU: baudrate, parity, dan mapping register untuk 6 sensor air (Water Humidity, Water Temp, ORP, EC, pH, Turbidity).
   - [ ] Kapan pengujian relay GPIO fisik diizinkan untuk diaktifkan (`ENABLE_PHYSICAL_ACTUATORS = true`).
2. **Tim Agronomi / Fisiologi Benih:**
   - [ ] Nilai batas toleransi histeresis suhu ($\pm 0.5^\circ\text{C}$) dan kelembapan ($\pm 2.0\%$).
   - [ ] Minimum Run Time (usulan 30s) dan Minimum Rest Time (usulan 60s) untuk mist maker.
   - [ ] Ambang batas kritis ketinggian air tangki untuk mematikan mist maker (usulan 20%).
   - [ ] Siklus blower: apakah blower hanya menyala sinkron dengan mist maker atau memerlukan siklus sirkulasi periodik mandiri.
3. **Tim Machine Learning:**
   - [ ] Format artefak model Decision Tree (apakah microservice Python FastAPI via HTTP atau file serialisasi ONNX).
   - [ ] Konfirmasi bahwa model ML bertindak sebagai *Advisory Recommender*, bukan pengendali langsung relay fisik.
