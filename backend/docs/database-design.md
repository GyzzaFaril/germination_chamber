# Analisis Kebutuhan Database & Rancangan ERD MySQL
## Proyek Germination Chamber
*Versi Dokumen:* 1.1 (Final Migration Design)  
*Terakhir Diperbarui:* 17 Oktober 2026

Dokumen ini berisi analisis kebutuhan data dari Flutter UI dan payload aktual hardware ESP32, data dictionary final, Entity-Relationship Diagram (ERD), skema migrasi MySQL, evaluasi performa, serta contoh query SQL untuk data sensor terbaru dan grafik historis downsampled.

---

## 1. Analisis Kebutuhan Data Berdasarkan Fitur Aplikasi & ESP32

### A. Fitur Dashboard / Beranda
- **Identitas Kabinet:** Menampilkan status kabinet aktif (`slave1`, `slave2`, dst.) beserta label ramah pengguna (`displayName`).
- **Status Operasional:** Menampilkan status keseluruhan (`NORMAL` / `OFFLINE` / `WARNING`) dan mode (`AUTO` / `MANUAL` / `DISCONNECTED`).
- **Kartu Sensor Realtime:**
  - Sensor Atas (Sensor 1): `suhu1` (°C), `kelembaban1` (% RH).
  - Sensor Bawah (Sensor 2): `suhu2` (°C), `kelembaban2` (% RH).
  - Rata-rata Ruang: `suhuAverage` (°C), `kelembabanAverage` (% RH) — *dihitung dari sensor 1 & 2*.
  - Intensitas Cahaya: Nilai mentah sensor `cahaya_raw_clear` (ADC count dari channel clear sensor AS7341). **Belum diklaim sebagai Lux terkalibrasi**.
  - Level Air: `water_level` (% 0–100).
- **Status Feedback Aktuator:**
  - Status nyata peralatan: `mist_maker` (ON/OFF), `blower` (ON/OFF), `intakefan` (%), `exhaustfan` (%), `lampu1` s.d. `lampu5` (ON/OFF).

### B. Fitur Control & Setpoint
- **Parameter Setpoint Lingkungan:**
  - Suhu: Target (`tempSetpoint`), Batas Bawah (`tempLower`), Batas Atas (`tempUpper`) dalam °C.
  - Kelembapan: Target (`humiditySetpoint`), Batas Bawah (`humidityLower`), Batas Atas (`humidityUpper`) dalam % RH.
  - Cahaya: Target (`lightSetpoint`), Batas Bawah (`lightLower`), Batas Atas (`lightUpper`).
  - Default Ventilasi: `intakeFanSpeed` (%), `exhaustFanSpeed` (%).
  - Default Timing: `blowerDelay` (detik), `mistOff` (detik).
- **Kontrol Aktuator (User Command):**
  - Mode Operasi: `All Auto` vs `All Manual`.
  - Kontrol individual per aktuator: Mode (`auto` / `manual`) dan status sakelar / kecepatan yang diminta oleh user.
  - *Prinsip Utama:* Perintah kontrol user (`chamber_actuator_commands`) dipisahkan secara tegas dari feedback fisik aktuator (`chamber_actuator_feedback`).

### C. Fitur Monitoring & Histori
- **Grafik Tren Historis (Filter Waktu: 1H, 6H, 24H, 7D):**
  - Tren Suhu & Kelembapan.
  - Tren Cahaya vs Target Setpoint.
  - Tren Ketinggian Air (Water Level).
- **Tabel Pembacaan Sensor Terbaru:**
  - Kolom: Waktu, Suhu Rata-rata, Kelembapan Rata-rata, Cahaya Mentah, Water Level (%).

### D. Fitur Notifikasi & Alarm
- Catatan kejadian saat parameter lingkungan melampaui batas toleransi (kritis/peringatan) atau air menipis: `id` (UUID), `slaveKey`, `level`, `title`, `description`, `isRead`, `triggeredAt`.

### E. Integrasi Machine Learning (Ekstensi Terpisah)
- Modul ML akan menganalisis data spektral AS7341 (`F1_415nm` s.d. `F8_680nm`, `clear`, `nir`) untuk klasifikasi pertumbuhan/kesehatan benih.
- Data ini disimpan di tabel terpisah `chamber_spectral_logs` agar tabel sensor utama tetap cepat dan tidak membebani query UI.

---

## 2. Klasifikasi Kebutuhan Penyimpanan

| Kategori Data | Karakteristik | Frekuensi Update | Kebutuhan MySQL |
| :--- | :--- | :--- | :--- |
| **Konfigurasi Kabinet** | Nama & status slave (`slave1`, `slave2`) | Jarang (manual via UI) | **Tabel Tersendiri** (`chambers`) dengan Soft Delete (`is_active`). |
| **Setpoint Lingkungan** | Ambang batas min/target/max | Jarang (disimpan user) | **Tabel Tersendiri** (`chamber_setpoints`) dengan CHECK constraints. |
| **Perintah Kontrol User** | Mode Auto/Manual & switch manual | Saat ditekan user | **Tabel Tersendiri** (`chamber_actuator_commands`). |
| **Kondisi Aktual Aktuator** | Feedback fisik status alat | Setiap interval sensor (1–5s) | **Tabel Single-Row Terkini** (`chamber_actuator_feedback`). |
| **Riwayat Sensor** | Logging per detik (1 Hz) | Disimpan setiap paket masuk | **Tabel Time-Series Terindeks** (`chamber_sensor_logs`). |
| **Alarm / Event** | Notifikasi bahaya / kondisi kritis | Saat terpicu | **Tabel Log Event** (`chamber_alarm_logs`). |
| **Spektrofotometri (ML)** | Raw spektral AS7341 (`F1..F8`, `nir`) | Bersamaan dengan sensor | **Tabel Ekstensi ML** (`chamber_spectral_logs`). |

---

## 3. Entity-Relationship Diagram (ERD)

```mermaid
erDiagram
    chambers ||--|| chamber_setpoints : "has setpoint config"
    chambers ||--|| chamber_actuator_commands : "has user commands"
    chambers ||--o| chamber_actuator_feedback : "has latest physical feedback"
    chambers ||--o{ chamber_sensor_logs : "historical telemetry (1 Hz)"
    chambers ||--o{ chamber_spectral_logs : "spectral ML data"
    chambers ||--o{ chamber_alarm_logs : "recorded alarms"

    chambers {
        varchar(32) slave_key PK "slave1, slave2, ..."
        varchar(100) display_name "Nama Tampilan UI"
        boolean is_active "1: aktif, 0: soft delete"
        datetime created_at
        datetime updated_at
    }

    chamber_setpoints {
        bigint id PK
        varchar(32) slave_key FK, UK
        decimal temp_target "Target Suhu °C"
        decimal temp_lower "Batas Bawah Suhu °C"
        decimal temp_upper "Batas Atas Suhu °C"
        smallint humidity_target "Target Kelembapan %"
        smallint humidity_lower "Batas Bawah Kelembapan %"
        smallint humidity_upper "Batas Atas Kelembapan %"
        int light_target "Target Cahaya"
        int light_lower "Batas Bawah Cahaya"
        int light_upper "Batas Atas Cahaya"
        tinyint intake_fan_speed "Default Fan Intake %"
        tinyint exhaust_fan_speed "Default Fan Exhaust %"
        int blower_delay "Delay Blower (detik)"
        int mist_off "Durasi Mist Off (detik)"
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
        boolean lampu1_command "Perintah Sakelar Lampu 1"
        boolean lampu2_command "Perintah Sakelar Lampu 2"
        boolean lampu3_command "Perintah Sakelar Lampu 3"
        boolean lampu4_command "Perintah Sakelar Lampu 4"
        boolean lampu5_command "Perintah Sakelar Lampu 5"
        datetime updated_at
    }

    chamber_actuator_feedback {
        varchar(32) slave_key PK, FK
        boolean mist_maker_state "Status fisik ON/OFF"
        boolean blower_state "Status fisik ON/OFF"
        tinyint intake_fan_speed "Kecepatan aktual 0-100%"
        tinyint exhaust_fan_speed "Kecepatan aktual 0-100%"
        boolean lampu1_state "Status fisik Lampu 1"
        boolean lampu2_state "Status fisik Lampu 2"
        boolean lampu3_state "Status fisik Lampu 3"
        boolean lampu4_state "Status fisik Lampu 4"
        boolean lampu5_state "Status fisik Lampu 5"
        datetime last_reported
    }

    chamber_sensor_logs {
        bigint id PK
        varchar(32) slave_key FK "INDEX (slave_key, recorded_at DESC)"
        decimal suhu1 "Sensor Atas °C"
        decimal suhu2 "Sensor Bawah °C"
        decimal suhu_avg "Rata-rata Suhu °C"
        decimal kelembaban1 "Sensor Atas %"
        decimal kelembaban2 "Sensor Bawah %"
        decimal kelembaban_avg "Rata-rata Kelembapan %"
        int cahaya_raw_clear "ADC Clear Count (bukan Lux terkalibrasi)"
        tinyint water_level "Level Air 0-100%"
        datetime recorded_at "Waktu Logging"
    }

    chamber_spectral_logs {
        bigint id PK
        varchar(32) slave_key FK "INDEX (slave_key, recorded_at DESC)"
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
        varchar(32) slave_key FK "INDEX (slave_key, is_read, triggered_at DESC)"
        enum level "critical, warning, info"
        varchar(150) title "Judul Alarm"
        text description "Deskripsi"
        boolean is_read "Status dibaca di UI"
        datetime triggered_at "Waktu Kejadian"
    }
```

---

## 4. Mekanisme Migration & Rollback

### A. File Migration
File migrasi SQL diletakkan di direktori backend:
- Script Skema: [backend/src/database/migrations/001_initial_schema.sql](file:///c:/Test%20flutter/germination_chamber/backend/src/database/migrations/001_initial_schema.sql)
- Script Rollback: [backend/src/database/migrations/001_initial_schema.rollback.sql](file:///c:/Test%20flutter/germination_chamber/backend/src/database/migrations/001_initial_schema.rollback.sql)

### B. Urutan Eksekusi
1. Membuat tabel metadata `_migrations` untuk mencatat versioning.
2. Membuat tabel master `chambers`.
3. Membuat tabel konfigurasi berelasi: `chamber_setpoints`, `chamber_actuator_commands`, `chamber_actuator_feedback`.
4. Membuat tabel time-series: `chamber_sensor_logs` dan `chamber_spectral_logs`.
5. Membuat tabel event log: `chamber_alarm_logs`.
6. Mengisi seed data awal untuk `slave1`, `slave2`, dan `slave3`.
7. Mencatat nama file migration ke tabel `_migrations`.

### C. Langkah Rollback yang Aman
Jika perlu mengembalikan ke kondisi awal tanpa tabel:
1. Mematikan foreign key checks sementara (`SET FOREIGN_KEY_CHECKS = 0;`).
2. Menghapus tabel secara terbalik: `chamber_spectral_logs`, `chamber_alarm_logs`, `chamber_sensor_logs`, `chamber_actuator_feedback`, `chamber_actuator_commands`, `chamber_setpoints`, `chambers`.
3. Menghapus catatan riwayat di `_migrations`.
4. Mengaktifkan kembali foreign key checks (`SET FOREIGN_KEY_CHECKS = 1;`).

---

## 5. Contoh Query SQL untuk Backend NestJS

### A. Mengambil Data Sensor & Status Aktuator Terbaru (Latest Telemetry)
Query ini digunakan untuk inisialisasi awal layar Dashboard sebelum pesan MQTT pertama tiba:
```sql
SELECT 
  c.slave_key,
  c.display_name,
  s.suhu1,
  s.suhu2,
  s.suhu_avg,
  s.kelembaban1,
  s.kelembaban2,
  s.kelembaban_avg,
  s.cahaya_raw_clear,
  s.water_level,
  s.recorded_at,
  f.mist_maker_state,
  f.blower_state,
  f.intake_fan_speed,
  f.exhaust_fan_speed,
  f.lampu1_state,
  cmd.operating_mode
FROM chambers c
LEFT JOIN (
  -- Ambil baris telemetri paling akhir untuk slave tertentu
  SELECT * FROM chamber_sensor_logs
  WHERE slave_key = 'slave1'
  ORDER BY recorded_at DESC
  LIMIT 1
) s ON s.slave_key = c.slave_key
LEFT JOIN chamber_actuator_feedback f ON f.slave_key = c.slave_key
LEFT JOIN chamber_actuator_commands cmd ON cmd.slave_key = c.slave_key
WHERE c.slave_key = 'slave1' AND c.is_active = 1;
```

---

### B. Query Agregasi Downsampling Grafik Monitoring (1H, 6H, 24H, 7D)
Untuk mencegah pengiriman ratusan ribu titik data mentah (86.400 baris/hari) ke Flutter, backend melakukan time-bucketing dinamis berbasis interval detik (`BUCKET_SECONDS`):

#### 1. Rentang 1 Jam (`1H` - Bucket: 30 detik -> ~120 titik)
```sql
SELECT 
  FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / 30) * 30) AS bucket_time,
  DATE_FORMAT(FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / 30) * 30), '%H:%i:%s') AS time_label,
  ROUND(AVG(suhu_avg), 1) AS avg_temperature,
  ROUND(AVG(kelembaban_avg), 1) AS avg_humidity,
  ROUND(AVG(cahaya_raw_clear)) AS avg_light,
  ROUND(AVG(water_level)) AS avg_water_level
FROM chamber_sensor_logs
WHERE slave_key = 'slave1' 
  AND recorded_at >= NOW() - INTERVAL 1 HOUR
GROUP BY bucket_time
ORDER BY bucket_time ASC;
```

#### 2. Rentang 6 Jam (`6H` - Bucket: 2 menit / 120 detik -> ~180 titik)
```sql
SELECT 
  FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / 120) * 120) AS bucket_time,
  DATE_FORMAT(FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / 120) * 120), '%H:%i') AS time_label,
  ROUND(AVG(suhu_avg), 1) AS avg_temperature,
  ROUND(AVG(kelembaban_avg), 1) AS avg_humidity,
  ROUND(AVG(cahaya_raw_clear)) AS avg_light,
  ROUND(AVG(water_level)) AS avg_water_level
FROM chamber_sensor_logs
WHERE slave_key = 'slave1' 
  AND recorded_at >= NOW() - INTERVAL 6 HOUR
GROUP BY bucket_time
ORDER BY bucket_time ASC;
```

#### 3. Rentang 24 Jam (`24H` - Bucket: 5 menit / 300 detik -> ~288 titik)
```sql
SELECT 
  FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / 300) * 300) AS bucket_time,
  DATE_FORMAT(FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / 300) * 300), '%H:%i') AS time_label,
  ROUND(AVG(suhu_avg), 1) AS avg_temperature,
  ROUND(AVG(kelembaban_avg), 1) AS avg_humidity,
  ROUND(AVG(cahaya_raw_clear)) AS avg_light,
  ROUND(AVG(water_level)) AS avg_water_level
FROM chamber_sensor_logs
WHERE slave_key = 'slave1' 
  AND recorded_at >= NOW() - INTERVAL 24 HOUR
GROUP BY bucket_time
ORDER BY bucket_time ASC;
```

#### 4. Rentang 7 Hari (`7D` - Bucket: 30 menit / 1800 detik -> ~336 titik)
```sql
SELECT 
  FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / 1800) * 1800) AS bucket_time,
  DATE_FORMAT(FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / 1800) * 1800), '%d/%m %H:%i') AS time_label,
  ROUND(AVG(suhu_avg), 1) AS avg_temperature,
  ROUND(AVG(kelembaban_avg), 1) AS avg_humidity,
  ROUND(AVG(cahaya_raw_clear)) AS avg_light,
  ROUND(AVG(water_level)) AS avg_water_level
FROM chamber_sensor_logs
WHERE slave_key = 'slave1' 
  AND recorded_at >= NOW() - INTERVAL 7 DAY
GROUP BY bucket_time
ORDER BY bucket_time ASC;
```

---

### C. Mengambil 20 Baris Pembacaan Sensor Terbaru (Tabel Monitoring)
Query ini digunakan langsung oleh tabel riwayat pada halaman Monitoring:
```sql
SELECT 
  id,
  DATE_FORMAT(recorded_at, '%H:%i:%s') AS reading_time,
  suhu_avg AS temperature,
  kelembaban_avg AS humidity,
  cahaya_raw_clear AS light,
  water_level,
  recorded_at
FROM chamber_sensor_logs
WHERE slave_key = 'slave1'
ORDER BY recorded_at DESC
LIMIT 20;
```
