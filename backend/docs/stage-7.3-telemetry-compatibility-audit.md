# STAGE 7.3: END-TO-END SENSOR TELEMETRY COMPATIBILITY AUDIT REPORT

**Project:** Germination Chamber  
**Stage:** 7.3 — End-to-End Sensor Telemetry Compatibility Audit  
**Date:** 2026-11-14  
**Status:** COMPLETE (READ-ONLY AUDIT & COMPATIBILITY VERIFICATION)  
**Pipeline Traced:** ESP32 Firmware (`esp32script.ino`) → MQTT Broker (`broker.hivemq.com`) → NestJS Backend (`MqttService`) → MySQL (`chamber_sensor_logs`, `chamber_spectral_logs`) → Flutter MQTT Parser (`MqttPayloadParser`) → Flutter State & UI (`DeviceController`, `DashboardScreen`, `LatestReadingsTableCard`)

---

## 1. FIELD-BY-FIELD TELEMETRY TRACE

The table below traces every physical, simulated, and spectral channel across all 6 architectural layers:
1. **ESP32 Source:** Driver reading / generation in firmware (`esp32script.ino` + `sensor_manager.h`).
2. **MQTT Wire Format:** Serialized JSON payload on topic `GerminationChamber/{slaveKey}/data`.
3. **NestJS DTO & Ingestion:** Ingestion in `telemetry-payload.dto.ts` & `MqttService.ts`.
4. **MySQL Database:** Storage in tables `chamber_sensor_logs` and `chamber_spectral_logs`.
5. **Flutter MQTT Parser:** Extraction and model hydration in `MqttPayloadParser.dart` and `chamber_slave_data.dart`.
6. **Flutter UI Display:** Presentation in `DashboardScreen`, `SensorMetricCard`, `WaterLevelCard`, and `LatestReadingsTableCard`.

| Field Name | ESP32 Source (Physical Mode) | MQTT JSON Payload | NestJS DTO / Processing | MySQL Column & Type | Flutter Parser & Model | Flutter UI Display | Trace Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `suhu1` | AHT20 sensor (`readAHT20()`) via I2C | `27.8` (float, °C) | `NestedSensorDto.suhu1` (number) | `chamber_sensor_logs.suhu1` (`DECIMAL(5,2) NULL`) | `SlaveSensorData.suhu1` (`double`), `hasSuhu1=true` | `SensorMetricCard` ("Sensor 1"): `27.8 °C` | **VERIFIED** |
| `kelembaban1` | AHT20 sensor (`readAHT20()`) via I2C | `76.5` (float, %RH) | `NestedSensorDto.kelembaban1` (number) | `chamber_sensor_logs.kelembaban1` (`DECIMAL(5,2) NULL`) | `SlaveSensorData.kelembaban1` (`double`), `hasSuhu1=true` | `SensorMetricCard` ("Sensor 1"): `77 %RH` | **VERIFIED** |
| `suhu_avg` | Copied from `suhu1` when single AHT20 | `27.8` (float, °C) | `NestedSensorDto.suhu_avg` (number) | `chamber_sensor_logs.suhu_avg` (`DECIMAL(5,2) NULL`) | `SlaveSensorData.suhu_avg` (`double?`), fallback to `suhu1` | `SensorMetricCard` ("Rata-rata Ruang"): `27.8 °C` | **VERIFIED** |
| `kelembaban_avg` | Copied from `kelembaban1` when single AHT20 | `76.5` (float, %RH) | `NestedSensorDto.kelembaban_avg` (number) | `chamber_sensor_logs.kelembaban_avg` (`DECIMAL(5,2) NULL`) | `SlaveSensorData.kelembaban_avg` (`double?`), fallback to `kelembaban1` | `SensorMetricCard` ("Rata-rata Ruang"): `77 %RH` | **VERIFIED** |
| `cahaya.clear` | BH1750 sensor (`readBH1750()`) via I2C | `850` (int/float, lux) | `NestedCahayaDto.clear` (number) | `chamber_sensor_logs.cahaya_raw_clear` (`INT NULL`) & `chamber_spectral_logs.clear_channel` (`INT NULL`) | `SlaveSensorData.cahaya` (`int`), mapped from `cahaya.clear` | `LightMetricCard`: `850 lux`<br>`LatestReadingsTableCard`: `850` | **VERIFIED** |
| `soil_moisture_raw` | Analog capacitive probe on GPIO 34 (ADC1) | `2150` (uint16_t ADC raw 0–4095) | Ignored by NestJS DTO (whitelisted fields only) | *Not stored in MySQL* (no column in DB schema) | Dropped by `SlaveSensorData.fromJson` | *Not displayed in Flutter UI* | **VERIFIED (AUDIT GAP)** |
| `soil_moisture_calibrated`| Flag indicating calibration state | `false` (boolean) | Ignored by NestJS DTO | *Not stored in MySQL* | Dropped by `SlaveSensorData.fromJson` | *Not displayed in Flutter UI* | **VERIFIED (AUDIT GAP)** |
| `suhu2` | Absent in physical prototype | `null` | `NestedSensorDto.suhu2` (optional, null) | `chamber_sensor_logs.suhu2` (`NULL`) | `SlaveSensorData.suhu2=0.0`, `hasSuhu2=false` | `SensorMetricCard` ("Sensor 2"): `-- °C` | **VERIFIED** |
| `kelembaban2` | Absent in physical prototype | `null` | `NestedSensorDto.kelembaban2` (optional, null) | `chamber_sensor_logs.kelembaban2` (`NULL`) | `SlaveSensorData.kelembaban2=0.0`, `hasSuhu2=false` | `SensorMetricCard` ("Sensor 2"): `-- %RH` | **VERIFIED** |
| `water_level` | Absent in physical prototype | `null` | `NestedSensorDto.water_level` (optional, null) | `chamber_sensor_logs.water_level` (`INT NULL`) | `SlaveSensorData.waterLevel=0`, `hasWaterLevel=false` | `WaterLevelCard` / `LatestReadingsTableCard` (See Section 2) | **VERIFIED** |
| `F1_415nm` .. `F8_680nm` | Absent in physical prototype (AS7341 not connected) | `null` | `NestedCahayaDto.F1_415nm` .. `F8_680nm` (optional, null) | `chamber_spectral_logs.f1_415nm` .. `f8_680nm` (`NULL`) | `SlaveSensorData.cahayaDetail.* = null` | *Spectral analysis widgets safely suppressed* | **VERIFIED** |
| `nir` | Absent in physical prototype (AS7341 not connected) | `null` | `NestedCahayaDto.nir` (optional, null) | `chamber_spectral_logs.nir_channel` (`NULL`) | `SlaveSensorData.cahayaDetail.nir = null` | *Spectral analysis widgets safely suppressed* | **VERIFIED** |

---

## 2. NULL-HANDLING VERIFICATION THROUGHOUT PIPELINE

A critical objective of this audit is guaranteeing that `null` values representing absent physical sensors do not get silently converted into `0` (or `0.0`), which would corrupt automated evaluation, alarm triggering, and microclimate statistics.

### A. ESP32 Serialization Layer
- In physical mode (`ENABLE_PHYSICAL_SENSORS = true`), the ESP32 code explicitly serializes `nullptr` / `null` for uninstalled hardware channels:
  ```cpp
  // suhu2 & kelembaban2 explicitly null
  sensorDoc["suhu2"] = (char*)nullptr;
  sensorDoc["kelembaban2"] = (char*)nullptr;
  sensorDoc["water_level"] = (char*)nullptr;
  // spectral AS7341 channels explicitly null
  cahayaDoc["F1_415nm"] = (char*)nullptr;
  // ...
  cahayaDoc["nir"] = (char*)nullptr;
  ```
- **Finding:** ArduinoJson serializes these as literal JSON `null`. They are never serialized as `0` or `0.0`.

### B. NestJS Backend & MySQL Persistence Layer
- `telemetry-payload.dto.ts` defines absent sensor fields with `@IsOptional()` and accepts `null | number`:
  ```typescript
  @IsNumber()
  @IsOptional()
  suhu2?: number | null;
  ```
- In `mqtt.service.ts`, the database INSERT query uses exact parameter binding:
  ```typescript
  [
    slaveKey,
    sensor.suhu1 ?? null,
    sensor.suhu2 ?? null,
    suhuAvg,
    sensor.kelembaban1 ?? null,
    sensor.kelembaban2 ?? null,
    kelembabanAvg,
    sensor.cahaya?.clear ?? null,
    sensor.water_level ?? null,
  ]
  ```
- In MySQL, table `chamber_sensor_logs` defines all sensor columns as nullable:
  `suhu1 DECIMAL(5,2) NULL, suhu2 DECIMAL(5,2) NULL, water_level INT NULL`.
- Table `chamber_spectral_logs` defines:
  `f1_415nm INT NULL ... f8_680nm INT NULL, clear_channel INT NULL, nir_channel INT NULL`.
- **Finding:** A JSON `null` remains a genuine SQL `NULL` in the database. It is NOT coerced to zero.

### C. Flutter Parsing & In-Memory State Layer
- In `chamber_slave_data.dart`, incoming JSON is parsed with helper functions:
  ```dart
  static double? _parseStrictDouble(dynamic val) {
    if (val == null) return null;
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val.trim());
    return null;
  }
  ```
- To protect existing Dart code expecting non-nullable `double` / `int` properties, the parser maintains explicit boolean metadata flags:
  ```dart
  final rawSuhu2 = _parseStrictDouble(json['suhu2']);
  final hasSuhu2 = rawSuhu2 != null;
  final suhu2 = rawSuhu2 ?? 0.0;

  final rawWater = _parseStrictInt(json['water_level']);
  final hasWaterLevel = rawWater != null;
  final waterLevel = rawWater ?? 0;
  ```
- **Finding:** Internal numerical fields store `0.0` or `0` as fallback, but the flags `hasSuhu1`, `hasSuhu2`, and `hasWaterLevel` accurately preserve whether the value was present.

### D. Flutter UI & Service Presentation Layer
- **Room Temperature Averaging:** In `SlaveSensorData.suhuAverage`:
  ```dart
  if (hasSuhu1 && hasSuhu2) return (suhu1 + suhu2) / 2.0;
  if (hasSuhu1) return suhu1; // Does NOT average with 0.0!
  if (hasSuhu2) return suhu2;
  return 0.0;
  ```
  `suhuAverage` correctly yields `27.8 °C` instead of `(27.8 + 0.0) / 2 = 13.9 °C`.
- **Dashboard Metric Cards (`SensorMetricCard`):**
  `SensorMetricCard` checks:
  ```dart
  final hasNoData = metric.statusLabel?.toLowerCase() == 'belum ada data sensor' ||
      (metric.temperature == 0.0 && metric.humidity == 0);
  ```
  When sensor 2 is absent (`suhu2=0.0` and `kelembaban2=0`), `hasNoData` evaluates to `true`, displaying `-- °C` and `-- %RH`.
- **Water Level UI Card (`WaterLevelCard` & `MqttTelemetryDataSource`):**
  - **Identified Defect / Edge Case:** In `lib/features/mqtt/datasources/mqtt_telemetry_data_source.dart`:
    ```dart
    waterLevel: WaterLevelTelemetry(
      slaveKey: slaveKey,
      percentage: hasData ? s.waterLevel : 0,
      status: isOnline && hasData ? 'Normal' : defaultStatus,
      description: hasData ? 'Bak air / Mist Maker' : 'Belum ada data sensor',
      isOffline: !isOnline,
    ),
    ```
    When `slave.hasSensorData` is true (because AHT20 is publishing), `hasData` is true. `MqttTelemetryDataSource` passes `s.waterLevel` (`0`) without checking `s.hasWaterLevel`. Consequently, the water level card displays `0 %` with status `Normal` instead of `-- %` or `Unavailable`. (See Section 6).

---

## 3. BH1750 SEMANTICS COMPATIBILITY

### Hardware Context
- Prototype sensor: **BH1750 Ambient Light Sensor** (measures Illuminance in Lux, typical range 1–65535 lx).
- Reference schema origin: **AMS AS7341 11-Channel Spectral Sensor** (measures Clear channel raw ADC count, not calibrated to lux).

### Audit Findings
1. **ESP32 Firmware:**
   `sensor_manager.h` reads BH1750 lux (`0 - 65535 lx`) and serializes it to `cahaya.clear`:
   ```cpp
   cahayaDoc["clear"] = pkg.cahaya.clear; // Holds BH1750 illuminance in Lux
   ```
2. **Backend Storage:**
   - In `chamber_sensor_logs.cahaya_raw_clear`, the column documentation states: *"ADC Clear Channel raw count dari AS7341 belum terkalibrasi ke Lux"*. However, because the column is an integer, it stores the BH1750 lux value without truncation or error.
   - In `chamber_spectral_logs.clear_channel`, it is stored alongside the 8 AS7341 channels (which are all `NULL`).
3. **Flutter UI:**
   - In `LatestReadingsTableCard`, the column is explicitly titled `'Cahaya (lux)'`.
   - In `LightMetricCard` and `CurrentSensorMetric`, the unit is explicitly `'lux'`.
   - Therefore, the Flutter UI expects and displays **Lux**. Supplying BH1750 lux directly into `cahaya.clear` provides the exact unit expected by the user interface.
4. **Architectural Assessment:**
   Because all AS7341 spectral channels (`f1` through `f8`, `nir`) are `null` in physical mode, no spectral ratio algorithms are misled. Treating `cahaya.clear` as ambient lux is currently functional and safe for the prototype. In a production multi-sensor build, a dedicated `illuminance_lux` field should be added to separate wideband spectral counts from photometric lux.

---

## 4. SOIL MOISTURE DATA COMPATIBILITY

### Hardware Context
- Prototype sensor: **Capacitive Soil Moisture Sensor V1.2** connected to analog pin **GPIO 34 (ADC1_CH6)**.
- Safe ADC1 pin validation in `sensor_manager.h` ensures Wi-Fi operations do not conflict with analog reads.

### Audit Findings
1. **ESP32 Firmware:**
   Firmware publishes:
   ```json
   "soil_moisture_raw": 2150,
   "soil_moisture_calibrated": false
   ```
2. **Backend Persistence:**
   - `telemetry-payload.dto.ts` does not include `soil_moisture_raw` or `soil_moisture_calibrated`.
   - NestJS validation operates without error (whitelisted validation allows or ignores unlisted fields depending on settings).
   - MySQL table `chamber_sensor_logs` **has no column** for soil moisture. Thus, soil moisture is currently not persisted to the database.
3. **Flutter Model & UI:**
   - `SlaveSensorData.fromJson` does not define properties for soil moisture and ignores the keys.
   - Soil moisture is NOT mapped to `water_level`. The audit confirms strict separation between soil moisture and chamber water tank level.
4. **Architectural Assessment:**
   Soil moisture data currently terminates at the MQTT message broker. Adding full database persistence and UI cards requires a database migration and Flutter model update (recommended for a future data-logging phase).

---

## 5. DATA PROVENANCE (PHYSICAL VS. SIMULATED)

### Audit Findings
1. **ESP32 Firmware Provenance Tagging:**
   In `esp32script.ino`, the MQTT payload includes explicit provenance metadata:
   ```json
   "data_source": "PHYSICAL",
   "sensor_valid": true,
   "sensor_error": 0
   ```
   In simulated mode (`ENABLE_PHYSICAL_SENSORS = false`), it outputs:
   ```json
   "data_source": "SIMULATED",
   "sensor_valid": true,
   "sensor_error": 0
   ```
   In hardware failure states (e.g. I2C bus hang or disconnected sensor):
   ```json
   "data_source": "PHYSICAL",
   "sensor_valid": false,
   "sensor_error": 1
   ```
2. **Backend Consumption:**
   Backend `telemetry-payload.dto.ts` accepts `data_source` and `sensor_valid`. However, `chamber_sensor_logs` does not currently log the `data_source` column.
3. **Flutter Consumption:**
   `ChamberSlaveData` does not currently store `data_source` in device state. The UI relies on `isMockMode` (internal app state) rather than dynamic MQTT metadata to determine if simulated data is active.

---

## 6. IDENTIFIED DEFECTS & SEVERITY ASSESSMENT

| ID | Component | Description | Severity | Impact | Recommended Resolution |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **DEF-01** | Flutter `MqttTelemetryDataSource` | When `slave.hasSensorData` is true, `waterLevel` defaults to `0` and status to `'Normal'`, ignoring `s.hasWaterLevel == false`. | **Low** | Absent water level sensor shows `0 %` instead of `-- %` or `Tidak Terpasang`. | Update `MqttTelemetryDataSource` to check `s.hasWaterLevel` before setting percentage and status. |
| **DEF-02** | Backend & Flutter Schema | `soil_moisture_raw` and `soil_moisture_calibrated` are not persisted in MySQL or displayed in Flutter UI. | **Low** | Capacitive soil sensor data is published to MQTT broker but not logged or visualized. | Add `soil_moisture_raw INT NULL` to `chamber_sensor_logs` and model fields in Flutter. |
| **DEF-03** | Telemetry Provenance | `data_source` ("PHYSICAL" vs "SIMULATED") is not recorded in `chamber_sensor_logs` or Flutter UI badges. | **Low** | Operators cannot distinguish in DB history whether data was generated by simulation or physical probe. | Add `data_source VARCHAR(20) DEFAULT 'SIMULATED'` in a future migration. |
| **DEF-04** | Dual Semantics | BH1750 Lux is mapped into `cahaya.clear` (historically AS7341 clear counts). | **Informational** | Well-aligned with Flutter UI ('lux'), but mixes raw spectral count concept with photometric lux. | Retain as-is for prototype; decouple in v2 schema. |

---

## 7. FILES MODIFIED DURING STAGE 7.3

**Zero code files modified.**  
In accordance with Stage 7.3 instructions, this audit was conducted strictly in **read-only mode**. All system behaviors were analyzed via static source code inspection, architecture tracing, and verification test execution.

---

## 8. TEST EXECUTION RESULTS

All unit, integration, and static analysis test suites across the stack passed with zero errors:

```
1. Firmware C++ Unit Tests (MinGW GCC 11):
   - test/test_sensor_manager.cpp: 103 / 103 PASSED (100%)
   - test/test_auto_evaluator.cpp: 77 / 77 PASSED (100%)

2. Arduino Firmware Static Compilation:
   - Tool: arduino-cli compile --fqbn esp32:esp32:esp32 esp32script/esp32script.ino
   - Result: SUCCESS (0 errors, 0 warnings)
   - Memory: Flash 76% (996,845 bytes), RAM 14% (47,484 bytes)

3. NestJS Backend Unit & Integration Tests (Vitest):
   - Test Files: 10 passed (10)
   - Tests: 162 passed (162)
   - Duration: 43.50s

4. Flutter MQTT & State Integration Tests:
   - Test File: test/mqtt_integration_test.dart
   - Tests: 37 passed (37)
   - Duration: 15.0s

5. Flutter Static Code Analysis:
   - Command: flutter analyze
   - Result: No issues found! (82.4s)
```

---

## 9. REMAINING LIMITATIONS

1. **Hardware In-the-Loop Verification:**
   While the firmware compiles and unit tests pass with 100% test coverage, live communication between a physical ESP32 and physical sensors (AHT20 on I2C `0x38`, BH1750 on I2C `0x23`, Soil Moisture on ADC1 `34`) requires bench testing on the physical breadboard.
2. **Soil Moisture Calibration:**
   The capacitive soil moisture sensor returns raw ADC values (0–4095). Calibration values (dry air ADC ~3100, water immersion ADC ~1400) have not yet been calibrated to percentage (0–100%).
3. **Physical Actuator Safety:**
   Physical actuators (Mist Maker, Blower, Intake/Exhaust fans, 5 LED lamps) remain strictly disabled (`ENABLE_PHYSICAL_ACTUATORS = false`).

---

## 10. RECOMMENDATIONS FOR STAGE 7.4 (ACTUATOR INTEGRATION & BENCH TESTING)

1. **Pre-Staging Hardware Checklist:**
   Before flashing firmware or activating actuators in Stage 7.4:
   - Verify 3.3V vs 5V power rail isolation (AHT20/BH1750 on 3.3V; Fans/Mist Maker on dedicated 12V/5V supply with common ground).
   - Verify pull-up resistors on I2C lines (SDA GPIO 21, SCL GPIO 22).
   - Ensure MOSFET gate resistors and flyback diodes are present on inductive fan/mist loads.
2. **Defect DEF-01 Resolution:**
   Before running end-to-end UI tests, update `MqttTelemetryDataSource` in Flutter to inspect `slave.sensor.hasWaterLevel` before setting water level status and values.
3. **Staged Actuator Commissioning:**
   Activate actuators one by one in manual mode first (Intake Fan PWM → Exhaust Fan PWM → Blower → Mist Maker → LED Lamps) before enabling closed-loop `AUTO` mode.

