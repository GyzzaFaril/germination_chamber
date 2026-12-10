#include <iostream>
#include <cmath>
#include <cstring>
#include <limits>
#include "../esp32script/sensor_manager.h"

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
  std::cout << " RUNNING SENSOR MANAGER V2 UNIT TESTS   " << std::endl;
  std::cout << "========================================" << std::endl;

  // 1. Valid simulated reading (AHT20 + BH1750 + Soil uncalibrated)
  ChamberSensorPackage pkg = generateSimulatedReading(28.34f, 76.26f, 1.67f, 2506, 5000);
  TEST_ASSERT(pkg.aht20Valid, "AHT20 marked valid");
  TEST_ASSERT(std::fabs(pkg.temperature.value - 28.3f) < 0.01f, "Temperature rounded to 28.3 C");
  TEST_ASSERT(std::fabs(pkg.humidity.value - 76.3f) < 0.01f, "Humidity rounded to 76.3 %");
  TEST_ASSERT(pkg.bh1750Valid, "BH1750 marked valid");
  TEST_ASSERT(std::fabs(pkg.light.lux - 1.67f) < 0.005f, "BH1750 light_lux preserves decimal 1.67");
  TEST_ASSERT(pkg.soilValid && pkg.soilMoisture.rawAdc == 2506, "Soil raw ADC 2506 valid");
  TEST_ASSERT(!pkg.soilMoisture.isCalibrated && std::isnan(pkg.soilMoisture.percent),
              "Uncalibrated soil moisture percent is NaN (serialized as JSON null)");

  // 2. Calibrated soil moisture percentage
  ChamberSensorPackage calPkg = generateSimulatedReading(28.0f, 80.0f, 100.0f, 2250, 6000, true, 3200, 1300);
  TEST_ASSERT(calPkg.soilMoisture.isCalibrated && std::fabs(calPkg.soilMoisture.percent - 50.0f) < 0.1f,
              "Calibrated soil moisture computes 50.0%");

  // 3. Invalid sensor data does NOT become 0 as if valid
  SingleSensorReading tOut, hOut;
  LightLuxReading lOut;
  SoilMoistureReading sOut;

  TEST_ASSERT(!validateTemperatureReading(std::numeric_limits<float>::quiet_NaN(), tOut), "Reject NaN temperature");
  TEST_ASSERT(!tOut.isValid && std::isnan(tOut.value), "Invalid temp stores NaN, not 0");
  TEST_ASSERT(!validateTemperatureReading(-5.0f, tOut), "Reject sub-zero temp");
  TEST_ASSERT(!validateTemperatureReading(65.0f, tOut), "Reject >60C temp");

  TEST_ASSERT(!validateHumidityReading(105.0f, hOut), "Reject >100% humidity");
  TEST_ASSERT(!hOut.isValid && std::isnan(hOut.value), "Invalid humidity stores NaN, not 0");

  TEST_ASSERT(!validateLightLuxReading(-1.0f, lOut), "Reject negative lux");
  TEST_ASSERT(!lOut.isValid && std::isnan(lOut.lux), "Invalid lux stores NaN, not 0");

  TEST_ASSERT(!validateSoilMoistureReading(5000, false, 3200, 1300, sOut), "Reject ADC > 4095");
  TEST_ASSERT(!sOut.isValid && sOut.rawAdc == -1, "Invalid ADC marked invalid");

  // 4. ADC1 Wi-Fi safe pin guard
  TEST_ASSERT(isSafeAdcPin(34), "GPIO 34 is safe ADC1 pin");
  TEST_ASSERT(!isSafeAdcPin(26), "GPIO 26 rejected as ADC2");
  TEST_ASSERT(!isSafeAdcPin(27), "GPIO 27 rejected as ADC2");
  TEST_ASSERT(!isSafeAdcPin(-1), "Unassigned pin rejected");

  // 5. Physical safety guards on host
  HardwareSensorConfig unverified = getDefaultHardwareSensorConfig();
  ChamberSensorPackage unvPkg = readPhysicalSensorsSafely(10000, unverified);
  TEST_ASSERT(!unvPkg.aht20Valid && unvPkg.overallError == SENSOR_ERR_UNVERIFIED_HARDWARE,
              "Unverified hardware config returns SENSOR_ERR_UNVERIFIED_HARDWARE");

  HardwareSensorConfig badSoilPin = unverified;
  badSoilPin.isHardwareConfigVerified = true;
  badSoilPin.i2cSdaPin = 21;
  badSoilPin.i2cSclPin = 22;
  badSoilPin.soilMoisturePin = 25; // ADC2 unsafe
  ChamberSensorPackage badPinPkg = readPhysicalSensorsSafely(10000, badSoilPin);
  TEST_ASSERT(badPinPkg.overallError == SENSOR_ERR_OUT_OF_RANGE, "Unsafe ADC2 soil pin rejected");

  // 6. Bridge to AutoSensorSnapshot
  AutoSensorSnapshot snap = bridgeToAutoSnapshot(pkg);
  TEST_ASSERT(snap.tempValid && snap.humidityValid && snap.lightValid && snap.soilValid,
              "Snapshot preserves all individual sensor validity flags");
  TEST_ASSERT(snap.timestampMs == 5000, "Snapshot preserves timestamp");

  std::cout << "========================================" << std::endl;
  std::cout << " RESULTS: " << g_passCount << " / " << g_testCount << " PASSED" << std::endl;
  std::cout << "========================================" << std::endl;
  return (g_passCount == g_testCount) ? 0 : 1;
}
