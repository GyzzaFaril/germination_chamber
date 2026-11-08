#include <iostream>
#include <cassert>
#include <cmath>
#include <cstring>
#include <string>
#include <limits>

// Include modul yang diuji
#include "esp32script/chamber_config.h"
#include "esp32script/auto_evaluator.h"
#include "esp32script/sensor_manager.h"

// Counter test
static int g_testCount = 0;
static int g_passCount = 0;

#define TEST_ASSERT(cond, msg) do { \
  g_testCount++; \
  if (cond) { \
    g_passCount++; \
    std::cout << "PASS: " << msg << std::endl; \
  } else { \
    std::cerr << "FAIL [LINE " << __LINE__ << "]: " << msg << std::endl; \
  } \
} while(0)

int main() {
  std::cout << "========================================" << std::endl;
  std::cout << " RUNNING SENSOR MANAGER C++ UNIT TESTS  " << std::endl;
  std::cout << " TAHAP 6A: HARDWARE ABSTRACTION & FAULTS" << std::endl;
  std::cout << "========================================" << std::endl;

  // ----------------------------------------------------
  // TEST GROUP 1: SIMULATED READING & DATA SOURCE TAGGING
  // ----------------------------------------------------
  {
    uint32_t now = 10000;
    ChamberSensorPackage pkg = generateSimulatedReading(28.0f, 28.4f, 75.0f, 76.0f, 80, now);

    TEST_ASSERT(pkg.dataSource == SENSOR_SOURCE_SIMULATED, "Data source tagged as SENSOR_SOURCE_SIMULATED");
    TEST_ASSERT(std::string(getSensorDataSourceName(pkg.dataSource)) == "SIMULATED", "Data source string is 'SIMULATED'");
    TEST_ASSERT(pkg.isValid == true, "Simulated reading within normal bounds is valid");
    TEST_ASSERT(pkg.overallError == SENSOR_ERR_NONE, "Simulated reading has SENSOR_ERR_NONE");
    TEST_ASSERT(std::fabs(pkg.tempAvg - 28.2f) < 0.001f, "tempAvg correctly averaged (28.2 C)");
    TEST_ASSERT(std::fabs(pkg.humidityAvg - 75.5f) < 0.001f, "humidityAvg correctly averaged (75.5 %)");
    TEST_ASSERT(pkg.waterLevel.value == 80.0f, "Water level is 80%");
    TEST_ASSERT(pkg.spectral.isValid == true, "Spectral data marked valid");
    TEST_ASSERT(pkg.spectral.clearChannel > 0, "Spectral clear channel has non-zero count");
  }

  // ----------------------------------------------------
  // TEST GROUP 2: PHYSICAL SENSOR SAFETY GUARD
  // ----------------------------------------------------
  {
    uint32_t now = 20000;
    ChamberSensorPackage physPkg = readPhysicalSensorsSafely(now);

    TEST_ASSERT(physPkg.dataSource == SENSOR_SOURCE_PHYSICAL, "Data source tagged as SENSOR_SOURCE_PHYSICAL");
    TEST_ASSERT(std::string(getSensorDataSourceName(physPkg.dataSource)) == "PHYSICAL", "Data source string is 'PHYSICAL'");
    TEST_ASSERT(physPkg.isValid == false, "Physical reading is guarded: isValid == false");
    TEST_ASSERT(physPkg.overallError == SENSOR_ERR_UNVERIFIED_HARDWARE, "Overall error is SENSOR_ERR_UNVERIFIED_HARDWARE");
    TEST_ASSERT(physPkg.temp1.isValid == false, "temp1 marked invalid");
    TEST_ASSERT(physPkg.temp1.errorCode == SENSOR_ERR_UNVERIFIED_HARDWARE, "temp1 errorCode is SENSOR_ERR_UNVERIFIED_HARDWARE");
    TEST_ASSERT(physPkg.humidity1.isValid == false, "humidity1 marked invalid");
    TEST_ASSERT(physPkg.waterLevel.isValid == false, "waterLevel marked invalid");
    TEST_ASSERT(physPkg.spectral.isValid == false, "spectral marked invalid");
  }

  // ----------------------------------------------------
  // TEST GROUP 3: BOUNDS & MATEMATIKA VALIDATION
  // ----------------------------------------------------
  {
    SingleSensorReading r;

    // Suhu di bawah 0°C
    bool tLow = validateTemperatureReading(-5.0f, r);
    TEST_ASSERT(!tLow && !r.isValid, "Reject sub-zero temperature (-5.0 C)");
    TEST_ASSERT(r.errorCode == SENSOR_ERR_OUT_OF_RANGE, "Error code OUT_OF_RANGE for sub-zero temp");

    // Suhu di atas 60°C
    bool tHigh = validateTemperatureReading(65.0f, r);
    TEST_ASSERT(!tHigh && !r.isValid, "Reject extreme temperature (65.0 C)");
    TEST_ASSERT(r.errorCode == SENSOR_ERR_OUT_OF_RANGE, "Error code OUT_OF_RANGE for extreme temp");

    // Suhu NaN
    float nanVal = std::numeric_limits<float>::quiet_NaN();
    bool tNan = validateTemperatureReading(nanVal, r);
    TEST_ASSERT(!tNan && !r.isValid, "Reject NaN temperature");
    TEST_ASSERT(r.errorCode == SENSOR_ERR_INVALID_MATH, "Error code INVALID_MATH for NaN temp");

    // Suhu Infinity
    float infVal = std::numeric_limits<float>::infinity();
    bool tInf = validateTemperatureReading(infVal, r);
    TEST_ASSERT(!tInf && !r.isValid, "Reject Infinity temperature");
    TEST_ASSERT(r.errorCode == SENSOR_ERR_INVALID_MATH, "Error code INVALID_MATH for Inf temp");

    // Kelembapan di bawah 5%
    bool hLow = validateHumidityReading(2.0f, r);
    TEST_ASSERT(!hLow && !r.isValid, "Reject humidity < 5%");
    TEST_ASSERT(r.errorCode == SENSOR_ERR_OUT_OF_RANGE, "Error code OUT_OF_RANGE for humidity < 5%");

    // Kelembapan di atas 100%
    bool hHigh = validateHumidityReading(105.0f, r);
    TEST_ASSERT(!hHigh && !r.isValid, "Reject humidity > 100%");
    TEST_ASSERT(r.errorCode == SENSOR_ERR_OUT_OF_RANGE, "Error code OUT_OF_RANGE for humidity > 100%");

    // Level air di luar 0-100%
    bool wLow = validateWaterLevelReading(-10.0f, r);
    TEST_ASSERT(!wLow && !r.isValid, "Reject negative water level");
    bool wHigh = validateWaterLevelReading(110.0f, r);
    TEST_ASSERT(!wHigh && !r.isValid, "Reject water level > 100%");
  }

  // ----------------------------------------------------
  // TEST GROUP 4: DUAL SENSOR DEVIATION & REDUNDANCY
  // ----------------------------------------------------
  {
    uint32_t now = 30000;
    // Suhu 1 = 25.0°C, Suhu 2 = 32.0°C -> Selisih 7°C (> batas 5°C)
    ChamberSensorPackage pkgDev = generateSimulatedReading(25.0f, 32.0f, 80.0f, 81.0f, 60, now);
    TEST_ASSERT(pkgDev.overallError == SENSOR_ERR_DEVIATION_HIGH, "High temperature deviation triggers SENSOR_ERR_DEVIATION_HIGH");
    TEST_ASSERT(pkgDev.temp1.errorCode == SENSOR_ERR_DEVIATION_HIGH, "temp1 flagged DEVIATION_HIGH");
    TEST_ASSERT(pkgDev.temp2.errorCode == SENSOR_ERR_DEVIATION_HIGH, "temp2 flagged DEVIATION_HIGH");

    // Kelembapan 1 = 70%, Kelembapan 2 = 90% -> Selisih 20% (> batas 15%)
    ChamberSensorPackage pkgHumDev = generateSimulatedReading(27.0f, 27.2f, 70.0f, 90.0f, 60, now);
    TEST_ASSERT(pkgHumDev.overallError == SENSOR_ERR_DEVIATION_HIGH, "High humidity deviation triggers SENSOR_ERR_DEVIATION_HIGH");

    // Redundansi: sensor 1 rusak (out of range), sensor 2 valid
    ChamberSensorPackage pkgPartial = generateSimulatedReading(-10.0f, 28.0f, 80.0f, 81.0f, 50, now);
    TEST_ASSERT(pkgPartial.isValid == true, "Partial sensor package still valid using healthy redundant sensor");
    TEST_ASSERT(std::fabs(pkgPartial.tempAvg - 28.0f) < 0.001f, "tempAvg falls back to sensor 2 (28.0 C)");
    TEST_ASSERT(!pkgPartial.temp1.isValid, "Sensor 1 marked invalid");
    TEST_ASSERT(pkgPartial.temp2.isValid, "Sensor 2 marked valid");

    // Keduanya rusak -> package invalid
    ChamberSensorPackage pkgBothFail = generateSimulatedReading(-10.0f, 80.0f, 80.0f, 81.0f, 50, now);
    TEST_ASSERT(pkgBothFail.isValid == false, "Both temperature sensors invalid makes package invalid");
  }

  // ----------------------------------------------------
  // TEST GROUP 5: BRIDGE TO AUTO SENSOR SNAPSHOT
  // ----------------------------------------------------
  {
    uint32_t now = 50000;
    ChamberConfig cfg = getDefaultChamberConfig();
    cfg.status = CONFIG_STATUS_CONFIRMED;
    cfg.operatingMode = MODE_AUTO;

    AutoEvaluatorState state = getDefaultAutoEvaluatorState();
    AutoActuatorTargets targets;
    std::memset(&targets, 0, sizeof(targets));

    // 5.1: Valid snapshot integration
    ChamberSensorPackage validPkg = generateSimulatedReading(27.5f, 27.5f, 75.0f, 75.0f, 70, now);
    AutoSensorSnapshot snapshotValid = bridgeToAutoSnapshot(validPkg, now);

    TEST_ASSERT(snapshotValid.isValid == true, "Bridge outputs valid snapshot for fresh valid package");
    TEST_ASSERT(snapshotValid.waterLevel == 70, "Bridge maps water level correctly");
    TEST_ASSERT(std::fabs(snapshotValid.tempAvg - 27.5f) < 0.001f, "Bridge maps tempAvg correctly");

    AutoDecisionResult decValid = evaluateAutoControl(cfg, snapshotValid, targets, state, now, true);
    TEST_ASSERT(decValid.status == AUTO_STATUS_APPLY_CHANGES || decValid.status == AUTO_STATUS_HOLD || decValid.status == AUTO_STATUS_NO_OP,
                "Auto evaluator functions normally on valid bridged snapshot");

    // 5.2: Physical unverified package integration -> AUTO safe-state
    ChamberSensorPackage physPkg = readPhysicalSensorsSafely(now);
    AutoSensorSnapshot snapshotPhys = bridgeToAutoSnapshot(physPkg, now);

    TEST_ASSERT(snapshotPhys.isValid == false, "Bridge outputs invalid snapshot for unverified physical package");
    AutoDecisionResult decPhys = evaluateAutoControl(cfg, snapshotPhys, targets, state, now, true);
    TEST_ASSERT(decPhys.status == AUTO_STATUS_FAILSAFE_INVALID_DATA, "Auto evaluator enters FAILSAFE_INVALID_DATA on unverified physical package");
    TEST_ASSERT(decPhys.targets.mistMaker == false, "Mist maker forced OFF in physical unverified safe-state");
    TEST_ASSERT(decPhys.targets.blower == false, "Blower forced OFF in physical unverified safe-state");
    TEST_ASSERT(decPhys.targets.intakeFan == 20, "Intake fan at failsafe 20% in physical unverified safe-state");
  }

  // ----------------------------------------------------
  // TEST GROUP 6: STALE DATA DETECTION
  // ----------------------------------------------------
  {
    uint32_t tRead = 10000;
    ChamberSensorPackage pkg = generateSimulatedReading(27.0f, 27.0f, 80.0f, 80.0f, 60, tRead);

    // Kasus 6.1: Waktu sekarang 25s kemudian (25.000 ms < 30.000 ms) -> Segar
    uint32_t tCheckFresh = tRead + 25000;
    AutoSensorSnapshot snapFresh = bridgeToAutoSnapshot(pkg, tCheckFresh);
    TEST_ASSERT(snapFresh.isValid == true, "Snapshot is fresh at 25s elapsed");

    // Kasus 6.2: Waktu sekarang 35s kemudian (35.000 ms > 30.000 ms) -> Stale
    uint32_t tCheckStale = tRead + 35000;
    AutoSensorSnapshot snapStale = bridgeToAutoSnapshot(pkg, tCheckStale);
    TEST_ASSERT(snapStale.isValid == true, "Snapshot payload itself has valid hardware status");
    TEST_ASSERT((tCheckStale - snapStale.timestampMs) > SensorConstants::MAX_SENSOR_STALE_MS, "Snapshot elapsed time exceeds stale threshold 30s");

    ChamberConfig cfg = getDefaultChamberConfig();
    cfg.status = CONFIG_STATUS_CONFIRMED;
    cfg.operatingMode = MODE_AUTO;
    AutoEvaluatorState state = getDefaultAutoEvaluatorState();
    AutoActuatorTargets targets;
    std::memset(&targets, 0, sizeof(targets));

    AutoDecisionResult decStale = evaluateAutoControl(cfg, snapStale, targets, state, tCheckStale, true);
    TEST_ASSERT(decStale.status == AUTO_STATUS_FAILSAFE_STALE, "Auto evaluator triggers FAILSAFE_STALE when bridge snapshot is stale");
    TEST_ASSERT(decStale.targets.mistMaker == false, "Mist maker forced OFF on stale snapshot");
  }

  // ----------------------------------------------------
  // TEST GROUP 7: SENSIRION SHT31 PROTOCOL & CRC-8
  // ----------------------------------------------------
  {
    // 7.1: Sensirion standard test vector: 0xBEEF -> CRC = 0x92
    uint8_t testVec[2] = {0xBE, 0xEF};
    uint8_t crcVec = calculateSensirionCRC8(testVec, 2);
    TEST_ASSERT(crcVec == 0x92, "Sensirion CRC-8 algorithm produces 0x92 for test vector {0xBE, 0xEF}");

    // 7.2: Generate valid SHT31 frame:
    // rawT = 0x6666 (26214) -> T = -45 + 175 * (26214 / 65535) = 25.0°C
    // rawH = 0x9999 (39321) -> RH = 100 * (39321 / 65535) = 60.0%
    uint8_t validFrame[6];
    validFrame[0] = 0x66;
    validFrame[1] = 0x66;
    validFrame[2] = calculateSensirionCRC8(&validFrame[0], 2);
    validFrame[3] = 0x99;
    validFrame[4] = 0x99;
    validFrame[5] = calculateSensirionCRC8(&validFrame[3], 2);

    float parsedT = 0.0f;
    float parsedH = 0.0f;
    SensorErrorCode errCode = SENSOR_ERR_NONE;

    bool parseOk = parseSHT31RawBytes(validFrame, parsedT, parsedH, errCode);
    TEST_ASSERT(parseOk == true, "parseSHT31RawBytes succeeds on valid frame with matching CRC");
    TEST_ASSERT(errCode == SENSOR_ERR_NONE, "Error code is SENSOR_ERR_NONE on valid SHT31 frame");
    TEST_ASSERT(std::fabs(parsedT - 25.0f) < 0.1f, "Parsed temperature is approx 25.0 C");
    TEST_ASSERT(std::fabs(parsedH - 60.0f) < 0.1f, "Parsed humidity is approx 60.0 %");

    // 7.3: Corrupt Temperature CRC
    uint8_t corruptTempFrame[6];
    std::memcpy(corruptTempFrame, validFrame, 6);
    corruptTempFrame[2] ^= 0xFF; // Invert CRC byte
    bool parseTempCorrupt = parseSHT31RawBytes(corruptTempFrame, parsedT, parsedH, errCode);
    TEST_ASSERT(parseTempCorrupt == false, "Reject frame with corrupt temperature CRC");
    TEST_ASSERT(errCode == SENSOR_ERR_CRC_FAIL, "Error code is SENSOR_ERR_CRC_FAIL on corrupt temp CRC");

    // 7.4: Corrupt Humidity CRC
    uint8_t corruptHumFrame[6];
    std::memcpy(corruptHumFrame, validFrame, 6);
    corruptHumFrame[5] ^= 0x55; // Corrupt CRC byte
    bool parseHumCorrupt = parseSHT31RawBytes(corruptHumFrame, parsedT, parsedH, errCode);
    TEST_ASSERT(parseHumCorrupt == false, "Reject frame with corrupt humidity CRC");
    TEST_ASSERT(errCode == SENSOR_ERR_CRC_FAIL, "Error code is SENSOR_ERR_CRC_FAIL on corrupt hum CRC");
  }

  // ----------------------------------------------------
  // TEST GROUP 8: AMS AS7341 SPECTRAL CHANNEL PARSER
  // ----------------------------------------------------
  {
    uint16_t raw10[10] = {1000, 2000, 3000, 4000, 5000, 6000, 7000, 8000, 25000, 1500};
    SpectralReading spec;
    SensorErrorCode errCode = SENSOR_ERR_NONE;

    bool specOk = parseAS7341RawChannels(raw10, spec, errCode);
    TEST_ASSERT(specOk == true, "parseAS7341RawChannels succeeds");
    TEST_ASSERT(spec.f1_415nm == 1000, "Channel F1 415nm mapped accurately");
    TEST_ASSERT(spec.f4_515nm == 4000, "Channel F4 515nm mapped accurately");
    TEST_ASSERT(spec.f8_680nm == 8000, "Channel F8 680nm mapped accurately");
    TEST_ASSERT(spec.clearChannel == 25000, "Clear channel mapped accurately");
    TEST_ASSERT(spec.nirChannel == 1500, "NIR channel mapped accurately");
    TEST_ASSERT(spec.isValid == true, "Spectral reading marked valid");
  }

  // ----------------------------------------------------
  // TEST GROUP 9: ADC PIN SAFETY GUARD (ADC1 vs ADC2)
  // ----------------------------------------------------
  {
    // Valid ADC1 pins on ESP32 (Aman bersama Wi-Fi)
    TEST_ASSERT(isSafeAdcPin(32) == true, "GPIO 32 is safe ADC1 pin");
    TEST_ASSERT(isSafeAdcPin(33) == true, "GPIO 33 is safe ADC1 pin");
    TEST_ASSERT(isSafeAdcPin(34) == true, "GPIO 34 is safe ADC1 pin");
    TEST_ASSERT(isSafeAdcPin(35) == true, "GPIO 35 is safe ADC1 pin");
    TEST_ASSERT(isSafeAdcPin(36) == true, "GPIO 36 is safe ADC1 pin");
    TEST_ASSERT(isSafeAdcPin(39) == true, "GPIO 39 is safe ADC1 pin");

    // Unsafe ADC2 pins (Bentrok dengan radio Wi-Fi ESP32)
    TEST_ASSERT(isSafeAdcPin(0) == false, "GPIO 0 rejected (ADC2 / Strapping)");
    TEST_ASSERT(isSafeAdcPin(2) == false, "GPIO 2 rejected (ADC2 / Strapping)");
    TEST_ASSERT(isSafeAdcPin(4) == false, "GPIO 4 rejected (ADC2)");
    TEST_ASSERT(isSafeAdcPin(12) == false, "GPIO 12 rejected (ADC2 / Strapping)");
    TEST_ASSERT(isSafeAdcPin(14) == false, "GPIO 14 rejected (ADC2)");
    TEST_ASSERT(isSafeAdcPin(25) == false, "GPIO 25 rejected (ADC2)");
    TEST_ASSERT(isSafeAdcPin(26) == false, "GPIO 26 rejected (ADC2)");
    TEST_ASSERT(isSafeAdcPin(-1) == false, "Unassigned pin (-1) rejected");
  }

  // ----------------------------------------------------
  // TEST GROUP 10: HARDWARE SENSOR ADAPTER GUARD
  // ----------------------------------------------------
  {
    uint32_t now = 70000;

    // 10.1: Default unverified hardware config
    HardwareSensorConfig defHw = getDefaultHardwareSensorConfig();
    TEST_ASSERT(defHw.isHardwareConfigVerified == false, "Default config has isHardwareConfigVerified == false");
    TEST_ASSERT(defHw.i2cSdaPin == -1, "Default i2cSdaPin is -1");
    TEST_ASSERT(defHw.i2cSclPin == -1, "Default i2cSclPin is -1");

    ChamberSensorPackage pkgUnverified = readPhysicalSensorsSafely(now, defHw);
    TEST_ASSERT(pkgUnverified.overallError == SENSOR_ERR_UNVERIFIED_HARDWARE, "Unverified config returns SENSOR_ERR_UNVERIFIED_HARDWARE");
    TEST_ASSERT(pkgUnverified.isValid == false, "Unverified config returns isValid == false");

    // 10.2: Verified I2C but unsafe ADC2 pin for water level
    HardwareSensorConfig badAdcConfig = defHw;
    badAdcConfig.isHardwareConfigVerified = true;
    badAdcConfig.i2cSdaPin = 21;
    badAdcConfig.i2cSclPin = 22;
    badAdcConfig.waterType = WATER_SENSOR_RESISTIVE_ANALOG;
    badAdcConfig.waterLevelPin = 25; // GPIO 25 is ADC2! Unsafe!

    ChamberSensorPackage pkgBadAdc = readPhysicalSensorsSafely(now, badAdcConfig);
    TEST_ASSERT(pkgBadAdc.overallError == SENSOR_ERR_OUT_OF_RANGE, "Unsafe ADC2 pin flags SENSOR_ERR_OUT_OF_RANGE");
    TEST_ASSERT(pkgBadAdc.waterLevel.errorCode == SENSOR_ERR_OUT_OF_RANGE, "waterLevel marked SENSOR_ERR_OUT_OF_RANGE on ADC2 pin");

    // 10.3: Verified I2C with safe ADC1 pin (GPIO 34)
    HardwareSensorConfig safeConfig = defHw;
    safeConfig.isHardwareConfigVerified = true;
    safeConfig.i2cSdaPin = 21;
    safeConfig.i2cSclPin = 22;
    safeConfig.waterType = WATER_SENSOR_RESISTIVE_ANALOG;
    safeConfig.waterLevelPin = 34; // GPIO 34 is ADC1 (Safe!)

    ChamberSensorPackage pkgSafe = readPhysicalSensorsSafely(now, safeConfig);
    // Di desktop/host tanpa sensor fisik riil terpasang di bus, adaptor mengembalikan SENSOR_ERR_DISCONNECTED
    TEST_ASSERT(pkgSafe.overallError == SENSOR_ERR_DISCONNECTED, "Verified config without physical bus returns SENSOR_ERR_DISCONNECTED");
    TEST_ASSERT(pkgSafe.isValid == false, "Package remains isValid == false when probe disconnected");
  }

  std::cout << "========================================" << std::endl;
  std::cout << " RESULTS: " << g_passCount << " / " << g_testCount << " PASSED" << std::endl;
  std::cout << "========================================" << std::endl;

  return (g_passCount == g_testCount) ? 0 : 1;
}
