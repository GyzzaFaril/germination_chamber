# Dokumen Perancangan Teknis: Automation Engine (Backend NestJS)
## Proyek: Germination Chamber
**Status:** DRAFT (Menunggu Tinjauan & Persetujuan)  
**Versi:** 1.0  
**Tanggal:** 19 Oktober 2026  
**Penulis:** Tim Pengembangan Perangkat Lunak Germination Chamber  
**Ruang Lingkup:** Backend NestJS, Database MySQL, Integrasi MQTT, Evaluasi Sensor, Failsafe Rules, dan Kontrak Machine Learning (ML).

---

## 1. Ringkasan Eksekutif & Latar Belakang

Sistem mikroklimat ruang perkecambahan benih (*Germination Chamber*) dirancang untuk memantau dan mengendalikan parameter lingkungan (suhu, kelembapan, cahaya, dan ventilasi) secara otomatis dan presisi pada beberapa ruang uji independen (*multi-chamber*: `slave1`, `slave2`, dst.).

### 1.1 Kondisi Saat Ini (Konteks Proyek)
1. **Frontend (Flutter):**
   - Halaman utama kontrol mikroklimat adalah `ControlSetpointScreen` (`/control-setpoint`).
   - Terdapat pemilih mode operasi global (`All Auto` / `All Manual`) serta pemilih mode individual per aktuator (`auto` / `manual`).
   - Status mode tersebut saat ini baru berfungsi sebagai **status konfigurasi tersimpan** di database dan state UI. Belum ada komponen backend yang secara otonom mengubah status fisik aktuator berdasarkan nilai sensor.
   - Aktuator lampu (`lampu1` s.d. `lampu5`) secara tegas didefinisikan sebagai **Manual Only**.
2. **Backend (NestJS + MySQL):**
   - Layanan [SetpointsService](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.service.ts) menyediakan endpoint `GET/PATCH /api/chambers/:slaveKey/setpoints` untuk membaca dan menyimpan batas parameter lingkungan (`temp_target`, `temp_lower`, `temp_upper`, `humidity_target`, dsb.).
   - Layanan [ActuatorsService](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts) menyediakan endpoint `GET/POST /api/chambers/:slaveKey/actuators` untuk membaca desired command, menyimpan ke tabel `chamber_actuator_commands`, dan mempublikasikan payload ke topik MQTT `GerminationChamber/:slaveKey/control`.
   - Layanan [MqttService](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts) menerima data telemetri dari `GerminationChamber/+/data`, memvalidasi payload, dan menyimpannya ke `chamber_sensor_logs`, `chamber_spectral_logs`, serta memperbarui `chamber_actuator_feedback`.
3. **Firmware ESP32:**
   - Beroperasi dengan konfigurasi `ENABLE_PHYSICAL_ACTUATORS = false` (mode simulasi memori). Pin GPIO fisik belum diaktifkan demi keselamatan perangkat keras.
   - Sensor masih menggunakan data simulasi/dummy matematika yang diterbitkan setiap 5 detik.
4. **Machine Learning (ML):**
   - Modul klasifikasi kesehatan benih dan rekomendasi spektrum dikerjakan secara paralel oleh tim ML. Belum ada model inferensi yang terintegrasi di backend.

### 1.2 Tujuan Automation Engine
Automation Engine dirancang sebagai **layanan otonom di backend NestJS** yang secara cerdas, deterministik, dan aman:
- Menerima dan mengevaluasi pembacaan sensor terbaru terhadap target setpoint chamber aktif.
- Menghasilkan keputusan pengendalian aktuator (Mist Maker, Blower, Intake Fan, Exhaust Fan).
- Menghindari pengiriman perintah redundan (*anti-flapping*, *hysteresis*, dan *cooldown*).
- Menjamin keselamatan perangkat keras melalui *safety interlocks* dan *failsafe mode*.
- Menyediakan *audit trail* transparan untuk setiap keputusan otomatis yang diambil.
- Menyediakan antarmuka terisolasi (kontrak data) bagi modul ML tanpa mengorbankan stabilitas kendali berbasis aturan (*rule-based control*).

---

## 2. Arsitektur Sistem & Modul NestJS

### 2.1 Diagram Arsitektur Komponen

```mermaid
flowchart TB
    subgraph ESP32 ["Perangkat Keras ESP32 (Chamber)"]
        Sensors["Sensor Simulasi / Fisik\n(SHT31, AS7341, Water Level)"]
        FirmwareActuators["Aktuator Simulasi / Relay\n(Mist, Blower, Fans, Lampu)"]
    end

    subgraph Broker ["MQTT Broker (HiveMQ)"]
        TopicData["GerminationChamber/:slaveKey/data"]
        TopicControl["GerminationChamber/:slaveKey/control"]
    end

    subgraph Backend ["Backend NestJS"]
        subgraph Ingestion ["Ingestion & Communication"]
            MqttSub["MqttService (Subscriber)"]
            MqttPub["MqttService (Publisher)"]
        end

        subgraph CoreAutomation ["Automation Engine (Modul Baru)"]
            AutoListener["AutomationTelemetryListener\n(Event / Ingestion Hook)"]
            Watchdog["AutomationWatchdogService\n(Stale Sensor Detection)"]
            Evaluator["AutomationEvaluatorService\n(Pure Rule-Based Logic)"]
            CooldownMgr["AutomationCooldownManager\n(Anti-Flapping & Debounce)"]
            AutoService["AutomationService\n(Orchestrator & Decision Dispatcher)"]
            AutoAudit["AutomationAuditService\n(Decision Logging & Audit Trail)"]
        end

        subgraph ExistingServices ["Layanan Eksisting"]
            ActService["ActuatorsService\n(Command Dispatcher)"]
            SetService["SetpointsService\n(Setpoint Provider)"]
            DbService["DatabaseService\n(MySQL Connection Pool)"]
        end
    end

    subgraph Database ["MySQL Database"]
        TblChambers[("chambers")]
        TblSetpoints[("chamber_setpoints")]
        TblSensorLogs[("chamber_sensor_logs")]
        TblCommands[("chamber_actuator_commands")]
        TblFeedback[("chamber_actuator_feedback")]
        TblAutoLogs[("chamber_automation_logs (Proposal)")]
    end

    subgraph MLSubsystem ["Ekstensi Machine Learning (Tim ML)"]
        MLService["ML Advisory Service\n(HTTP / gRPC Service)"]
    end

    %% Data Ingestion Flow
    Sensors -->|Telemetry 5s| TopicData
    TopicData --> MqttSub
    MqttSub -->|1. Simpan Telemetri| DbService
    DbService --> TblSensorLogs
    MqttSub -->|2. Emit TelemetryIngestedEvent| AutoListener

    %% Automation Engine Flow
    AutoListener --> AutoService
    Watchdog -.->|Sensor Timeout Alert| AutoService
    AutoService -->|Ambil Setpoint| SetService
    SetService -.-> TblSetpoints
    AutoService -->|Ambil Target Aktif| DbService
    DbService -.-> TblCommands
    AutoService --> Evaluator
    Evaluator --> CooldownMgr
    CooldownMgr -->|Keputusan Berubah & Lolos Cooldown| AutoService
    AutoService -->|3. Eksekusi Perintah| ActService
    AutoService -->|4. Catat Log Keputusan| AutoAudit
    AutoAudit --> TblAutoLogs

    %% Command Dispatch Flow
    ActService -->|Simpan Command Baru| DbService
    ActService -->|Publish MQTT| MqttPub
    MqttPub --> TopicControl
    TopicControl --> FirmwareActuators

    %% ML Flow
    AutoService -.->|Opsional: Query Rekomendasi| MLService
```

### 2.2 Desain Modul NestJS (`AutomationModule`)

Modul otomatisasi akan ditempatkan pada direktori `backend/src/automation/` dengan struktur modular berikut:

```
backend/src/automation/
├── automation.module.ts              # Registrasi modul, providers, dan import dependensi
├── automation.service.ts             # Orchestrator alur evaluasi & interlock
├── automation-evaluator.service.ts   # Pure functions evaluasi kondisi mikroklimat
├── automation-cooldown.manager.ts    # State in-memory timer, debounce, & hysteresis
├── automation-watchdog.service.ts    # Cron / timer berkala pendeteksi sensor stale
├── automation-audit.service.ts       # Logging riwayat keputusan & audit trail
├── dto/
│   ├── automation-context.dto.ts     # DTO input gabungan (sensor, setpoint, commands)
│   ├── automation-decision.dto.ts    # DTO hasil evaluasi (target aktuator & alasan)
│   └── ml-recommendation.dto.ts      # DTO kontrak komunikasi dengan modul ML
└── interfaces/
    └── automation-rules.interface.ts # Interface aturan evaluasi & threshold boundaries
```

### 2.3 Pola Eksekusi: Event-Driven vs Polling Cron

| Karakteristik | Pendekatan Polling Cron (Interval) | Pendekatan Event-Driven (Direkomendasikan) |
| :--- | :--- | :--- |
| **Pemicu (Trigger)** | `setInterval` atau `@Cron('*/5 * * * * *')` setiap N detik membaca database. | Dipicu langsung sesaat setelah `MqttService.handleIncomingMessage` berhasil menyimpan telemetri (`EventEmitter2` internal NestJS). |
| **Latensi Respon** | 0 hingga interval detik (berisiko terlambat merespons lonjakan suhu). | Instan (< 10 ms setelah paket telemetri diterima). |
| **Beban Database** | Query `SELECT` terus-menerus meskipun tidak ada data sensor baru yang masuk. | Query hanya berjalan ketika ada telemetri baru dari chamber aktif. |
| **Sinkronisasi Data** | Berisiko mengevaluasi data lama yang sama berulang kali. | Menggunakan snapshot data telemetri yang baru saja divalidasi. |
| **Kelemahan & Mitigasi**| Jika ESP32 mati, cron tetap berjalan tetapi mengevaluasi data stale. | Menggunakan **Hybrid Event-Driven + Periodic Watchdog**: Event-driven untuk kondisi normal, dan Watchdog (30 detik) untuk mendeteksi hilangnya koneksi sensor. |

**Keputusan Desain:** Gunakan arsitektur **Hybrid Event-Driven didukung Watchdog Timer**.

---

## 3. Alur Evaluasi Sensor & Pengambilan Keputusan (Decision Flow)

### 3.1 Diagram Pohon Keputusan (Decision Tree)

```mermaid
flowchart TD
    Start([Paket Telemetri Masuk / Trigger]) --> CheckActive{Chamber Aktif?\nis_active == 1}
    CheckActive -- Tidak --> Ignore[Abaikan / Hentikan Evaluasi]
    CheckActive -- Ya --> CheckStale{Sensor Segar?\nage < 30 detik}
    
    CheckStale -- Kadaluarsa (Stale) --> FailsafeStale[FAILSAFE: Masuk Safe Mode\nMist OFF, Fans Default, Blower OFF\nCatat Alarm SENSOR_STALE]
    CheckStale -- Segar --> CheckWater{Level Air >= 20%?\nDry-Run Guard}
    
    CheckWater -- Kritis (<20%) --> InterlockWater[INTERLOCK AKTIF:\nMist Maker Dipaksa OFF\nKeluarkan Warning Alarm]
    CheckWater -- Cukup (>=20%) --> EvalAutoMode{Operating Mode == 'auto'?}

    EvalAutoMode -- All Manual --> SkipAuto[Skip: Seluruh Aktuator Mode Manual]
    EvalAutoMode -- Mode Auto Aktif --> EvalActuators[Evaluasi Aktuator Mandiri Berdasarkan Mode]

    subgraph PerActuatorEval ["Evaluasi Parameter per Aktuator"]
        EvalActuators --> EvalMist{mist_maker_mode == 'auto'?}
        EvalActuators --> EvalFans{intake/exhaust_mode == 'auto'?}
        EvalActuators --> EvalBlower{blower_mode == 'auto'?}
        EvalActuators --> EvalLamp[Lampu: DIABAIKAN\nSelalu Manual Only]

        EvalMist --> CheckRH{RH_avg < humidity_lower - Hysteresis?}
        CheckRH -- Ya --> MistON[Target Mist: ON]
        CheckRH -- Tidak --> CheckRHTarget{RH_avg >= humidity_target + Hysteresis?}
        CheckRHTarget -- Ya --> MistOFF[Target Mist: OFF]
        CheckRHTarget -- Tidak --> MistHold[Target Mist: Pertahankan Status]

        EvalFans --> CheckTempHigh{Suhu_avg > temp_upper + Hysteresis?}
        CheckTempHigh -- Ya --> FanBoost[Target Fans: Kecepatan Tinggi / Exhaust Max]
        CheckTempHigh -- Tidak --> CheckTempLow{Suhu_avg < temp_lower - Hysteresis?}
        CheckTempLow -- Ya --> FanMin[Target Fans: Kecepatan Minimal]
        CheckTempLow -- Tidak --> FanDefault[Target Fans: Setpoint Default Fan]

        EvalBlower --> CheckBlowerDelay{Mist baru saja OFF?\nTiming blower_delay / mist_off}
        CheckBlowerDelay -- Ya --> BlowerCirculate[Target Blower: ON Sirkulasi]
        CheckBlowerDelay -- Tidak --> BlowerNormal[Target Blower: Sesuai Siklus / Standby]
    end

    MistON --> MergeDecision[Gabungkan Keputusan Kandidat]
    MistOFF --> MergeDecision
    MistHold --> MergeDecision
    FanBoost --> MergeDecision
    FanMin --> MergeDecision
    FanDefault --> MergeDecision
    BlowerCirculate --> MergeDecision
    BlowerNormal --> MergeDecision

    MergeDecision --> CheckCooldown{Lolos Cooldown\n& Debounce?}
    CheckCooldown -- Masih Periode Cooldown --> SupressCommand[Tahan: Jangan Kirim Perintah\nCatat Status Cooldown]
    CheckCooldown -- Lolos Cooldown --> CheckDiff{Target Berbeda dari\nCommand Aktif Saat Ini?}

    CheckDiff -- Sama Persis --> NoOp[NO-OP: Target Tidak Berubah\nTidak Ada Publish MQTT]
    CheckDiff -- Berbeda --> Dispatch[Kirim Perintah via ActuatorsService\nSimpan Audit Log]
    Dispatch --> End([Selesai])
    NoOp --> End
    SupressCommand --> End
    FailsafeStale --> End
    InterlockWater --> MergeDecision
```

### 3.2 Aturan Evaluasi Berbasis Aturan (Rule-Based Matrix)

| Aktuator | Parameter Sensor Input | Kondisi Memicu ON / Naik | Kondisi Memicu OFF / Turun | Safety Interlock Wajib |
| :--- | :--- | :--- | :--- | :--- |
| **Mist Maker** | `kelembaban_avg`, `water_level` | `kelembaban_avg < (humidity_lower - H_rh)` | `kelembaban_avg >= (humidity_target + H_rh)` | **Water Level < 20%**: Mist Maker WAJIB OFF seketika (mencegah kerusakan keramik transduser akibat dry-run). |
| **Blower** | Status Mist Maker, `blower_delay`, `mist_off` | Aktif saat Mist Maker ON atau selama durasi `blower_delay` setelah Mist Maker mati untuk meratakan kabut. | Mati setelah `blower_delay` selesai dan sirkulasi homogen tercapai. | Matikan jika terjadi alarm overheating parah pada kabinet. |
| **Intake Fan** | `suhu_avg`, `kelembaban_avg` | Kecepatan dinaikkan jika `suhu_avg > (temp_upper + H_temp)` atau kelembapan melebihi batas atas. | Kembali ke `intake_fan_speed` default saat parameter dalam rentang normal. | Hindari lonjakan kecepatan drastis (gunakan kenaikan bertahap/ramping). |
| **Exhaust Fan** | `suhu_avg`, `kelembaban_avg` | Bekerja sinkron dengan intake fan untuk membuang panas berlebih keluar ruang. | Kembali ke `exhaust_fan_speed` default saat parameter stabil. | Bekerja sinergis dengan intake fan untuk menjaga tekanan ruang netral. |
| **Lampu (1–5)**| `cahaya_raw_clear` | **TIDAK ADA AKSI OTOMATIS** | **TIDAK ADA AKSI OTOMATIS** | **Manual Only**: Mengikuti arsitektur UI dan keamanan pengujian biologis tanaman. |

---

## 4. Mekanisme Anti-Flapping (Hysteresis, Debounce, Cooldown, & Idempotency)

Dalam kendali aktuator mikroklimat, fluktuasi pembacaan sensor pada batas ambang (misal pembacaan kelembapan melompat antara 79.9% dan 80.1%) dapat menyebabkan relay menyala dan mati secara berulang-ulang (*flapping* / *short-cycling*). Hal ini merusak sakelar mekanik relay, memperpendek umur piezoelektrik mist maker, dan membebani lalu lintas MQTT.

Untuk mengatasi ini, Automation Engine menerapkan **4 lapisan peredam getaran kendali**:

### 4.1 Lapisan 1: Hysteresis (Deadband)
Automation Engine tidak menggunakan ambang tunggal, melainkan pita toleransi (*deadband*):
- **Suhu:** Toleransi default $H_{temp} = \pm 0.5^\circ\text{C}$ (Perlu persetujuan).
  - Pemanasan/pendinginan diaktifkan jika $T < T_{lower} - H_{temp}$ atau $T > T_{upper} + H_{temp}$.
  - Dimatikan hanya jika nilai telah kembali melampaui target sejauh $H_{temp}$.
- **Kelembapan:** Toleransi default $H_{rh} = \pm 2.0\% \text{ RH}$ (Perlu persetujuan).

### 4.2 Lapisan 2: Debounce Waktu (Minimum On-Time / Minimum Off-Time)
Setiap aktuator tipe *toggle* (Mist Maker dan Blower) dilindungi oleh aturan durasi minimum:
- **Minimum Run Time (Min ON):** Sekali dinyalakan, aktuator tidak boleh dimatikan sebelum berjalan minimal **30 detik**, meskipun sensor mendadak naik sesaat.
- **Minimum Rest Time (Min OFF):** Sekali dimatikan, aktuator tidak boleh dinyalakan kembali sebelum beristirahat minimal **60 detik**.

### 4.3 Lapisan 3: Cooldown & Rate Limiting Perintah
- Modul `AutomationCooldownManager` mencatat timestamp terakhir pengiriman perintah untuk masing-masing aktuator per chamber.
- Interval pengiriman perintah ke topik MQTT untuk chamber yang sama dibatasi maksimal **1 kali per 10 detik** (kecuali kondisi darurat *Safety Interlock* seperti air habis yang dieksekusi instan).

### 4.4 Lapisan 4: Idempotensi Target Command (Target State Comparison)
Sebelum memanggil [ActuatorsService](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts), Automation Engine membandingkan kandidat keputusan terhadap target aktif di tabel `chamber_actuator_commands`:
$$\Delta = \text{CandidateTargets} \setminus \text{CurrentSavedCommands}$$
- Jika $\Delta = \emptyset$ (tidak ada perubahan target aktuator apa pun), evaluasi diselesaikan dengan status **`NO_OP`**.
- **Tidak ada query UPDATE database dan tidak ada publish MQTT yang dilakukan.**

---

## 5. Penanganan Kondisi Darurat & Failsafe (Fault Tolerance)

Automation Engine wajib memprioritaskan keselamatan perangkat keras dan integritas benih di atas segala optimasi otomatisasi.

### 5.1 Matriks Skenario Kegagalan & Perilaku Failsafe

| Skenario Anomali | Indikator Deteksi | Aksi Failsafe Otomatis | Notifikasi & Audit |
| :--- | :--- | :--- | :--- |
| **Sensor Offline / Stale** | Tidak ada telemetri baru selama $> 30$ detik (`CURRENT_TIMESTAMP - last_seen_at > 30s`). | 1. Set status chamber ke `OFFLINE`.<br>2. Matikan Mist Maker.<br>3. Set kipas ke kecepatan aman default (misal 30%).<br>4. Tahan status aktuator lain. | Terbitkan log alarm `LEVEL_WARNING` bertajuk `Sensor Telemetry Stale`. |
| **Data Sensor Rusak (Out-of-Bounds)** | Suhu terbaca $< 0^\circ\text{C}$ atau $> 60^\circ\text{C}$, RH $< 0\%$ atau $> 100\%$, atau nilai `NaN`/`null`. | Abaikan nilai pembacaan tersebut dari evaluasi. Gunakan pembacaan sensor cadangan jika tersedia (misal `suhu2` jika `suhu1` rusak). | Catat error `SENSOR_CORRUPTED` ke log audit. |
| **Level Air Kritis (Low Water)** | `water_level < 20%`. | **Hard Interlock:** Matikan Mist Maker seketika tanpa menunggu siklus evaluasi normal. Blokir perintah penyalaan mist maker otomatis. | Terbitkan log alarm `LEVEL_CRITICAL` bertajuk `Level Air Kritis - Mist Maker Dinonaktifkan`. |
| **Chamber Nonaktif** | Kolom `is_active == 0` pada tabel `chambers`. | Hentikan seluruh evaluasi otomatis untuk chamber tersebut. | Abaikan diam-diam (*silent drop*). |
| **Kegagalan Broker MQTT** | Hasil publikasi [MqttService.publish](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts) mengembalikan `false`. | Simpan target perintah di database sebagai *desired state*. Beri tanda peringatan bahwa sinkronisasi hardware tertunda. | Tandai di log audit: `MQTT_DELIVERY_FAILED`. |

---

## 6. Penanganan Konflik & Keamanan Konkurensi

### 6.1 Transisi Mode: AUTO ke MANUAL (Manual Override)
- **Prinsip Utama:** Perintah manusia (*Human-in-the-Loop*) memiliki prioritas tertinggi mutlak di atas logika otomatis.
- **Alur Override:**
  1. Saat pengguna mengubah sakelar aktuator atau memilih `Manual` melalui Flutter UI, request dikirim ke `POST /api/chambers/:slaveKey/actuators`.
  2. [ActuatorsService](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts) mengupdate kolom mode aktuator terkait menjadi `'manual'` dan menyimpan nilai sakelar baru.
  3. Pada siklus evaluasi telemetri berikutnya, Automation Engine memeriksa kolom mode per aktuator (`mist_maker_mode`, `blower_mode`, dsb.).
  4. Setiap aktuator yang berstatus `'manual'` **dilewati sepenuhnya (bypassed)** oleh engine, sehingga Automation Engine tidak akan pernah menimpa (*overwrite*) pengaturan manual pengguna.

### 6.2 Konkurensi Antar-Proses (Race Condition Prevention)
Untuk mencegah benturan saat pengguna menekan tombol kontrol tepat bersamaan dengan tibanya paket telemetri MQTT:
- Backend NestJS menerapkan **In-Memory Mutex Lock per `slaveKey`**:
  ```typescript
  // Konsep penguncian berbasis slaveKey
  await this.chamberLockManager.runWithLock(slaveKey, async () => {
    // Jalankan evaluasi atau eksekusi perintah aktuator secara terisolasi
  });
  ```
- Dengan mekanisme ini, evaluasi otomatis dan eksekusi REST API dari pengguna diproses secara berurutan (*serialized*), bukan paralel pada chamber yang sama.

### 6.3 Status Asinkron: Desired Command vs Physical Feedback
- Automation Engine mengelola **Desired Command** (apa yang diinginkan sistem).
- Kondisi fisik aktual dicatat pada tabel `chamber_actuator_feedback`.
- Jika Automation Engine telah memerintahkan `mistMaker = true`, tetapi setelah 15 detik feedback `mist_maker_state` masih `0`, engine **TIDAK mengulang kirim perintah membabi buta**. Engine mencatat status `DISCREPANCY_DETECTED` untuk diinvestigasi oleh teknisi hardware.

---

## 7. Pemisahan Logika Berbasis Aturan dan Integrasi Machine Learning

Sesuai arahan proyek, model Machine Learning sedang dikembangkan oleh tim lain. Untuk menjamin stabilitas sistem, arsitektur memisahkan secara tegas antara **Rule-Based Automation Engine** dan **ML Advisory Layer**.

### 7.1 Filosofi Arsitektur: ML sebagai Penasihat (*Advisory*), Bukan Pengendali Langsung
1. **Rule-Based Engine adalah Otoritas Tunggal:**
   - Keputusan akhir penyalaan relay dan kecepatan kipas tetap berada di bawah kendali Rule-Based Engine yang deterministik.
   - Model ML tidak diizinkan mengirim instruksi biner langsung ke hardware tanpa melalui filter keselamatan (*Safety Guard*).
2. **Peran Machine Learning:**
   - Menganalisis kurva pertumbuhan benih berdasarkan 10 saluran spektrum AS7341 (`f1_415nm` s.d. `f8_680nm`, `clear`, `nir`).
   - Memberikan rekomendasi penyesuaian nilai setpoint dinamis (*Dynamic Setpoint Tuning*), misalnya menaikkan suhu target sebesar $0.5^\circ\text{C}$ pada fase perkecambahan tertentu.
3. **Penyaring Batas Keras (Hard Bounds Guard):**
   - Setiap nilai rekomendasi dari ML akan divalidasi terhadap batas mutlak setpoint (`temp_lower` dan `temp_upper`) yang dikonfigurasi operator manusia. Jika rekomendasi ML berada di luar batas, sistem membatasi nilainya (*clamping*).

### 7.2 Spesifikasi Kontrak Antarmuka ML (DRAFT ML Interface Contract)

Komunikasi antara Backend NestJS dan Modul ML dirancang menggunakan REST API internal / gRPC dengan kontrak payload berikut:

#### A. Request dari Backend ke Modul ML (`POST /api/ml/predict-microclimate`)
```json
{
  "contractVersion": "1.0",
  "slaveKey": "slave1",
  "timestamp": "2026-10-19T10:00:00.000Z",
  "plantAgeDays": 3,
  "recentSensorReadings": [
    {
      "recordedAt": "2026-10-19T09:59:55.000Z",
      "suhuAvg": 24.8,
      "kelembabanAvg": 82.5,
      "cahayaRawClear": 680,
      "waterLevel": 85
    }
  ],
  "spectralReading": {
    "f1_415nm": 120,
    "f2_445nm": 180,
    "f3_480nm": 240,
    "f4_515nm": 310,
    "f5_555nm": 420,
    "f6_590nm": 380,
    "f7_630nm": 290,
    "f8_680nm": 210,
    "clearChannel": 1500,
    "nirChannel": 450
  },
  "activeSetpoints": {
    "tempTarget": 25.0,
    "tempLower": 20.0,
    "tempUpper": 30.0,
    "humidityTarget": 80,
    "humidityLower": 70,
    "humidityUpper": 90
  }
}
```

#### B. Response dari Modul ML ke Backend
```json
{
  "contractVersion": "1.0",
  "modelVersion": "seedling-growth-v0.2.1-beta",
  "predictionTimestamp": "2026-10-19T10:00:01.200Z",
  "confidenceScore": 0.88,
  "growthStage": "RADICLE_EMERGENCE",
  "recommendedAdjustments": {
    "tempTarget": 25.5,
    "humidityTarget": 85,
    "lightIntensityAdjustmentPercent": 0
  },
  "actionSuggested": "APPLY_RECOMMENDATION",
  "notes": "Kelembapan optimal dinaikkan untuk mendukung pemanjangan radikula."
}
```

---

## 8. Analisis Skema Database & Kebutuhan Audit Log

### 8.1 Evaluasi Skema Database Eksisting
Skema database saat ini (didefinisikan di [backend/docs/database-design.md](file:///c:/Test%20flutter/germination_chamber/backend/docs/database-design.md)) telah mencakup:
- `chambers`: Informasi slave dan status aktif.
- `chamber_setpoints`: Parameter target lingkungan.
- `chamber_actuator_commands`: Target perintah terkini.
- `chamber_actuator_feedback`: Feedback fisik terkini.
- `chamber_sensor_logs`: Riwayat telemetri time-series.
- `chamber_alarm_logs`: Pencatatan alarm dan kejadian kritis.

### 8.2 Kebutuhan Tabel Baru: Audit Trail Keputusan Otomatisasi
Tabel `chamber_actuator_commands` saat ini hanya menyimpan *single-row* status terakhir per chamber, sehingga riwayat alasan perubahan kendali otomatis tidak terekam.  
Mencampurkan seluruh keputusan otomatis ke `chamber_alarm_logs` juga kurang tepat karena tabel alarm ditujukan untuk peringatan kegagalan/bahaya bagi pengguna, bukan log keputusan rutin.

Oleh karena itu, direkomendasikan pembuatan **1 tabel audit terisolasi**: `chamber_automation_logs`.

> [!IMPORTANT]
> **Pemberitahuan Kepatuhan Aturan:** Sesuai instruksi tugas, **skema database tidak diubah pada tahap ini**. DDL di bawah disajikan murni sebagai **usulan desain** yang akan dieksekusi setelah persetujuan.

```sql
-- PROPOSAL DDL (Belum dieksekusi)
CREATE TABLE IF NOT EXISTS chamber_automation_logs (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    slave_key VARCHAR(32) NOT NULL,
    trigger_type ENUM('telemetry_event', 'watchdog_stale', 'failsafe_trigger', 'ml_advisory') NOT NULL,
    input_suhu_avg DECIMAL(5,2) NULL,
    input_kelembaban_avg DECIMAL(5,2) NULL,
    input_water_level TINYINT NULL,
    evaluated_rule VARCHAR(100) NOT NULL,
    decision_reason VARCHAR(255) NOT NULL,
    action_taken JSON NOT NULL,
    is_dispatched BOOLEAN DEFAULT FALSE,
    mqtt_published BOOLEAN DEFAULT FALSE,
    created_at DATETIME(3) DEFAULT CURRENT_TIMESTAMP(3),
    INDEX idx_auto_logs_slave_time (slave_key, created_at DESC)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
```

---

## 9. Rencana Implementasi Bertahap & Strategi Pengujian

Implementasi Automation Engine dibagi menjadi 4 fase terukur untuk memastikan stabilitas dan keamanan total:

### 9.1 Tahapan Implementasi

```mermaid
gantt
    title Roadmap Implementasi Automation Engine
    dateFormat  YYYY-MM-DD
    section Fase 1: Perancangan & Mock
    Persetujuan Desain & Parameter          :done,    p1, 2026-10-19, 1d
    Implementasi Evaluator Pure Logic       :active,  p2, after p1, 2d
    Pengujian Unit Evaluator                :         p3, after p2, 2d
    section Fase 2: Service & Dispatcher
    Implementasi Cooldown & Watchdog        :         p4, after p3, 2d
    Integrasi Event dengan MqttService      :         p5, after p4, 2d
    Migrasi Tabel Audit Log (MySQL)         :         p6, after p5, 1d
    section Fase 3: Uji Simulasi Sensor
    Harness Simulasi Sensor Beragam Skenario :        p7, after p6, 3d
    Verifikasi Anti-Flapping & Cooldown     :         p8, after p7, 2d
    Uji Transisi Manual Override            :         p9, after p8, 2d
    section Fase 4: Integrasi ML (Masa Depan)
    Validasi Kontrak ML dengan Tim ML       :         p10, after p9, 3d
    Implementasi ML Advisory Adapter        :         p11, after p10, 3d
```

### 9.2 Strategi Pengujian dengan Sensor Simulasi

Pengujian Automation Engine dilakukan sepenuhnya menggunakan lingkungan simulasi tanpa menyentuh perangkat keras fisik:

1. **Unit Testing Pure Logic (`automation-evaluator.spec.ts`):**
   - Uji batas ambang: Memasukkan angka sensor tepat di bawah, di dalam pita histeresis, dan di atas batas.
   - Uji kombinasi parameter: Suhu tinggi + Kelembapan rendah, Suhu rendah + Kelembapan tinggi.
   - Uji dry-run guard: Memastikan Mist Maker selalu bernilai `false` jika `waterLevel < 20%`.
2. **Integration Testing (`automation.service.spec.ts`):**
   - Simulasi data sensor normal berulang: Memastikan `ActuatorsService.updateActuator` hanya dipanggil **1 kali** saat target berubah dan menghasilkan `NO_OP` pada paket berikutnya.
   - Simulasi hilangnya data telemetri (>30 detik): Memastikan Watchdog memicu mode failsafe dan menerbitkan status safe-state.
3. **End-to-End Test dengan MQTT Live Test Harness:**
   - Menggunakan skrip pengujian [backend/test/mqtt-live-harness.mjs](file:///c:/Test%20flutter/germination_chamber/backend/test/mqtt-live-harness.mjs) untuk menerbitkan data telemetri skenario ekstrem ke broker HiveMQ dan memeriksa payload kontrol yang diterbitkan backend.

---

## 10. Daftar Keputusan & Parameter yang Memerlukan Persetujuan

Sebelum logika kendali diimplementasikan dalam kode, parameter dan aturan berikut **wajib ditinjau dan disetujui** oleh pemilik sistem / ahli agronomi:

| No | Parameter / Kebijakan Kendali | Nilai Usulan Default | Status Persetujuan | Catatan / Dampak |
| :---: | :--- | :--- | :---: | :--- |
| **1** | **Lebar Hysteresis Suhu ($H_{temp}$)** | $\pm 0.5^\circ\text{C}$ | ⏳ *Menunggu Konfirmasi* | Menentukan toleransi mati-nyala sistem pendingin/pemanas. |
| **2** | **Lebar Hysteresis Kelembapan ($H_{rh}$)** | $\pm 2.0\% \text{ RH}$ | ⏳ *Menunggu Konfirmasi* | Mencegah sakelar mist maker bergetar cepat saat mendekati target. |
| **3** | **Ambang Batas Air Minimum (Dry-Run Guard)** | $20\%$ | ⏳ *Menunggu Konfirmasi* | Melindungi piringan piezoelektrik humidifier dari pemanasan tanpa air. |
| **4** | **Minimum Run Time Mist Maker** | $30\text{ detik}$ | ⏳ *Menunggu Konfirmasi* | Durasi minimal mist maker beroperasi sekali dinyalakan. |
| **5** | **Minimum Rest Time Mist Maker** | $60\text{ detik}$ | ⏳ *Menunggu Konfirmasi* | Waktu jeda pendinginan transduser sebelum boleh dinyalakan lagi. |
| **6** | **Strategi Sinkronisasi Blower** | Nyala bersama Mist Maker + `blower_delay` setelah Mist OFF | ⏳ *Menunggu Konfirmasi* | Perlu konfirmasi apakah blower juga bertugas sebagai sirkulator periodik terlepas dari mist maker. |
| **7** | **Batas Waktu Sensor Stale** | $30\text{ detik}$ (6 kali interval sensor 5s) | ⏳ *Menunggu Konfirmasi* | Waktu toleransi sebelum sistem dinyatakan kehilangan data sensor. |
| **8** | **Status Lampu Tetap Manual Only** | Tetap Manual Only (Sesuai UI & Dokumen Desain) | ⏳ *Menunggu Konfirmasi* | Otomatisasi fotoperiode lampu belum diaktifkan pada v1. |
| **9** | **Persetujuan Tabel Baru `chamber_automation_logs`** | Diterima sebagai tabel audit trail baru | ⏳ *Menunggu Konfirmasi* | Diperlukan jika riwayat keputusan otomatisasi ingin dapat diinspeksi. |

---

## 11. Kesimpulan & Rekomendasi Langkah Selanjutnya

1. **Kesiapan Fondasi:** Arsitektur backend NestJS yang ada ([ActuatorsService](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts), [SetpointsService](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.service.ts), dan [MqttService](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts)) telah siap menerima modul `AutomationModule` tanpa perlu merombak API eksisting.
2. **Kepatuhan Terhadap Batasan:** Perancangan ini menjamin bahwa **tidak ada aktuator fisik yang dinyalakan**, **skema database belum diubah**, dan **model ML tidak diasumsikan telah tersedia**.
3. **Langkah Berikutnya:** Setelah dokumen perancangan dan nilai parameter pada Bagian 10 disetujui, pengembangan dapat dimulai dari **Fase 1 (Implementasi Evaluator Pure Logic dan Unit Test)**.
