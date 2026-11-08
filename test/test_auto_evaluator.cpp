#include <iostream>
#include <cassert>
#include <cmath>
#include <cstring>
#include "../esp32script/auto_evaluator.h"

static int g_tests_run = 0;
static int g_tests_passed = 0;

#define ASSERT_TEST(cond, msg) do { \
  g_tests_run++; \
  if (!(cond)) { \
    std::cerr << "FAIL: " << msg << " (Line " << __LINE__ << ")" << std::endl; \
  } else { \
    g_tests_passed++; \
    std::cout << "PASS: " << msg << std::endl; \
  } \
} while(0)

// Helper untuk membuat konfigurasi terkonfirmasi valid
ChamberConfig getValidConfirmedConfig() {
  ChamberConfig cfg = getDefaultChamberConfig();
  cfg.status = CONFIG_STATUS_CONFIRMED;
  cfg.operatingMode = MODE_AUTO;
  cfg.configVersion = 100;
  cfg.modeVersion = 10;
  cfg.tempLower = 25.0f;
  cfg.tempSetpoint = 28.0f;
  cfg.tempUpper = 30.0f;
  cfg.humidityLower = 80.0f;
  cfg.humiditySetpoint = 85.0f;
  cfg.humidityUpper = 90.0f;
  cfg.intakeFanSpeed = 50;
  cfg.exhaustFanSpeed = 45;
  cfg.blowerDelay = 60; // 60 detik
  cfg.mistOff = 50;     // 50 detik
  return cfg;
}

// Helper untuk membuat snapshot sensor valid
AutoSensorSnapshot getValidSensorSnapshot(uint32_t nowMs = 100000U) {
  AutoSensorSnapshot s;
  s.tempAvg = 28.0f;
  s.humidityAvg = 85.0f;
  s.waterLevel = 80;
  s.timestampMs = nowMs;
  s.isValid = true;
  return s;
}

// Helper untuk aktuator awal (semua mati, lampu manual dipertahankan)
AutoActuatorTargets getInitialActuators() {
  AutoActuatorTargets a;
  a.mistMaker = false;
  a.blower = false;
  a.intakeFan = 0;
  a.exhaustFan = 0;
  a.lampu1 = true;
  a.lampu2 = false;
  a.lampu3 = false;
  a.lampu4 = false;
  a.lampu5 = false;
  return a;
}

// =============================================================================
// SKENARIO 1: SUHU NAIK MELEWATI BATAS ATAS, KIPAS MERESPONS, LALU SUHU TURUN
// MELEWATI AMBANG PELEPASAN
// =============================================================================
void test_sequence_1_temperature_rise_and_release() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 1.1: Suhu awal normal 28.0°C -> Kipas beroperasi pada setpoint default (50% & 45%)
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.tempAvg = 28.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 50, "Seq 1.1: Suhu normal 28C sets intakeFan to 50%");
  ASSERT_TEST(res.targets.exhaustFan == 45, "Seq 1.1: Suhu normal 28C sets exhaustFan to 45%");
  current = res.targets;

  // 1.2: Suhu naik ke 30.4°C (di bawah ambang pemicu overheat 30.5°C) -> Kipas tetap 50%
  now += 5000U;
  s.timestampMs = now;
  s.tempAvg = 30.4f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 50, "Seq 1.2: Suhu 30.4C (<= 30.5C) kipas tetap setpoint 50%");
  current = res.targets;

  // 1.3: Suhu naik ke 30.6°C (> 30.5°C) -> Pemicu Overheat teraktivasi! Kipas 100%
  now += 5000U;
  s.timestampMs = now;
  s.tempAvg = 30.6f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 100, "Seq 1.3: Suhu 30.6C (> 30.5C) pemicu overheat intakeFan 100%");
  ASSERT_TEST(res.targets.exhaustFan == 100, "Seq 1.3: Suhu 30.6C (> 30.5C) exhaustFan 100%");
  current = res.targets;

  // 1.4: Suhu mendingin ke 30.3°C (di bawah pemicu 30.5°C, tapi di atas ambang pelepasan 30.0°C) -> Tetap 100%
  now += 5000U;
  s.timestampMs = now;
  s.tempAvg = 30.3f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 100, "Seq 1.4: Suhu 30.3C (> ambang pelepasan 30.0C) kipas ditahan di 100%");
  current = res.targets;

  // 1.5: Suhu mendingin ke 30.0°C (mencapai ambang pelepasan <= 30.0°C) -> Kipas lepas ke normal 50%
  now += 5000U;
  s.timestampMs = now;
  s.tempAvg = 30.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 50, "Seq 1.5: Suhu 30.0C (lepas ambang pelepasan) kembali ke setpoint 50%");
  ASSERT_TEST(res.targets.exhaustFan == 45, "Seq 1.5: Suhu 30.0C exhaustFan kembali ke setpoint 45%");
  current = res.targets;

  // 1.6: Suhu terus mendingin ke 28.0°C -> Tetap normal
  now += 5000U;
  s.timestampMs = now;
  s.tempAvg = 28.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 50, "Seq 1.6: Suhu 28.0C stabil di 50%");
}

// =============================================================================
// SKENARIO 2: SUHU BERFLUKTUASI DI SEKITAR BATAS DAN TIDAK MENYEBABKAN SWITCHING
// BERULANG (ANTI-FLAPPING)
// =============================================================================
void test_sequence_2_temperature_fluctuation_no_flapping() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 2.1: Picu Overheat pada 30.6°C
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.tempAvg = 30.6f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 100, "Seq 2.1: Overheat terpicu pada 30.6C");
  current = res.targets;

  // 2.2: Fluktuasi ke 30.4°C -> Harus tetap 100%
  now += 2000U; s.timestampMs = now; s.tempAvg = 30.4f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 100, "Seq 2.2: Fluktuasi 30.4C kipas tetap 100%");
  current = res.targets;

  // 2.3: Fluktuasi naik lagi ke 30.5°C -> Harus tetap 100%
  now += 2000U; s.timestampMs = now; s.tempAvg = 30.5f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 100, "Seq 2.3: Fluktuasi 30.5C kipas tetap 100%");
  current = res.targets;

  // 2.4: Fluktuasi turun ke 30.2°C -> Harus tetap 100%
  now += 2000U; s.timestampMs = now; s.tempAvg = 30.2f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 100, "Seq 2.4: Fluktuasi 30.2C kipas tetap 100%");
  current = res.targets;

  // 2.5: Turun ke 29.8°C (melewati ambang pelepasan 30.0°C) -> Lepas ke setpoint 50%
  now += 2000U; s.timestampMs = now; s.tempAvg = 29.8f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 50, "Seq 2.5: Suhu 29.8C lepas dari overheat ke 50%");
  current = res.targets;

  // 2.6: Fluktuasi naik ke 30.2°C (di bawah pemicu 30.5°C) -> TIDAK BOLEH re-trigger overheat! Kipas tetap 50%
  now += 2000U; s.timestampMs = now; s.tempAvg = 30.2f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 50, "Seq 2.6: Suhu 30.2C tidak memicu overheat ulang (anti-flapping)");
}

// =============================================================================
// SKENARIO 3: KELEMBAPAN TURUN SEHINGGA MIST MAKER AKTIF, KEMUDIAN MENCAPAI
// BATAS BERHENTI
// =============================================================================
void test_sequence_3_humidity_drop_and_target_shutoff() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 3.1: RH awal 85% (normal) -> Mist OFF, Blower OFF
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.humidityAvg = 85.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 3.1: RH 85% Mist Maker OFF");
  ASSERT_TEST(res.targets.blower == false, "Seq 3.1: RH 85% Blower OFF");
  current = res.targets;

  // 3.2: RH turun ke 77.0% (< humidityLower - 2.0 = 78.0%) -> Mist ON & Blower ON
  now += 5000U; s.timestampMs = now; s.humidityAvg = 77.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 3.2: RH 77.0% (<78.0%) Mist Maker ON");
  ASSERT_TEST(res.targets.blower == true, "Seq 3.2: Blower sinkron ON dengan Mist");
  current = res.targets;

  // 3.3: RH naik ke 82.0% (dalam deadband 78% s.d. 87%) -> Status HOLD, Mist tetap ON
  now += 5000U; s.timestampMs = now; s.humidityAvg = 82.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 3.3: RH 82.0% dalam deadband Mist tetap ON (HOLD)");
  current = res.targets;

  // 3.4: RH mencapai 87.0% (>= humiditySetpoint + 2.0 = 87.0%) -> Mist OFF, Blower post-purge
  now += 5000U; s.timestampMs = now; s.humidityAvg = 87.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 3.4: RH 87.0% target tercapai Mist Maker OFF");
  ASSERT_TEST(res.targets.blower == true, "Seq 3.4: Blower tetap ON untuk sirkulasi post-purge");
}

// =============================================================================
// SKENARIO 4: LEVEL AIR TURUN KETIKA MIST MAKER AKTIF (PROTEKSI KERING)
// =============================================================================
void test_sequence_4_water_level_drop_during_mist() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 4.1: Nyalakan Mist Maker pada RH 70.0% dengan air 80%
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.humidityAvg = 70.0f;
  s.waterLevel = 80;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 4.1: Mist Maker aktif pada air 80%");
  current = res.targets;

  // 4.2: Level air turun ke 15% (< 20% ambang batas keselamatan) -> Mist Maker WAJIB OFF seketika
  now += 5000U; s.timestampMs = now; s.waterLevel = 15;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 4.2: Level air 15% memaksa Mist Maker OFF (Interlock Kering)");
  ASSERT_TEST(res.status == AUTO_STATUS_FAILSAFE_LOW_WATER, "Seq 4.2: Status FAILSAFE_LOW_WATER");
  current = res.targets;

  // 4.3: Air diisi ulang ke 80% pada 10 detik kemudian (cooldown mistOff 50s belum selesai) -> Mist Maker TETAP OFF
  now += 10000U; s.timestampMs = now; s.waterLevel = 80;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 4.3: Mist Maker ditahan OFF oleh mistOff cooldown pasca air terisi");
  current = res.targets;

  // 4.4: 55 detik kemudian (> 50s cooldown) -> Mist Maker baru diizinkan menyala kembali
  now += 45000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 4.4: Mist Maker menyala kembali setelah cooldown mistOff terpenuhi");
}

// =============================================================================
// SKENARIO 5: MIST MAKER BERHENTI DAN BLOWER MENJALANKAN POST-PURGE
// =============================================================================
void test_sequence_5_mist_stop_and_blower_post_purge() {
  ChamberConfig cfg = getValidConfirmedConfig();
  cfg.blowerDelay = 60; // 60 detik post-purge
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 5.1: Nyalakan Mist Maker pada t=100.000ms
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.humidityAvg = 70.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true && res.targets.blower == true, "Seq 5.1: Mist & Blower ON");
  current = res.targets;

  // 5.2: Matikan Mist Maker pada t=110.000ms (RH=88%) -> Blower harus tetap ON
  now = 110000U; s.timestampMs = now; s.humidityAvg = 88.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 5.2: Mist Maker OFF pada target RH");
  ASSERT_TEST(res.targets.blower == true, "Seq 5.2: Blower post-purge aktif pada t=110.000ms");
  current = res.targets;

  // 5.3: Pada t=140.000ms (30s kemudian, masih di dalam 60s) -> Blower masih ON
  now = 140000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.blower == true, "Seq 5.3: Blower masih ON pada 30s post-purge");
  current = res.targets;

  // 5.4: Pada t=171.000ms (61s kemudian, > 60s) -> Blower harus MATI
  now = 171000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.blower == false, "Seq 5.4: Blower OFF setelah blowerDelay 60s berakhir");
}

// =============================================================================
// SKENARIO 6: TIMER MIST-OFF MENCEGAH AKTIVASI ULANG SEBELUM WAKTUNYA
// =============================================================================
void test_sequence_6_mist_off_cooldown_prevent_retrigger() {
  ChamberConfig cfg = getValidConfirmedConfig();
  cfg.mistOff = 50; // 50 detik cooldown
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 6.1: Nyalakan lalu matikan Mist Maker pada t=110.000ms
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.humidityAvg = 70.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  current = res.targets;

  now = 110000U; s.timestampMs = now; s.humidityAvg = 88.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 6.1: Mist Maker dimatikan pada t=110.000ms");
  current = res.targets;

  // 6.2: Pada t=120.000ms (10s pasca mati), RH mendadak anjlok ke 60% -> Mist TIDAK BOLEH ON!
  now = 120000U; s.timestampMs = now; s.humidityAvg = 60.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 6.2: RH 60% ditolak ON karena cooldown 10s < 50s");
  current = res.targets;

  // 6.3: Pada t=150.000ms (40s pasca mati), RH masih 60% -> Mist MASIH TIDAK BOLEH ON
  now = 150000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 6.3: Cooldown 40s < 50s tetap menahan Mist Maker OFF");
  current = res.targets;

  // 6.4: Pada t=161.000ms (51s pasca mati, > 50s) -> Mist baru boleh ON
  now = 161000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 6.4: Mist Maker ON setelah mistOff 50s terpenuhi");
}

// =============================================================================
// SKENARIO 7: SENSOR MENJADI TIDAK VALID KETIKA KONTROL SEDANG BERJALAN
// =============================================================================
void test_sequence_7_sensor_invalid_during_run() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 7.1: Kontrol berjalan normal: Mist ON, Blower ON, Kipas 50%
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.humidityAvg = 70.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 7.1: Mist ON dalam kontrol normal");
  current = res.targets;

  // 7.2: Sensor rusak di tengah jalan (isValid = false) -> Failsafe shut-off
  now += 5000U; s.timestampMs = now; s.isValid = false;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.status == AUTO_STATUS_FAILSAFE_INVALID_DATA, "Seq 7.2: Status FAILSAFE_INVALID_DATA");
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 7.2: Mist Maker dimatikan demi keamanan");
  ASSERT_TEST(res.targets.blower == false, "Seq 7.2: Blower dimatikan demi keamanan");
  ASSERT_TEST(res.targets.intakeFan == 20, "Seq 7.2: Kipas dialihkan ke sirkulasi minimum 20%");
  current = res.targets;

  // 7.3: Sensor pulih (isValid = true) -> Kontrol normal kembali aktif
  now += 5000U; s.timestampMs = now; s.isValid = true;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 50, "Seq 7.3: Pemulihan sensor mengembalikan kipas ke normal 50%");
}

// =============================================================================
// SKENARIO 8: TELEMETRI MENJADI KEDALUWARSA, LALU KEMBALI SEGAR
// =============================================================================
void test_sequence_8_telemetry_stale_and_recovery() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 8.1: Data segar pada t=100.000ms
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.status == AUTO_STATUS_APPLY_CHANGES || res.status == AUTO_STATUS_NO_OP, "Seq 8.1: Data segar normal");
  current = res.targets;

  // 8.2: Waktu bergerak ke t=135.000ms tapi sensor timestamp macet di 100.000ms (35s stale > 30s timeout)
  now = 135000U; // sensor.timestampMs tetap 100.000ms
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.status == AUTO_STATUS_FAILSAFE_STALE, "Seq 8.2: Status FAILSAFE_STALE saat data 35s macet");
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 8.2: Mist Maker dimatikan saat sensor stale");
  ASSERT_TEST(res.targets.intakeFan == 20, "Seq 8.2: Kipas disetel 20% saat stale");
  current = res.targets;

  // 8.3: Telemetri segar baru tiba pada t=136.000ms
  now = 136000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.status != AUTO_STATUS_FAILSAFE_STALE, "Seq 8.3: Keluar dari status stale setelah data baru tiba");
  ASSERT_TEST(res.targets.intakeFan == 50, "Seq 8.3: Kipas kembali ke setpoint 50%");
}

// =============================================================================
// SKENARIO 9: SETPOINT BERUBAH SAAT AUTO AKTIF
// =============================================================================
void test_sequence_9_setpoint_change_during_auto() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 9.1: RH 79% dengan setpoint [80%, 85%] -> Mist ON
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.humidityAvg = 77.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 9.1: Mist ON pada setpoint awal");
  current = res.targets;

  // 9.2: Pengguna menurunkan target RH ke [60%, 70%] saat kelembaban bilik 77%
  now += 5000U; s.timestampMs = now;
  cfg.humidityLower = 60.0f;
  cfg.humiditySetpoint = 70.0f;
  cfg.humidityUpper = 75.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 9.2: Setpoint diturunkan membuat Mist Maker langsung OFF");
  current = res.targets;

  // 9.3: Pengguna menurunkan target suhu ke setpoint=26.0C, upper=27.0C saat suhu bilik 28.0C (> 27.5C) -> Overheat aktif
  cfg.tempSetpoint = 26.0f;
  cfg.tempUpper = 27.0f;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.intakeFan == 100, "Seq 9.3: Penurunan tempUpper langsung memicu overheat fan 100%");
}

// =============================================================================
// SKENARIO 10: KONFIGURASI KEHILANGAN STATUS TERKONFIRMASI
// =============================================================================
void test_sequence_10_config_loss_of_confirmation() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 10.1: AUTO aktif terkonfirmasi
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.humidityAvg = 70.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 10.1: Terkonfirmasi aktif normal");
  current = res.targets;

  // 10.2: Konfigurasi kehilangan status terkonfirmasi (misal fallback ke unconfirmed)
  cfg.status = CONFIG_STATUS_DEFAULT_UNCONFIRMED;
  now += 5000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.status == AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG, "Seq 10.2: Status FAILSAFE_UNCONFIRMED_CFG");
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 10.2: Mist Maker dimatikan saat unconfirmed");
  ASSERT_TEST(res.targets.intakeFan == 20, "Seq 10.2: Kipas safe-state 20%");
  current = res.targets;

  // 10.3: Konfigurasi dikonfirmasi kembali
  cfg.status = CONFIG_STATUS_CONFIRMED;
  now += 5000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.status != AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG, "Seq 10.3: Resumable setelah konfigurasi confirmed");
}

// =============================================================================
// SKENARIO 11: MODE AUTO BERPINDAH KE MANUAL KETIKA SUATU AKTUATOR SEDANG ON
// =============================================================================
void test_sequence_11_auto_to_manual_with_active_actuator() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 11.1: Dalam AUTO, Mist=ON, Blower=ON, Kipas=100%
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.tempAvg = 32.0f; // overheat
  s.humidityAvg = 70.0f; // low humidity
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.targets.mistMaker == true && res.targets.intakeFan == 100, "Seq 11.1: AUTO mengaktifkan mist & fan 100%");
  current = res.targets;

  // 11.2: Pengguna mengubah mode ke MANUAL
  cfg.operatingMode = MODE_MANUAL;
  now += 1000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.status == AUTO_STATUS_BYPASS_MANUAL, "Seq 11.2: Mode MANUAL memicu AUTO_STATUS_BYPASS_MANUAL");
  ASSERT_TEST(res.hasChanges == false, "Seq 11.2: Evaluator tidak mengubah target aktuator saat beralih ke manual");
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 11.2: Status mistMaker manual dipertahankan");
  ASSERT_TEST(res.targets.intakeFan == 100, "Seq 11.2: Status intakeFan manual dipertahankan");
}

// =============================================================================
// SKENARIO 12: MODE MANUAL BERPINDAH KE AUTO
// =============================================================================
void test_sequence_12_manual_to_auto_transition() {
  ChamberConfig cfg = getValidConfirmedConfig();
  cfg.operatingMode = MODE_MANUAL;
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  current.intakeFan = 75;
  current.mistMaker = false;
  uint32_t now = 100000U;

  // 12.1: Awalnya di mode MANUAL
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.humidityAvg = 70.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.status == AUTO_STATUS_BYPASS_MANUAL, "Seq 12.1: Berada di mode manual");

  // 12.2: Berpindah ke AUTO -> Evaluator mendeteksi transisi dan menerapkan kalkulasi mikroklimat
  cfg.operatingMode = MODE_AUTO;
  now += 1000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now);
  ASSERT_TEST(res.status == AUTO_STATUS_APPLY_CHANGES, "Seq 12.2: Transisi ke AUTO menghasilkan status APPLY_CHANGES");
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 12.2: Mist Maker dinyalakan sesuai kebutuhan kelembaban");
  ASSERT_TEST(res.targets.intakeFan == 50, "Seq 12.2: Kecepatan kipas diselaraskan ke setpoint default 50%");
}

// =============================================================================
// SKENARIO 13: WAKTU MELEWATI BATAS ROLL-OVER MILLIS() (UNSIGNED ARITHMETIC)
// =============================================================================
void test_sequence_13_millis_wraparound_unsigned_arithmetic() {
  ChamberConfig cfg = getValidConfirmedConfig();
  cfg.blowerDelay = 60; // 60s
  cfg.mistOff = 50;     // 50s
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();

  // 13.1: Timestamp sensor dicatat tepat sebelum rollover 32-bit (0xFFFFFF00)
  uint32_t sensorTime = 0xFFFFFF00U;
  // currentMillis bergulir melewati 0xFFFFFFFF ke 0x00000050 (336 ms setelah rollover)
  uint32_t nowWrapped = 0x00000050U;

  AutoSensorSnapshot s = getValidSensorSnapshot(sensorTime);
  s.humidityAvg = 70.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, nowWrapped);
  ASSERT_TEST(res.status != AUTO_STATUS_FAILSAFE_STALE, "Seq 13.1: Data 336ms pasca rollover tidak dianggap stale");
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 13.1: Mist Maker berhasil ON melintasi rollover");
  current = res.targets;

  // 13.2: Uji deteksi stale melintasi rollover: 35.000 ms kemudian
  // 0xFFFFFF00 + 35.000 = 0x000087A8
  uint32_t staleTimeWrapped = sensorTime + 35000U;
  res = evaluateAutoControl(cfg, s, current, state, staleTimeWrapped);
  ASSERT_TEST(res.status == AUTO_STATUS_FAILSAFE_STALE, "Seq 13.2: Data 35s melintasi rollover tepat dideteksi sebagai stale");

  // 13.3: Uji cooldown mistOff & blowerDelay melintasi rollover
  state.isInitialized = true;
  state.previousOperatingMode = MODE_AUTO;
  state.mistTurnedOffAt = 0xFFFFFF80U;
  state.lastMistDecision = false;
  s.timestampMs = nowWrapped;
  // Pada nowWrapped (0x00000050), waktu berlalu dari mistTurnedOffAt adalah:
  // 0x00000050 - 0xFFFFFF80 = 208 ms < 50.000 ms cooldown -> Mist WAJIB tetap OFF
  res = evaluateAutoControl(cfg, s, current, state, nowWrapped);
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 13.3: Cooldown mistOff tetap aktif aman melintasi rollover");
  ASSERT_TEST(res.targets.blower == true, "Seq 13.3: Blower post-purge tetap aktif aman melintasi rollover");

  // 13.4: 55 detik pasca mistTurnedOffAt: 0xFFFFFF80 + 55.000 = 0x0000D648
  uint32_t afterCooldownWrapped = 0xFFFFFF80U + 55000U;
  s.timestampMs = afterCooldownWrapped;
  res = evaluateAutoControl(cfg, s, current, state, afterCooldownWrapped);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 13.4: Cooldown mistOff berakhir tepat waktu melintasi rollover");
}

// =============================================================================
// SKENARIO 14: MQTT TERPUTUS DAN TERSAMBUNG KEMBALI KETIKA AUTO AKTIF
// =============================================================================
void test_sequence_14_mqtt_disconnect_and_reconnect() {
  ChamberConfig cfg = getValidConfirmedConfig();
  AutoEvaluatorState state = getDefaultAutoEvaluatorState();
  AutoActuatorTargets current = getInitialActuators();
  uint32_t now = 100000U;

  // 14.1: Normal saat MQTT terhubung
  AutoSensorSnapshot s = getValidSensorSnapshot(now);
  s.humidityAvg = 70.0f;
  AutoDecisionResult res = evaluateAutoControl(cfg, s, current, state, now, true);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 14.1: MQTT terhubung normal");
  current = res.targets;

  // 14.2: MQTT terputus (offline), tapi otonomi lokal aktif (allowControlWhenMqttDisconnected = true)
  now += 5000U; s.timestampMs = now;
  res = evaluateAutoControl(cfg, s, current, state, now, false);
  ASSERT_TEST(res.targets.mistMaker == true, "Seq 14.2: Otonomi lokal mempertahankan kontrol saat MQTT offline");
  ASSERT_TEST(res.status != AUTO_STATUS_FAILSAFE_MQTT_OFFLINE, "Seq 14.2: Tidak memicu offline failsafe saat otonomi aktif");
  current = res.targets;

  // 14.3: Jika konfigurasi mematikan kontrol offline (allowControlWhenMqttDisconnected = false)
  AutoEvaluatorConfig strictCfg = getDefaultAutoEvaluatorConfig();
  strictCfg.allowControlWhenMqttDisconnected = false;
  res = evaluateAutoControl(cfg, s, current, state, now, false, strictCfg);
  ASSERT_TEST(res.status == AUTO_STATUS_FAILSAFE_MQTT_OFFLINE, "Seq 14.3: Mematikan kontrol offline memicu status failsafe");
  ASSERT_TEST(res.targets.mistMaker == false, "Seq 14.3: Aktuator masuk safe-state saat offline strict");

  // 14.4: MQTT tersambung kembali
  res = evaluateAutoControl(cfg, s, current, state, now, true, strictCfg);
  ASSERT_TEST(res.status != AUTO_STATUS_FAILSAFE_MQTT_OFFLINE, "Seq 14.4: Pulih normal setelah MQTT reconnect");
}

// =====================================================
// MAIN TEST RUNNER
// =====================================================
int main() {
  std::cout << "========================================" << std::endl;
  std::cout << " RUNNING AUTO EVALUATOR C++ UNIT TESTS  " << std::endl;
  std::cout << " TAHAP 5B: SEQUENCE & STATE VALIDATION  " << std::endl;
  std::cout << "========================================" << std::endl;

  test_sequence_1_temperature_rise_and_release();
  test_sequence_2_temperature_fluctuation_no_flapping();
  test_sequence_3_humidity_drop_and_target_shutoff();
  test_sequence_4_water_level_drop_during_mist();
  test_sequence_5_mist_stop_and_blower_post_purge();
  test_sequence_6_mist_off_cooldown_prevent_retrigger();
  test_sequence_7_sensor_invalid_during_run();
  test_sequence_8_telemetry_stale_and_recovery();
  test_sequence_9_setpoint_change_during_auto();
  test_sequence_10_config_loss_of_confirmation();
  test_sequence_11_auto_to_manual_with_active_actuator();
  test_sequence_12_manual_to_auto_transition();
  test_sequence_13_millis_wraparound_unsigned_arithmetic();
  test_sequence_14_mqtt_disconnect_and_reconnect();

  std::cout << "========================================" << std::endl;
  std::cout << " RESULTS: " << g_tests_passed << " / " << g_tests_run << " PASSED" << std::endl;
  std::cout << "========================================" << std::endl;

  return (g_tests_passed == g_tests_run) ? 0 : 1;
}
