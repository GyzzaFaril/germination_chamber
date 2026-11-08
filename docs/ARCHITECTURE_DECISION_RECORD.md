# Architecture Decision Record (ADR): Germination Chamber Automation Engine

- **Status:** APPROVED (Disetujui oleh User pada 8 November 2026)
- **Tanggal:** 8 November 2026
- **Pengusul:** Antigravity Engineering Team
- **Dasar Evaluasi:** `docs/SOFTWARE_AUDIT_REPORT.md`
- **Cakupan Sistem:** ESP32 Firmware (`esp32script/`), NestJS Backend (`backend/src/`), Flutter App (`lib/`), Database MySQL (`backend/src/database/migrations/`), Komunikasi MQTT (HiveMQ)

---

## 1. Context & Problem Statement

Pada perancangan awal sistem Germination Chamber, ditemukan duplikasi komponen evaluasi otomasi:
1. Terdapat `auto_evaluator.h` yang aktif dieksekusi di memori ESP32 setiap 5 detik.
2. Terdapat `AutomationEvaluatorService` di server NestJS yang terisolasi (*dormant/orphaned*) dan tidak dipanggil oleh proses mana pun.

Selain itu, belum terdapat batasan yang tegas mengenai:
- Siapa pengendali utama aktuator saat mode AUTO dan MANUAL.
- Apakah backend berhak mengirim perintah kontrol saat bilik berada di mode AUTO.
- Bagaimana arsitektur alarm insiden dan penanganan anomali telemetri.
- Bagaimana mencegah pengguna mengirim perintah manual ke aktuator iklim saat mode AUTO sedang aktif.

---

## 2. Decision Summary (Keputusan yang Disetujui)

Berdasarkan tinjauan arsitektur, telah disetujui keputusan-keputusan berikut:

### 2.1 Adopsi Edge Automation Penuh
- **ESP32 bertindak sebagai pengendali utama (Primary Controller) untuk mode AUTO maupun MANUAL.**
- Evaluasi parameter mikroklimat sensor terhadap setpoint dan penentuan status fisik aktuator dijalankan secara lokal di mikrokontroler ESP32.
- **Backend NestJS bertindak sebagai Supervisory System.**
- **Backend TIDAK MENGIRIM perintah kontrol otomatis ke aktuator ketika chamber berada dalam mode AUTO.** Backend hanya menerbitkan perintah kontrol ke topik MQTT saat pengguna melakukan tindakan manual eksplisit pada mode MANUAL.

### 2.2 Pemisahan Tanggung Jawab Alarm (Separated Alarm Architecture)
- **`AutomationEvaluatorService` tetap dipertahankan dan dipisahkan dari manajemen alarm.** Service ini tidak dihapus, berfungsi sebagai pure deterministic calculation engine dan referensi validasi logika otomasi.
- Dibangun modul terpisah: **`AlarmsModule` dan `AlarmService`** di NestJS yang bertugas:
  1. Menganalisis telemetri masuk untuk mendeteksi anomali kritis (level air $< 20\%$, suhu melebihi batas atas keselamatan, atau sensor *stale*).
  2. Mencatat insiden secara atomik ke tabel `chamber_alarm_logs` di MySQL.
  3. Menyediakan REST API Notification/Alarm bagi frontend Flutter untuk menggantikan data dummy in-memory.

### 2.3 Aturan Validasi Kontrol Manual Multi-Layer
- Aktuator mikroklimat (**Mist Maker, Blower, Intake Fan, Exhaust Fan**) **TIDAK DAPAT** dikontrol secara manual saat bilik berada dalam mode AUTO.
- Kontrol individual per aktuator hanya dapat digunakan saat mode bilik berada dalam **MANUAL**.
- **Lampu (Lampu 1–5)** bersifat independen dan manual-only (dapat dihidupkan/dimatikan kapan saja terlepas dari mode AUTO atau MANUAL bilik).
- **Validasi Wajib Multi-Layer:** Pembatasan ini tidak hanya diterapkan dengan mendisikan elemen UI (disabled state) di Flutter, melainkan **wajib divalidasi dan ditolak secara tegas di sisi Backend ([ActuatorsService](file:///c:/Test%20flutter/germination_chamber/backend/src/actuators/actuators.service.ts)) dan Firmware ESP32 ([esp32script.ino](file:///c:/Test%20flutter/germination_chamber/esp32script/esp32script.ino))** apabila ada payload perintah yang masuk saat mode AUTO.

---

## 3. Current Architecture (Kondisi Eksisting)

Berdasarkan audit menyeluruh terhadap kode lokal, arsitektur eksisting memiliki kondisi sebagai berikut:

```mermaid
flowchart TD
    subgraph ESP32["ESP32 Microcontroller (Edge)"]
        SENS["Sensor Manager (SHT31, AS7341, Water)"]
        EEVAL["Auto Evaluator (auto_evaluator.h)\n- Aktif Tiap 5 Detik\n- Stateful Cooldown & Purge"]
        ACT["Actuator RAM & GPIO Output"]
        NVS["Flash NVS (ChamberConfig CRC32)"]
        
        SENS -->|"Snapshot"| EEVAL
        NVS -.->|"Confirmed Setpoint"| EEVAL
        EEVAL -->|"Update State"| ACT
    end

    subgraph Broker["MQTT Broker (HiveMQ)"]
        TDATA["GerminationChamber/:slaveKey/data"]
        TCTRL["GerminationChamber/:slaveKey/control"]
        TCFG["GerminationChamber/:slaveKey/setpoint"]
        TMODE["GerminationChamber/:slaveKey/mode"]
        TACK["GerminationChamber/:slaveKey/ack"]
    end

    subgraph Backend["NestJS Backend"]
        MSVC["MqttService (Telemetry Subscriber)"]
        DB[(MySQL Database)]
        BEVAL["AutomationEvaluatorService\n(Dipisahkan / Standalone)"]
        ACTSVC["ActuatorsService"]
        SETSVC["SetpointsService"]
    end

    ACT -->|"Publish Telemetry + Actuator Feedback"| TDATA
    TDATA -->|"Ingest"| MSVC
    MSVC -->|"Save Logs & Feedback"| DB
    
    ACTSVC -.->|"Mode Publish (retain)"| TMODE
    TMODE -->|"Receive Mode"| ESP32
    SETSVC -.->|"Setpoint Publish"| TCFG
    TCFG -->|"Receive Setpoint"| ESP32
    ESP32 -->|"Send ACK"| TACK
    TACK -->|"Sync Status DB"| Backend
```

---

## 4. Approved Architecture (Edge Automation & Cloud Supervision)

```mermaid
flowchart LR
    subgraph Edge["ESP32 (Primary Autonomous Controller)"]
        E1["Sensor Sampling (1-5 Hz)"]
        E2["Auto Evaluator (auto_evaluator.h)\n- Primary Microclimate Decision\n- Dry-Run Water Interlock\n- Cooldown & Purge Timers"]
        E3["Hardware Outputs (Relay/PWM)"]
        E4["NVS Persistent Storage"]
        E5["Command Guard:\nTolak Perintah Iklim Manual saat AUTO"]
        E1 --> E2 --> E3
        E4 <--> E2
        E5 -.-> E3
    end

    subgraph Transport["MQTT Transport (HiveMQ)"]
        M1["Telemetry & Actual Feedback (5s)"]
        M2["Setpoint & Mode Sync (QoS 1)"]
        M3["Manual Actuator Commands (QoS 1)"]
        M4["Bidirectional Acknowledgments"]
    end

    subgraph Cloud["NestJS Backend (Supervisory & Storage Plane)"]
        B1["Telemetry Ingestion & Time-Series DB"]
        B2["Setpoint & Mode Versioning Engine"]
        B3["AlarmService (Dedicated Anomaly Detection)\n-> chamber_alarm_logs"]
        B4["ActuatorsService Command Guard:\nReject Climate Commands when AUTO"]
        B5["REST API Endpoints"]
        B6["AutomationEvaluatorService (Preserved / Decoupled)"]
    end

    subgraph Client["Flutter Application"]
        F1["Dashboard & Charts"]
        F2["Unified Control & Setpoint UI\n(Disabled Climate Switches during AUTO)"]
        F3["Alarm & Notification Center (via REST API)"]
    end

    Edge -->|"Publish Sensor & Actual State"| M1
    M1 --> B1
    B1 --> B3
    B3 -->|"Insert Incident"| Cloud
    B5 <--> F1
    F2 -->|"REST API"| B5
    B2 -->|"Publish Config"| M2
    M2 -->|"Receive Config"| Edge
    Edge -->|"Publish ACK"| M4
    M4 -->|"Verify Sync"| B2
    F2 -.->|"Direct MQTT Stream"| M1
```

---

## 5. Perbandingan Edge vs Cloud Automation

| Parameter Penilaian | Edge Automation (Disetujui) | Cloud/Backend Automation | Keputusan & Justifikasi |
| :--- | :--- | :--- | :--- |
| **Ketahanan saat Koneksi Internet Putus (*Network Resilience*)** | **Sangat Tinggi (Otonom):** ESP32 tetap mengatur suhu & kabut secara presisi menggunakan setpoint di NVS. | **Rentan:** Jika Wi-Fi/Internet terputus, aktuator terjebak di status terakhir atau masuk ke failsafe statis. | Disetujui Edge Automation agar bibit tidak mati saat gangguan internet. |
| **Latensi Respon Aktuator** | **< 1 milidetik:** Keputusan diambil langsung di memori RAM chip. | **500 ms – 3000 ms:** Tergantung RTT MQTT broker publik (HiveMQ). | Memungkinkan proteksi dry-run (*low water level*) mematikan mist maker seketika sebelum piezoelektrik terbakar. |
| **Siklus Pewaktuan (Delay & Cooldown)** | **Sangat Akurat:** Dihitung dengan timer internal hardware (`millis()`). | **Kasar & Rawan Jitter:** Terpengaruh fluktuasi latensi jaringan dan antrean event-loop NodeJS. | `blowerDelay` (post-purge kabut) dan `mistOff` membutuhkan ketepatan waktu nyata. |
| **Beban Jaringan & Biaya Broker** | **Rendah:** Hanya mengirim paket telemetri 5 detik sekali. Tidak ada banjir pesan perintah kontrol balik. | **Tinggi:** Setiap telemetri harus dibalas dengan pesan perintah kontrol melalui broker MQTT. | Menghemat kuota data dan mengurangi risiko *message drop* pada broker publik. |
| **Fungsi Service Backend** | `AlarmService` independen bertugas mendeteksi anomali telemetri & insiden. `AutomationEvaluatorService` tetap dipertahankan. | Backend menjadi pengendali aktif tiap detik. | Disetujui pemisahan tanggung jawab (*separation of concerns*). |

---

## 6. Batasan dan Tanggung Jawab Komponen

### 6.1 ESP32 Microcontroller (Edge Controller)
- **Otoritas:** Pengendali utama otomasi dan eksekusi fisik.
- **Tanggung Jawab:**
  1. Melakukan sampling sensor (SHT31, AS7341, Water Level).
  2. Mengeksekusi `auto_evaluator.h` saat `operatingMode == MODE_AUTO`.
  3. Memastikan *hard safety interlock* (mematikan mist maker saat air $<20\%$, menahan post-purge blower, dan menjaga cooldown mist).
  4. Menolak perintah aktuator iklim yang masuk dari MQTT `GerminationChamber/:slaveKey/control` apabila `operatingMode == MODE_AUTO` (kecuali lampu 1–5).
  5. Menerbitkan telemetri sensor dan feedback fisik aktuator setiap 5 detik ke `GerminationChamber/:slaveKey/data`.
  6. Menyimpan setpoint dan mode operasi ke NVS dengan verifikasi CRC32 serta membalas dengan `ACK`.

### 6.2 NestJS Backend (Supervisory System)
- **Otoritas:** Pengawas (*Supervisor*), pengelola konfigurasi, dan pencatat histori.
- **Tanggung Jawab:**
  1. Ingest telemetri dari MQTT ke database MySQL (`chamber_sensor_logs`, `chamber_spectral_logs`, `chamber_actuator_feedback`, `chambers.last_seen_at`).
  2. **Dilarang mengirim perintah kendali otomatis ke MQTT saat bilik dalam mode AUTO.**
  3. Mengelola versioning monotonik setpoint (`config_version`) dan mode (`mode_version`).
  4. Memvalidasi perintah kontrol manual pada endpoint `POST /api/chambers/:slaveKey/actuators`: jika mode bilik adalah AUTO, tolak request update aktuator iklim dengan error `400 Bad Request`.
  5. `AlarmService`: Menganalisis telemetri masuk untuk mendeteksi anomali dan menyimpan ke `chamber_alarm_logs`.
  6. Menyediakan REST API lengkap untuk frontend Flutter.
  7. Mempertahankan `AutomationEvaluatorService` secara mandiri.

### 6.3 Flutter Application (User Interface)
- **Otoritas:** Antarmuka visual dan kontrol pengguna.
- **Tanggung Jawab:**
  1. Menampilkan metrik lingkungan, grafik historis, dan status konektivitas perangkat.
  2. Menyediakan form setpoint dengan proteksi *unsaved changes*.
  3. Saat mode AUTO aktif: mendisikan/mengunci kontrol manual Mist Maker, Blower, Intake Fan, dan Exhaust Fan, serta menampilkan keterangan informatif bahwa aktuator sedang dikendalikan oleh sistem otomatis.
  4. Mengizinkan kontrol bebas untuk Lampu 1–5.
  5. Menghubungkan pusat notifikasi ke REST API `chamber_alarm_logs` di backend.

---

## 7. Desain Topik dan Payload MQTT Dinamis

Topik MQTT dibakukan dengan format hierarkis ter-scope per slave:

```
GerminationChamber/{slaveKey}/{channel}
```

| Kanal (`channel`) | Arah | QoS | Retain | Fungsi |
| :--- | :--- | :---: | :---: | :--- |
| `data` | ESP32 $\rightarrow$ Backend/Flutter | 1 | False | Telemetri sensor berkala (5 detik) + kondisi fisik aktual aktuator. |
| `setpoint` | Backend $\rightarrow$ ESP32 | 1 | False | Target parameter mikroklimat baru. |
| `mode` | Backend $\rightarrow$ ESP32 | 1 | **True** | Mode operasi (`auto` / `manual`) dengan flag retain untuk boot recovery. |
| `control` | Backend $\rightarrow$ ESP32 | 1 | False | Perintah aktuator manual saat mode MANUAL (atau perintah lampu kapan saja). |
| `ack` | ESP32 $\rightarrow$ Backend | 1 | False | Konfirmasi NVS atomik (`SETPOINT_ACK` atau `MODE_ACK`). |

---

## 8. Alur Sinkronisasi Mode Operasi (AUTO / MANUAL Flow)

```mermaid
sequenceDiagram
    autonumber
    actor Pengguna
    participant Flutter as Flutter App
    participant Backend as NestJS Backend (ActuatorsService)
    participant DB as MySQL DB
    participant Broker as MQTT Broker
    participant ESP32 as ESP32 (Firmware)

    Pengguna->>Flutter: Toggle Mode "AUTO"
    Flutter->>Backend: POST /api/chambers/slave1/actuators<br/>{"operating_mode": "auto"}
    Backend->>DB: UPDATE chamber_actuator_commands<br/>SET operating_mode='auto', mode_version=vNext, mode_sync_status='PENDING'
    Backend->>Broker: Publish GerminationChamber/slave1/mode<br/>{"mode":"auto", "version":vNext} (Retain=True)
    Backend-->>Flutter: 200 OK (Status PENDING)
    
    Broker->>ESP32: Message on GerminationChamber/slave1/mode
    ESP32->>ESP32: Validasi Versi & Tulis ke NVS
    ESP32->>ESP32: Update activeChamberConfig.operatingMode = MODE_AUTO
    ESP32->>ESP32: Reset AutoEvaluatorState (timers & last decisions)
    ESP32->>Broker: Publish GerminationChamber/slave1/ack<br/>{"type":"MODE_ACK", "version":vNext, "accepted":true}

    Broker->>Backend: Message on GerminationChamber/slave1/ack
    Backend->>DB: UPDATE chamber_actuator_commands<br/>SET mode_sync_status='IN_SYNC', mode_ack_version=vNext
    Flutter->>Backend: GET /api/chambers/slave1/actuators
    Backend-->>Flutter: 200 OK (mode: auto, sync_status: IN_SYNC)
    Flutter->>Pengguna: Kunci kontrol manual iklim di UI (Disabled)
```

---

## 9. Alur Kontrol Manual & Guard Validasi Multi-Layer

```mermaid
sequenceDiagram
    autonumber
    actor Pengguna
    participant Flutter as Flutter App
    participant Backend as NestJS Backend (ActuatorsService)
    participant Broker as MQTT Broker
    participant ESP32 as ESP32 (Firmware)

    alt Skenario 1: Percobaan Kontrol Manual saat Mode AUTO (Ditolak)
        Pengguna->>Backend: POST /api/chambers/slave1/actuators<br/>{"mist_maker": true}
        Backend->>Backend: Cek operating_mode di DB == 'auto'
        Backend-->>Pengguna: 400 Bad Request<br/>"Aktuator iklim tidak dapat diubah secara manual saat bilik dalam mode AUTO"
    else Skenario 2: Kontrol Lampu saat Mode AUTO (Diizinkan)
        Pengguna->>Backend: POST /api/chambers/slave1/actuators<br/>{"lampu1": true}
        Backend->>Backend: Lampu diizinkan independen
        Backend->>Broker: Publish GerminationChamber/slave1/control {"lampu1": true}
        Broker->>ESP32: Terapkan lampu1=true (Lampu tidak diubah oleh evaluator AUTO)
        Backend-->>Pengguna: 200 OK
    else Skenario 3: Kontrol Manual saat Mode MANUAL (Diizinkan)
        Pengguna->>Backend: POST /api/chambers/slave1/actuators<br/>{"mist_maker": true, "blower": true}
        Backend->>Broker: Publish GerminationChamber/slave1/control
        Broker->>ESP32: Terapkan ke Relay/GPIO
        Backend-->>Pengguna: 200 OK
    end
```

---

## 10. Perilaku Saat Kondisi Terputus dan Failsafe (Offline & Failsafe Behavior)

1. **Broker MQTT atau Internet Terputus:**
   - ESP32 beroperasi penuh secara mandiri (`allowControlWhenMqttDisconnected = true`).
   - Evaluasi otomasi mikroklimat tetap berjalan normal tiap 5 detik di memori RAM dan fisik aktuator.
   - Reconnect Wi-Fi & MQTT berjalan di latar belakang secara non-blocking (*exponential backoff*).
   - Backend mendeteksi hilangnya telemetri jika `last_seen_at > 15s` dan menandai chamber `offline`.
2. **Kegagalan / Anomali Sensor:**
   - Jika data sensor korup, NaN, atau *stale* (>30 detik): ESP32 mengalihkan aktuator ke status aman (*Safe State*: Mist Maker OFF, Blower OFF, Kipas Intake & Exhaust 20%).
3. **Air Habis / Rendah (< 20%):**
   - Interlock keras mematikan Mist Maker seketika, mengizinkan sisa waktu post-purge blower, lalu blower mati.
4. **Blackout Recovery:**
   - ESP32 boot langsung dengan pin relay OFF. Membaca konfigurasi terkonfirmasi dari NVS dan langsung melanjutkan siklus otomasi secara lokal.
