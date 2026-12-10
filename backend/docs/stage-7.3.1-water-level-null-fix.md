# STAGE 7.3.1: WATER LEVEL NULL DISPLAY FIX REPORT (DEF-01)

**Project:** Germination Chamber  
**Stage:** 7.3.1 — Water Level Null Display Fix  
**Date:** 2026-11-14  
**Status:** RESOLVED & VERIFIED  
**Associated Defect:** DEF-01 (Identified in Stage 7.3 Telemetry Compatibility Audit)

---

## 1. OBJECTIVE & PROBLEM STATEMENT

In Stage 7.3 audit, defect **DEF-01** was identified:
When the physical ESP32 prototype published telemetry without a water level sensor (`"water_level": null`), `MqttTelemetryDataSource` defaulted `waterLevel` to `0` and assigned status `'Normal'`. Consequently:
1. Absent/uninstalled water level sensors were misleadingly rendered on the Flutter dashboard as `0 %` with status `Normal` instead of an unavailable indicator (`-- %` / `Tidak Terpasang`).
2. An uninstalled sensor risked being conflated with a critical dry-tank condition (0% liquid level), potentially causing erroneous low-water alarms.

Stage 7.3.1 resolves DEF-01 across data models, data sources, UI widgets, and automated tests.

---

## 2. REQUIRED BEHAVIOR IMPLEMENTATION

### A. When `hasWaterLevel == false` (Missing / Null Water Level)
1. **Model & Data Source:**
   - `WaterLevelTelemetry.isAvailable` is set to `false`.
   - `WaterLevelTelemetry.status` is set to `'Tidak Terpasang'`.
   - `WaterLevelTelemetry.description` is set to `'Sensor tidak terpasang'`.
   - `WaterLevelTelemetry.percentageDisplay` returns `'-- %'`.
   - `WaterLevelTelemetry.valueString` returns `'--'`.
   - `WaterLevelTelemetry.percentage` holds `0` as safe numeric fallback without leaking to UI.
2. **Alarm Suppression:**
   - `WaterLevelTelemetry.isLowWater` returns `false` (only evaluates when `isAvailable && !isOffline`).
   - Unavailable data does NOT trigger low-water failsafes or warning alerts.
3. **UI Rendering:**
   - `WaterLevelCard` (Dashboard): Renders `'Tidak Terpasang'` and `'-- %'`. Progress indicator clamped to `0.0`. Status color rendered in neutral slate grey (`0xFF64748B`).
   - `WaterLevelControlCard` (Control & Setpoint): Renders `'Tidak Terpasang'` and `'-- %'`. Water drop icon container styled with neutral background (`0xFFF1F5F9`) and muted icon color (`0xFF94A3B8`).
   - `MonitoringScreen` / `LatestReadingsTableCard`: Displays `'--'` for value and `'Tidak Terpasang'` for status.

### B. When `hasWaterLevel == true` (Sensor Present & Active)
1. **Explicit Zero (`water_level: 0`):**
   - `isAvailable` is `true`.
   - `percentage` is `0`.
   - `status` is `'Normal'`.
   - `percentageDisplay` returns `'0 %'`.
   - `valueString` returns `'0'`.
   - `isLowWater` evaluates to `true` (valid low water condition).
   - `WaterLevelCard` displays `'0 %'` and `'Normal'` with standard primary branding color.
2. **Nominal Reading (`water_level: 50`):**
   - `isAvailable` is `true`.
   - `percentage` is `50`.
   - `status` is `'Normal'`.
   - `percentageDisplay` returns `'50 %'`.
   - `valueString` returns `'50'`.
   - `isLowWater` evaluates to `false`.
   - `WaterLevelCard` displays `'50 %'` and `'Normal'`. Progress bar renders at `0.5` (50%).

---

## 3. MODIFIED FILES

| File | Changes Made |
| :--- | :--- |
| `lib/features/sensor/models/water_level_telemetry.dart` | Added `isAvailable` flag (default `true`). Added `isLowWater` getter (`isAvailable && !isOffline && percentage <= 20`). Updated `percentageDisplay` and `valueString` to yield `'-- %'` and `'--'` when unavailable or offline. |
| `lib/features/mqtt/datasources/mqtt_telemetry_data_source.dart` | Updated `waterLevelTelemetry` construction: checks `s.hasWaterLevel`. When false, sets status to `'Tidak Terpasang'`, description to `'Sensor tidak terpasang'`, and `isAvailable: false`. Preserves `s.waterLevel` when `isWaterAvailable` is true. |
| `lib/features/dashboard/widgets/water_level_card.dart` | Added `_isUnavailable` getter checking for `'Tidak Terpasang'`, `'--'`, `'Belum ada data sensor'`, `'Offline' && percentage == 0`, and `'Unavailable'`. Displays `'-- %'` and clamps progress bar to `0.0` with neutral styling. |
| `lib/features/device_control/widgets/water_level_control_card.dart` | Added `isUnavailable` check for neutral icon and text styling when status is `'Tidak Terpasang'`, `'--'`, or `'Offline'`. |
| `lib/features/devices/models/chamber_slave_data.dart` | Ensured `SlaveSensorData.fromJson` applies strict parsing for `hasWaterLevel: _parseStrictInt(json['water_level']) != null`. |
| `lib/features/devices/services/device_controller.dart` | Updated `updateSlaveSensorFromLatestTelemetry` to explicitly set `hasWaterLevel: true` upon receiving valid REST telemetry. |
| `test/mqtt_integration_test.dart` | Added group `'Stage 7.3.1 — Water Level Null Display Fix (DEF-01)'` with 5 automated integration tests. |

---

## 4. TEST EXECUTION & VERIFICATION RESULTS

### A. Dedicated Stage 7.3.1 Tests (`test/mqtt_integration_test.dart`)
1. **Test 1 (`water_level: null`):**
   - Payload: `{"water_level": null}` on `GerminationChamber/slave1/data`.
   - Verified: `hasWaterLevel == false`, `isAvailable == false`, `status == 'Tidak Terpasang'`, `percentageDisplay == '-- %'`, `valueString == '--'`. `WaterLevelCard` renders `'Tidak Terpasang'` and `'-- %'`. **PASSED**.
2. **Test 2 (Missing `water_level`):**
   - Payload: Flat JSON without `water_level` key on `mygerminationchamber/data`.
   - Verified: `hasWaterLevel == false`, `isAvailable == false`, `status == 'Tidak Terpasang'`, `WaterLevelControlCard` renders `'Tidak Terpasang'` and `'-- %'`. **PASSED**.
3. **Test 3 (`water_level: 0`):**
   - Payload: `{"water_level": 0}` on `GerminationChamber/slave1/data`.
   - Verified: `hasWaterLevel == true`, `percentage == 0`, `status == 'Normal'`, `percentageDisplay == '0 %'`, `valueString == '0'`. `WaterLevelCard` renders `'Normal'` and `'0 %'`. **PASSED**.
4. **Test 4 (`water_level: 50`):**
   - Payload: `{"water_level": 50}` on `GerminationChamber/slave1/data`.
   - Verified: `hasWaterLevel == true`, `percentage == 50`, `status == 'Normal'`, `percentageDisplay == '50 %'`, `valueString == '50'`. `WaterLevelCard` renders `'Normal'` and `'50 %'`. **PASSED**.
5. **Test 5 (Alarm Isolation):**
   - Verified: `nullPayload` yields `isLowWater == false` and non-alarm status. `zeroPayload` yields `isLowWater == true`. **PASSED**.

### B. Comprehensive Suite Execution Summary

| Test Suite | Command | Total Tests | Result |
| :--- | :--- | :--- | :--- |
| **MQTT Integration Tests** | `flutter test test/mqtt_integration_test.dart` | **42 / 42 Passed** | 100% PASS |
| **Monitoring API & UI Tests** | `flutter test test/monitoring_api_service_test.dart` | **15 / 15 Passed** | 100% PASS |
| **Full Flutter Test Suite** | `flutter test` | **237 / 237 Passed** | 100% PASS (0 Failures) |
| **Flutter Static Analysis** | `flutter analyze` | **0 issues found** | Clean (19.0s) |
| **Backend Vitest Suite** | `npm --prefix backend test` | **162 / 162 Passed** | 100% PASS (10 files) |
| **Firmware C++ Unit Tests** | `g++ test/test_sensor_manager.cpp` | **103 / 103 Passed** | 100% PASS |

---

## 5. REMAINING LIMITATIONS & COMPLIANCE

1. **Physical Sensor Installation:**
   The water level sensor is currently physically uninstalled in the prototype hardware. When installed in the future, it will send `water_level: <0-100>` and seamlessly transition the UI from `'Tidak Terpasang'` to `'Normal'` with actual percentage readings.
2. **Schema & Protocol Compliance:**
   - Zero changes made to MQTT topics or JSON wire formats.
   - Zero changes made to MySQL database schema.
   - Zero changes made to AUTO/MANUAL control loops.
   - Physical actuators remain safely disabled (`ENABLE_PHYSICAL_ACTUATORS = false`).
   - Zero Git commits or pushes made.

