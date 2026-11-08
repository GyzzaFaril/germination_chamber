# Germination Chamber — Implementation Plan

Dokumen ini merupakan panduan implementasi teknis bertahap untuk merealisasikan arsitektur **Edge Automation**, **Supervisory Backend**, **Alarm Management**, dan **Multi-Layer Actuator Guards** sesuai dengan keputusan yang disetujui pada `docs/ARCHITECTURE_DECISION_RECORD.md`.

---

## 1. Urutan Implementasi (Implementation Sequence)

Implementasi dibagi menjadi **4 Fase Bertahap** yang terisolasi dan dapat diuji secara independen:

```mermaid
flowchart TD
    Fase1["Fase 1: Fondasi Backend & Validasi Guard\n- Backend CORS\n- Guard Validasi Kontrol Manual di ActuatorsService\n- Dynamic MQTT Topics di Firmware ESP32"]
    Fase2["Fase 2: Modul Alarms & Notification Backend\n- Pembuatan AlarmsModule, Controller & Service\n- Anomaly Detector Terhubung ke Ingest Telemetri\n- REST API Endpoint Alarms (/api/chambers/:slaveKey/alarms)"]
    Fase3["Fase 3: Integrasi Frontend Flutter\n- Update UI Guard (Disable Climate Switches saat AUTO)\n- Integrasi NotificationController ke REST API Alarm Backend\n- Persistensi Pengaturan Lokal (shared_preferences)"]
    Fase4["Fase 4: Konsolidasi & Pembersihan Technical Debt\n- Konsolidasi Rute Halaman Setpoint & Kontrol ke /control-setpoint\n- Pengujian End-to-End & Regresi Menyeluruh"]

    Fase1 --> Fase2 --> Fase3 --> Fase4
```

---

### Fase 1: Fondasi Backend & Validasi Guard (Paling Kritis)
- **Tugas 1.1 — Konfigurasi CORS Backend:**
  - Menambahkan `app.enableCors()` pada file `backend/src/main.ts` agar API dapat diakses oleh Flutter Web dan client eksternal.
- **Tugas 1.2 — Guard Validasi Kontrol Manual di Backend:**
  - Pada `ActuatorsService.updateActuators()`, tambahkan validasi status `operating_mode`:
    - Jika mode bilik saat ini adalah `auto` dan payload memuat perintah aktuator iklim (`mist_maker`, `blower`, `intakefan`, `exhaustfan`), tolak request dengan `BadRequestException("Aktuator iklim tidak dapat diubah secara manual saat bilik berada dalam mode AUTO")`.
    - Jika payload hanya memuat perintah lampu (`lampu1` s.d. `lampu5`) atau pembaruan `operating_mode`, request diizinkan.
- **Tugas 1.3 — Dinamisasi Topik & JSON Root pada ESP32:**
  - Mengubah deklarasi topik statis pada `esp32script.ino` menjadi buffer dinamis yang dibentuk via fungsi `updateMqttTopics(activeChamberConfig.slaveKey)`.
  - Mengganti string literal `"slave1"` pada root payload telemetri dengan `activeChamberConfig.slaveKey`.
  - Menambahkan guard pada parser kontrol MQTT firmware untuk menolak perintah aktuator iklim jika mode aktif adalah `MODE_AUTO`.

---

### Fase 2: Modul Alarms & Notification Backend
- **Tugas 2.1 — Struktur Modul Alarms di NestJS:**
  - Membuat `backend/src/alarms/dto/alarm.dto.ts`.
  - Membuat `backend/src/alarms/alarms.service.ts` yang mengakses tabel `chamber_alarm_logs`.
  - Membuat `backend/src/alarms/alarms.controller.ts` dengan endpoint:
    - `GET /api/chambers/:slaveKey/alarms` (mengambil riwayat alarm dengan filter `unreadOnly`).
    - `PATCH /api/chambers/:slaveKey/alarms/:id/read` (menandai alarm telah dibaca).
    - `PATCH /api/chambers/:slaveKey/alarms/read-all` (menandai seluruh alarm telah dibaca).
  - Mendaftarkan `AlarmsModule` ke `backend/src/app.module.ts`.
- **Tugas 2.2 — Deteksi Anomali Sensor pada Ingest Telemetri:**
  - Pada `MqttService.handleIncomingMessage()`, setelah menyimpan telemetri ke `chamber_sensor_logs`, panggil fungsi evaluasi anomali pada `AlarmsService`:
    - Level air $< 20\%$ $\rightarrow$ Catat alarm level `critical`: "Level Air Reservoir Kritis (<20%)".
    - Rata-rata suhu di luar batas aman ($<15^\circ\text{C}$ atau $>35^\circ\text{C}$) $\rightarrow$ Catat alarm level `warning`: "Suhu Bilik Melebihi Batas Aman".
    - Flag hardware sensor `isValid == false` $\rightarrow$ Catat alarm level `critical`: "Kegagalan Pembacaan Sensor Hardware".
  - Mekanisme *de-duplication*: Cegah pencatatan alarm berturut-turut untuk anomali yang sama jika insiden sebelumnya belum diselesaikan atau baru tercatat dalam 5 menit terakhir.

---

### Fase 3: Integrasi Frontend Flutter
- **Tugas 3.1 — Penegakan UI Guard pada Mode AUTO:**
  - Pada `ControlSetpointScreen` (`lib/features/control_setpoint/screens/control_setpoint_screen.dart`):
    - Ketika `selectedChamber.isAutoMode` aktif, nonaktifkan *interactive switch/slider* untuk Mist Maker, Blower, Intake Fan, dan Exhaust Fan.
    - Tampilkan lencana/keterangan informatif: *"Aktuator dikendalikan otomatis oleh ESP32 berdasarkan setpoint"*.
    - Pastikan sakelar Lampu 1–5 tetap aktif dan dapat diklik.
- **Tugas 3.2 — Integrasi Pusat Notifikasi ke Backend REST API:**
  - Membuat `AlarmApiService` di Flutter untuk memanggil endpoint `GET /api/chambers/:slaveKey/alarms` dan `PATCH /read`.
  - Memperbarui `NotificationController` di `lib/features/notifications/services/notification_controller.dart` agar memuat data riil dari backend menggantikan `AlarmEvent.initialEvents` (dummy list).
- **Tugas 3.3 — Persistensi Pengaturan Lokal:**
  - Menambahkan dependensi `shared_preferences` ke `pubspec.yaml`.
  - Mengintegrasikan penyimpanan dan pemuatan `ThemeMode`, bahasa, format jam, dan custom host IP pada `SettingsController`.

---

### Fase 4: Konsolidasi & Pembersihan Technical Debt
- **Tugas 4.1 — Konsolidasi Halaman Setpoint & Kontrol:**
  - Mengarahkan menu navigasi dan rute `/device-control` serta `/setpoint` agar beralih ke `/control-setpoint`.
  - Mempensiunkan widget screen lama setelah seluruh pengujian terverifikasi aman.
- **Tugas 4.2 — Pengujian Komprehensif:**
  - Menjalankan seluruh test suite unit, widget, integrasi, dan build pada frontend dan backend.

---

## 2. Dependensi Antarfitur (Feature Dependencies)

```
[Tugas 1.1: Backend CORS]
       │
       ▼
[Tugas 1.2: Backend Control Guard] ──────► [Tugas 3.1: Flutter UI Guard]
       │
       ▼
[Tugas 2.1: AlarmsModule & Service]
       │
       ▼
[Tugas 2.2: Telemetry Ingest Anomaly Trigger]
       │
       ▼
[Tugas 3.2: Flutter Alarm API Integration]
       │
       ▼
[Tugas 3.3: Flutter Settings Persistence]
       │
       ▼
[Tugas 4.1: Konsolidasi Screen] ──────► [Tugas 4.2: End-to-End Regression]
```

- **Fase 2 (Alarm API)** bergantung pada **Fase 1 (Backend Foundation)**.
- **Fase 3 (Flutter Notification Integration)** bergantung pada tersedianya endpoint REST API dari **Fase 2**.
- **Fase 3 (Flutter UI Guard)** selaras dengan aturan backend dari **Tugas 1.2**.

---

## 3. Berkas yang Terdampak (Affected Files)

### Backend NestJS
| File Path | Jenis Perubahan | Deskripsi Perubahan |
| :--- | :---: | :--- |
| `backend/src/main.ts` | Edit | Mengaktifkan `app.enableCors()`. |
| `backend/src/actuators/actuators.service.ts` | Edit | Menambahkan validasi penolakan perintah manual iklim jika bilik dalam mode AUTO. |
| `backend/src/actuators/actuators.service.spec.ts` | Edit | Menambahkan unit test untuk validasi penolakan kontrol iklim saat mode AUTO. |
| `backend/src/mqtt/mqtt.service.ts` | Edit | Memanggil `AlarmsService.evaluateTelemetryAnomalies()` setelah log sensor tersimpan. |
| `backend/src/alarms/alarms.module.ts` | File Baru | Definisi modul Alarms baru. |
| `backend/src/alarms/alarms.service.ts` | File Baru | Logika deteksi anomali, de-duplikasi, query database `chamber_alarm_logs`. |
| `backend/src/alarms/alarms.controller.ts` | File Baru | REST API endpoint `/api/chambers/:slaveKey/alarms`. |
| `backend/src/alarms/alarms.service.spec.ts` | File Baru | Unit test komprehensif untuk `AlarmsService`. |
| `backend/src/alarms/dto/alarm.dto.ts` | File Baru | DTO response dan query parameter alarm. |
| `backend/src/app.module.ts` | Edit | Mendaftarkan `AlarmsModule`. |

### ESP32 Firmware
| File Path | Jenis Perubahan | Deskripsi Perubahan |
| :--- | :---: | :--- |
| `esp32script/esp32script.ino` | Edit | Dinamisasi buffer topik MQTT berbasis `activeChamberConfig.slaveKey`, dinamisasi root JSON, dan guard penolakan perintah kontrol manual iklim saat `operatingMode == MODE_AUTO`. |

### Flutter Application
| File Path | Jenis Perubahan | Deskripsi Perubahan |
| :--- | :---: | :--- |
| `pubspec.yaml` | Edit | Menambahkan package `shared_preferences: ^2.5.4`. |
| `lib/features/control_setpoint/screens/control_setpoint_screen.dart` | Edit | Mengunci/disable sakelar manual Mist Maker, Blower, dan Fan saat mode AUTO, serta menampilkan label status interaktif. |
| `lib/features/notifications/services/alarm_api_service.dart` | File Baru | HTTP client untuk modul Alarm backend. |
| `lib/features/notifications/services/notification_controller.dart` | Edit | Memuat data alarm aktual dari backend dan menyinkronkan status baca. |
| `lib/features/settings/services/settings_controller.dart` | Edit | Persistensi tema, bahasa, dan konfigurasi IP ke storage lokal perangkat. |
| `test/control_setpoint_api_integration_test.dart` | Edit | Verifikasi interaksi disabled state dan penolakan backend. |

---

## 4. Kriteria Keberhasilan (Success Criteria)

1. **CORS & Aksesibilitas:** Backend dapat diakses melalui browser/web tanpa error CORS preflight.
2. **Multi-Layer Actuator Guard:**
   - Ketika bilik dalam mode AUTO, panggilan API `POST /api/chambers/:slaveKey/actuators` dengan field `mist_maker`, `blower`, `intakefan`, atau `exhaustfan` menghasilkan HTTP `400 Bad Request`.
   - Perintah lampu 1–5 pada mode AUTO tetap mengembalikan HTTP `200 OK` dan berhasil dipublikasikan ke broker MQTT.
   - UI Flutter menampilkan switch aktuator iklim dalam keadaan terkunci (disabled) saat mode AUTO.
3. **Penyimpanan Alarm Real-Time:**
   - Telemetri dengan `water_level < 20%` otomatis memicu pembuatan baris baru di tabel `chamber_alarm_logs`.
   - Tidak terjadi banjir (*spam*) pencatatan alarm ganda untuk kondisi anomali yang sama dalam interval berdekatan.
4. **Sinkronisasi Notifikasi:**
   - Halaman `NotificationsScreen` di Flutter menampilkan data alarm riil dari database.
   - Aksi "Tandai Telah Dibaca" di Flutter memperbarui kolom `is_read = 1` di database MySQL.
5. **Persistensi Pengaturan:**
   - Perubahan ThemeMode (Dark/Light) atau Bahasa tetap tersimpan setelah aplikasi Flutter dimatikan dan dibuka kembali.
6. **Zero Regression:**
   - Seluruh 142 test di backend tetap lolos (`npm test`).
   - Seluruh 213 test di Flutter tetap lolos (`flutter test`).
   - Tidak ada error pada `flutter analyze` dan `npm run build`.

---

## 5. Strategi Pengujian (Testing Strategy)

### 5.1 Unit & Integration Testing Backend (Vitest)
- **Actuators Guard Test:**
  - Uji penolakan perintah mist/blower/fan saat `operating_mode == 'auto'` $\rightarrow$ Expect `400 Bad Request`.
  - Uji penerimaan perintah lampu saat `operating_mode == 'auto'` $\rightarrow$ Expect `200 OK`.
  - Uji penerimaan seluruh perintah saat `operating_mode == 'manual'` $\rightarrow$ Expect `200 OK`.
- **Alarms Service Test:**
  - Mock telemetri anomali (air 10%, suhu 40°C) $\rightarrow$ Verifikasi baris `chamber_alarm_logs` terbuat.
  - Uji mekanisme anti-spam de-duplikasi $\rightarrow$ Verifikasi tidak membuat alarm ganda dalam window 5 menit.
  - Uji endpoint controller `GET /alarms` dan `PATCH /read`.

### 5.2 Widget & UI Testing Flutter
- **ControlSetpointScreen UI Guard Test:**
  - Saat mode bilik AUTO: pastikan tombol switch mist maker dan slider fan tidak merespon *tap*.
  - Pastikan switch lampu tetap merespon *tap*.
  - Saat mode bilik MANUAL: pastikan seluruh switch aktif kembali.
- **Alarm & Notification Test:**
  - Mock response REST API alarm $\rightarrow$ Verifikasi badge unread counter dan kartu riwayat alarm ter-render dengan benar.

### 5.3 Static Analysis & Build Verification
- Jalankan `npm run build` di backend untuk menjamin tidak ada kesalahan tipe TypeScript.
- Jalankan `flutter analyze` untuk memastikan tidak ada lint error, dead code, atau warning.

---

## 6. Risiko Implementasi dan Rencana Mitigasi (Risks & Mitigations)

| Risiko | Tingkat Dampak | Probabilitas | Rencana Mitigasi |
| :--- | :---: | :---: | :--- |
| **1. Regresi Test Existing di Backend** | Sedang | Rendah | Buat unit test baru secara spesifik untuk fitur alarm dan guard tanpa mengubah mock pada test existing yang sudah stabil. |
| **2. Banjir Data Alarm (*Log Flooding*)** | Tinggi | Sedang | Pasang mekanisme *cooldown debouncing* (misal: jika jenis alarm yang sama untuk slave yang sama sudah aktif dalam 5 menit terakhir, lewati insert baru). |
| **3. Ketidaksesuaian State Flutter saat Polling** | Sedang | Rendah | Gunakan `ApiResult` yang menangani kegagalan koneksi secara *graceful* tanpa memblokir rendering UI lokal. |
| **4. Keausan NVS pada ESP32** | Rendah | Rendah | Pertahankan algoritma dirty-check dan CRC32 yang sudah terpasang rapi pada `esp32script/chamber_config.h`. |
| **5. Kerusakan Format Tanggal/Zona Waktu pada Alarm** | Sedang | Rendah | Seluruh timestamp di database menggunakan `DATETIME(3)` dalam standar waktu UTC (`ISO 8601`). |

