# CURRENT STATE — Germination Chamber

Tanggal verifikasi: `2026-12-14` (Setelah penyelesaian **Tahap 3A — Database Runtime Readiness** & **Tahap 3B — MQTT Local Broker Readiness**)
Branch aktif: `main` (`HEAD` di commit `e8e2232`)

## 1. Status Perubahan Lokal (Belum Di-commit — Wajib Dipertahankan)
- **Modified (16 file tracked, unstaged):**
  - `backend/.gitignore` (mengabaikan `/backups` & `*.sql.bak`)
  - `backend/package.json` (menambahkan script `db:backup`, `db:setup-user`, dan `db:migrate`)
  - `backend/src/actuators/actuators.service.ts` (sinkronisasi `last_command_id`/`last_command_status` pada per-actuator `MODE_ACK` dan penyelarasan mode `DEFAULT_UNCONFIRMED` dari runtime telemetry)
  - `backend/src/database/local-network-e2e.integration.spec.ts` (`listener 0.0.0.0` & verifikasi `MODE_ACK` -> `APPLIED`)
  - `deploy/mosquitto/mosquitto.local.conf` (`listener 1883 0.0.0.0`, `allow_anonymous false`, ACL & password file)
  - `deploy/mosquitto/acl.conf` (least-privilege ACL `gc_esp32_slave1` & `gc_nestjs_backend` + topic uji terisolasi `GerminationChamber/_broker_test`)
  - `deploy/mosquitto/README.md` (panduan Mosquitto Windows Service `%MOSQUITTO_DIR%\mosquitto.conf` & aturan firewall `LocalSubnet`)
  - `esp32script/mqtt_manager.h` (subscribe eksplisit `QoS 1` pada `/control`, `/setpoint`, `/mode`)
  - `esp32script/secrets.example.h` (template Wi-Fi & IP lokal laptop)
  - `lib/features/control_setpoint/screens/control_setpoint_screen.dart` (tampilan feedback aktual ESP32 & banner Dry-Run dari REST)
  - `lib/features/device_control/models/device_control_state.dart` (getter status aktual vs target perintah & `clearLastCommandStatus`)
  - `lib/features/device_control/screens/device_control_screen.dart` (tampilan feedback aktual ESP32 & banner Dry-Run)
  - `lib/features/device_control/services/device_control_controller.dart` (rollback & error banner otomatis saat REST poll menerima `REJECTED`/`TIMEOUT`)
  - `lib/features/device_control/widgets/device_control_card.dart` (pewarnaan netral untuk status `OFF` / `N/A`)
  - `test/local_rest_deployment_test.dart` (pengujian feedback aktual vs requested & rollback command ditolak)
  - `test/test_auto_evaluator.cpp` (pengujian safety gate fisik & rekoneksi Wi-Fi/MQTT)
- **Untracked:**
  - `backend/scripts/backup-db.mjs` (backup penuh `mysqldump` dengan verifikasi integritas `Dump completed`)
  - `backend/scripts/run-migrations.mjs` (runner migrasi SQL non-destruktif)
  - `backend/scripts/setup-db-user.mjs` (provisi akun least-privilege `gc_backend` DML-only pada `germination_chamber.*`)
  - `deploy/mosquitto/activate-mosquitto-admin.ps1` (aktivasi idempoten service Windows `mosquitto` + aturan Firewall `LocalSubnet`)
  - `docs/ai-context/` (6 dokumen konteks AI)

## 2. Apa yang Sudah Terbukti Berjalan
- **Broker MQTT Lokal Eclipse Mosquitto 2.1.2 Aktif & Siap Penuh (Tahap 3B Selesai):**
  - Windows Service `mosquitto` berjalan (`State: Running`, `StartMode: Auto`, `PathName: "C:\Program Files\Mosquitto\mosquitto.exe" run`) membaca konfigurasi aktif `C:\Program Files\Mosquitto\mosquitto.conf` (sinkron SHA-256 dengan `C:\ProgramData\mosquitto\mosquitto.local.conf`, backup bawaan di `mosquitto.conf.default.bak`).
  - Listener aktif pada `0.0.0.0:1883` (`TCP`), terverifikasi dapat dijangkau melalui loopback `127.0.0.1:1883` (NestJS) maupun IPv4 Wi-Fi laptop saat ini `192.168.2.102:1883` (jaringan `KOS LANTAI 3`, profil `Private`).
  - Autentikasi wajib (`allow_anonymous false`) menggunakan `C:\ProgramData\mosquitto\mosquitto.passwd` (`gc_nestjs_backend` & `gc_esp32_slave1`) dan isolasi topic `C:\ProgramData\mosquitto\acl.conf` terbukti menolak koneksi anonim, password salah, serta publish silang/forged.
  - Aturan Windows Firewall `GerminationChamber - Local Mosquitto MQTT (LocalSubnet Only)` aktif (`Inbound`, `Allow`, `TCP 1883`, `Profile: Private`, `RemoteAddress: LocalSubnet`).
  - Koneksi live NestJS `AppModule` ke `mqtt://127.0.0.1:1883` (`MqttService.isConnected() = true`, subscribe `GerminationChamber/+/data` & `GerminationChamber/+/ack`) dan MySQL `8.0.46` (`DatabaseService.checkHealth()` `ok`) terbukti berjalan bersamaan.
- **Database Operasional MySQL 8.0.46 Siap Penuh (Tahap 3A Selesai):**
  - Backup pra-migrasi terverifikasi di `backend/backups/germination_chamber_pre_006_20261214_085403.sql` (`1.478.836 bytes`, gitignored).
  - Akun least-privilege `'gc_backend'@'127.0.0.1'` dan `'gc_backend'@'localhost'` aktif dengan hak akses eksklusif `SELECT, INSERT, UPDATE, DELETE ON germination_chamber.*` (akses DDL & `mysql.user` terbukti ditolak).
  - Seluruh migrasi `001`–`006` (`006_independent_actuator_modes_and_telemetry.sql`) telah diterapkan pada `germination_chamber` (`6 applied, 0 pending`) tanpa kehilangan data (`7.778` baris `chamber_sensor_logs` utuh).
- **Kontrak Software Jalur Aktuator (Teruji Otomatis):**
  - C++ Host Tests: `test_auto_evaluator` (`95/95` PASS), `test_chamber_config` (`62/62` PASS).
  - NestJS Vitest Suites: `88/88` PASS (Tahap 3A) & `mqtt.service.spec.ts` + `local-network-e2e.integration.spec.ts` (`48/48` PASS di Tahap 3B).
  - Flutter REST & Firmware v2 Actuator Tests: `30/30` test PASS.

## 3. Apa yang Menghalangi Gerakan Aktuator Fisik Saat Ini
1. **Kredensial Wi-Fi & IP Broker di `esp32script/secrets.h` Belum Disesuaikan & Di-flash:** `esp32script/secrets.h` masih berisi placeholder `SECRET_WIFI_SSID = "YOUR_LOCAL_WIFI_SSID"` dan IP lama `192.168.0.115` (IP Wi-Fi laptop saat ini pada `KOS LANTAI 3` adalah `192.168.2.102`).
2. **Safety Gate Firmware Masih Dry-Run:** `#define ENABLE_PHYSICAL_ACTUATORS false` di `esp32script/esp32script.ino:60` sengaja menahan seluruh GPIO aktuator pada kondisi OFF/0%.
