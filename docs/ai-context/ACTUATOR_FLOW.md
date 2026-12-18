# ACTUATOR FLOW — End-to-End Command, ACK, GPIO, & Feedback

## 1. Kontrak Topik MQTT & ACL (`deploy/mosquitto/acl.conf`)
| Topik | Publisher | Subscriber | QoS | Retain | Fungsi |
|---|---|---|---:|---|---|
| `GerminationChamber/{slaveKey}/mode` | NestJS (`gc_nestjs_backend`) | ESP32 (`gc_esp32_slave1`) | `1` | `true` (global) / `false` (per-aktuator) | Ubah mode `AUTO`/`MANUAL` global atau individual |
| `GerminationChamber/{slaveKey}/control` | NestJS (`gc_nestjs_backend`) | ESP32 (`gc_esp32_slave1`) | `1` | `false` | Perintah manual aktuator (`mist_maker`, `led_heater`, `fan`) |
| `GerminationChamber/{slaveKey}/setpoint` | NestJS (`gc_nestjs_backend`) | ESP32 (`gc_esp32_slave1`) | `1` | `true` | Sinkronisasi parameter setpoint & timer safety |
| `GerminationChamber/{slaveKey}/ack` | ESP32 (`gc_esp32_slave1`) | NestJS (`gc_nestjs_backend`) | `0` (PubSubClient publish) | `false` | `MODE_ACK`, `COMMAND_ACK`, `SETPOINT_ACK` |
| `GerminationChamber/{slaveKey}/data` | ESP32 (`gc_esp32_slave1`) | NestJS (`gc_nestjs_backend`) | `0` (PubSubClient publish) | `false` | Telemetri sensor + feedback aktuator aktual & requested tiap 5 detik |

## 2. Alur Perubahan Mode Independen (`AUTO` ↔ `MANUAL`)
1. **Flutter:** `DeviceControlController.setMistMakerMode` / `setLedHeaterMode` / `setFanMode` (`device_control_controller.dart:350-452`) menghasilkan `command_id` (`1..39` karakter) dan mengirim `POST /api/chambers/slave1/actuators` berisi `{ "command_id": "...", "actuator": "mist_maker"|"led_heater"|"fan", "mode": "auto"|"manual" }`. Khusus Fan `AUTO → MANUAL`, target lokal langsung di-set ke `0%`.
2. **NestJS:** `ActuatorsService.updateActuators` (`actuators.service.ts:831-989`) menaikkan `mode_version` secara monotonik, menyimpan status `PENDING` ke MySQL, dan mempublikasikan `{ command_id, slaveKey, actuator, mode: "AUTO"|"MANUAL", version, timestamp }` ke `GerminationChamber/slave1/mode`.
3. **ESP32:** `handleModeMessage` (`esp32script.ino:493-573`) memvalidasi payload via `parseAndValidateActuatorModePayload` (`chamber_config.h:711-850`), memperbarui **hanya** mode aktuator terkait di NVS (dengan CRC32 read-back), memanggil `resetActuatorForModeTransition` (`auto_evaluator.h:190-213` — Fan `AUTO → MANUAL` wajib `0%`, Mist Maker/LED Heater `false`, timer cooldown Mist Maker tetap utuh), mengevaluasi output, lalu mengirim `MODE_ACK` (`mqtt_manager.h:204-253`).
4. **Rekonsiliasi ACK:** `ActuatorsService.handleModeAck` (`actuators.service.ts:411-534`) mengubah `mode_sync_status = 'IN_SYNC'` dan `last_command_status = 'APPLIED'` (atau `'REJECTED'` bila gagal).

## 3. Alur Perintah Manual (`ON`/`OFF` & Fan PWM `0–100%`)
1. **Flutter:**
   - Mist Maker: `setMistMaker` → `{ command_id, actuator: "mist_maker", value: true|false }`
   - LED Heater: `setLedHeater` → `{ command_id, actuator: "led_heater", value: true|false }`
   - Fan Group: `setFanSpeed` → `{ command_id, actuator: "fan", value: 0..100 }`
2. **NestJS:** `ActuatorsService.updateActuators` (`actuators.service.ts:740-847, 990-1080`) menolak `command_id` duplikat, menolak perintah manual jika aktuator target masih `AUTO`, menyimpan `last_command_status = 'PENDING'`, dan mempublikasikan `{ command_id, actuator, value }` ke `GerminationChamber/slave1/control`.
3. **ESP32:** `handleControlMessage` (`esp32script.ino:384-449`):
   - Validasi format & rentang (`parseAndValidateCommandPayload`, `chamber_config.h:857-951`).
   - Tolak duplikat `command_id` via `g_commandDeduplicator` (`chamber_config.h:145-179`).
   - Evaluasi kebijakan safety via `evaluateManualCommandPolicy` (`auto_evaluator.h:605-667`): tolak jika aktuator masih `AUTO`, jika LED Heater `ON` saat overtemp/sensor invalid/cooling-dehumidifying aktif, jika Mist Maker `ON` saat sensor invalid/cooldown aktif, atau jika Fan `< 100%` saat overtemp.
   - Simpan ke `g_manualTargets`, jalankan `evaluateChamberControl`, panggil `applyPhysicalOutputs(g_latestDecision.targets)` (`esp32script.ino:245-253`), dan kirim `COMMAND_ACK` (`mqtt_manager.h:255-284`).
4. **GPIO Gate (`esp32script.ino:166-183, 245-253`):**
   - `g_requestedActuators = targets` (selalu mencerminkan hasil kontrol).
   - `g_activeActuators = resolveAppliedActuators(targets, ENABLE_PHYSICAL_ACTUATORS)`: saat `ENABLE_PHYSICAL_ACTUATORS == false`, `g_activeActuators` dipaksa `{false, false, 0}` dan pin fisik dipertahankan OFF (`HIGH` untuk relay Active-LOW GPIO26/27, `LOW` untuk MOSFET PWM GPIO18).
5. **Feedback ke Flutter:** Telemetri `/data` mengirim `actuator` (kondisi fisik aktual `g_activeActuators`) secara terpisah dari `actuator_requested` (`g_requestedActuators`) dan `controller.physical_outputs_enabled`. Kolom `VALUE` di `DeviceControlScreen` & `ControlSetpointScreen` menampilkan feedback aktual (`OFF`/`0 %` saat Dry-Run), bukan sekadar nilai target yang diminta.
