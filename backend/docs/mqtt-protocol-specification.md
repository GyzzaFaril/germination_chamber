# Spesifikasi Protokol Komunikasi MQTT (MQTT Protocol Contract)
## Proyek Germination Chamber

**Dokumen:** `backend/docs/mqtt-protocol-specification.md`  
**Status:** Draf Kontrak Protokol & Spesifikasi Arsitektur Target  
**Komponen Terkait:** Firmware ESP32, Backend NestJS, Frontend Flutter, MQTT Broker  
**Versi Protokol:** 2.0.0-draft  
**Tanggal:** 25 Oktober 2026  

---

## 1. Audit Protokol MQTT Aktual (Current-State Audit)

Berdasarkan inspeksi langsung terhadap *source code* aktual pada firmware, backend, dan aplikasi Flutter:

### 1.1. Topik & Parameter Aktual
| Parameter | Topik Telemetri (`data`) | Topik Kontrol Aktuator (`control`) |
|---|---|---|
| **Pola Topik** | `GerminationChamber/{slaveKey}/data`<br>*(ESP32: Hardcoded `GerminationChamber/slave1/data`)* | `GerminationChamber/{slaveKey}/control`<br>*(ESP32: Hardcoded `GerminationChamber/slave1/control`)* |
| **Publisher** | ESP32 ([`esp32script.ino:837-842`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L837-L842)) | Backend NestJS ([`actuators.service.ts:212-218`](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts#L212-L218)) |
| **Subscriber** | 1. NestJS: `GerminationChamber/+/data` ([`mqtt.service.ts:167`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts#L167))<br>2. Flutter: `GerminationChamber/#` ([`mqtt_config.dart:17`](file:///c:/Test%20flutter/germination_chamber/lib/features/mqtt/models/mqtt_config.dart#L17)) | ESP32 ([`esp32script.ino:514-516`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L514-L516)) |
| **QoS Publikasi** | QoS 0 (Default `PubSubClient`) | QoS 1 ([`mqtt.service.ts:117`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/mqtt.service.ts#L117)) |
| **QoS Langganan** | NestJS: QoS 1; Flutter: QoS 0 | ESP32: QoS 0 (Default `PubSubClient`) |
| **Retain Policy** | `false` (Pesan tidak disimpan di broker) | `false` (Pesan tidak disimpan di broker) |
| **Interval Pengiriman**| Setiap 5.000 ms (5 detik) berbasis `millis()` | Ad-hoc (hanya saat user mengirim HTTP POST dari Flutter) |

### 1.2. Struktur Payload Aktual
1. **Payload Telemetri Masuk (`.../data`):**
   ```json
   {
     "GerminationChamber": {
       "slave1": {
         "sensor": {
           "suhu1": 24.5, "suhu2": 25.1,
           "kelembaban1": 82.3, "kelembaban2": 84.0,
           "water_level": 78,
           "cahaya": {
             "F1_415nm": 1200, "F2_445nm": 2100, "F3_480nm": 3400, "F4_515nm": 4500,
             "F5_555nm": 6200, "F6_590nm": 5800, "F7_630nm": 4100, "F8_680nm": 3200,
             "clear": 15400, "nir": 950
           }
         },
         "aktuator": {
           "mist_maker": false, "blower": false,
           "intakefan": 60, "exhaustfan": 50,
           "lampu1": false, "lampu2": false, "lampu3": false, "lampu4": false, "lampu5": false
         }
       }
     }
   }
   ```
   - **Karakteristik Validasi:**
     - Backend ([`telemetry-payload.dto.ts:52-160`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/dto/telemetry-payload.dto.ts#L52-L160)) memverifikasi root `GerminationChamber`, `slaveKey` dengan regex `/^slave[1-9]\d*$/`, dan rentang `water_level` 0–100%.
     - Flutter ([`mqtt_payload_parser.dart:24-68`](file:///c:/Test%20flutter/germination_chamber/lib/features/mqtt/services/mqtt_payload_parser.dart#L24-L68)) memvalidasi root `GerminationChamber` dan mengekstrak entri slave secara dinamis.
2. **Payload Kontrol Keluar (`.../control`):**
   ```json
   {
     "mist_maker": true,
     "blower": true,
     "intakefan": 80,
     "exhaustfan": 60,
     "lampu1": true
   }
   ```
   - **Karakteristik Validasi:**
     - Firmware ESP32 ([`esp32script.ino:197-212`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L197-L212)) menolak seluruh payload jika memuat key di luar daftar izin (*strict allowlist rejection*).

### 1.3. Ketiadaan Fitur Kritis pada Protokol Aktual
1. **Tidak Ada Topik Setpoint:** Backend (`SetpointsService`) menyimpan perubahan setpoint ke MySQL `chamber_setpoints`, namun **sama sekali tidak mempublikasikan setpoint ke MQTT**.
2. **Mode AUTO/MANUAL Terisolasi:** Perubahan `operatingMode` di backend tidak memicu publish ke MQTT karena baris [`actuators.service.ts:230-233`](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts#L230-L233) mencatat bahwa mode tidak menghasilkan payload fisik.
3. **Ketiadaan Acknowledgment (ACK):** Tidak ada pesan balasan konfirmasi dari ESP32 saat perintah diterima atau ditolak.
4. **Ketiadaan Last Will and Testament (LWT):** Jika ESP32 mati lampu atau koneksi terputus, broker tidak mengirimkan notifikasi status offline.
5. **Ketiadaan Pesan ID / Timestamp:** Payload kontrol tidak memiliki `commandId` atau `timestamp`, rentan terhadap eksekusi berulang akibat *network replay/jitter*.

---

## 2. Kontrak Protokol Target (Target MQTT Protocol Contract)

Untuk menjadikan ESP32 sebagai pengendali mandiri (*primary autonomous edge controller*), protokol diperluas menjadi kontrak standar berbasis topik semantik:

### 2.1. Matriks Topik Protokol Target
| No | Pola Topik | Arah Alur | Publisher | Subscriber | QoS | Retain | Tujuan Komunikasi |
|---|---|---|---|---|---|---|---|
| 1 | `GerminationChamber/{slaveKey}/data` | ESP32 $\to$ Cloud/App | ESP32 | NestJS & Flutter | 0 | `false` | Telemetri periodik mikroklimat & spektral (1–5s) |
| 2 | `GerminationChamber/{slaveKey}/status` | ESP32 $\to$ Cloud/App | ESP32 | NestJS & Flutter | 1 | `true` | Status operasional, firmware version, LWT online/offline |
| 3 | `GerminationChamber/{slaveKey}/feedback` | ESP32 $\to$ Cloud/App | ESP32 | NestJS & Flutter | 1 | `true` | Konfirmasi kondisi fisik aktuator & active mode |
| 4 | `GerminationChamber/{slaveKey}/setpoint` | Backend $\to$ ESP32 | NestJS | ESP32 | 1 | `true` | Distribusi parameter batas kontrol lingkungan |
| 5 | `GerminationChamber/{slaveKey}/mode` | Backend/App $\to$ ESP32 | NestJS | ESP32 | 1 | `true` | Sinkronisasi mode operasi global (AUTO/MANUAL) |
| 6 | `GerminationChamber/{slaveKey}/control` | Backend $\to$ ESP32 | NestJS | ESP32 | 1 | `false` | Perintah override aktuator manual dari pengguna |
| 7 | `GerminationChamber/{slaveKey}/ack` | ESP32 $\to$ Backend | ESP32 | NestJS | 1 | `false` | Konfirmasi penerimaan setpoint, mode, atau perintah manual |
| 8 | `GerminationChamber/{slaveKey}/error` | ESP32 $\to$ Backend | ESP32 | NestJS | 1 | `false` | Notifikasi penolakan perintah, sensor fault, atau dry-run lockout |

---

## 3. Spesifikasi Rinci Topik & Skema Payload JSON

### 3.1. Topik Ketersediaan Perangkat & LWT (`.../status`)
- **Topik:** `GerminationChamber/{slaveKey}/status`
- **QoS:** 1 | **Retain:** `true`
- **Publisher:** ESP32 | **Subscriber:** NestJS, Flutter
- **Last Will and Testament (LWT) Payload (Didaftarkan saat `mqttClient.connect`):**
  ```json
  {
    "slaveKey": "slave1",
    "online": false,
    "reason": "LWT_DISCONNECTED",
    "timestamp": 1792900800000
  }
  ```
- **Online / Heartbeat Payload (Dipublish saat boot & berkala per 60 detik):**
  ```json
  {
    "slaveKey": "slave1",
    "online": true,
    "firmwareVersion": "2.0.0",
    "ipAddress": "192.168.1.105",
    "rssi": -62,
    "freeHeap": 184320,
    "uptimeSeconds": 1420,
    "timestamp": 1792900805000
  }
  ```

---

### 3.2. Topik Konfigurasi Setpoint (`.../setpoint`)
- **Topik:** `GerminationChamber/{slaveKey}/setpoint`
- **QoS:** 1 | **Retain:** `true`
- **Publisher:** NestJS | **Subscriber:** ESP32
- **Tujuan:** Mengirimkan parameter ambang batas yang harus disimpan di Flash NVS ESP32 dan dijadikan acuan kontrol loop AUTO.
- **Skema Payload:**
  ```json
  {
    "version": 12,
    "timestamp": 1792900900000,
    "slaveKey": "slave1",
    "temp": {
      "target": 28.0,
      "lower": 26.0,
      "upper": 30.0,
      "hysteresis": 0.5
    },
    "humidity": {
      "target": 85,
      "lower": 80,
      "upper": 90,
      "hysteresis": 2.0
    },
    "light": {
      "target": 7000,
      "lower": 6000,
      "upper": 8000
    },
    "ventilation": {
      "intakeFanSpeed": 60,
      "exhaustFanSpeed": 50,
      "overheatFanSpeed": 100,
      "undercoolFanSpeed": 20
    },
    "timing": {
      "blowerDelay": 60,
      "mistOff": 50
    },
    "safety": {
      "minWaterLevel": 20,
      "staleSensorTimeoutSeconds": 30
    }
  }
  ```
- **Validasi Wajib di ESP32:**
  1. `version` harus berupa bilangan bulat monotonik strictly increasing.
  2. Proteksi Versi Monotonik & Idempotensi:
     - Jika `incomingVersion < activeVersion`: Tolak (pesan basi / rollback prevention).
     - Jika `incomingVersion == activeVersion`:
       - Jika seluruh parameter identik dengan konfigurasi aktif: Terima secara idempoten (penulisan flash NVS dilewati untuk *wear-leveling* flash).
       - Jika terdapat parameter berbeda dengan versi yang sama: Tolak dengan alasan `Konflik versi: v{version} sudah aktif dengan parameter berbeda`.
     - Jika `incomingVersion > activeVersion`: Terima sebagai konfigurasi baru yang sah.
  3. Konsistensi batas relasional: `temp.lower <= temp.target <= temp.upper` dan `humidity.lower <= humidity.target <= humidity.upper` serta `light.lower <= light.target <= light.upper`.
  4. Rentang nilai fisik: suhu 0–50°C, kelembaban 0–100%, cahaya 0–20000, fan speed 0–100%, delay timing 0–3600 detik.
  5. Integritas tipe numerik: Nilai desimal float tidak boleh `NaN` atau `Infinity`.
  6. Batas ukuran payload: Maksimum 2048 bytes (ditolak jika melebihi ukuran buffer aman).

---

### 3.3. Topik Mode Operasi (`.../mode`) — Tahap 4
- **Topik:** `GerminationChamber/{slaveKey}/mode`
- **QoS:** 1 | **Retain:** `true` (Wajib retained agar ESP32 menerima mode terbaru saat boot/reconnect)
- **Publisher:** NestJS | **Subscriber:** ESP32
- **Skema Payload Terimplementasi:**
  ```json
  {
    "slaveKey": "slave1",
    "mode": "auto",
    "version": 1792909000,
    "timestamp": 1792909000
  }
  ```
- **Aturan Validasi & Penanganan Firmware ESP32:**
  1. **Validasi slaveKey:** Wajib sama persis dengan `activeChamberConfig.slaveKey` lokal. Jika berbeda, payload ditolak.
  2. **Validasi Mode:** Hanya string `"auto"` atau `"manual"` (case-insensitive) yang diizinkan. Mode yang tidak dikenal langsung ditolak.
  3. **Versi Monotonik:** Versi harus berupa unsigned integer positif. Jika `incomingVersion < active.modeVersion`, pesan ditolak sebagai versi kedaluwarsa.
  4. **Idempotensi Versi Sama:** Jika `incomingVersion == active.modeVersion`:
     - Jika `mode == active.operatingMode`: Diterima secara idempoten (penulisan flash NVS dilewati untuk memperpanjang usia flash).
     - Jika `mode != active.operatingMode`: Ditolak karena konflik versi.
  5. **Atomic Storage Protection:** Mode disimpan ke flash NVS (`Preferences.h`) dengan CRC32 verification. Jika penulisan NVS gagal, RAM tidak diubah dan ACK dikirim dengan `accepted: false, persistedNvs: false`.
  6. **Batasan Tahap 4:** Penerimaan mode `auto` pada tahap ini hanya menyimpan status mode pada ESP32 tanpa mengaktifkan kontrol otomatis atau aktuator fisik (`ENABLE_PHYSICAL_ACTUATORS = false`).

---

### 3.4. Topik Perintah Override Manual (`.../control`)
- **Topik:** `GerminationChamber/{slaveKey}/control`
- **QoS:** 1 | **Retain:** `false` (Wajib non-retained agar tidak tereksekusi acak saat ESP32 restart)
- **Publisher:** NestJS | **Subscriber:** ESP32
- **Skema Payload:**
  ```json
  {
    "commandId": "cmd-act-20261025-042",
    "timestamp": 1792900925000,
    "slaveKey": "slave1",
    "targets": {
      "mist_maker": true,
      "blower": true,
      "intakefan": 80,
      "exhaustfan": 70,
      "lampu1": true,
      "lampu2": false,
      "lampu3": false,
      "lampu4": false,
      "lampu5": false
    }
  }
  ```
- **Aturan Proteksi:**
  - Jika timestamp perintah sudah berusia > 15 detik saat diterima ESP32 (misal akibat antrean koneksi), ESP32 **wajib membuang perintah** tersebut untuk mencegah lonjakan aksi yang sudah tidak relevan (*stale command rejection*).

---

### 3.5. Topik Acknowledgment & Status Eksekusi (`.../ack`)
- **Topik:** `GerminationChamber/{slaveKey}/ack`
- **QoS:** 1 | **Retain:** `false`
- **Publisher:** ESP32 | **Subscriber:** NestJS
- **Skema Payload Setpoint ACK (`SETPOINT_ACK`):**
  ```json
  {
    "slaveKey": "slave1",
    "type": "SETPOINT_ACK",
    "version": 1792905000,
    "accepted": true,
    "persistedNvs": true,
    "errorReason": "",
    "timestamp": 5120
  }
  ```
- **Skema Payload Mode ACK (`MODE_ACK` — Tahap 4):**
  ```json
  {
    "slaveKey": "slave1",
    "type": "MODE_ACK",
    "mode": "auto",
    "version": 1792909000,
    "accepted": true,
    "persistedNvs": true,
    "errorReason": "",
    "timestamp": 5120
  }
  ```
- **Nilai `type` yang Sah:** `SETPOINT_ACK`, `MODE_ACK`, `COMMAND_ACK`.
- **Status Sinkronisasi Backend:**
  - `accepted: true` $\to$ status berubah menjadi `IN_SYNC`.
  - `accepted: false` $\to$ status berubah menjadi `REJECTED` beserta `errorReason`.
  - Tanpa respons sebelum batas waktu (default 10 detik) $\to$ `TIMEOUT`.

---

### 3.6. Topik Penolakan & Error Perangkat (`.../error`)
- **Topik:** `GerminationChamber/{slaveKey}/error`
- **QoS:** 1 | **Retain:** `false`
- **Publisher:** ESP32 | **Subscriber:** NestJS
- **Skema Payload:**
  ```json
  {
    "slaveKey": "slave1",
    "errorCode": "ERR_INTERLOCK_DRY_RUN",
    "commandId": "cmd-act-20261025-042",
    "message": "Perintah mist_maker ditolak karena level air (14%) berada di bawah batas ambang keselamatan (<20%).",
    "timestamp": 1792900925150
  }
  ```
- **Standar Kode Kesalahan:**
  - `ERR_INVALID_SCHEMA`: Format JSON salah atau memuat field tidak dikenal.
  - `ERR_STALE_COMMAND`: Pesan kontrol manual kadaluarsa (>15 detik).
  - `ERR_INTERLOCK_DRY_RUN`: Permintaan menyalakan mist maker dibatalkan karena level air rendah atau sensor air putus.
  - `ERR_SENSOR_FAULT`: Sensor mikroklimat SHT31 atau AS7341 mengalami kegagalan I2C.

---

### 3.7. Topik Feedback Kondisi Fisik Aktuator (`.../feedback`)
- **Topik:** `GerminationChamber/{slaveKey}/feedback`
- **QoS:** 1 | **Retain:** `true`
- **Publisher:** ESP32 | **Subscriber:** NestJS & Flutter
- **Tujuan:** Melaporkan status fisik peralatan yang sedang aktif, mode kontrol, dan alasan keputusan kontrol otomatis.
- **Skema Payload:**
  ```json
  {
    "slaveKey": "slave1",
    "timestamp": 1792900930000,
    "operatingMode": "auto",
    "actuators": {
      "mistMaker": { "state": false, "mode": "auto", "reason": "HUMIDITY_IN_DEADBAND" },
      "blower": { "state": false, "mode": "auto", "reason": "BLOWER_SYNC_OFF" },
      "intakeFan": { "speed": 60, "mode": "auto", "reason": "TEMPERATURE_NORMAL" },
      "exhaustFan": { "speed": 50, "mode": "auto", "reason": "TEMPERATURE_NORMAL" },
      "lampu1": { "state": true, "mode": "manual" },
      "lampu2": { "state": false, "mode": "manual" },
      "lampu3": { "state": false, "mode": "manual" },
      "lampu4": { "state": false, "mode": "manual" },
      "lampu5": { "state": false, "mode": "manual" }
    },
    "interlocks": {
      "dryRunActive": false,
      "sensorStale": false,
      "physicalGpioActive": false
    }
  }
  ```

---

## 4. Siklus Hidup Pesan & Tingkatan Acknowledgment

Sistem membedakan secara tegas tiga tingkat konfirmasi untuk menghindari ambiguitas operasional:

```mermaid
stateDiagram-v2
    [*] --> PublishedToBroker: User Input di Flutter / REST API
    PublishedToBroker --> BrokerAcknowledged: Broker menerima pesan (QoS 1 PUBACK)
    BrokerAcknowledged --> MessageReceived: ESP32 menerima payload di Callback
    
    MessageReceived --> CommandRejected: Validasi Gagal / Stale / Interlock
    CommandRejected --> ErrorTopicPublished: Publish ke .../error
    
    MessageReceived --> CommandAccepted: Lolos Validasi & Interlock Aman
    CommandAccepted --> AckTopicPublished: Publish ke .../ack
    
    CommandAccepted --> PhysicalActuatorUpdated: GPIO Driven (digitalWrite / PWM)
    PhysicalActuatorUpdated --> FeedbackReported: State dikonfirmasi di .../feedback & .../data
    FeedbackReported --> [*]
```

1. **Tingkat 1 - Message Received:** Paket MQTT tiba di callback ESP32 dan berhasil diparse oleh `deserializeJson`.
2. **Tingkat 2 - Command Accepted:** Validasi tipe, rentang, dan keselamatan interlock lolos. ESP32 mengupdate memori/NVS dan mengirim `.../ack`.
3. **Tingkat 3 - Physical State Confirmed (Feedback):** Output GPIO terpicu, dan status peralatan dilaporkan pada topik `.../feedback` dan `.../data`.

---

## 5. Alur Sinkronisasi Setpoint (Sequence Diagram)

```mermaid
sequenceDiagram
    autonumber
    participant UI as Flutter App
    participant Nest as Backend NestJS
    participant DB as MySQL Database
    participant Broker as MQTT Broker
    participant ESP as ESP32 (Firmware NVS)

    UI->>Nest: PATCH /api/chambers/:slaveKey/setpoints (UpdateSetpointDto)
    Nest->>Nest: Validasi boundary & konsistensi (lower <= target <= upper)
    Nest->>DB: UPDATE chamber_setpoints & increment config_version
    DB-->>Nest: OK
    
    Nest->>Broker: Publish GerminationChamber/{slaveKey}/setpoint (QoS 1, retain: true)
    Broker-->>Nest: PUBACK
    Nest-->>UI: 200 OK (syncStatus: "PENDING_HARDWARE_ACK")

    Broker->>ESP: Deliver .../setpoint (Retained atau Live)
    ESP->>ESP: Validasi Skema & Version Check (newVersion >= savedVersion)
    
    alt Validasi Berhasil
        ESP->>ESP: Tulis ke Flash NVS (Preferences.h)
        ESP->>ESP: Muat ke Memori Kerja Kontrol AUTO
        ESP->>Broker: Publish .../ack (type: "SETPOINT_ACK", version: 12, accepted: true)
        Broker->>Nest: Deliver .../ack
        Nest->>DB: UPDATE chambers SET last_synced_setpoint_version = 12
        Note over UI,Nest: Flutter menerima status tersinkronisasi ("IN_SYNC")
    else Validasi Gagal / Nilai Tidak Konsisten
        ESP->>ESP: Tolak! Pertahankan Setpoint Terakhir di NVS (Last Known Good)
        ESP->>Broker: Publish .../error (errorCode: "ERR_SETPOINT_INVALID")
        Broker->>Nest: Deliver .../error
        Nest->>DB: Catat riwayat penolakan di audit event
    end
```

---

## 6. Alur Kontrol AUTO dan MANUAL di ESP32

```mermaid
flowchart TD
    Start([Loop Utama ESP32 - 1 Hz]) --> ReadSensors[Baca Sensor Fisik SHT31, AS7341, Water Level]
    ReadSensors --> CheckSensorFresh[Pemeriksaan Integritas & Freshness Sensor]
    
    CheckSensorFresh -- Sensor Rusak / Disconnect --> SafeFailsafe[AKTIFKAN FAILSAFE: Mist OFF, Blower OFF, Fan 20%]
    CheckSensorFresh -- Sensor Normal --> CheckGlobalMode{Operating Mode?}
    
    CheckGlobalMode -- Mode MANUAL --> ExecManual[Jalankan Nilai Manual User dari Memori]
    CheckGlobalMode -- Mode AUTO --> EvalActuatorModes
    
    subgraph Evaluasi AUTO Tertutup di ESP32
        EvalActuatorModes --> CheckWater{Water Level < 20%?}
        CheckWater -- Ya (Bahaya Kering) --> ForceMistOff[Hard Lock: Mist Maker Dipaksa OFF]
        CheckWater -- Tidak (Air Cukup) --> EvalHumidity
        
        EvalHumidity --> CheckRHLo{RH < lower - H_rh?}
        CheckRHLo -- Ya --> TurnMistOn[Mist Maker = ON, Blower = ON]
        CheckRHLo -- Tidak --> CheckRHHi{RH >= target + H_rh?}
        CheckRHHi -- Ya --> TurnMistOff[Mist Maker = OFF, Blower = OFF]
        CheckRHHi -- Tidak --> HoldRH[HOLD: Pertahankan Status Sebelumnya]
        
        ForceMistOff --> EvalTemp
        TurnMistOn --> EvalTemp
        TurnMistOff --> EvalTemp
        HoldRH --> EvalTemp
        
        EvalTemp --> CheckTHi{Suhu > upper + H_temp?}
        CheckTHi -- Ya (Overheat) --> FanOverheat[Intake & Exhaust Fan = 100%]
        CheckTHi -- Tidak --> CheckTLo{Suhu < lower - H_temp?}
        CheckTLo -- Ya (Dingin) --> FanUndercool[Intake & Exhaust Fan = 20%]
        CheckTLo -- Tidak --> FanNormal[Kipas = Setpoint Default Intake/Exhaust]
    end
    
    ExecManual --> ApplyOutput[Terapkan Output GPIO Fisik & PWM]
    FanOverheat --> ApplyOutput
    FanUndercool --> ApplyOutput
    FanNormal --> ApplyOutput
    
    ApplyOutput --> PublishTelemetry[Publish .../data & .../feedback setiap 5s]
    SafeFailsafe --> ApplyOutput
```

---

## 7. Ketahanan Offline & Perilaku Rekoneksi

1. **Independensi Loop Kontrol Fisik:**
   - Loop kendali mikroklimat berjalan pada interval waktu `millis()` (setiap 1.000 ms) **tanpa ketergantungan pada status keterhubungan MQTT atau WiFi**.
   - Reconnect jaringan diatur dalam *non-blocking state machine* (mencoba reconnect setiap 10 detik sekali tanpa fungsi `while delay`).
2. **Ketiadaan / Kehilangan Konfigurasi Saat Booting:**
   - Jika Flash NVS kosong (misal saat pertama kali dinyalakan dari pabrik), ESP32 **wajib memuat konstanta konfigurasi aman default** (Suhu 28°C, RH 85%, Kipas 60%/50%, Mist Maker OFF) dan status mode disetel ke `MANUAL` demi keamanan.
3. **Penerimaan Pesan Retained Saat Reconnect:**
   - Saat koneksi MQTT pulih, broker akan mengirimkan pesan *retained* terakhir untuk `.../setpoint` dan `.../mode`.
   - ESP32 memverifikasi `version` setpoint. Jika `version` retained sama dengan `version` di NVS, ESP32 tidak melakukan penulisan ulang ke flash (mencegah *flash memory wear*).
4. **Pembuangan Perintah Manual Basi (*Stale Manual Commands*):**
   - Topik `.../control` **dilarang menggunakan flag retain**.
   - Setiap pesan kontrol yang membawa timestamp lebih tua dari 15 detik langsung dibuang tanpa dieksekusi.
5. **Kegagalan / Stale Sensor Saat Offline:**
   - Jika sensor I2C tidak merespons selama >30 detik saat offline, ESP32 secara otomatis mengaktifkan status `FAILSAFE_SENSOR_STALE`: mematikan Mist Maker & Blower, serta menjalankan kipas pada kecepatan aman 20%.

---

## 8. Analisis Risiko Keamanan Broker Aktual & Rekomendasi Mitigasi

### 8.1. Risiko Keamanan Konfigurasi Broker Saat Ini
1. **Public Broker Tanpa Enkripsi (Cleartext TCP 1883):**
   - Menggunakan `broker.hivemq.com` port 1883 ([`esp32script.ino:46-47`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L46-L47)). Seluruh telemetri, perintah aktuator, dan konfigurasi setpoint dikirimkan tanpa enkripsi SSL/TLS, rentan terhadap penyadapan (*eavesdropping*) pada jaringan WiFi lokal/publik.
2. **Ketiadaan Autentikasi & Otorisasi:**
   - Tidak ada `username` dan `password` pada firmware.
   - Siapa pun di internet yang mengetahui topik `GerminationChamber/slave1/control` dapat mengirimkan pesan JSON berbahaya untuk menyalakan/mematikan pemanas, kipas, atau mist maker.
3. **Collision Client ID:**
   - Meskipun Client ID diacak ([`esp32script.ino:484-494`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L484-L494)), pada broker publik dengan jutaan pengguna, benturan client ID dapat memutuskan koneksi mikrokontroler sewaktu-waktu.

### 8.2. Rekomendasi Pengamanan Target Arsitektur
1. **Migrasi ke Private MQTT Broker:** Menggunakan instance Eclipse Mosquitto atau EMQX internal (lokal server / container Docker backend) dengan akses terproteksi firewall.
2. **Enkripsi MQTTS (TLS v1.2/1.3 Port 8883):** Seluruh komunikasi ESP32, NestJS, dan Flutter dienkripsi menggunakan sertifikat CA terverifikasi.
3. **Autentikasi Kredensial Per Perangkat:** Setiap modul ESP32 memiliki username/password unik yang dibatasi oleh Access Control List (ACL) sehingga modul `slave1` hanya diizinkan mempublikasikan dan menerima topik `GerminationChamber/slave1/*`.

---

## 9. Catatan Kompatibilitas Sistem yang Ada (*Backward Compatibility*)

Agar migrasi tidak merusak fungsionalitas Flutter dan NestJS yang saat ini telah berjalan:

1. **Preservasi Format Telemetri Utama (`.../data`):**
   - Payload pada `GerminationChamber/{slaveKey}/data` **tetap mempertahankan struktur root `GerminationChamber.{slaveKey}.sensor` dan `.aktuator`** seperti yang diuji di [`MqttPayloadParser`](file:///c:/Test%20flutter/germination_chamber/lib/features/mqtt/services/mqtt_payload_parser.dart) dan [`validateTelemetryPayload`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/dto/telemetry-payload.dto.ts).
   - Penambahan topik `.../feedback` dan `.../status` bersifat komplementer (*additive*) dan tidak merusak listener lama.
2. **Kompatibilitas REST API:**
   - Endpoint `GET/PATCH /api/chambers/:slaveKey/setpoints` dan `GET/POST /api/chambers/:slaveKey/actuators` tetap berfungsi identik bagi aplikasi Flutter.
   - NestJS bertindak sebagai *bridge translator* antara HTTP REST dan topik MQTT baru.

---

## 10. Roadmap Tahapan Migrasi Berdasarkan Dependensi

```
[Tahap 1: Backend MQTT Contract Update]
  ├── Tambahkan MqttService.publish ke topik .../setpoint & .../mode
  └── Buat handler langganan untuk topik .../ack dan .../status
        │
        ▼
[Tahap 2: Firmware ESP32 Non-Blocking Architecture]
  ├── Hapus perulangan blocking connectMQTT() & connectWiFi()
  ├── Terapkan FreeRTOS Task / millis() state machine untuk loop kontrol
  └── Konfigurasi Last Will and Testament (LWT) pada koneksi MQTT
        │
        ▼
[Tahap 3: Implementasi Local Storage & Deserializer di ESP32]
  ├── Integrasikan #include <Preferences.h> untuk menyimpan setpoint & mode
  └── Buat parser JSON untuk topik .../setpoint dan kirim .../ack
        │
        ▼
[Tahap 4: Implementasi Engine AUTO di Firmware]
  ├── Porting logika histeresis & interlock dry-run dari backend ke C++
  ├── Implementasikan status feedback nyata di .../feedback
  └── Uji fungsi failsafe saat kabel sensor dilepas atau air < 20%
        │
        ▼
[Tahap 5: Sinkronisasi Status di UI Flutter]
  ├── Tambahkan badge status sinkronisasi setpoint hardware di UI
  └── Tampilkan alert notifikasi jika ESP32 offline via LWT
```

---

## 11. Kriteria Penerimaan Implementasi (Acceptance Criteria)

1. **AC-1 (Verifikasi Setpoint NVS):** Ketika setpoint diubah di Flutter dan disimpan, ESP32 menerima payload di `.../setpoint`, menyimpannya ke Flash NVS, dan mengirim `.../ack`. Setelah ESP32 direstart tanpa koneksi jaringan, setpoint baru tersebut tetap utuh di memori kerja.
2. **AC-2 (Verifikasi Ketahanan Offline):** Ketika broker MQTT dimatikan atau kabel router dicabut selama 1 jam, loop evaluasi AUTO di ESP32 **tetap berjalan aktif**: kipas merespons fluktuasi suhu, dan Mist Maker merespons kelembaban.
3. **AC-3 (Verifikasi Proteksi Kekeringan Air):** Ketika level air disimulasikan/dibaca < 20%, Mist Maker mati seketika (<500 ms) dan ESP32 mempublikasikan event penolakan ke `.../error` tanpa menunggu perintah backend.
4. **AC-4 (Verifikasi Preservasi Last Known Good):** Jika backend mengirim payload setpoint yang rusak/tidak lengkap, ESP32 menolak payload tersebut, mempublikasikan `.../error`, dan tetap menjalankan setpoint valid sebelumnya tanpa korupsi data.
5. **AC-5 (Verifikasi Failsafe Sensor Stale):** Jika telemetri sensor SHT31 terputus selama >30 detik, ESP32 otomatis mematikan Mist Maker & Blower, serta membatasi kipas ke 20%.

---

## 12. Keputusan yang Belum Ditetapkan & Referensi Kode Sumber

Berikut adalah daftar pertanyaan teknis yang memerlukan konfirmasi sebelum pengkodean firmware:

| No | Topik Keputusan | Pilihan Teknis | Rekomendasi Arsitektur | File / Simbol Referensi |
|---|---|---|---|---|
| 1 | **Struktur Topik Telemetri** | Apakah tetap mempertahankan format nested 4 level atau beralih ke flat JSON per topik? | Pertahankan nested pada `.../data` untuk backward-compatibility Flutter, gunakan flat untuk topik baru (`.../feedback`). | [`MqttPayloadParser.dart:30`](file:///c:/Test%20flutter/germination_chamber/lib/features/mqtt/services/mqtt_payload_parser.dart#L30)<br>[`telemetry-payload.dto.ts:71`](file:///c:/Test%20flutter/germination_chamber/backend/src/mqtt/dto/telemetry-payload.dto.ts#L71) |
| 2 | **Penyimpanan Setpoint Versi** | Apakah menggunakan bilangan bulat monontonik (`version: number`) atau Hash MD5 konfigurasi? | Bilangan bulat monotonik (`version: 1, 2, 3...`) dikelola oleh database MySQL `chamber_setpoints.updated_at` / counter. | [`setpoints.service.ts:243`](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/setpoints.service.ts#L243) |
| 3 | **Batas Waktu Stale Command** | Batas toleransi usia pesan kontrol manual sebelum dibuang oleh ESP32. | 15 detik (dihitung dari `timestamp` payload terhadap internal clock / relative timer). | [`actuators.service.ts:212`](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts#L212) |
| 4 | **Siklus Istirahat Mist Maker** | Apakah siklus `mistOff` dan `blowerDelay` dijalankan secara berkala saat kelembaban belum tercapai? | Dijalankan sebagai timer non-blocking lokal di ESP32 setelah kelembaban masuk rentang toleransi. | [`setpoint.dto.ts:14-15`](file:///c:/Test%20flutter/germination_chamber/backend/src/setpoints/dto/setpoint.dto.ts#L14-L15) |
| 5 | **Identitas Chamber Dinamis** | Mekanisme penggantian identitas `slaveKey` pada firmware ESP32 tanpa kompilasi ulang. | Simpan `slaveKey` di NVS dengan konfigurasi awal melalui Serial Command / Web captive portal saat startup. | [`esp32script.ino:51, 55`](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino#L51) |
