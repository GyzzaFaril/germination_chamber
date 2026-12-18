#include <iostream>
#include <cmath>
#include <cstring>
#include "../esp32script/auto_evaluator.h"

static int g_tests_run = 0;
static int g_tests_passed = 0;

#define ASSERT_TEST(cond, msg) do { \
  g_tests_run++; \
  if (!(cond)) { \
    std::cerr << "FAIL [LINE " << __LINE__ << "]: " << msg << std::endl; \
  } else { \
    g_tests_passed++; \
    std::cout << "PASS: " << msg << std::endl; \
  } \
} while(0)

ChamberConfig makeValidAutoConfig() {
  ChamberConfig cfg = getDefaultChamberConfig();
  cfg.status = CONFIG_STATUS_CONFIRMED;
  cfg.operatingMode = MODE_AUTO;
  cfg.tempLower = 26.0f;
  cfg.tempSetpoint = 28.0f;
  cfg.tempUpper = 30.0f;
  cfg.humidityLower = 80.0f;
  cfg.humiditySetpoint = 85.0f;
  cfg.humidityUpper = 90.0f;
  cfg.fanVentilationSpeed = 30;
  cfg.fanCoolingSpeed = 100;
  cfg.mistMaxOnDurationSec = 60;
  cfg.mistCooldownSec = 120;
  return cfg;
}

AutoSensorSnapshot makeSensor(float t, float h, uint32_t ts, bool tOk = true, bool hOk = true, float lux = 0.5f, int soil = 3000) {
  AutoSensorSnapshot s;
  s.temperature = t;
  s.tempValid = tOk;
  s.humidity = h;
  s.humidityValid = hOk;
  s.lightLux = lux;
  s.lightValid = true;
  s.soilMoistureRaw = soil;
  s.soilValid = true;
  s.timestampMs = ts;
  return s;
}

void test_temperature_hysteresis_and_led_heater() {
  ChamberConfig cfg = makeValidAutoConfig();
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets cur = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = getDefaultSafeActuatorTargets();

  // Normal temp (27.5 C) with very low lux (0.0 lux): LED heater stays OFF (BH1750 does NOT trigger heater)
  AutoDecisionResult r = evaluateChamberControl(cfg, makeSensor(27.5f, 85.0f, 1000, true, true, 0.0f), cur, man, st, 1000);
  ASSERT_TEST(!r.targets.ledHeater, "LED heater stays OFF at 27.5C even when BH1750 is 0 lux");
  ASSERT_TEST(r.targets.fanSpeed == 30, "Fan runs at normal ventilation speed 30%");
  cur = r.targets;

  // Below tempLower (25.5 C): LED heater turns ON
  r = evaluateChamberControl(cfg, makeSensor(25.5f, 85.0f, 2000), cur, man, st, 2000);
  ASSERT_TEST(r.targets.ledHeater, "LED heater turns ON below tempLower (25.5 < 26.0)");
  ASSERT_TEST(r.controllerState == CTRL_STATE_HEATING, "State is HEATING");
  cur = r.targets;

  // Inside deadband [26.0, 28.0) -> 27.0 C: holds LED heater ON
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 85.0f, 3000), cur, man, st, 3000);
  ASSERT_TEST(r.targets.ledHeater, "LED heater holds ON inside hysteresis deadband (27.0C)");
  cur = r.targets;

  // Reaches tempSetpoint (28.0 C): LED heater turns OFF
  r = evaluateChamberControl(cfg, makeSensor(28.0f, 85.0f, 4000), cur, man, st, 4000);
  ASSERT_TEST(!r.targets.ledHeater, "LED heater turns OFF at tempSetpoint (28.0C)");
  ASSERT_TEST(r.controllerState == CTRL_STATE_NORMAL, "State returns to NORMAL");
}

void test_humidity_hysteresis_max_on_and_cooldown() {
  ChamberConfig cfg = makeValidAutoConfig();
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets cur = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = getDefaultSafeActuatorTargets();

  // High dry soil ADC (3500) with normal RH (85%): Soil does NOT trigger Mist Maker
  AutoDecisionResult r = evaluateChamberControl(cfg, makeSensor(28.0f, 85.0f, 10000, true, true, 50.0f, 3500), cur, man, st, 10000);
  ASSERT_TEST(!r.targets.mistMaker, "Dry soil moisture does NOT trigger Mist Maker");
  cur = r.targets;

  // RH drops below humidityLower (78% < 80%): Mist Maker ON at t=20000ms
  r = evaluateChamberControl(cfg, makeSensor(28.0f, 78.0f, 20000), cur, man, st, 20000);
  ASSERT_TEST(r.targets.mistMaker, "Mist Maker turns ON when RH < 80%");
  ASSERT_TEST(r.controllerState == CTRL_STATE_HUMIDIFYING, "State is HUMIDIFYING");
  cur = r.targets;

  // RH in deadband (82% in [80, 85)): Mist Maker holds ON at t=50000ms (30s elapsed < 60s max ON)
  r = evaluateChamberControl(cfg, makeSensor(28.0f, 82.0f, 50000), cur, man, st, 50000);
  ASSERT_TEST(r.targets.mistMaker, "Mist Maker holds ON in [humidityLower, humiditySetpoint) deadband (82%)");
  cur = r.targets;

  // Max ON duration reached at t=80000ms (60s elapsed >= 60s): Force OFF + enter cooldown!
  r = evaluateChamberControl(cfg, makeSensor(28.0f, 75.0f, 80000), cur, man, st, 80000);
  ASSERT_TEST(!r.targets.mistMaker, "Mist Maker forced OFF after 60s max continuous ON");
  ASSERT_TEST(r.safetyOverride, "Safety override flagged on max ON timeout");
  ASSERT_TEST(r.controllerState == CTRL_STATE_COOLDOWN, "State transitions to COOLDOWN");
  cur = r.targets;

  // During cooldown at t=140000ms (60s < 120s cooldown): Mist Maker stays OFF even at low RH 70%
  r = evaluateChamberControl(cfg, makeSensor(28.0f, 70.0f, 140000), cur, man, st, 140000);
  ASSERT_TEST(!r.targets.mistMaker, "Mist Maker blocked during 120s cooldown");
  ASSERT_TEST(r.controllerState == CTRL_STATE_COOLDOWN, "State remains COOLDOWN");
  cur = r.targets;

  // After cooldown expires at t=200000ms (120s elapsed): Mist Maker allowed ON again
  r = evaluateChamberControl(cfg, makeSensor(28.0f, 75.0f, 200000), cur, man, st, 200000);
  ASSERT_TEST(r.targets.mistMaker, "Mist Maker resumes ON after cooldown expires");
  cur = r.targets;

  // DEF-06: Reaches humiditySetpoint (85%): Mist Maker turns OFF (does not overshoot to 90%)
  r = evaluateChamberControl(cfg, makeSensor(28.0f, 85.0f, 210000), cur, man, st, 210000);
  ASSERT_TEST(!r.targets.mistMaker, "DEF-06: Mist Maker turns OFF at humiditySetpoint (85%)");
}

void test_def03_heating_vs_dehumidifying_conflict() {
  ChamberConfig cfg = makeValidAutoConfig();
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets cur = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = getDefaultSafeActuatorTargets();

  // Observed physical telemetry: T=25.3C (< 26.0C) AND RH=97.8% (> 92.0%)
  // High-RH purge must take priority: Heater MUST be OFF, Fan 100%, State == DEHUMIDIFYING (NOT COOLING!)
  AutoDecisionResult r = evaluateChamberControl(cfg, makeSensor(25.3f, 97.8f, 1000), cur, man, st, 1000);
  ASSERT_TEST(!r.targets.ledHeater, "DEF-03: LED Heater is OFF during high-RH purge even when T=25.3C < tempLower");
  ASSERT_TEST(!r.targets.mistMaker, "DEF-03: Mist Maker is OFF during high-RH purge");
  ASSERT_TEST(r.targets.fanSpeed == 100, "DEF-03: Shared fan runs at 100% during high-RH purge");
  ASSERT_TEST(r.controllerState == CTRL_STATE_DEHUMIDIFYING, "DEF-03: High-RH-only purge reports DEHUMIDIFYING (not COOLING)");
  cur = r.targets;

  // Hysteresis hold: RH=91.0% (> 90.0%) still holds DEHUMIDIFYING with Heater OFF
  r = evaluateChamberControl(cfg, makeSensor(25.3f, 91.0f, 2000), cur, man, st, 2000);
  ASSERT_TEST(!r.targets.ledHeater && r.targets.fanSpeed == 100 && r.controllerState == CTRL_STATE_DEHUMIDIFYING,
              "DEF-03: Hysteresis holds DEHUMIDIFYING at RH=91.0% with Heater OFF");
  cur = r.targets;

  // Release: RH drops to 90.0% (<= humidityUpper): purge releases, fan returns to 30%, Heating now allowed!
  r = evaluateChamberControl(cfg, makeSensor(25.3f, 90.0f, 3000), cur, man, st, 3000);
  ASSERT_TEST(r.targets.ledHeater, "DEF-03: LED Heater turns ON once high-RH purge releases (RH=90.0%)");
  ASSERT_TEST(r.targets.fanSpeed == 30, "DEF-03: Shared fan returns to ventilation speed 30%");
  ASSERT_TEST(r.controllerState == CTRL_STATE_HEATING, "DEF-03: State transitions cleanly to HEATING");
  cur = r.targets;

  // Thermal cooling (T=30.0C, RH=85%): State == COOLING, Heater OFF, Fan 100%
  r = evaluateChamberControl(cfg, makeSensor(30.0f, 85.0f, 4000), cur, man, st, 4000);
  ASSERT_TEST(!r.targets.ledHeater && r.targets.fanSpeed == 100 && r.controllerState == CTRL_STATE_COOLING,
              "DEF-03: High temperature (30.0C) reports COOLING with Heater OFF and Fan 100%");
}

void test_def04_manual_mist_max_on_no_auto_restart() {
  ChamberConfig cfg = makeValidAutoConfig();
  cfg.operatingMode = MODE_MANUAL;
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets cur = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = { false, true, 30 }; // User commands Mist Maker ON

  // t=10000ms: Mist Maker turns ON in MANUAL
  AutoDecisionResult r = evaluateChamberControl(cfg, makeSensor(27.0f, 75.0f, 10000), cur, man, st, 10000);
  ASSERT_TEST(r.targets.mistMaker && !r.manualMistTargetReset, "DEF-04: Manual Mist Maker ON starts timer");
  cur = r.targets;

  // t=70000ms (60s elapsed >= maxOnDurationSec): Forced OFF + manualMistTargetReset == true!
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 75.0f, 70000), cur, man, st, 70000);
  ASSERT_TEST(!r.targets.mistMaker && r.safetyOverride && r.manualMistTargetReset,
              "DEF-04: Manual Mist Maker forced OFF at 60s and signals manualMistTargetReset");
  if (r.manualMistTargetReset) {
    man.mistMaker = false; // Mirrors esp32script.ino behavior
  }
  cur = r.targets;

  // t=200000ms (130s > 120s cooldown): Mist Maker MUST stay OFF (no auto-restart!)
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 75.0f, 200000), cur, man, st, 200000);
  ASSERT_TEST(!r.targets.mistMaker && !r.safetyOverride && r.controllerState == CTRL_STATE_MANUAL,
              "DEF-04: Mist Maker does NOT auto-restart after cooldown expires in MANUAL");
  cur = r.targets;

  // t=210000ms: New explicit manual ON command succeeds after cooldown
  man.mistMaker = true;
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 75.0f, 210000), cur, man, st, 210000);
  ASSERT_TEST(r.targets.mistMaker && !r.safetyOverride,
              "DEF-04: New explicit manual Mist Maker ON succeeds after cooldown");
}

void test_dry_run_safety_outputs_and_pin_levels() {
  // Safe startup pin levels: GPIO26/27 Active-LOW -> HIGH (1), GPIO18 Fan -> LOW (0)
  ASSERT_TEST(resolveSafeRelayOffLevel(true) == 1,
              "Dry-Run: Active-LOW relay safe startup level is HIGH (1) for GPIO26 & GPIO27");
  ASSERT_TEST(resolveSafeFanOffLevel() == 0,
              "Dry-Run: Shared Fan PWM safe startup level is LOW (0) for GPIO18");

  // AUTO mode requests heating (ledHeater=true, fanSpeed=30) -> applied physical outputs MUST remain OFF/0%
  ChamberConfig cfg = makeValidAutoConfig();
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets req = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = getDefaultSafeActuatorTargets();

  AutoDecisionResult autoRes = evaluateChamberControl(cfg, makeSensor(25.3f, 85.0f, 1000), req, man, st, 1000);
  ASSERT_TEST(autoRes.targets.ledHeater && autoRes.targets.fanSpeed == 30 && autoRes.controllerState == CTRL_STATE_HEATING,
              "Dry-Run: AUTO requested targets still evaluate HEATING (ledHeater=true, fan=30%)");

  AutoActuatorTargets appliedAuto = resolveAppliedActuators(autoRes.targets, false);
  ASSERT_TEST(!appliedAuto.ledHeater && !appliedAuto.mistMaker && appliedAuto.fanSpeed == 0,
              "Dry-Run: Physical applied outputs stay OFF/0% even when AUTO requests HEATING");

  // MANUAL mode MQTT command requests all outputs ON -> applied physical outputs MUST remain OFF/0%
  cfg.operatingMode = MODE_MANUAL;
  man = { true, true, 100 };
  AutoDecisionResult manRes = evaluateChamberControl(cfg, makeSensor(27.0f, 75.0f, 2000), req, man, st, 2000);
  ASSERT_TEST(manRes.targets.ledHeater && manRes.targets.mistMaker && manRes.targets.fanSpeed == 100,
              "Dry-Run: MANUAL requested targets reflect user command");

  AutoActuatorTargets appliedManual = resolveAppliedActuators(manRes.targets, false);
  ASSERT_TEST(!appliedManual.ledHeater && !appliedManual.mistMaker && appliedManual.fanSpeed == 0,
              "Dry-Run: Manual MQTT commands cannot energize physical outputs when disabled");

  // When physicalOutputsEnabled == true, applied outputs match requested targets
  AutoActuatorTargets appliedEnabled = resolveAppliedActuators(autoRes.targets, true);
  ASSERT_TEST(appliedEnabled.ledHeater && appliedEnabled.fanSpeed == 30,
              "Physical enabled mode applies requested targets normally");
}

void test_relay_polarity_manual_off_and_mode_transitions() {
  // 1. Relay polarity abstraction (Active-LOW: ON=0/LOW, OFF=1/HIGH)
  ASSERT_TEST(resolveRelayGpioLevel(true, true) == 0,
              "Active-LOW relay logical ON maps to LOW (0)");
  ASSERT_TEST(resolveRelayGpioLevel(false, true) == 1,
              "Active-LOW relay logical OFF maps to HIGH (1)");
  ASSERT_TEST(resolveRelayGpioLevel(true, false) == 1 && resolveRelayGpioLevel(false, false) == 0,
              "Active-HIGH relay polarity maps ON=1, OFF=0");

  // 2. MANUAL Heater ON -> OFF and Mist Maker ON -> OFF (even during cooldown/sensor fault, OFF is allowed)
  ChamberConfig cfg = makeValidAutoConfig();
  cfg.operatingMode = MODE_MANUAL;
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets req = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = { true, true, 50 };

  AutoDecisionResult r = evaluateChamberControl(cfg, makeSensor(27.0f, 75.0f, 10000), req, man, st, 10000);
  ASSERT_TEST(r.targets.ledHeater && r.targets.mistMaker && r.targets.fanSpeed == 50,
              "MANUAL ON applies Heater, Mist Maker, and Fan 50%");
  req = r.targets;

  char rejectReason[128] = {0};
  ValidatedManualCommand offHeater = {"cmd-off-h", ACTUATOR_LED_HEATER, false, 0};
  ValidatedManualCommand offMist   = {"cmd-off-m", ACTUATOR_MIST_MAKER, false, 0};
  ASSERT_TEST(evaluateManualCommandPolicy(cfg, offHeater, makeSensor(NAN, NAN, 11000, false, false), st, 11000, rejectReason, sizeof(rejectReason)),
              "MANUAL Heater OFF command is never blocked even if sensor is invalid");
  ASSERT_TEST(evaluateManualCommandPolicy(cfg, offMist, makeSensor(NAN, NAN, 11000, false, false), st, 11000, rejectReason, sizeof(rejectReason)),
              "MANUAL Mist Maker OFF command is never blocked even if sensor is invalid");

  man.ledHeater = false;
  man.mistMaker = false;
  man.fanSpeed  = 0;
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 75.0f, 12000), req, man, st, 12000);
  ASSERT_TEST(!r.targets.ledHeater && !r.targets.mistMaker && r.targets.fanSpeed == 0,
              "MANUAL OFF commands cleanly turn Heater, Mist Maker, and Fan OFF with no residual ON state");

  // 3. AUTO -> MANUAL transition must NOT inherit AUTO ON outputs
  cfg.operatingMode = MODE_AUTO;
  st = getDefaultAutoEvaluatorState();
  req = getDefaultSafeActuatorTargets();
  man = { true, true, 80 };
  r = evaluateChamberControl(cfg, makeSensor(25.0f, 75.0f, 20000), req, man, st, 20000);
  ASSERT_TEST(r.targets.ledHeater && r.targets.mistMaker, "AUTO turns Heater & Mist ON at 25C/75%");
  req = r.targets;

  resetStateForModeTransition(MODE_MANUAL, man, st);
  cfg.operatingMode = MODE_MANUAL;
  r = evaluateChamberControl(cfg, makeSensor(25.0f, 75.0f, 21000), req, man, st, 21000);
  ASSERT_TEST(!man.ledHeater && !man.mistMaker && man.fanSpeed == 0 &&
              !r.targets.ledHeater && !r.targets.mistMaker && r.targets.fanSpeed == 0,
              "AUTO -> MANUAL transition resets targets to safe OFF (no unintentional inherited ON)");

  // 4. MANUAL -> AUTO transition clears manual overrides & AUTO latches while preserving Mist cooldown safety!
  man = { true, true, 100 };
  st.mistCooldownActive = true;
  st.mistTurnedOffAt = 21000;
  st.tempCoolingEngaged = true;
  st.humVentEngaged = true;
  st.lastLedHeater = true;

  resetStateForModeTransition(MODE_AUTO, man, st);
  ASSERT_TEST(!man.ledHeater && !man.mistMaker && man.fanSpeed == 0,
              "MANUAL -> AUTO clears manualTargets to OFF");
  ASSERT_TEST(!st.tempCoolingEngaged && !st.humVentEngaged && !st.lastLedHeater && st.mistCooldownActive,
              "MANUAL -> AUTO resets stale AUTO latches while preserving Mist Maker cooldown safety timer");
}

void test_fan_cooling_and_overtemp_safety() {
  ChamberConfig cfg = makeValidAutoConfig();
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets cur = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = getDefaultSafeActuatorTargets();

  // Temp reaches upper (30.0 C): fan engages cooling speed (100%)
  AutoDecisionResult r = evaluateChamberControl(cfg, makeSensor(30.0f, 85.0f, 1000), cur, man, st, 1000);
  ASSERT_TEST(r.targets.fanSpeed == 100, "Shared fan ramps to cooling speed 100% at tempUpper");
  ASSERT_TEST(r.controllerState == CTRL_STATE_COOLING, "State is COOLING");
  cur = r.targets;

  // Temp 29.7 C (> 30.0 - 0.5 hysteresis): fan holds cooling speed
  r = evaluateChamberControl(cfg, makeSensor(29.7f, 85.0f, 2000), cur, man, st, 2000);
  ASSERT_TEST(r.targets.fanSpeed == 100, "Fan holds cooling speed in hysteresis band (29.7C)");
  cur = r.targets;

  // Temp 29.5 C (<= 29.5): fan releases back to ventilation speed 30%
  r = evaluateChamberControl(cfg, makeSensor(29.5f, 85.0f, 3000), cur, man, st, 3000);
  ASSERT_TEST(r.targets.fanSpeed == 30, "Fan returns to ventilation speed 30% after hysteresis");
  cur = r.targets;

  // Overtemperature (32.5 C >= 30.0 + 2.0): safety override, heater OFF, fan 100%
  r = evaluateChamberControl(cfg, makeSensor(32.5f, 85.0f, 4000), cur, man, st, 4000);
  ASSERT_TEST(!r.targets.ledHeater && r.targets.fanSpeed == 100 && r.safetyOverride,
              "Overtemperature triggers safety override: Heater OFF, Fan 100%");
}

void test_sensor_failure_and_manual_safety_override() {
  ChamberConfig cfg = makeValidAutoConfig();
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets cur = { true, true, 50 };
  AutoActuatorTargets man = { true, true, 20 };

  // AUTO: Temperature sensor invalid -> LED heater OFF, Mist Maker still allowed if humidity valid
  AutoDecisionResult r = evaluateChamberControl(cfg, makeSensor(NAN, 75.0f, 5000, false, true), cur, man, st, 5000);
  ASSERT_TEST(!r.targets.ledHeater && r.safetyOverride, "Invalid temp forces LED heater OFF in AUTO");

  // AUTO: Humidity sensor invalid -> Mist Maker OFF
  r = evaluateChamberControl(cfg, makeSensor(25.0f, NAN, 6000, true, false), cur, man, st, 6000);
  ASSERT_TEST(!r.targets.mistMaker && r.safetyOverride, "Invalid humidity forces Mist Maker OFF in AUTO");

  // MANUAL mode: normal manual commands work when sensors healthy
  cfg.operatingMode = MODE_MANUAL;
  st = getDefaultAutoEvaluatorState();
  cur = getDefaultSafeActuatorTargets();
  man = { true, true, 65 };
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 80.0f, 10000), cur, man, st, 10000);
  ASSERT_TEST(r.targets.ledHeater && r.targets.mistMaker && r.targets.fanSpeed == 65 && !r.safetyOverride,
              "MANUAL mode applies user targets when safe");
  ASSERT_TEST(r.controllerState == CTRL_STATE_MANUAL, "State is MANUAL");
  cur = r.targets;

  // MANUAL mode + Overtemperature: Safety override overrides manual heater=ON and fan=65%!
  r = evaluateChamberControl(cfg, makeSensor(33.0f, 80.0f, 15000), cur, man, st, 15000);
  ASSERT_TEST(!r.targets.ledHeater && r.targets.fanSpeed == 100 && r.safetyOverride,
              "Safety override beats MANUAL on overtemperature (Heater OFF, Fan 100%)");

  // MANUAL mode + Humidity sensor failure: Safety override forces Mist Maker OFF
  r = evaluateChamberControl(cfg, makeSensor(27.0f, NAN, 16000, true, false), cur, man, st, 16000);
  ASSERT_TEST(!r.targets.mistMaker && r.safetyOverride,
              "Safety override beats MANUAL on humidity sensor failure");

  // Manual command policy rejection tests
  char rejectReason[128] = {0};
  ValidatedManualCommand cmd = {"cmd-10", ACTUATOR_LED_HEATER, true, 0};

  // Reject in AUTO mode
  cfg.operatingMode = MODE_AUTO;
  ASSERT_TEST(!evaluateManualCommandPolicy(cfg, cmd, makeSensor(27.0f, 80.0f, 20000), st, 20000, rejectReason, sizeof(rejectReason)),
              "Manual command rejected when chamber is in AUTO mode");

  // Reject in MANUAL mode during overtemp
  cfg.operatingMode = MODE_MANUAL;
  ASSERT_TEST(!evaluateManualCommandPolicy(cfg, cmd, makeSensor(33.0f, 80.0f, 20000), st, 20000, rejectReason, sizeof(rejectReason)),
              "Manual LED heater ON rejected during overtemperature");

  // Reject invalid config in AUTO
  cfg.operatingMode = MODE_AUTO;
  cfg.tempLower = 40.0f; // Invalid: lower > setpoint
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 80.0f, 25000), cur, man, st, 25000);
  ASSERT_TEST(!r.targets.ledHeater && !r.targets.mistMaker && r.controllerState == CTRL_STATE_FAILSAFE,
              "Invalid setpoint config forces FAILSAFE in AUTO");
}

void test_mist_safety_timer_helpers() {
  std::cout << "\n--- Mist Safety Timer Helper Tests ---" << std::endl;
  ChamberConfig cfg = getDefaultChamberConfig();
  cfg.mistMaxOnDurationSec = 60;
  cfg.mistCooldownSec = 120;
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets cur = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = getDefaultSafeActuatorTargets();

  ASSERT_TEST(getMistOnElapsedSec(st, 1000) == 0, "Idle Mist Maker ON elapsed is 0s");
  ASSERT_TEST(getMistCooldownRemainingSec(cfg, st, 1000) == 0, "Idle Mist Maker cooldown remaining is 0s");

  auto r = evaluateChamberControl(cfg, makeSensor(27.0f, 65.0f, 10000), cur, man, st, 10000);
  cur = r.targets;
  ASSERT_TEST(getMistOnElapsedSec(st, 35000) == 25, "Mist Maker ON elapsed reports 25s after 25000ms");

  r = evaluateChamberControl(cfg, makeSensor(27.0f, 65.0f, 70000), cur, man, st, 70000);
  ASSERT_TEST(getMistOnElapsedSec(st, 70000) == 0, "Mist Maker ON elapsed resets to 0s after timeout");
  ASSERT_TEST(getMistCooldownRemainingSec(cfg, st, 70000) == 120, "Cooldown remaining starts at 120s");
  ASSERT_TEST(getMistCooldownRemainingSec(cfg, st, 100000) == 90, "Cooldown remaining drops to 90s after 30s");
  ASSERT_TEST(getMistCooldownRemainingSec(cfg, st, 190000) == 0, "Cooldown remaining reaches 0s at expiry");
}

void test_independent_actuator_modes_fan_zero_and_pwm_boundaries() {
  std::cout << "\n--- Independent Actuator Modes, Fan 0% Policy & PWM Boundary Tests ---" << std::endl;

  // 1. PWM boundary conversion (0%, 1%, 50%, 99%, 100%, >100%)
  ASSERT_TEST(computeFanPwmDuty(0) == 0, "PWM 0% -> duty 0");
  ASSERT_TEST(computeFanPwmDuty(1) == 3, "PWM 1% -> duty 3");
  ASSERT_TEST(computeFanPwmDuty(50) == 128, "PWM 50% -> duty 128");
  ASSERT_TEST(computeFanPwmDuty(99) == 252, "PWM 99% -> duty 252");
  ASSERT_TEST(computeFanPwmDuty(100) == 255, "PWM 100% -> duty 255");
  ASSERT_TEST(computeFanPwmDuty(150) == 255, "PWM >100% clamped -> duty 255");

  // 2. Start all AUTO: T=30.5C (cooling -> Fan 100%, Heater OFF), RH=75% (<80% -> Mist ON)
  ChamberConfig cfg = getDefaultChamberConfig();
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets cur = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = { false, false, 75 }; // pre-populated old manual fan value

  auto r = evaluateChamberControl(cfg, makeSensor(30.5f, 75.0f, 1000), cur, man, st, 1000);
  cur = r.targets;
  ASSERT_TEST(r.targets.fanSpeed == 100 && r.targets.mistMaker && !r.targets.ledHeater,
              "All AUTO: Fan=100% (cooling), Mist=ON, Heater=OFF");

  // 3. Switch ONLY Fan AUTO -> MANUAL: Fan MUST initialize to 0% without changing Mist/Heater modes!
  cfg.fanMode = MODE_MANUAL;
  syncDerivedOperatingMode(cfg);
  resetActuatorForModeTransition(ACTUATOR_FAN, MODE_MANUAL, man, st);
  ASSERT_TEST(man.fanSpeed == 0, "Fan AUTO -> MANUAL initializes manualTargets.fanSpeed to 0%");
  ASSERT_TEST(cfg.mistMakerMode == MODE_AUTO && cfg.ledHeaterMode == MODE_AUTO,
              "Changing Fan mode does NOT change Mist Maker or LED Heater modes");

  // Evaluate at normal temp 27.0C, RH 75%: Fan=0% (MANUAL), Mist=ON (AUTO), Heater=OFF (AUTO)
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 75.0f, 6000), cur, man, st, 6000);
  cur = r.targets;
  ASSERT_TEST(r.targets.fanSpeed == 0 && r.targets.mistMaker && !r.targets.ledHeater,
              "Mixed mode: Fan stays 0% (MANUAL) while Mist Maker runs AUTO");

  // 4. Per-actuator manual command policy: Fan accepted (MANUAL), Mist Maker rejected (still AUTO)
  char rejectReason[128] = {0};
  ValidatedManualCommand fanCmd = {"cmd-f1", ACTUATOR_FAN, false, 65};
  ValidatedManualCommand mistCmd = {"cmd-m1", ACTUATOR_MIST_MAKER, true, 0};
  ASSERT_TEST(evaluateManualCommandPolicy(cfg, fanCmd, makeSensor(27.0f, 75.0f, 7000), st, 7000, rejectReason, sizeof(rejectReason)),
              "Manual Fan command accepted when fanMode is MANUAL");
  ASSERT_TEST(!evaluateManualCommandPolicy(cfg, mistCmd, makeSensor(27.0f, 75.0f, 7000), st, 7000, rejectReason, sizeof(rejectReason)),
              "Manual Mist Maker command rejected while mistMakerMode is still AUTO");

  // Apply manual Fan 65%, then switch Fan MANUAL -> AUTO: Fan returns to AUTO ventilation (30%)
  man.fanSpeed = 65;
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 85.0f, 8000), cur, man, st, 8000);
  ASSERT_TEST(r.targets.fanSpeed == 65, "Manual Fan 65% applied");
  cfg.fanMode = MODE_AUTO;
  syncDerivedOperatingMode(cfg);
  resetActuatorForModeTransition(ACTUATOR_FAN, MODE_AUTO, man, st);
  r = evaluateChamberControl(cfg, makeSensor(27.0f, 85.0f, 9000), r.targets, man, st, 9000);
  ASSERT_TEST(r.targets.fanSpeed == 30, "Fan MANUAL -> AUTO returns control to AUTO ventilation (30%)");

  // 5. Global Safety Interlock: Manual LED Heater ON blocked during high-RH dehumidifying (93% RH)
  cfg.ledHeaterMode = MODE_MANUAL;
  syncDerivedOperatingMode(cfg);
  man.ledHeater = true;
  r = evaluateChamberControl(cfg, makeSensor(25.0f, 93.0f, 12000), r.targets, man, st, 12000);
  ASSERT_TEST(!r.targets.ledHeater && r.safetyOverride,
              "Global interlock forces Manual LED Heater OFF during DEHUMIDIFYING");
}

void test_reconnect_and_physical_output_gate_safety() {
  ChamberConfig cfg = getDefaultChamberConfig();
  AutoEvaluatorState st = getDefaultAutoEvaluatorState();
  AutoActuatorTargets cur = getDefaultSafeActuatorTargets();
  AutoActuatorTargets man = getDefaultSafeActuatorTargets();
  CommandDeduplicator dedup;
  dedup.reset();

  // 1. Requested vs Actual gate: Dry-Run (false) forces OFF/0%, Physical Enabled (true) maps exact targets
  AutoActuatorTargets req = {true, true, 65};
  AutoActuatorTargets dryApplied = resolveAppliedActuators(req, false);
  AutoActuatorTargets physApplied = resolveAppliedActuators(req, true);
  ASSERT_TEST(!dryApplied.ledHeater && !dryApplied.mistMaker && dryApplied.fanSpeed == 0,
              "Dry-Run gate keeps actual physical outputs strictly OFF / 0%");
  ASSERT_TEST(physApplied.ledHeater && physApplied.mistMaker && physApplied.fanSpeed == 65,
              "Physical output gate passes validated targets when explicitly enabled");
  ASSERT_TEST(resolveRelayGpioLevel(dryApplied.mistMaker, true) == 1 &&
              resolveRelayGpioLevel(physApplied.mistMaker, true) == 0,
              "Active-LOW relay level is HIGH (1) when Dry-Run OFF and LOW (0) when physically ON");
  ASSERT_TEST(computeFanPwmDuty(dryApplied.fanSpeed) == 0 &&
              computeFanPwmDuty(physApplied.fanSpeed) == 166,
              "Active-HIGH 8-bit PWM duty is 0 in Dry-Run and 166 (65%) when physically enabled");

  // 2. Switch all actuators to MANUAL v100 -> all manual targets start safe OFF / 0%
  setAllActuatorModes(cfg, MODE_MANUAL);
  cfg.modeVersion = 100;
  cfg.status = CONFIG_STATUS_CONFIRMED;
  cfg.checksum = calculateConfigCRC32(&cfg);
  resetStateForModeTransition(MODE_MANUAL, man, st);
  AutoDecisionResult r = evaluateChamberControl(cfg, makeSensor(27.0f, 82.0f, 15000), cur, man, st, 15000);
  ASSERT_TEST(!r.targets.ledHeater && !r.targets.mistMaker && r.targets.fanSpeed == 0,
              "Entering MANUAL initializes all actuators safely OFF / 0%");

  // 3. Simulate Wi-Fi / MQTT reconnect redelivering retained /mode messages (same v100 & stale v99)
  ValidatedModeCommand modeCmd;
  bool isIdemp = false;
  char err[160] = {0};
  const char* retainedSameJson = "{\"slaveKey\":\"slave1\",\"mode\":\"manual\",\"version\":100}";
  ASSERT_TEST(parseAndValidateActuatorModePayload(retainedSameJson, cfg, modeCmd, isIdemp, err, sizeof(err)) && isIdemp,
              "Retained same-version /mode after MQTT reconnect is handled idempotently");
  ASSERT_TEST(!man.ledHeater && !man.mistMaker && man.fanSpeed == 0,
              "MQTT reconnect retained /mode does NOT activate any actuator");

  cfg.mistMakerMode = MODE_AUTO;
  syncDerivedOperatingMode(cfg);
  cfg.modeVersion = 101;
  const char* retainedStaleJson = "{\"slaveKey\":\"slave1\",\"mode\":\"manual\",\"version\":100}";
  ASSERT_TEST(!parseAndValidateActuatorModePayload(retainedStaleJson, cfg, modeCmd, isIdemp, err, sizeof(err)),
              "Stale retained /mode (v100 < active v101) rejected on MQTT reconnect");
  ASSERT_TEST(cfg.mistMakerMode == MODE_AUTO,
              "Stale retained /mode does NOT overwrite newer per-actuator AUTO mode");

  // 4. QoS 1 duplicate command_id redelivery after hotspot packet retry cannot re-trigger turned-off actuator
  dedup.record("cmd-hotspot-mist-1");
  ASSERT_TEST(dedup.isDuplicate("cmd-hotspot-mist-1"),
              "Duplicate QoS 1 command_id detected after hotspot MQTT retry/reconnect");
}

int main() {
  std::cout << "========================================" << std::endl;
  std::cout << " RUNNING AUTO/MANUAL & SAFETY V2 TESTS  " << std::endl;
  std::cout << "========================================" << std::endl;

  test_temperature_hysteresis_and_led_heater();
  test_humidity_hysteresis_max_on_and_cooldown();
  test_def03_heating_vs_dehumidifying_conflict();
  test_def04_manual_mist_max_on_no_auto_restart();
  test_dry_run_safety_outputs_and_pin_levels();
  test_relay_polarity_manual_off_and_mode_transitions();
  test_fan_cooling_and_overtemp_safety();
  test_sensor_failure_and_manual_safety_override();
  test_mist_safety_timer_helpers();
  test_independent_actuator_modes_fan_zero_and_pwm_boundaries();
  test_reconnect_and_physical_output_gate_safety();

  std::cout << "========================================" << std::endl;
  std::cout << " RESULTS: " << g_tests_passed << " / " << g_tests_run << " PASSED" << std::endl;
  std::cout << "========================================" << std::endl;
  return (g_tests_passed == g_tests_run) ? 0 : 1;
}
