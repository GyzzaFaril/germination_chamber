# KNOWN ISSUES & BLOCKERS — Germination Chamber

Daftar temuan aktual berdasarkan inspeksi kode dan environment lokal per `2026-12-14`:

## ISSUE-01 — [RESOLVED di Tahap 3A] Skema Database Operasional Telah Menerapkan `Migration 006`
- **Resolusi (`2026-12-14`):** Backup penuh (`1.478.836 bytes`) dibuat terlebih dahulu di `backend/backups/`, lalu `006_independent_actuator_modes_and_telemetry.sql` diterapkan melalui `npm run db:migrate` (`6 applied, 0 pending`). Seluruh `7.778` baris `chamber_sensor_logs` utuh, kolom `led_heater_mode`/`fan_mode`, 9 kolom extended feedback, dan tabel `chamber_command_audit_logs` telah aktif.

## ISSUE-02 — [RESOLVED di Tahap 3A] Akun MySQL Runtime `gc_backend` & `setup-db-user.mjs` Aktif
- **Resolusi (`2026-12-14`):** `backend/scripts/setup-db-user.mjs` dilengkapi dan dijalankan atas persetujuan pengguna. Akun `'gc_backend'@'127.0.0.1'` dan `'gc_backend'@'localhost'` telah dibuat dengan hak akses eksklusif `SELECT, INSERT, UPDATE, DELETE ON germination_chamber.*` (DDL & akses `mysql.user` terverifikasi ditolak).

## ISSUE-03 — [RESOLVED di Tahap 3B] Service Mosquitto Windows, Autentikasi, ACL, & Firewall `LocalSubnet` Aktif
- **Resolusi (`2026-12-14`):** File runtime `mosquitto.local.conf`, `acl.conf`, dan `mosquitto.passwd` (`gc_nestjs_backend` & `gc_esp32_slave1`) telah diprovisikan ke `C:\ProgramData\mosquitto\` dan konfigurasi service aktif disalin ke `C:\Program Files\Mosquitto\mosquitto.conf` (`%MOSQUITTO_DIR%\mosquitto.conf`, backup di `mosquitto.conf.default.bak`). Atas persetujuan pengguna, Windows Service `mosquitto` telah diaktifkan (`Running` / `Auto`) pada `0.0.0.0:1883`, profil Wi-Fi aktif disetel ke `Private`, dan aturan Firewall `GerminationChamber - Local Mosquitto MQTT (LocalSubnet Only)` telah diaktifkan serta lulus seluruh uji autentikasi, ACL, dan koneksi live NestJS.

## ISSUE-04 — Kredensial Wi-Fi di `esp32script/secrets.h` Masih Placeholder [HIGH BLOCKER]
- **Bukti:** `esp32script/secrets.h` memiliki `SECRET_WIFI_SSID = "YOUR_LOCAL_WIFI_SSID"` dan `SECRET_MQTT_BROKER = "192.168.0.115"`.
- **Dampak:** ESP32 tidak dapat tersambung ke jaringan Wi-Fi 2.4 GHz lokal (`WL_NO_SSID_AVAIL`) sampai SSID, password Wi-Fi, dan IPv4 laptop terkini (`ipconfig`) diisi lalu di-flash ke ESP32.
- **Perbaikan Minimal:** Isi `SECRET_WIFI_SSID`, `SECRET_WIFI_PASSWORD`, dan `SECRET_MQTT_BROKER` pada `esp32script/secrets.h` sesuai jaringan Wi-Fi 2.4 GHz yang digunakan bersama laptop.

## ISSUE-05 — Physical Output Gate Sengaja Masih `false` (Dry-Run) [SAFETY GATE]
- **Bukti:** `#define ENABLE_PHYSICAL_ACTUATORS false` pada `esp32script/esp32script.ino:60`.
- **Dampak:** Walaupun command diterima ESP32, lolos validasi safety, dan menghasilkan `COMMAND_ACK` (`accepted: true`), fungsi `resolveAppliedActuators()` dan `writeRelayPinSafe()` / `writeFanPwmDuty()` tetap memaksa GPIO 26 (`HIGH`), GPIO 27 (`HIGH`), dan GPIO 18 (`LOW` / `0%`) tetap OFF secara fisik.
- **Perbaikan Minimal:** Uji end-to-end terlebih dahulu dalam mode Dry-Run; hanya ubah menjadi `true` dan flash ulang setelah mendapat persetujuan eksplisit pengguna.
