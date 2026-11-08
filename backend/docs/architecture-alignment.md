# Laporan Audit & Penyelarasan Arsitektur Sistem: Germination Chamber
## Menyelaraskan Kondisi Implementasi Aktual dengan Arsitektur Target
**Status Dokumen:** DRAFT TEKNIS (Audit & Rekomendasi Arsitektur)  
**Versi:** 1.0  
**Tanggal:** 19 Oktober 2026  
**Penulis:** Tim Pengembangan Sistem Germination Chamber  
**Ruang Lingkup:** Data Acquisition Unit (ESP32 & RS485 Water Sensors), MQTT Broker HiveMQ, Backend NestJS, Database MySQL, Frontend Flutter, Subsistem Machine Learning (Decision Tree), dan Rencana Deployment Cloud/AWS.

---

## 1. Ringkasan Eksekutif & Batasan Ruang Lingkup

Dokumen ini disusun untuk menyandingkan dan menyelaraskan **Diagram Arsitektur Target** proyek Germination Chamber dengan **Kondisi Implementasi Aktual** yang saat ini berjalan pada repositori.

### 1.1 Komponen Arsitektur Target
Berdasarkan spesifikasi target sistem, arsitektur menyeluruh mencakup:
1. **Data Acquisition Unit:** ESP32 yang terhubung ke **6 parameter sensor air melalui bus komunikasi industri RS485**.
2. **MQTT Broker:** HiveMQ sebagai *message broker* pengiriman data telemetri dan penerimaan instruksi kendali.
3. **Backend System:** NestJS sebagai penyedia REST API, MQTT Ingestion, dan pusat koordinasi logika otomatisasi (*Automation Engine*).
4. **Database:** MySQL sebagai penyimpanan data relasional terstruktur (konfigurasi kabinet, setpoint, time-series sensor, perintah aktuator, dan feedback).
5. **Frontend System:** Flutter yang berkomunikasi melalui REST API dengan format pertukaran data JSON.
6. **Machine Learning (ML):** Pipeline yang mencakup *Data Preparation*, *Dataset*, dan model *Decision Tree* untuk klasifikasi/rekomendasi mikroklimat.
7. **Infrastruktur Target:** Cloud Server / Amazon Web Services (AWS), dengan fase transisi yang tetap dapat berjalan secara mandiri di lingkungan lokal (*local development*).

### 1.2 Batasan Keras Audit & Prinsip Desain
- **Fakta vs Rekomendasi:** Dokumen ini secara tegas membedakan apa yang sudah ada di basis kode saat ini (*actual facts*) dari apa yang baru berupa spesifikasi atau rencana ke depan (*target architecture*). Tidak ada klaim bahwa komponen target sudah selesai jika fisiknya belum ada.
- **Pencegahan Mutasi Dini:** Tidak ada perubahan pada skema database (`migrations`), kode runtime backend, firmware ESP32, konfigurasi GPIO, atau pengiriman sinyal kontrol aktuator fisik pada tahap perancangan ini.
- **Pemisahan Domain Sensor:** Menegaskan pemisahan konsep antara parameter mikroklimat udara (suhu udara & kelembapan udara ruang chamber) dengan 6 parameter kualitas air nutrisi/substrat (Water Humidity, Water Temperature, ORP, EC, pH, Turbidity).

---

## 2. Diagram Arsitektur Komparatif

### 2.1 Arsitektur Target Konseptual

```mermaid
flowchart TB
    subgraph TargetDAU ["1. Data Acquisition Unit (Chamber)"]
        SensorsRS485["6 Parameter Sensor Air (RS485 Modbus):\n• Water Humidity\n• Water Temperature\n• ORP Water\n• Electrical Conductivity (EC)\n• Water pH\n• Water Turbidity"]
        MicroAirSensors["Sensor Lingkungan Udara\n(SHT31 / Suhu & RH, Spektral AS7341)"]
        ESP32Target["ESP32 Microcontroller\n(RS485 Transceiver + WiFi + MQTT Client)"]
        ActuatorsTarget["Aktuator Fisik (Relay & PWM):\nMist Maker, Blower, Intake/Exhaust Fan, Lampu"]
        
        SensorsRS485 -->|RS485 / Modbus RTU| ESP32Target
        MicroAirSensors -->|I2C / ADC| ESP32Target
        ESP32Target -.->|Driver / Relay| ActuatorsTarget
    end

    subgraph TargetBroker ["2. MQTT Broker"]
        HiveMQTarget["HiveMQ Broker\n(Cloud / Enterprise Cluster)\nTLS Port 8883"]
    end

    subgraph TargetBackend ["3. Backend System (NestJS Core)"]
        MqttClientTarget["MqttService (Ingestion & Dispatcher)"]
        AutoEngineTarget["Automation Engine\n(Decision Coordinator)"]
        ActServiceTarget["ActuatorsService"]
        SetServiceTarget["SetpointsService"]
        RestControllers["REST API Controllers (JSON)"]
    end

    subgraph TargetML ["4. Machine Learning Subsystem"]
        DataPrep["Data Preparation & Feature Pipeline"]
        DatasetStore[("Historical Dataset (Cleaned)")]
        DecisionTreeModel["Decision Tree Classifier / Recommender"]
    end

    subgraph TargetDatabase ["5. Database (MySQL)"]
        MySQLTarget[("MySQL Database\n• chambers\n• chamber_setpoints\n• chamber_sensor_logs (Air)\n• chamber_water_quality_logs (RS485 Target)\n• chamber_actuator_commands\n• chamber_actuator_feedback")]
    end

    subgraph TargetFrontend ["6. Frontend System (Flutter)"]
        FlutterApp["Flutter Multiplatform App\n(Dashboard, Control, Monitoring, Settings)"]
    end

    subgraph TargetInfra ["7. Deployment Environment"]
        CloudTarget["Target Akhir: Cloud Server / AWS\n(EC2 / ECS, RDS MySQL, AWS Secrets Manager)"]
    end

    %% Koneksi Target
    ESP32Target -->|MQTT Telemetry| HiveMQTarget
    HiveMQTarget -->|MQTT Sub| MqttClientTarget
    MqttClientTarget --> MySQLTarget
    MqttClientTarget --> AutoEngineTarget
    AutoEngineTarget --> ActServiceTarget
    ActServiceTarget -->|MQTT Pub Control| HiveMQTarget
    HiveMQTarget -.->|MQTT Control Payload| ESP32Target

    MySQLTarget --> DataPrep
    DataPrep --> DatasetStore
    DatasetStore --> DecisionTreeModel
    DecisionTreeModel -.->|Advisory Interface| AutoEngineTarget

    RestControllers <-->|REST API / JSON| FlutterApp
    RestControllers <--> MySQLTarget
```

### 2.2 Arsitektur Implementasi Aktual Saat Ini

```mermaid
flowchart TB
    subgraph ActualDAU ["Data Acquisition (Kondisi Saat Ini)"]
        ESP32Script["esp32script/esp32script.ino\n• Data dummy suhu/kelembaban udara matematika\n• Objek cahaya AS7341 (10 channel spektral)\n• water_level (persentase tangki 0-100%)\n• 6 Sensor Air RS485: BELUM ADA DI KODE\n• ENABLE_PHYSICAL_ACTUATORS = false (Mode Simulasi)"]
    end

    subgraph ActualBroker ["MQTT Broker"]
        HiveMQPub["broker.hivemq.com:1883\n(Public Broker, Plain TCP, Non-TLS)"]
    end

    subgraph ActualBackend ["Backend System (NestJS Lokal)"]
        MqttServiceAct["MqttService\n(Langganan 'GerminationChamber/+/data')"]
        ActuatorsServiceAct["ActuatorsService\n(Tersedia GET/POST /api/chambers/:slaveKey/actuators)"]
        SetpointsServiceAct["SetpointsService\n(Tersedia GET/PATCH /api/chambers/:slaveKey/setpoints)"]
        AutoEngineAct["Automation Engine:\nBARU BERUPA DOKUMEN RANCANGAN\n(automation-engine-design.md)"]
    end

    subgraph ActualML ["Machine Learning"]
        MLState["Modul ML Decision Tree:\nBELUM TERINTEGRASI\n(Dikerjakan terpisah oleh tim ML)"]
    end

    subgraph ActualDatabase ["Database MySQL (Lokal)"]
        MySQLLocal[("MySQL Lokal: localhost:3306\n• chambers\n• chamber_setpoints\n• chamber_sensor_logs (suhu1,2, avg, rh1,2, avg, clear, water_level)\n• chamber_spectral_logs (f1..f8, clear, nir)\n• chamber_actuator_commands\n• chamber_actuator_feedback")]
    end

    subgraph ActualFrontend ["Frontend System (Flutter)"]
        FlutterAct["Flutter App (Lokal)\n• /control-setpoint terhubung ke REST API\n• /device-control telah dibersihkan dari state dummy lokal\n• Status aktuator transparan (Perintah, MQTT, Telemetry, Fisik Simulasi)"]
    end

    %% Hubungan Aktual
    ESP32Script -->|Publish interval 5s| HiveMQPub
    HiveMQPub --> MqttServiceAct
    MqttServiceAct --> MySQLLocal
    ActuatorsServiceAct --> MySQLLocal
    ActuatorsServiceAct -->|Publish control| HiveMQPub
    HiveMQPub -.-> ESP32Script

    FlutterAct <-->|REST API JSON| ActuatorsServiceAct
    FlutterAct <-->|REST API JSON| SetpointsServiceAct
```

---

## 3. Matriks Pemetaan Komponen Sistem (Target vs Aktual)

Tabel berikut menyajikan perbandingan eksplisit antara arsitektur target dan kondisi implementasi riil pada repositori saat ini:

| Komponen Arsitektur | Spesifikasi Target | Kondisi Implementasi Riil di Kode | Status Kesiapan | Rencana Tindak Lanjut |
| :--- | :--- | :--- | :---: | :--- |
| **Data Acquisition Unit** | ESP32 membaca 6 parameter sensor air melalui bus komunikasi RS485. | [esp32script/esp32script.ino](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino) menerbitkan data dummy suhu/kelembaban udara, 10 saluran AS7341, dan level air tangki (0–100%). Belum ada library/kode RS485. | 🟡 **Masih Simulasi** | Menunggu integrasi modul hardware RS485 Modbus RTU pada mikrokontroler ESP32. |
| **Sensor Kualitas Air (6 Parameter)** | Water Humidity, Water Temp, ORP, EC, pH, Turbidity terhubung fisik via RS485. | Belum ada kode pembacaan RS485 maupun penerimaan field ini pada DTO [telemetry-payload.dto.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/dto/telemetry-payload.dto.ts). | 🔴 **Belum Diimplementasikan** | Menunggu konfirmasi datasheet probe sensor (tipe Modbus register, baudrate, unit pengukuran). |
| **Sensor Lingkungan Udara** | Suhu dan Kelembapan Ruang (SHT31), Spektrofotometri (AS7341). | Kode simulasi matematika di ESP32 menerbitkan `suhu1`, `suhu2`, `kelembaban1`, `kelembaban2`, dan objek `cahaya` (`F1`–`F8`, `clear`, `nir`). | 🟡 **Masih Simulasi** | Diterapkan pada hardware saat unit fisik ruang perkecambahan dirakit. |
| **Aktuator Fisik & GPIO** | Relay/Driver menggerakkan mist maker, blower, kipas, lampu secara fisik. | `ENABLE_PHYSICAL_ACTUATORS = false` (mode simulasi memori). Pin GPIO bernilai dummy `-1`. | 🟡 **Masih Simulasi** | Tetap nonaktif hingga pengujian kelistrikan hardware disetujui. |
| **MQTT Broker** | HiveMQ (Cluster Cloud / Dedicated Instance dengan otentikasi TLS port 8883). | Menggunakan broker publik `broker.hivemq.com:1883` tanpa otentikasi dan non-TLS (Plain TCP). | 🟡 **Masih Simulasi** (Dev Public) | Migrasi ke HiveMQ Cloud / AWS Mosquitto dengan enkripsi TLS dan kredensial privat. |
| **Backend Framework** | NestJS (Node.js TypeScript) modular dengan Connection Pool MySQL dan MQTT Ingestion. | Backend NestJS telah aktif pada direktori `backend/`, memiliki modul `MqttModule`, `ActuatorsModule`, `SetpointsModule`, `MonitoringModule`, `ChambersModule`. | 🟢 **Sudah Tersedia** | Mengembangkan modul `AutomationModule` sebagai orkestrator kendali. |
| **Pusat Koordinasi Otomatisasi** | Automation Engine terpusat di NestJS mengevaluasi sensor, setpoint, dan mengendalikan aktuator. | Perancangan teknis telah selesai di [automation-engine-design.md](file:///c:/Test%20flutter/germination_chamber/backend/docs/automation-engine-design.md). Logika kode eksekusi AUTO belum diaktifkan. | 🔵 **Menunggu Konfirmasi** | Menunggu persetujuan nilai parameter threshold dan pengujian unit. |
| **Database RDBMS** | MySQL menyimpan konfigurasi chamber, setpoint, time-series telemetri, dan perintah aktuator. | MySQL database `germination_chamber` berjalan aktif dengan 6 tabel operasional (`chambers`, `chamber_setpoints`, `chamber_sensor_logs`, dll.). | 🟢 **Sudah Tersedia** | Skema eksisting dipertahankan; proposal tabel baru menunggu konfirmasi sensor air. |
| **Frontend UI** | Flutter Client multiplatform (Desktop & Mobile) terhubung via REST API JSON. | Flutter UI telah terintegrasi dengan REST API backend untuk Setpoint dan Actuators. Route lama `/device-control` telah diselaraskan dengan controller global. | 🟢 **Sudah Tersedia** | Memperbarui UI tampilan metrik ketika parameter sensor air telah aktif di backend. |
| **Machine Learning (Decision Tree)** | Pipeline Data Preparation, Dataset, dan Model Decision Tree untuk klasifikasi benih/rekomendasi. | Belum ada model inferensi atau dataset yang terintegrasi pada backend. Baru dirumuskan kontrak DTO antarmuka awal. | 🔴 **Belum Diimplementasikan** | Menunggu penyerahan model dan dataset dari anggota tim ML. |
| **Infrastruktur Hosting** | Cloud Server / Amazon Web Services (AWS) dengan environment config dan secret management. | Seluruh sistem berjalan pada lingkungan pengembang lokal (`localhost`, Node.js lokal, MySQL lokal). | 🔵 **Menunggu Konfirmasi** | Mengonfigurasi Dockerfile, docker-compose, dan AWS Cloud template pada fase deployment. |

---

## 4. Audit & Pemetaan Mendalam 6 Parameter Sensor Air (RS485)

Salah satu perbedaan paling signifikan antara implementasi saat ini dan diagram target adalah masuknya **enam parameter kualitas air** yang dihubungkan melalui jalur komunikasi industri **RS485**.

> [!CAUTION]
> **Peringatan Semantik Data:**
> 1. **Water Humidity $\neq$ Kelembapan Udara:** `kelembaban_avg` saat ini mengukur kelembapan relatif udara ruang kabinet (% RH) melalui SHT31. *Water Humidity* pada diagram target merujuk pada kelembapan substrat/media tanam (*soil/substrate moisture content* % VWC) atau kelembapan reservoir air.
> 2. **Water Temperature $\neq$ Suhu Lingkungan:** `suhu_avg` saat ini mengukur suhu udara ambient kabinet (°C). *Water Temperature* adalah suhu larutan air/nutrisi cair perkecambahan (°C) yang diukur langsung dengan probe terendam.

### 4.1 Analisis & Perbandingan 6 Parameter Sensor Air

| No | Parameter Target | Nama Teknis / Notasi | Satuan Fisik | Definisi & Peran Fisiologis dalam Perkecambahan | Kondisi di Database & DTO Saat Ini |
| :---: | :--- | :--- | :---: | :--- | :--- |
| **1** | **Water Humidity** | Substrate / Water Moisture | `%` (VWC / RH) | Mengukur kadar air media perkecambahan atau kelembapan ruang perakaran benih. | **Tidak Ada.** Saat ini hanya ada `kelembaban1` & `kelembaban2` (kelembapan udara ambient % RH). |
| **2** | **Water Temperature** | Liquid / Solution Temp | `°C` | Suhu larutan air rendaman/nutrisi. Mempengaruhi kecepatan imbibisi dan penyerapan air oleh embrio benih. | **Tidak Ada.** Saat ini hanya ada `suhu1` & `suhu2` (suhu udara ruang). |
| **3** | **ORP Water** | Oxidation-Reduction Potential | `mV` | Mengukur potensial reduksi-oksidasi air. Indikator sanitasi air, aktivitas disinfeksi ozon/oksigen terlarut, dan keberadaan patogen pembusuk akar. | **Tidak Ada.** Belum pernah dimodelkan di backend maupun DTO telemetri. |
| **4** | **Electrical Conductivity** | EC (Konduktivitas Listrik) | `µS/cm` atau `mS/cm` | Mengukur kadar ion garam/mineral terlarut dalam larutan nutrisi benih. Mencegah keracunan salinitas atau defisiensi ion. | **Tidak Ada.** Belum ada kolom atau validasi untuk konduktivitas listrik cairan. |
| **5** | **Water pH** | Derajat Keasaman Cairan | `pH` (0.00 – 14.00) | Menentukan ketersediaan nutrisi terlarut dan mencegah perkembangbiakan jamur akibat larutan terlalu asam/basa. | **Tidak Ada.** Belum ada field derajat keasaman air. |
| **6** | **Water Turbidity** | Kekeruhan Cairan | `NTU` (Nephelometric Turbidity Units) | Mengukur partikel tersuspensi dalam air cadangan/nutrisi. Mengindikasikan pembentukan alga, biofilm bakteri, atau endapan lumpur. | **Tidak Ada.** Yang ada saat ini adalah `water_level` (% ketinggian tangki 0–100%), bukan kekeruhan. |

### 4.2 Usulan Desain Pemetaan Skema Database (Proposal DDL Baru)

Sesuai instruksi tugas, **skema database tidak dimodifikasi pada tahap ini**. Setelah spesifikasi probe RS485 dan rentang registrasinya dikonfirmasi oleh tim hardware, diusulkan penambahan tabel khusus time-series kualitas air: `chamber_water_quality_logs`.

Pemilihan tabel terpisah (bukan menjejalkan ke `chamber_sensor_logs`) mengikuti prinsip modularitas yang telah diterapkan pada `chamber_spectral_logs`:
- Mempertahankan performa query dashboard yang hanya membutuhkan telemetri mikroklimat udara.
- Mendukung frekuensi sampling RS485 yang mungkin berbeda dari sensor I2C mikroklimat.

```sql
-- PROPOSAL SKEMA MIGRASI (Belum dieksekusi ke database)
CREATE TABLE IF NOT EXISTS chamber_water_quality_logs (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    slave_key VARCHAR(32) NOT NULL,
    water_humidity DECIMAL(5,2) NULL COMMENT 'Kadar air substrat / kelembaban air (% VWC atau %)',
    water_temperature DECIMAL(4,1) NULL COMMENT 'Suhu cairan nutrisi / air (°C)',
    orp_mv INT NULL COMMENT 'Oxidation-Reduction Potential (mV)',
    ec_microsiemens INT UNSIGNED NULL COMMENT 'Electrical Conductivity (µS/cm)',
    water_ph DECIMAL(4,2) NULL COMMENT 'Tingkat keasaman air (0.00 - 14.00 pH)',
    turbidity_ntu DECIMAL(6,2) NULL COMMENT 'Kekeruhan cairan (NTU)',
    raw_status_flags INT UNSIGNED DEFAULT 0 COMMENT 'Status register error diagnostik probe RS485',
    recorded_at DATETIME(3) DEFAULT CURRENT_TIMESTAMP(3),
    INDEX idx_water_slave_time (slave_key, recorded_at DESC),
    CONSTRAINT fk_water_quality_chamber FOREIGN KEY (slave_key) 
        REFERENCES chambers(slave_key) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
```

### 4.3 Usulan Payload Telemetri MQTT yang Diperluas (Future Payload Contract)

Ketika firmware ESP32 telah mengintegrasikan modul RS485, format payload JSON topik `GerminationChamber/:slaveKey/data` diusulkan diperluas dengan namespace terisolasi `water_quality`:

```json
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {
        "suhu1": 24.5,
        "suhu2": 24.8,
        "kelembaban1": 85.0,
        "kelembaban2": 84.2,
        "water_level": 80
      },
      "water_quality": {
        "water_humidity": 65.5,
        "water_temperature": 23.2,
        "orp_mv": 320,
        "ec_microsiemens": 1250,
        "water_ph": 6.35,
        "turbidity_ntu": 4.2
      },
      "cahaya": {
        "F1": 120, "F2": 180, "F3": 240, "F4": 310,
        "F5": 420, "F6": 380, "F7": 290, "F8": 210,
        "Clear": 1500, "NIR": 450
      },
      "aktuator": {
        "mist_maker": false,
        "blower": true,
        "intakefan": 60,
        "exhaustfan": 50,
        "lampu1": false, "lampu2": false, "lampu3": false, "lampu4": false, "lampu5": false
      }
    }
  }
}
```

---

## 5. Perancangan Alur Machine Learning: Decision Tree

Sesuai diagram arsitektur target, modul Machine Learning memiliki alur berurutan: **Data Preparation $\rightarrow$ Dataset $\rightarrow$ Decision Tree**.

```mermaid
flowchart LR
    subgraph DataStorage ["Data Source (MySQL)"]
        RawSensors[("chamber_sensor_logs")]
        RawWater[("chamber_water_quality_logs")]
        RawSpectral[("chamber_spectral_logs")]
    end

    subgraph MLPipeline ["Pipeline Machine Learning (Tim ML)"]
        DataExtraction["1. Data Extraction\n(Time-window slicing)"]
        DataPrep["2. Data Preparation\n• Outlier Filtering\n• Missing Value Imputation\n• Feature Normalization"]
        DatasetBuild["3. Dataset Construction\n• Labeling (Ground Truth)\n• Train/Val/Test Splitting"]
        DecisionTree["4. Decision Tree Training\n(Scikit-Learn / FastTree)\nInterpretability & Rules"]
        ModelArtifact["5. Model Artifact\n(ONNX / Microservice API)"]
    end

    subgraph BackendBridge ["Integrasi ke NestJS"]
        MLAdapter["ML Advisory Adapter\n(NestJS HTTP / Service)"]
        Guard["Safety Hard-Bounds Guard"]
        AutoEngine["Automation Engine\n(Decision Coordinator)"]
    end

    RawSensors --> DataExtraction
    RawWater --> DataExtraction
    RawSpectral --> DataExtraction

    DataExtraction --> DataPrep
    DataPrep --> DatasetBuild
    DatasetBuild --> DecisionTree
    DecisionTree --> ModelArtifact

    ModelArtifact -->|Inference Result| MLAdapter
    MLAdapter --> Guard
    Guard --> AutoEngine
```

### 5.1 Penegasan Batasan: Menghindari Rekayasa Prematur
Sesuai arahan tugas: **Tidak mengarang label kelas target, fitur input final, atau aturan pemotongan (*split rules*) pohon keputusan** sebelum tim ML menyerahkan kontrak data definitif.

Poin-poin yang saat ini masih terbuka dan **harus dikonfirmasi dengan tim ML**:
1. **Target Prediksi Model Decision Tree:**
   - Apakah Decision Tree memprediksi *Fase Pertumbuhan Benih* (misal: Imbibisi, Muncul Radikula, Hipokotil Terangkat, Daun Kotiledon)?
   - Atau model memprediksi *Status Kesehatan Lingkungan* (misal: Optimal, Risiko Jamur, Hipoksia Akar, Dehidrasi)?
   - Atau model bertindak sebagai *Setpoint Generator* langsung (menghasilkan angka target suhu/RH/EC rekomendasi)?
2. **Fitur Input yang Digunakan:**
   - Apakah model menggunakan gabungan mikroklimat udara + sensor air RS485 + 10 saluran AS7341?
   - Berapa panjang jendela waktu historis (*time-window aggregation*, misal rata-rata 1 jam atau tren perubahan $\Delta T/\Delta t$)?
3. **Format Distribusi Model:**
   - Apakah model diekspor sebagai runtime ringan (ONNX / PMML / JSON Decision Rules) yang dieksekusi langsung di runtime Node.js?
   - Atau modul ML berjalan sebagai *microservice* Python terpisah (misal FastAPI) yang dipanggil via HTTP oleh NestJS?

### 5.2 Kontrak Antarmuka Awal Machine Learning (DRAFT Interface Contract)

Meskipun logika internal model belum ditentukan, kontrak antarmuka pertukaran data antara NestJS dan Modul ML disepakati sebagai berikut:

```typescript
// Kontrak Data Masukan untuk Inferensi ML (DRAFT)
export interface MlInferenceInputDto {
  slaveKey: string;
  evaluatedAt: string; // ISO 8601 Timestamp
  plantType?: string;  // Jenis benih (misal: 'Padi Ciherang', 'Kacang Hijau')
  dayOfGrowth?: number;// Umur benih sejak semai (hari)

  // Snapshot Mikroklimat Udara
  ambientAir: {
    temperatureAvg: number;
    humidityAvg: number;
    lightClearAdc: number;
  };

  // Snapshot Kualitas Air (RS485) - Opsional jika sensor terpasang
  waterQuality?: {
    waterHumidity?: number;
    waterTemperature?: number;
    orpMv?: number;
    ecMicroSiemens?: number;
    waterPh?: number;
    turbidityNtu?: number;
  };

  // Snapshot Saluran Spektral AS7341
  spectral?: {
    f1_415nm: number;
    f2_445nm: number;
    f3_480nm: number;
    f4_515nm: number;
    f5_555nm: number;
    f6_590nm: number;
    f7_630nm: number;
    f8_680nm: number;
    clearChannel: number;
    nirChannel: number;
  };
}

// Kontrak Hasil Keluaran dari Model Decision Tree (DRAFT)
export interface MlDecisionTreeOutputDto {
  modelIdentifier: string;        // Nama/Versi model (misal: 'dt-germination-v1.0')
  inferenceTimestamp: string;
  predictedClassification: string;// Label kelas (Menunggu konfirmasi tim ML)
  confidenceProbability: number;  // Tingkat keyakinan inferensi (0.0 - 1.0)
  
  // Rekomendasi Penyesuaian Lingkungan (Advisory)
  recommendedAdjustments?: {
    suggestedTempTarget?: number;
    suggestedHumidityTarget?: number;
    suggestedIntakeFanSpeed?: number;
    suggestedExhaustFanSpeed?: number;
  };

  decisionPathNodeIds?: string[]; // Node ID pohon keputusan untuk kebutuhan explainability/audit
  warningFlags?: string[];        // Deteksi anomali (misal: 'POSSIBLE_WATER_CONTAMINATION')
}
```

---

## 6. Sentralisasi Koordinasi Automation Engine di NestJS

Diagram target mengonfirmasi posisi **NestJS sebagai pusat koordinasi kendali mikroklimat**.

### 6.1 Pemisahan 5 Tingkatan Status Sistem

Untuk mencegah kebingungan data dan menghindari klaim keliru bahwa perangkat keras sudah aktif, sistem menerapkan pemisahan 5 tingkatan status:

```
[1. Rekomendasi ML]
       │
       ▼
[2. Evaluasi Rule-Based] ──► Safety Guards (Dry-Run, Water Level, Hard Setpoint Bounds)
       │
       ▼
[3. Desired Command]     ──► Tersimpan di MySQL (chamber_actuator_commands)
       │
       ▼
[4. Status Publikasi MQTT]──► Published: true/false ke topik GerminationChamber/:slaveKey/control
       │
       ▼
[5. Feedback Perangkat]   ──► Dilaporkan ESP32 via telemetri (chamber_actuator_feedback)
```

1. **ML Advisory / Classification Result:** Hasil prediksi probabilistik dari model Decision Tree. Status ini bersifat saran (*advisory*) dan tidak memiliki izin menyalakan relay secara langsung.
2. **Rule-Based Decision (Deterministic Evaluator):** Keputusan kendali berbasis ambang batas setpoint dan interlock keselamatan. Aturan keselamatan (seperti level air rendah atau sensor stale) dapat membatalkan rekomendasi ML.
3. **Desired Command (Perintah Target):** State target yang disetujui untuk dikirim ke aktuator, disimpan di tabel `chamber_actuator_commands`.
4. **MQTT Publication Status:** Konfirmasi apakah payload perintah berhasil diterbitkan oleh backend ke broker HiveMQ (`published: true` atau `published: false`).
5. **Physical Device Feedback:** Status fisik nyata yang dilaporkan balik oleh ESP32 melalui paket telemetri dan disimpan di `chamber_actuator_feedback`. Karena `ENABLE_PHYSICAL_ACTUATORS = false`, status fisik saat ini bertanda tegas **`Mode Simulasi Memori`**.

### 6.2 Penggunaan Service Eksisting (Tanpa Duplikasi Jalur Kontrol)

Automation Engine tidak membuat rute pengiriman kontrol terpisah. Eksekusi perintah dilakukan dengan memanfaatkan [ActuatorsService.updateActuator](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts) yang sudah ada:
- **Single Source of Truth:** Seluruh validasi field, penyimpanan ke database, dan publikasi MQTT terpusat di satu layanan.
- **Konsistensi UI:** Setiap perintah yang dihasilkan oleh Automation Engine langsung dapat terbaca oleh Flutter UI melalui endpoint standar `GET /api/chambers/:slaveKey/actuators`.

---

## 7. Strategi Infrastruktur: Dari Lokal Menuju Cloud/AWS

Diagram target mencantumkan **Cloud Server / AWS** sebagai target deployment akhir. Namun, pada fase saat ini sistem wajib tetap dapat beroperasi secara penuh di lingkungan pengembang lokal.

### 7.1 Fase 1: Lingkungan Lokal Saat Ini (Local Development)
- **Komponen Berjalan Lokal:**
  - Backend NestJS: Berjalan di Node.js host lokal (`http://localhost:3000`).
  - Database MySQL: Berjalan di server MySQL lokal (`127.0.0.1:3306`).
  - Frontend Flutter: Berjalan sebagai aplikasi native desktop/mobile yang menembus endpoint API lokal.
  - MQTT Broker: Menggunakan server publik `broker.hivemq.com:1883` port TCP standar.
- **Konfigurasi Lingkungan:** Dikelola melalui file lokal [backend/.env](file:///c:/Test%20flutter/germination_chamber/backend/.env) (tidak di-commit ke Git).

### 7.2 Fase 2: Rencana Target Deployment Cloud / AWS (Fase Berikutnya)

Rencana arsitektur cloud dirancang tanpa mengganggu kemudahan pengujian lokal saat ini:

```mermaid
flowchart TB
    subgraph AWSCloud ["Amazon Web Services (AWS) Cloud"]
        subgraph PublicSubnet ["Public Subnet / Edge"]
            ALB["Application Load Balancer (ALB)\nHTTPS (Port 443) dengan AWS ACM SSL"]
        end

        subgraph PrivateSubnet ["Private Subnet (VPC)"]
            ECSService["AWS ECS (Fargate) / EC2 Container\nNestJS Application Instance"]
            RDSMySQL[("Amazon RDS for MySQL\n(Multi-AZ, Encrypted, Automated Backups)")]
            SecretsMgr["AWS Secrets Manager / SSM Parameter Store\n(Kredensial DB, MQTT Token, API Keys)"]
        end

        subgraph CloudBroker ["Managed MQTT Broker"]
            HiveMQCloud["HiveMQ Cloud Dedicated / AWS IoT Core\nTLS Port 8883 dengan Client X.509 / Token Auth"]
        end
    end

    subgraph ExternalClients ["Klien Sistem"]
        FlutterClient["Aplikasi Flutter (Mobile / Desktop / Web)"]
        ChamberESP32["ESP32 Hardware (Chambers)\nKoneksi Internet via WiFi / Cellular"]
    end

    FlutterClient -->|HTTPS REST API / JSON| ALB
    ALB --> ECSService
    ECSService --> RDSMySQL
    ECSService <--> SecretsMgr
    ECSService <-->|MQTTS Port 8883| HiveMQCloud
    ChamberESP32 <-->|MQTTS Port 8883| HiveMQCloud
```

### 7.3 Kebutuhan Pengelolaan Secret & Konfigurasi Lingkungan Cloud
Untuk transisi ke AWS, variabel lingkungan berikut perlu distandarisasi:

| Kunci Konfigurasi | Nilai Lokal Saat Ini | Rekomendasi Target Cloud (AWS) |
| :--- | :--- | :--- |
| `NODE_ENV` | `development` | `production` |
| `PORT` | `3000` | `3000` (diekspos ke ALB melalui port 443 HTTPS) |
| `DB_HOST` | `127.0.0.1` | Endpoint Amazon RDS (misal `db.xxxx.ap-southeast-1.rds.amazonaws.com`) |
| `DB_PORT` | `3306` | `3306` (hanya dapat diakses dalam Security Group VPC privat) |
| `DB_USER` / `DB_PASSWORD` | Kredensial MySQL lokal | Diambil secara otomatis dari **AWS Secrets Manager** |
| `MQTT_BROKER_HOST` | `broker.hivemq.com` | Endpoint privat HiveMQ Cloud / AWS IoT Core |
| `MQTT_BROKER_PORT` | `1883` | `8883` (Wajib TLS/SSL) |
| `MQTT_BROKER_PROTOCOL`| `mqtt` | `mqtts` |
| `MQTT_USERNAME` / `PASSWORD`| Kosong (Publik) | Kredensial terenkripsi per-tenant dari Secrets Manager |

---

## 8. Matriks Risiko & Keputusan yang Belum Final

Tabel berikut merangkum risiko teknis, area yang masih membutuhkan konfirmasi antar-tim, dan strategi penanganannya:

| No | Area / Komponen | Deskripsi Risiko | Tingkat Dampak | Keputusan yang Dibutuhkan / Rekomendasi Mitigasi |
| :---: | :--- | :--- | :---: | :--- |
| **1** | **Spesifikasi Sensor Air RS485** | Protokol register Modbus, alamat baudrate, serta pinout RS485 pada ESP32 belum tersedia. | **TINGGI** | Menunggu lembar spesifikasi teknis (datasheet) modul sensor RS485 dari tim hardware sebelum menyusun parser telemetri. |
| **2** | **Kontrak Output Decision Tree** | Jika tim ML menghasilkan output kendali langsung tanpa safety guard, aktuator rentan rusak akibat anomali inferensi. | **TINGGI** | Menetapkan bahwa Decision Tree **hanya memberikan advisory setpoint**. Keputusan akhir aktuator wajib melewati *Rule-Based Safety Interlock*. |
| **3** | **Perubahan Payload MQTT** | Penambahan 6 parameter air ke payload MQTT berpotensi memutus parser lama jika tidak kompatibel mundur (*backward compatible*). | **SEDANG** | Menggunakan namespace terisolasi `water_quality` dalam JSON payload dan memastikan parser backend bersifat opsional/non-blocking jika field belum hadir. |
| **4** | **Batas Waktu Transisi AWS** | Menjalankan arsitektur cloud terlalu dini membebani biaya dan memperlambat pengujian unit sehari-hari. | **SEDANG** | Tetap memprioritaskan arsitektur yang dapat dijalankan secara instan di lokal via script development hingga integrasi software tuntas. |
| **5** | **Ketergantungan Broker Publik** | Penggunaan `broker.hivemq.com` rentan terhadap collision client ID dan tidak memiliki jaminan SLA uptime. | **SEDANG** | Segera gunakan instance Mosquitto lokal (via Docker) untuk isolasi dev sebelum migrasi ke cloud broker. |

---

## 9. Rencana Implementasi Bertahap (Roadmap)

```mermaid
gantt
    title Roadmap Penyelarasan Arsitektur
    dateFormat  YYYY-MM-DD
    section Fase 1: Penyelarasan Desain & Audit (Saat Ini)
    Audit Kode Eksisting & Penyusunan Dokumen   :done, p1, 2026-10-19, 1d
    Review & Konfirmasi dengan Tim ML & Hardware :active, p2, after p1, 3d
    section Fase 2: Implementasi Automation Engine Lokal
    Implementasi Rule-Based Evaluator Pure Logic : p3, after p2, 3d
    Simulasi Anti-Flapping & Cooldown           : p4, after p3, 2d
    Pengujian Unit & Integrasi Lokal             : p5, after p4, 2d
    section Fase 3: Integrasi RS485 Water Sensors
    Penyusunan Parser RS485 di ESP32 & Backend  : p6, after p5, 4d
    Migrasi Skema chamber_water_quality_logs    : p7, after p6, 2d
    Update Tampilan Metrik Air di Flutter UI    : p8, after p7, 3d
    section Fase 4: Integrasi Modul Machine Learning
    Penyelarasan Dataset & Data Preparation     : p9, after p8, 4d
    Integrasi Model Decision Tree (Advisory API) : p10, after p9, 4d
    section Fase 5: Deployment Cloud / AWS
    Containerization Backend (Docker)           : p11, after p10, 3d
    Setup AWS RDS, ECS/EC2, & Secrets Manager   : p12, after p11, 4d
    Migrasi Broker MQTT ke MQTTS TLS (Port 8883): p13, after p12, 2d
```

### Rincian Fase:
1. **Fase 1 (Tahap Saat Ini):** Audit menyeluruh, pemetaan komponen, penyelarasan terminologi (sensor air vs udara), dan perumusan kontrak antarmuka DTO. **Tidak ada perubahan kode atau database.**
2. **Fase 2:** Implementasi `AutomationModule` berbasis aturan di backend NestJS pada lingkungan lokal menggunakan sensor simulasi yang sudah ada.
3. **Fase 3:** Integrasi data 6 parameter air RS485 setelah perangkat keras probe tersedia, mencakup firmware ESP32, DTO backend, dan migrasi tabel database.
4. **Fase 4:** Menghubungkan pipeline Machine Learning Decision Tree sebagai penasihat mikroklimat setelah model siap.
5. **Fase 5:** Deployment ke infrastruktur AWS Cloud dengan enkripsi TLS dan pengelolaan secret yang aman.

---

## 10. Kesimpulan

1. **Kejelasan Status Komponen:** Sistem saat ini memiliki fondasi REST API backend, database MySQL, dan Flutter UI yang telah stabil untuk kontrol dan setpoint, namun **enam parameter air RS485 dan modul Decision Tree ML masih berada pada tahap rancangan/belum diimplementasikan**.
2. **Kepatuhan Terhadap Batasan Proyek:** Tidak ada kode runtime yang dimodifikasi, GPIO fisik tetap dinonaktifkan, database tidak diubah secara prematur, dan pengembangan lokal tetap dipertahankan sebagai prioritas sebelum melangkah ke AWS.
3. **Penyelarasan Selesai:** Dengan diterbitkannya dokumen [backend/docs/architecture-alignment.md](file:///c:/Test%20flutter/germination_chamber/backend/docs/architecture-alignment.md), tim proyek memiliki peta jalan yang jernih untuk menghubungkan implementasi saat ini dengan visi arsitektur target.
