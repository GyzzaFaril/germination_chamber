# Analisis Kebutuhan Database & Rancangan ERD MySQL
## Proyek Germination Chamber

Dokumen ini berisi analisis kebutuhan data dari Flutter UI dan payload aktual hardware ESP32, data dictionary, Entity-Relationship Diagram (ERD), evaluasi performa, serta rekomendasi skema database minimum untuk aplikasi Germination Chamber.

---

## 1. Analisis Kebutuhan Data Berdasarkan Fitur Aplikasi & ESP32

### A. Fitur Dashboard / Beranda
- **Identitas Kabinet:** Menampilkan status kabinet aktif (`slave1`, `slave2`, dst.) beserta label ramah pengguna (`displayName`).
- **Status Operasional:** Menampilkan status keseluruhan (`NORMAL` / `OFFLINE` / `WARNING`) dan mode (`AUTO` / `MANUAL` / `DISCONNECTED`).
- **Kartu Sensor Realtime:**
  - Sensor Atas (Sensor 1): `suhu1` (°C), `kelembaban1` (% RH).
  - Sensor Bawah (Sensor 2): `suhu2` (°C), `kelembaban2` (% RH).
  - Rata-rata Ruang: `suhuAverage` (°C), `kelembabanAverage` (% RH) — *dihitung dari sensor 1 & 2*.
  - Intensitas Cahaya: `cahaya.clear` (Lux).
  - Level Air: `water_level` (% 0–100).
- **Status Feedback Aktuator:**
  - Status nyata peralatan: `mist_maker` (ON/OFF), `blower` (ON/OFF), `intakefan` (%), `exhaustfan` (%), `lampu1` s.d. `lampu5` (ON/OFF).

### B. Fitur Control & Setpoint
- **Parameter Setpoint Lingkungan:**
  - Suhu: Target (`tempSetpoint`), Batas Bawah (`tempLower`), Batas Atas (`tempUpper`) dalam °C.
  - Kelembapan: Target (`humiditySetpoint`), Batas Bawah (`humidityLower`), Batas Atas (`humidityUpper`) dalam % RH.
  - Cahaya: Target (`lightSetpoint`), Batas Bawah (`lightLower`), Batas Atas (`lightUpper`) dalam Lux.
  - Default Ventilasi: `intakeFanSpeed` (%), `exhaustFanSpeed` (%).
  - Default Timing: `blowerDelay` (detik), `mistOff` (detik).
- **Kontrol Aktuator (User Command):**
  - Mode Operasi: `All Auto` vs `All Manual`.
  - Kontrol individual per aktuator: Mode (`auto` / `manual`) dan status sakelar / kecepatan yang diminta oleh user.
  - *Penting:* Perintah kontrol user harus dipisahkan dari feedback fisik aktuator.

### C. Fitur Monitoring & Histori
- **Grafik Tren Historis (Filter Waktu: 1H, 6H, 24H, 7D):**
  - Tren Suhu & Kelembapan.
  - Tren Cahaya vs Target Setpoint.
  - Tren Ketinggian Air (Water Level).
- **Tabel Pembacaan Sensor Terbaru:**
  - Kolom: Waktu, Suhu Rata-rata, Kelembapan Rata-rata, Cahaya (Lux), Water Level (%).

### D. Fitur Notifikasi & Alarm
- Catatan kejadian saat parameter lingkungan melampaui batas toleransi (kritis/peringatan) atau air menipis: `id` (UUID), `slaveKey`, `level`, `title`, `description`, `isRead`, `triggeredAt`.

### E. Integrasi Machine Learning (Fase Mendatang)
- Di masa depan, modul ML akan menganalisis data spektral AS7341 (`F1_415nm` s.d. `F8_680nm`, `clear`, `nir`) atau citra kamera untuk klasifikasi pertumbuhan/kesehatan benih.
- Data ini **belum digunakan oleh UI saat ini**, sehingga dipisahkan ke tabel ekstensi fase lanjutan agar skema awal tetap ramping.

---

## 2. Analisis Payload Aktual ESP32 (`esp32script/esp32script.ino`)

Berdasarkan kode firmware aktual ESP32, data diterbitkan setiap 5 detik dengan format:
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

### Temuan Penamaan Field:
1. **Sensor Cahaya:** ESP32 mengirim object `"cahaya"` berisi spektral dan `"clear"`. UI Flutter hanya membutuhkan `"clear"` sebagai representasi Lux.
2. **Kipas Ventilasi:** ESP32 menggunakan `"intakefan"` dan `"exhaustfan"` (tanpa underscore). Di database disarankan memakai standar snake_case (`intake_fan`, `exhaust_fan`).
3. **Lampu:** ESP32 menyediakan 5 channel (`lampu1` s.d. `lampu5`).

---

## 3. Klasifikasi Kebutuhan Penyimpanan

| Kategori Data | Karakteristik | Frekuensi Update | Kebutuhan MySQL |
| :--- | :--- | :--- | :--- |
| **Konfigurasi Kabinet** | Nama & status slave (`slave1`, `slave2`) | Jarang (manual via UI) | **Tabel Tersendiri** (`chambers`) dengan Soft Delete. |
| **Setpoint Lingkungan** | Ambang batas min/target/max | Jarang (disimpan user) | **Tabel Tersendiri** (`chamber_setpoints`). |
| **Perintah Kontrol User** | Mode Auto/Manual & switch manual | Saat ditekan user | **Tabel Tersendiri** (`chamber_actuator_commands`). |
| **Kondisi Aktual Aktuator** | Feedback fisik status alat | Setiap interval sensor (5s) | **Tabel Single-Row Terkini** (`chamber_actuator_telemetry`). |
| **Riwayat Sensor** | Logging berkala untuk grafik 1H–7D | Disimpan periodik (misal tiap 1 menit) | **Tabel Time-Series Terindeks** (`chamber_sensor_logs`). |
| **Alarm / Event** | Notifikasi bahaya / kondisi kritis | Saat terpicu | **Tabel Log Event** (`chamber_alarm_logs`). |
| **Spektrofotometri (ML)** | Raw spektral AS7341 (`F1..F8`, `nir`) | Riset ML berkala | **Tabel Opsional Fase Lanjutan** (`chamber_spectral_logs`). |

---

## 4. Entity-Relationship Diagram (ERD)

```mermaid
erDiagram
    chambers ||--|| chamber_setpoints : "has setpoint config"
    chambers ||--|| chamber_actuator_commands : "has user commands"
    chambers ||--o| chamber_actuator_telemetry : "has latest feedback"
    chambers ||--o{ chamber_sensor_logs : "historical telemetry"
    chambers ||--o{ chamber_alarm_logs : "recorded alarms"

    chambers {
        varchar(32) slave_key PK "slave1, slave2, ..."
        varchar(100) display_name "Nama Tampilan UI"
        boolean is_active "Soft delete flag"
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
        int light_target "Target Cahaya Lux"
        int light_lower "Batas Bawah Cahaya Lux"
        int light_upper "Batas Atas Cahaya Lux"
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
        boolean lampu1_command "Perintah Lampu 1"
        boolean lampu2_command "Perintah Lampu 2"
        boolean lampu3_command "Perintah Lampu 3"
        boolean lampu4_command "Perintah Lampu 4"
        boolean lampu5_command "Perintah Lampu 5"
        datetime updated_at
    }

    chamber_actuator_telemetry {
        varchar(32) slave_key PK, FK
        boolean mist_maker_state "Status fisik ON/OFF"
        boolean blower_state "Status fisik ON/OFF"
        tinyint intake_fan_speed "Kecepatan riil 0-100%"
        tinyint exhaust_fan_speed "Kecepatan riil 0-100%"
        boolean lampu1_state "Status fisik Lampu 1"
        boolean lampu2_state "Status fisik Lampu 2"
        boolean lampu3_state "Status fisik Lampu 3"
        boolean lampu4_state "Status fisik Lampu 4"
        boolean lampu5_state "Status fisik Lampu 5"
        datetime last_updated
    }

    chamber_sensor_logs {
        bigint id PK
        varchar(32) slave_key FK "INDEX (slave_key, recorded_at)"
        decimal suhu1 "Sensor Atas °C"
        decimal suhu2 "Sensor Bawah °C"
        decimal suhu_avg "Rata-rata Suhu °C"
        decimal kelembaban1 "Sensor Atas %"
        decimal kelembaban2 "Sensor Bawah %"
        decimal kelembaban_avg "Rata-rata Kelembapan %"
        int cahaya_lux "Nilai Clear (Lux)"
        tinyint water_level "Level Air 0-100%"
        datetime recorded_at "Waktu Logging"
    }

    chamber_alarm_logs {
        varchar(64) id PK "UUID"
        varchar(32) slave_key FK "INDEX (slave_key, triggered_at)"
        enum level "critical, warning, info"
        varchar(150) title "Judul Alarm"
        text description "Deskripsi"
        boolean is_read "Status dibaca di UI"
        datetime triggered_at "Waktu Kejadian"
    }
```

---

## 5. Data Dictionary Lengkap

### 1. Tabel `chambers` (Konfigurasi Induk Kabinet)
| Kolom | Tipe Data MySQL | Null | Default | Satuan | Deskripsi & Fungsi |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `slave_key` | `VARCHAR(32)` | NO | - | - | **PRIMARY KEY**. Kunci identitas slave (`slave1`, `slave2`, dst.). |
| `display_name` | `VARCHAR(100)` | NO | - | - | Label nama tampilan kabinet yang dapat diubah di UI. |
| `is_active` | `TINYINT(1)` | NO | `1` | boolean | `1` = aktif, `0` = dinonaktifkan (Soft Delete untuk menjaga histori sensor). |
| `created_at` | `DATETIME(3)` | NO | `CURRENT_TIMESTAMP(3)` | waktu | Waktu penambahan kabinet. |
| `updated_at` | `DATETIME(3)` | NO | `CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)` | waktu | Waktu terakhir metadata kabinet diubah. |

### 2. Tabel `chamber_setpoints` (Ambang Batas & Target Lingkungan)
| Kolom | Tipe Data MySQL | Null | Default | Satuan | Deskripsi & Fungsi |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `id` | `BIGINT UNSIGNED` | NO | `AUTO_INCREMENT` | - | **PRIMARY KEY**. |
| `slave_key` | `VARCHAR(32)` | NO | - | - | **FOREIGN KEY** -> `chambers(slave_key)` **UNIQUE**. |
| `temp_target` | `DECIMAL(4,1)` | NO | `28.0` | °C | Suhu target yang diinginkan user. |
| `temp_lower` | `DECIMAL(4,1)` | NO | `26.0` | °C | Batas suhu minimum sebelum peringatan/aktuator aktif. |
| `temp_upper` | `DECIMAL(4,1)` | NO | `30.0` | °C | Batas suhu maksimum sebelum alarm/pendingin aktif. |
| `humidity_target`| `SMALLINT UNSIGNED`| NO | `85` | % RH | Target kelembapan ruang. |
| `humidity_lower` | `SMALLINT UNSIGNED`| NO | `80` | % RH | Batas kelembapan minimum. |
| `humidity_upper` | `SMALLINT UNSIGNED`| NO | `90` | % RH | Batas kelembapan maksimum. |
| `light_target` | `INT UNSIGNED` | NO | `7000` | Lux | Target intensitas cahaya. |
| `light_lower` | `INT UNSIGNED` | NO | `6000` | Lux | Batas intensitas cahaya minimum. |
| `light_upper` | `INT UNSIGNED` | NO | `8000` | Lux | Batas intensitas cahaya maksimum. |
| `intake_fan_speed`| `TINYINT UNSIGNED`| NO | `60` | % | Kecepatan default fan intake (0–100%). |
| `exhaust_fan_speed`|`TINYINT UNSIGNED`| NO | `50` | % | Kecepatan default fan exhaust (0–100%). |
| `blower_delay` | `INT UNSIGNED` | NO | `60` | detik | Waktu tunda kerja blower. |
| `mist_off` | `INT UNSIGNED` | NO | `50` | detik | Durasi istirahat mist maker. |
| `updated_at` | `DATETIME(3)` | NO | `CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)` | waktu | Waktu pembaruan setpoint. |

### 3. Tabel `chamber_actuator_commands` (Perintah & Mode Kontrol User)
| Kolom | Tipe Data MySQL | Null | Default | Satuan | Deskripsi & Fungsi |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `slave_key` | `VARCHAR(32)` | NO | - | - | **PRIMARY KEY & FOREIGN KEY** -> `chambers(slave_key)`. |
| `operating_mode` | `ENUM('auto', 'manual')` | NO | `'auto'` | - | Mode global kabinet (All Auto vs All Manual). |
| `mist_maker_mode`| `ENUM('auto', 'manual')` | NO | `'auto'` | - | Mode operasional mist maker. |
| `mist_maker_command` | `TINYINT(1)` | NO | `0` | boolean | Perintah manual switch mist maker (`1`: ON, `0`: OFF). |
| `blower_mode` | `ENUM('auto', 'manual')` | NO | `'auto'` | - | Mode operasional blower. |
| `blower_command` | `TINYINT(1)` | NO | `0` | boolean | Perintah manual switch blower (`1`: ON, `0`: OFF). |
| `intake_fan_mode` | `ENUM('auto', 'manual')` | NO | `'auto'` | - | Mode operasional intake fan. |
| `intake_fan_speed`| `TINYINT UNSIGNED` | NO | `60` | % | Kecepatan yang diminta user (0–100%). |
| `exhaust_fan_mode`| `ENUM('auto', 'manual')` | NO | `'auto'` | - | Mode operasional exhaust fan. |
| `exhaust_fan_speed`|`TINYINT UNSIGNED` | NO | `50` | % | Kecepatan yang diminta user (0–100%). |
| `lampu1_command` | `TINYINT(1)` | NO | `0` | boolean | Perintah sakelar lampu channel 1. |
| `lampu2_command` | `TINYINT(1)` | NO | `0` | boolean | Perintah sakelar lampu channel 2. |
| `lampu3_command` | `TINYINT(1)` | NO | `0` | boolean | Perintah sakelar lampu channel 3. |
| `lampu4_command` | `TINYINT(1)` | NO | `0` | boolean | Perintah sakelar lampu channel 4. |
| `lampu5_command` | `TINYINT(1)` | NO | `0` | boolean | Perintah sakelar lampu channel 5. |
| `updated_at` | `DATETIME(3)` | NO | `CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)` | waktu | Waktu terakhir perintah kontrol diperbarui. |

### 4. Tabel `chamber_actuator_telemetry` (Status Fisik / Feedback Aktual Aktuator)
| Kolom | Tipe Data MySQL | Null | Default | Satuan | Deskripsi & Fungsi |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `slave_key` | `VARCHAR(32)` | NO | - | - | **PRIMARY KEY & FOREIGN KEY** -> `chambers(slave_key)`. |
| `mist_maker_state`| `TINYINT(1)` | NO | `0` | boolean | Kondisi relay nyata mist maker dari feedback slave. |
| `blower_state` | `TINYINT(1)` | NO | `0` | boolean | Kondisi relay nyata blower dari feedback slave. |
| `intake_fan_speed`| `TINYINT UNSIGNED` | NO | `0` | % | Kecepatan aktual intake fan yang sedang berputar. |
| `exhaust_fan_speed`|`TINYINT UNSIGNED` | NO | `0` | % | Kecepatan aktual exhaust fan yang sedang berputar. |
| `lampu1_state` s.d. `lampu5_state` | `TINYINT(1)` | NO | `0` | boolean | Kondisi nyata lampu channel 1 s.d. 5. |
| `last_updated` | `DATETIME(3)` | NO | `CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)` | waktu | Waktu payload terakhir diterima. |

### 5. Tabel `chamber_sensor_logs` (Riwayat Sensor Time-Series)
| Kolom | Tipe Data MySQL | Null | Default | Satuan | Deskripsi & Fungsi |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `id` | `BIGINT UNSIGNED` | NO | `AUTO_INCREMENT` | - | **PRIMARY KEY**. |
| `slave_key` | `VARCHAR(32)` | NO | - | - | **FOREIGN KEY** -> `chambers(slave_key)`. |
| `suhu1` | `DECIMAL(4,1)` | YES | NULL | °C | Pembacaan sensor suhu 1 (Atas). |
| `suhu2` | `DECIMAL(4,1)` | YES | NULL | °C | Pembacaan sensor suhu 2 (Bawah). |
| `suhu_avg` | `DECIMAL(4,1)` | YES | NULL | °C | Rata-rata suhu ruang (untuk mempercepat query grafik). |
| `kelembaban1` | `DECIMAL(4,1)` | YES | NULL | % RH | Pembacaan sensor kelembapan 1 (Atas). |
| `kelembaban2` | `DECIMAL(4,1)` | YES | NULL | % RH | Pembacaan sensor kelembapan 2 (Bawah). |
| `kelembaban_avg`| `DECIMAL(4,1)` | YES | NULL | % RH | Rata-rata kelembapan ruang. |
| `cahaya_lux` | `INT UNSIGNED` | YES | NULL | Lux | Intensitas cahaya dari channel `clear`. |
| `water_level` | `TINYINT UNSIGNED` | YES | NULL | % | Level air tandon (0–100%). |
| `recorded_at` | `DATETIME(3)` | NO | `CURRENT_TIMESTAMP(3)` | waktu | Waktu pencatatan log. |

- **Indeks Wajib:** `INDEX idx_sensor_slave_time (slave_key, recorded_at)`

### 6. Tabel `chamber_alarm_logs` (Riwayat Alarm & Insiden)
| Kolom | Tipe Data MySQL | Null | Default | Satuan | Deskripsi & Fungsi |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `id` | `VARCHAR(64)` | NO | - | - | **PRIMARY KEY** (UUID string dari model Flutter `AlarmEvent.id`). |
| `slave_key` | `VARCHAR(32)` | NO | - | - | **FOREIGN KEY** -> `chambers(slave_key)`. |
| `level` | `ENUM('critical', 'warning', 'info')` | NO | `'info'` | - | Tingkat keparahan insiden. |
| `title` | `VARCHAR(150)` | NO | - | - | Judul alarm (misal: "Suhu Melebihi Batas Atas"). |
| `description` | `TEXT` | YES | NULL | - | Keterangan rincian kejadian alarm. |
| `is_read` | `TINYINT(1)` | NO | `0` | boolean | Status sudah dilihat oleh pengguna di UI (`1`/`0`). |
| `triggered_at` | `DATETIME(3)` | NO | `CURRENT_TIMESTAMP(3)` | waktu | Waktu insiden terjadi. |

- **Indeks Wajib:** `INDEX idx_alarm_slave_unread (slave_key, is_read, triggered_at)`

---

## 6. Tabel Tambahan Fase Lanjutan (Integrasi Machine Learning)

Tabel berikut **dipisahkan** dan tidak dimasukkan ke dalam paket migrasi awal, karena fitur klasifikasi ML belum diimplementasikan:

### Tabel `chamber_spectral_logs` (Opsional / Fase ML)
*Menyimpan 10 channel spektrum AS7341 untuk model machine learning klasifikasi benih/tanaman.*
- `id` (BIGINT AUTO_INCREMENT PK)
- `slave_key` (VARCHAR(32) FK)
- `f1_415nm`, `f2_445nm`, `f3_480nm`, `f4_515nm`, `f5_555nm`, `f6_590nm`, `f7_630nm`, `f8_680nm` (INT UNSIGNED)
- `clear_channel`, `nir_channel` (INT UNSIGNED)
- `recorded_at` (DATETIME(3))

### Tabel `chamber_ml_predictions` (Opsional / Fase ML)
*Menyimpan hasil inferensi model Machine Learning.*
- `id` (BIGINT AUTO_INCREMENT PK)
- `slave_key` (VARCHAR(32) FK)
- `prediction_label` (VARCHAR(100)) - contoh: *"Tahap Perkecambahan Hari Ke-3"*, *"Jamur Terdeteksi"*
- `confidence_score` (DECIMAL(5,4)) - contoh: `0.9450`
- `model_version` (VARCHAR(50))
- `predicted_at` (DATETIME(3))

---

## 7. Rekomendasi Struktur Minimum untuk Versi Pertama (MVP)

Untuk tahap pertama (v1.0), struktur tabel minimum yang harus diimplementasikan adalah **5 tabel inti**:
1. `chambers`: Master data kabinet (`slave1`, `slave2`, dst.).
2. `chamber_setpoints`: Parameter target lingkungan.
3. `chamber_actuator_commands`: Mode operasional dan perintah user yang dipersistenkan.
4. `chamber_sensor_logs`: Time-series telemetri untuk grafik monitoring (dengan interval logging teratur, misalnya 1 menit sekali).
5. `chamber_alarm_logs`: Penyimpanan insiden alarm dan status keterbacaan.

*Status fisik aktuator (`chamber_actuator_telemetry`)* dapat digabungkan atau ditambahkan segera saat modul ingestion MQTT di backend mulai diaktifkan.

---

## 8. Asumsi & Pertanyaan yang Perlu Dikonfirmasi Sebelum Migrasi Database

1. **Interval Logging Historis:**
   - ESP32 mempublikasikan data setiap 5 detik. Menyimpan ke MySQL setiap 5 detik menghasilkan 17.280 baris/hari/slave. Disarankan backend melakukan pencatatan ke `chamber_sensor_logs` setiap **1 menit** (1.440 baris/hari/slave) atau saat terjadi deviasi/delta nilai signifikan. *Apakah interval 1 menit disetujui?*
2. **Kanal Lampu:**
   - ESP32 menyediakan 5 output (`lampu1` s.d. `lampu5`), sementara UI saat ini hanya memiliki sakelar tunggal. Skema di atas sudah menyediakan kolom terpisah `lampu1` s.d. `lampu5` agar fleksibel untuk pengembangan UI multi-lampu di masa mendatang.
3. **Mekanisme Soft Delete:**
   - Disepakati bahwa foreign key ke `chambers` menggunakan `ON DELETE RESTRICT` dan penghapusan kabinet di UI hanya mengubah `is_active = 0`, sehingga data grafik historis dan log alarm tidak akan terhapus secara tidak sengaja.
