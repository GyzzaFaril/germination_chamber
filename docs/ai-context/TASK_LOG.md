# TASK LOG — Germination Chamber Directed Refactor

## [2026-12-14] Tahap 0, Tahap 1, & Tahap 2 — Project Baseline, Audit Kontrol Aktuator, & Dokumentasi Konteks AI
- **Status:** Selesai (Read-Only terhadap source code firmware, backend, dan Flutter).
- **Pekerjaan yang Dilakukan:**
  1. Memverifikasi branch `main` (`e8e2232`) dan mengamankan seluruh perubahan lokal (`14` file modified + folder untracked `backend/scripts/`) tanpa reset, overwrite, atau commit.
  2. Mengaudit jalur kontrol 3 aktuator (`Mist Maker` GPIO 26, `LED Heater` GPIO 27, `Fan Group` PWM GPIO 18) dari UI Flutter (`DeviceControlScreen` & `ControlSetpointScreen`) → REST NestJS (`ActuatorsController` / `ActuatorsService`) → MQTT Mosquitto (`/mode`, `/control`, `/ack`, `/data`) → Firmware ESP32 (`esp32script.ino`, `mqtt_manager.h`, `chamber_config.h`, `auto_evaluator.h`).
  3. Mengidentifikasi 5 penghambat aktual menuju penggerakan hardware fisik (`ISSUE-01` s/d `ISSUE-05` di `KNOWN_ISSUES.md`).
  4. Menjalankan pengujian otomatis terarah tanpa menyentuh database operasional atau mengaktifkan GPIO fisik:
     - C++ Host Tests: `test_auto_evaluator` (`95/95` PASS), `test_chamber_config` (`62/62` PASS).
     - NestJS Vitest + Live User-Space Mosquitto `2.1.2` E2E: `actuators.service.spec.ts` (`30/30`), `mode-sync.integration.spec.ts` (`14/14`), `local-network-e2e.integration.spec.ts` (`3/3`) → total `47/47` PASS.
     - Status Migrasi DB Operasional (`npm run db:migrate -- --status`): `5 applied` (`001`–`005`), `1 pending` (`006`).
     - Flutter Tests: `actuator_api_service_test.dart`, `firmware_v2_flutter_integration_test.dart`, `local_rest_deployment_test.dart` → total `30/30` PASS.
  5. Membuat paket dokumentasi konteks AI di `docs/ai-context/` (`CURRENT_STATE.md`, `ARCHITECTURE.md`, `ACTUATOR_FLOW.md`, `HARDWARE_REFERENCE.md`, `KNOWN_ISSUES.md`, `TASK_LOG.md`).
- **Langkah Berikutnya (Menunggu Instruksi Pengguna):**
  - Lanjut ke Tahap 3A (Database Runtime Readiness).

## [2026-12-14] Tahap 3A — Database Runtime Readiness
- **Status:** Selesai & Terverifikasi.
- **Pekerjaan yang Dilakukan:**
  1. Memverifikasi kompatibilitas DDL operasional (`chambers`, `chamber_actuator_commands`, `chamber_actuator_feedback`, `_migrations`) terhadap Migration `006`.
  2. Melengkapi `backend/scripts/setup-db-user.mjs`, menambahkan `backend/scripts/backup-db.mjs`, memperbarui `backend/package.json` (`db:backup`, `db:setup-user`), dan mengabaikan `/backups` di `backend/.gitignore`.
  3. Membuat backup penuh `backend/backups/germination_chamber_pre_006_20261214_085403.sql` (`1.478.836 bytes`, `Dump completed`).
  4. Atas persetujuan eksplisit pengguna, memprovisikan `'gc_backend'@'127.0.0.1'` & `'gc_backend'@'localhost'` (`SELECT, INSERT, UPDATE, DELETE ON germination_chamber.*`) serta menerapkan `006_independent_actuator_modes_and_telemetry.sql` (`6 applied, 0 pending`, `7.778` baris sensor utuh).
  5. Memverifikasi penolakan hak akses DDL/`mysql.user`, koneksi live NestJS (`DatabaseService.checkHealth()`), pembacaan endpoint operasional (`GET /telemetry/latest`, `GET /actuators`), penulisan DML `gc_backend` (telemetri v2 + `POST /actuators` + `chamber_command_audit_logs`), serta 4 suite Vitest (`88/88` PASS).
- **Penghambat Berikutnya (Menunggu Instruksi Tahap Berikutnya):**
  1. Provisi & aktivasi service Windows `mosquitto` (`C:\ProgramData\mosquitto\`) + aturan Firewall `TCP 1883` (`LocalSubnet`).
  2. Pengisian kredensial Wi-Fi 2.4 GHz & IP lokal laptop di `esp32script/secrets.h` serta uji Dry-Run ESP32 (`ENABLE_PHYSICAL_ACTUATORS = false`).
  3. Aktivasi `#define ENABLE_PHYSICAL_ACTUATORS true` setelah mendapat persetujuan terpisah.

## [2026-12-14] Tahap 3B — MQTT Local Broker Readiness
- **Status:** Selesai & Terverifikasi.
- **Pekerjaan yang Dilakukan:**
  1. Mengaudit instalasi Eclipse Mosquitto `2.1.2` (`C:\Program Files\Mosquitto\`), Windows Service `mosquitto`, aturan firewall lama yang terkunci ke subnet `192.168.43.0/24`, dan IPv4 Wi-Fi laptop saat ini (`192.168.2.102` pada SSID `KOS LANTAI 3`).
  2. Menyiapkan konfigurasi jaringan fleksibel `listener 1883 0.0.0.0`, `allow_anonymous false`, `C:\ProgramData\mosquitto\acl.conf` (termasuk topic uji terisolasi `GerminationChamber/_broker_test` khusus `gc_nestjs_backend`), serta `C:\ProgramData\mosquitto\mosquitto.passwd` (`gc_nestjs_backend` & `gc_esp32_slave1` tanpa mencetak secret).
  3. Atas persetujuan eksplisit pengguna melalui UAC Administrator (`deploy/mosquitto/activate-mosquitto-admin.ps1`), memperketat ACL NTFS `mosquitto.passwd`, menyalin konfigurasi aktif ke `%MOSQUITTO_DIR%\mosquitto.conf` (`C:\Program Files\Mosquitto\mosquitto.conf`, backup `mosquitto.conf.default.bak`), mengubah profil Wi-Fi aktif ke `Private`, menambahkan aturan Windows Firewall `GerminationChamber - Local Mosquitto MQTT (LocalSubnet Only)` (`TCP 1883`, `Private`, `LocalSubnet`), dan menghidupkan service `mosquitto` (`Running` / `Auto`).
  4. Menjalankan dan meluluskan seluruh 7 pengujian verifikasi: validasi konfigurasi, listener `0.0.0.0:1883` (`127.0.0.1` & `192.168.2.102`), autentikasi MQTT, isolasi ACL pub/sub, koneksi live NestJS `AppModule` + Vitest (`48/48` PASS), round-trip topic terisolasi `GerminationChamber/_broker_test`, serta integritas MySQL (`7.778` baris sensor utuh) dan kode sumber (`ENABLE_PHYSICAL_ACTUATORS = false`).
- **Penghambat Berikutnya (Menunggu Instruksi Tahap Berikutnya):**
  1. Menyesuaikan SSID, password Wi-Fi 2.4 GHz, dan IP broker (`SECRET_MQTT_BROKER`) pada `esp32script/secrets.h`, lalu melakukan kompilasi/flash ESP32 untuk uji integrasi Dry-Run (`ENABLE_PHYSICAL_ACTUATORS = false`).
  2. Aktivasi aktuator fisik (`#define ENABLE_PHYSICAL_ACTUATORS true`) hanya setelah uji Dry-Run berhasil dan disetujui secara eksplisit oleh pengguna.
