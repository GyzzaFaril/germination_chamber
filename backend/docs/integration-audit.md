# Laporan Audit Menyeluruh & Rencana Integrasi Sensor Real-Time
## Proyek: Germination Chamber
**Tanggal Audit:** 17 Oktober 2026  
**Ruang Lingkup:** Frontend Flutter, Firmware ESP32, Backend NestJS, dan Database MySQL (`germination_chamber`).

---

## 1. Ringkasan Eksekutif & Temuan Utama

Aplikasi Germination Chamber dirancang untuk memantau dan mengontrol kondisi mikroklimat ruang perkecambahan benih berbasis multi-chamber/slave (`slave1`, `slave2`, `slave3`, dst.).

### Kondisi Saat Ini:
1. **Frontend (Flutter):**
   - UI telah selesai dan stabil (Dashboard, Monitoring, Control & Setpoint, Notifikasi, Pengaturan Chamber).
   - Memiliki arsitektur ganda data telemetri:
     - Jalur Realtime: Telah memiliki `MqttService` terhubung ke `broker.hivemq.com:1883`, berlangganan topic `GerminationChamber/#`, mengalir ke `TelemetryService` dan `DeviceController`.
     - Jalur Historis & Setpoint: Bagian grafik monitoring (`1H`, `6H`, `24H`, `7D`), tabel pembacaan riwayat, setpoint, dan log alarm **masih 100% menggunakan mock / in-memory static data** (`MonitoringService`, `InMemorySlaveConfigurationRepository`, `NotificationController`).
2. **Firmware Hardware (ESP32):**
   - File aktual [esp32script/esp32script.ino](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino) menerbitkan data sensor dummy + status aktuator setiap **5 detik** (bukan 1 detik, diatur oleh konstanta `interval = 5000;`) ke topik MQTT:
     - Publikasi: `GerminationChamber/slave1/data`
     - Berlangganan Kontrol: `GerminationChamber/slave1/control`
   - Paket JSON memuat sensor (`suhu1`, `suhu2`, `kelembaban1`, `kelembaban2`, `water_level`, dan objek `cahaya` yang berisi 10 saluran spektral AS7341) serta status aktuator (`mist_maker`, `blower`, `intakefan`, `exhaustfan`, `lampu1` s.d. `lampu5`).
3. **Backend (NestJS + MySQL):**
   - Berada di `backend/` menggunakan NestJS ESM, TypeScript, dan connection pool mentah `mysql2/promise` (tanpa ORM TypeORM/Prisma).
   - Koneksi ke database MySQL `germination_chamber` pada `127.0.0.1:3306` telah teruji via `GET /health/database` dan `GET /health/database/query` (`SELECT 1`).
   - Backend **belum memiliki**: modul MQTT subscriber, ingestion worker, tabel database operasional, dan endpoint REST API untuk melayani query data sensor ke Flutter.

---

## 2. Inventarisasi Data Flutter (Aktual, Mock, & Dependensi)

| Modul / Layanan | File Sumber Terkait | Status Saat Ini | Sumber Data Aktual | Kesenjangan untuk Integrasi Real-Time |
| :--- | :--- | :--- | :--- | :--- |
| **Header & Chamber Selector** | [device_controller.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/devices/services/device_controller.dart), [slave_configuration_repository.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/devices/services/slave_configuration_repository.dart) | State In-Memory (`InMemorySlaveConfigurationRepository`) | Initial static map (`slave1`, `slave2`, `slave3`) | Perlu disinkronkan dengan tabel `chambers` di MySQL melalui REST API agar penambahan/pengubahan nama chamber tetap ada setelah Mini PC reboot. |
| **Dashboard (Sensor Real-Time)** | [dashboard_service.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/dashboard/services/dashboard_service.dart), [telemetry_service.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/sensor/services/telemetry_service.dart) | Hybrid (Mock default, beralih ke MQTT saat ada pesan masuk) | MQTT `GerminationChamber/#` via [mqtt_service.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/mqtt/services/mqtt_service.dart) | Membaca instan dari memori `TelemetryService`. Perlu endpoint fallback `GET /api/chambers/:slaveKey/telemetry/latest` dari backend saat aplikasi baru dibuka sebelum paket MQTT pertama masuk. |
| **Monitoring (Grafik & Tabel)** | [monitoring_service.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/monitoring/services/monitoring_service.dart), [monitoring_data.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/monitoring/models/monitoring_data.dart) | **100% Mock Data Statis** | File kode statis `MonitoringData.latestReadings` & fungsi generator dummy | Membutuhkan endpoint REST API backend: `GET /api/chambers/:slaveKey/charts?period={1H,6H,24H,7D}` dan `GET /api/chambers/:slaveKey/readings?limit=20`. |
| **Control & Setpoint** | [setpoint_screen.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/setpoint/screens/setpoint_screen.dart), [setpoint_data.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/setpoint/models/setpoint_data.dart) | Local UI State (StatefulWidget draft & saved state) | Hardcoded default di `SetpointData.initial()` | Membutuhkan endpoint `GET /api/chambers/:slaveKey/setpoints` saat init dan `PUT /api/chambers/:slaveKey/setpoints` saat tombol Save ditekan. |
| **Device Control (Aktuator)** | [device_control_controller.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/device_control/services/device_control_controller.dart), [device_control_state.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/device_control/models/device_control_state.dart) | In-Memory ChangeNotifier Singleton | Hardcoded `defaultSlave1`, `defaultSlave2`, `defaultSlave3` | Perlu persistensi state perintah user ke MySQL dan kemampuan mengirim payload kontrol ke MQTT topic `GerminationChamber/:slaveKey/control`. |
| **Notifikasi & Alarm** | [notification_controller.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/notifications/services/notification_controller.dart), [alarm_event.dart](file:///c:/Test%20flutter/germination_chamber/lib/features/notifications/models/alarm_event.dart) | In-Memory ChangeNotifier Singleton | Hardcoded `AlarmEvent.slaveEvents` (7 events mock) | Membutuhkan tabel `chamber_alarm_logs` di MySQL serta endpoint `GET /api/chambers/:slaveKey/alarms` dan `PATCH /api/alarms/:id/read`. |

---

## 3. Analisis Firmware ESP32 & Topik MQTT

### A. Konfigurasi MQTT ESP32
- **Broker:** `broker.hivemq.com`, Port: `1883`
- **Publish Topic:** `GerminationChamber/slave1/data` (Catatan: di kode ESP32 tertulis `topic_data = "GerminationChamber/slave1/data"`)
- **Subscribe Topic:** `GerminationChamber/slave1/control`
- **Interval Aktual:** `const unsigned long interval = 5000;` (ESP32 mengirim data setiap **5 detik**, bukan 1 detik).

### B. Struktur Payload JSON ESP32
```json
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {
        "suhu1": 25.4,
        "suhu2": 24.8,
        "kelembaban1": 85.2,
        "kelembaban2": 82.1,
        "water_level": 75,
        "cahaya": {
          "F1_415nm": 1200,
          "F2_445nm": 2400,
          "F3_480nm": 3800,
          "F4_515nm": 5200,
          "F5_555nm": 8100,
          "F6_590nm": 6500,
          "F7_630nm": 4900,
          "F8_680nm": 3200,
          "clear": 18500,
          "nir": 1100
        }
      },
      "aktuator": {
        "mist_maker": false,
        "blower": false,
        "intakefan": 60,
        "exhaustfan": 50,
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

### C. Catatan Teknis Sensor & Aktuator
1. **Sensor Cahaya AS7341:** Nilai `cahaya.clear` adalah **raw ADC count sensor** dan **bukan Lux terkalibrasi**. UI Flutter menampilkan angka ini dengan label tampilan, tetapi database tidak boleh mengasumsikan satuan Lux tanpa rumus kurva kalibrasi. Kolom database harus dinamai `raw_clear` atau `cahaya_raw_clear`.
2. **Kanal Spektral AS7341 (Kebutuhan Machine Learning):** Terdapat 8 channel spektral sempit (`F1` s.d. `F8`) + `nir`. Data ini sangat berguna untuk model ML klasifikasi bibit/kesehatan perkecambahan, namun tidak ditampilkan di UI utama Flutter.
3. **Pemisahan Perintah vs Feedback Aktuator:**
   - Objek `"aktuator"` dalam payload di atas adalah **feedback aktual fisik** relay dan PWM dari ESP32.
   - Perintah dari user dikirim melalui topic terpisah (`GerminationChamber/slave1/control`) dalam format JSON ringkas `{"mist_maker": true, "intakefan": 70}`.

---

## 4. Evaluasi Performa Penyimpanan Frekuensi Tinggi (1 Detik / 5 Detik)

Skenario target penyimpanan per detik:
- **1 detik per paket per slave:**
  - $1 \text{ baris/detik} \times 86.400 \text{ detik/hari} = \mathbf{86.400 \text{ baris/hari/slave}}$.
  - Untuk 3 slave: $\mathbf{259.200 \text{ baris/hari}} \approx \mathbf{7,7 \text{ juta baris/bulan}}$.
  - Pada interval aktual ESP32 saat ini (5 detik): $\mathbf{17.280 \text{ baris/hari/slave}}$.

### Risiko Performa & Solusi Arsitektur:
1. **Beban I/O & Disk MySQL:**
   - Menulis 1 baris per detik ke InnoDB relatif ringan jika menggunakan query batch atau single autocommit terindeks dengan baik pada SSD.
   - Namun, query grafik untuk rentang `7D` (7 hari = 604.800 baris) tanpa agregasi akan menyebabkan:
     - Memory spike di backend NestJS saat serialisasi ratusan ribu object JSON.
     - Payload response HTTP berukuran 30–50 MB yang akan membebani Flutter dan membuat UI membeku (*jank/ANR*).
2. **Strategi Agregasi Grafik (Time-Bucket / Downsampling):**
   - **Rentang `1H` (1 Jam):** Ambil data mentah per 10-30 detik (120–360 titik data) atau sampling langsung.
   - **Rentang `6H` (6 Jam):** Agregasi rata-rata per 1-2 menit (180–360 titik data).
   - **Rentang `24H` (24 Jam):** Agregasi rata-rata per 5 menit (288 titik data).
   - **Rentang `7D` (7 Hari):** Agregasi rata-rata per 30 menit (336 titik data).
   - *Teknik Query MySQL 8.0:* Gunakan fungsi matematis waktu untuk bucketing:
     ```sql
     SELECT 
       FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / 300) * 300) AS time_bucket,
       AVG(suhu_avg) AS avg_temp,
       AVG(kelembaban_avg) AS avg_humidity,
       AVG(cahaya_raw_clear) AS avg_light,
       AVG(water_level) AS avg_water
     FROM chamber_sensor_logs
     WHERE slave_key = ? AND recorded_at >= NOW() - INTERVAL 24 HOUR
     GROUP BY time_bucket
     ORDER BY time_bucket ASC;
     ```

---

## 5. Usulan Desain Skema Database MySQL (`germination_chamber`)

### ERD Skema Relasional

```mermaid
erDiagram
    chambers ||--|| chamber_setpoints : "has setpoints"
    chambers ||--|| chamber_actuator_commands : "has user commands"
    chambers ||--o| chamber_actuator_feedback : "latest physical state"
    chambers ||--o{ chamber_sensor_logs : "records telemetry (per second)"
    chambers ||--o{ chamber_spectral_logs : "records ML spectra"
    chambers ||--o{ chamber_alarm_logs : "records alerts"

    chambers {
        varchar(32) slave_key PK "slave1, slave2, ..."
        varchar(100) display_name "Nama tampilan di UI"
        boolean is_active "1: aktif, 0: soft delete"
        datetime created_at
        datetime updated_at
    }

    chamber_setpoints {
        bigint id PK
        varchar(32) slave_key FK, UK
        decimal temp_target "°C"
        decimal temp_lower "°C"
        decimal temp_upper "°C"
        smallint humidity_target "%"
        smallint humidity_lower "%"
        smallint humidity_upper "%"
        int light_target "Target Lux / clear count"
        int light_lower
        int light_upper
        tinyint intake_fan_speed "%"
        tinyint exhaust_fan_speed "%"
        int blower_delay "detik"
        int mist_off "detik"
        datetime updated_at
    }

    chamber_actuator_commands {
        varchar(32) slave_key PK, FK
        enum operating_mode "auto, manual"
        enum mist_maker_mode "auto, manual"
        boolean mist_maker_command "Perintah ON/OFF"
        enum blower_mode "auto, manual"
        boolean blower_command "Perintah ON/OFF"
        enum intake_fan_mode "auto, manual"
        tinyint intake_fan_speed "Kecepatan diminta 0-100%"
        enum exhaust_fan_mode "auto, manual"
        tinyint exhaust_fan_speed "Kecepatan diminta 0-100%"
        boolean lampu1_command "Perintah sakelar"
        boolean lampu2_command
        boolean lampu3_command
        boolean lampu4_command
        boolean lampu5_command
        datetime updated_at
    }

    chamber_actuator_feedback {
        varchar(32) slave_key PK, FK
        boolean mist_maker_state "Status fisik nyata"
        boolean blower_state "Status fisik nyata"
        tinyint intake_fan_speed "Kecepatan aktual %"
        tinyint exhaust_fan_speed "Kecepatan aktual %"
        boolean lampu1_state
        boolean lampu2_state
        boolean lampu3_state
        boolean lampu4_state
        boolean lampu5_state
        datetime last_reported
    }

    chamber_sensor_logs {
        bigint id PK
        varchar(32) slave_key FK "INDEX (slave_key, recorded_at)"
        decimal suhu1 "Sensor 1 Atas °C"
        decimal suhu2 "Sensor 2 Bawah °C"
        decimal suhu_avg "Rata-rata Suhu °C"
        decimal kelembaban1 "Sensor 1 Atas % RH"
        decimal kelembaban2 "Sensor 2 Bawah % RH"
        decimal kelembaban_avg "Rata-rata Kelembapan % RH"
        int cahaya_raw_clear "ADC Clear Count (bukan Lux terkalibrasi)"
        tinyint water_level "Water level 0-100%"
        datetime recorded_at "Waktu perekaman paket"
    }

    chamber_spectral_logs {
        bigint id PK
        varchar(32) slave_key FK "INDEX (slave_key, recorded_at)"
        int f1_415nm
        int f2_445nm
        int f3_480nm
        int f4_515nm
        int f5_555nm
        int f6_590nm
        int f7_630nm
        int f8_680nm
        int clear_channel
        int nir_channel
        datetime recorded_at
    }

    chamber_alarm_logs {
        varchar(64) id PK "UUID"
        varchar(32) slave_key FK "INDEX (slave_key, triggered_at)"
        enum level "critical, warning, info"
        varchar(150) title
        text description
        boolean is_read
        datetime triggered_at
    }
```

### Rincian Tabel:

1. **`chambers`**: Master data identitas slave (`slave1`, `slave2`, dst.) dengan soft delete (`is_active`). Foreign key dari log sensor menggunakan `ON DELETE RESTRICT` agar riwayat pengukuran tidak hilang saat kabinet dinonaktifkan.
2. **`chamber_setpoints`**: Menyimpan nilai target dan batas toleransi suhu, kelembapan, cahaya, serta default fan & delay timing.
3. **`chamber_actuator_commands`**: Menyimpan perintah kontrol yang dipilih pengguna dari UI (Auto/Manual, tombol sakelar, target slider speed) agar tetap persisten setelah server reboot.
4. **`chamber_actuator_feedback`**: Menyimpan status fisik terbaru aktuator yang dilaporkan oleh ESP32 (single row per slave, di-update dengan `ON DUPLICATE KEY UPDATE`).
5. **`chamber_sensor_logs`**: Menyimpan setiap paket sensor yang masuk setiap 1 detik / 5 detik.
   - Indeks: `KEY idx_slave_time (slave_key, recorded_at DESC)`
6. **`chamber_spectral_logs` (Kebutuhan Machine Learning)**: Memisahkan 10 saluran AS7341 (`F1_415nm` s.d. `F8_680nm`, `clear`, `nir`) ke tabel terpisah agar tabel `chamber_sensor_logs` tetap ramping dan cepat saat di-query oleh UI Flutter.
7. **`chamber_alarm_logs`**: Catatan insiden alarm untuk panel lonceng notifikasi di UI.

---

## 6. Desain REST API Backend NestJS

Semua endpoint dirancang menggunakan prefix `/api`:

| Method | Endpoint | Deskripsi & Parameter | Penggunaan di Flutter UI |
| :--- | :--- | :--- | :--- |
| `GET` | `/api/chambers` | Mengambil seluruh daftar kabinet yang aktif (`is_active = 1`). | Menghuni opsi `DeviceSelector` di header semua layar. |
| `POST` | `/api/chambers` | Menambah kabinet baru (`slave_key`, `display_name`). | Menu Pengaturan Kabinet. |
| `PUT` | `/api/chambers/:slaveKey` | Mengubah nama tampilan (`display_name`) atau status aktif. | Modal edit nama chamber di Pengaturan. |
| `GET` | `/api/chambers/:slaveKey/telemetry/latest` | Mengambil pembacaan sensor terbaru dan status feedback aktuator terkini. | Initial load Dashboard dan indikator kartu sensor sebelum paket MQTT pertama masuk. |
| `GET` | `/api/chambers/:slaveKey/charts` | Query data tren grafik historis.<br>**Query Params:** `period` (`1H`, `6H`, `24H`, `7D`). Backend otomatis melakukan time-bucketing downsampling. | Digunakan oleh widget `TelemetryLineChart` di halaman Monitoring. |
| `GET` | `/api/chambers/:slaveKey/readings` | Mengambil baris pembacaan sensor terbaru dalam bentuk list.<br>**Query Params:** `limit` (default: 20). | Mengisi data pada widget `LatestReadingsTableCard` di halaman Monitoring. |
| `GET` | `/api/chambers/:slaveKey/setpoints` | Mengambil konfigurasi setpoint aktif untuk slave tertentu. | Menginisialisasi form di layar `SetpointScreen`. |
| `PUT` | `/api/chambers/:slaveKey/setpoints` | Memperbarui parameter setpoint lingkungan dan ventilasi. | Tombol "Simpan Setpoint" di `SetpointScreen`. |
| `GET` | `/api/chambers/:slaveKey/control` | Mengambil mode operasional dan perintah aktuator user. | Menginisialisasi switch dan slider di layar `DeviceControlScreen`. |
| `PUT` | `/api/chambers/:slaveKey/control` | Mengubah perintah kontrol aktuator (misal switch ON/OFF atau kecepatan fan). Backend menyimpan ke DB dan mempublikasikan ke MQTT topic `control`. | Respon seketika dari interaksi sakelar pengguna di UI. |
| `GET` | `/api/chambers/:slaveKey/alarms` | Mengambil daftar event alarm aktif dan historis. | Menampilkan list alarm di layar Notifikasi. |
| `PATCH` | `/api/alarms/:id/read` | Menandai alarm tertentu sebagai sudah dibaca. | Interaksi klik "Tandai Dibaca" di panel lonceng notifikasi. |

---

## 7. Rencana Implementasi Bertahap & Daftar File

### Tahap 1: Persiapan Database MySQL
1. Buat file migration / skrip DDL SQL untuk 7 tabel di atas.
2. Buat seeder data awal untuk `slave1`, `slave2`, `slave3` serta setpoint defaultnya agar sistem langsung siap pakai.

### Tahap 2: Backend Core Modules (NestJS)
1. **`src/chambers/`**: Modul CRUD master kabinet `chambers`.
2. **`src/telemetry/`**:
   - `telemetry.service.ts`: Logika query agregasi time-bucket untuk grafik (`1H`, `6H`, `24H`, `7D`) dan tabel pembacaan.
   - `telemetry.controller.ts`: Endpoint `/api/chambers/:slaveKey/charts`, `/api/chambers/:slaveKey/readings`, dan `/api/chambers/:slaveKey/telemetry/latest`.
3. **`src/setpoints/`**: Modul GET dan PUT konfigurasi setpoint lingkungan.
4. **`src/control/`**: Modul kontrol aktuator (menyimpan perintah user & forward ke MQTT).
5. **`src/mqtt/` (Ingestion Background Worker)**:
   - Membuat service subscriber MQTT NestJS yang terhubung ke `broker.hivemq.com:1883`, berlangganan `GerminationChamber/+/data`.
   - Meng-insert setiap paket masuk ke `chamber_sensor_logs` dan `chamber_spectral_logs`, serta memperbarui `chamber_actuator_feedback`.

### Tahap 3: Integrasi Frontend Flutter (Tanpa Mengubah Desain UI)
1. Buat `ApiClient` HTTP (menggunakan `http` yang sudah ada di Flutter) yang mengarah ke `http://127.0.0.1:3000/api`.
2. Implementasikan `HttpMonitoringRepository` untuk menggantikan mock generator pada `MonitoringService`.
3. Implementasikan `HttpSetpointRepository` pada layar Setpoint.
4. Hubungkan `SlaveConfigurationRepository` dengan endpoint `/api/chambers`.
5. Hubungkan `NotificationController` dengan endpoint `/api/alarms`.

---

## 8. Rencana Pengujian yang Diperlukan

1. **Pengujian Ingestion Database:**
   - Uji penulisan batch dan ketahanan single-insert per detik pada MySQL menggunakan simulator payload.
   - Verifikasi bahwa foreign key `slave_key` bekerja dengan presisi pada `slave1`, `slave2`, dst.
2. **Pengujian Performa Query Agregasi:**
   - Isi tabel `chamber_sensor_logs` dengan 100.000 data dummy.
   - Ukur latensi query endpoint `/api/chambers/slave1/charts?period=7D`. Target latensi: `< 150 ms`.
3. **Pengujian Kompatibilitas UI Flutter:**
   - Pastikan widget grafik fl_chart menerima array titik data tanpa lag atau frame-drop.
   - Pastikan perlindungan *Unsaved Changes* pada layar Setpoint tetap berjalan mulus dengan data dari API.
