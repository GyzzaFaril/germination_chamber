#include <iostream>
#include <cassert>
#include <cstring>
#include "../esp32script/chamber_config.h"

int tests_run = 0;
int tests_passed = 0;

#define ASSERT_TEST(cond, msg) do { \
  tests_run++; \
  if (!(cond)) { \
    std::cerr << "FAIL: " << msg << " (Line " << __LINE__ << ")" << std::endl; \
  } else { \
    tests_passed++; \
    std::cout << "PASS: " << msg << std::endl; \
  } \
} while(0)

void test_default_config() {
  ChamberConfig cfg = getDefaultChamberConfig();
  char errBuf[128] = {0};

  ASSERT_TEST(cfg.magic == CONFIG_MAGIC, "Default config has correct CONFIG_MAGIC");
  ASSERT_TEST(cfg.schemaVersion == CURRENT_CONFIG_SCHEMA_VERSION, "Default config has current schema version");
  ASSERT_TEST(cfg.status == CONFIG_STATUS_DEFAULT_UNCONFIRMED, "Default config status is DEFAULT_UNCONFIRMED");
  ASSERT_TEST(cfg.operatingMode == MODE_MANUAL, "Default config operating mode is MODE_MANUAL");
  ASSERT_TEST(strcmp(cfg.slaveKey, "slave1") == 0, "Default config slaveKey is slave1");

  bool valid = validateChamberConfig(cfg, errBuf, sizeof(errBuf));
  ASSERT_TEST(valid, "Default config passes validation");
  ASSERT_TEST(strlen(errBuf) == 0, "Default config validation returns no error");
}

void test_temperature_validation() {
  ChamberConfig cfg = getDefaultChamberConfig();
  char errBuf[128] = {0};

  // Case 1: Inverted lower > setpoint
  cfg.tempLower = 29.0f;
  cfg.tempSetpoint = 28.0f;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject tempLower > tempSetpoint");

  // Case 2: Inverted setpoint > upper
  cfg = getDefaultChamberConfig();
  cfg.tempSetpoint = 31.0f;
  cfg.tempUpper = 30.0f;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject tempSetpoint > tempUpper");

  // Case 3: Out of range lower (< 0)
  cfg = getDefaultChamberConfig();
  cfg.tempLower = -1.0f;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject tempLower < 0.0");

  // Case 4: Out of range upper (> 50)
  cfg = getDefaultChamberConfig();
  cfg.tempUpper = 51.0f;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject tempUpper > 50.0");
}

void test_humidity_validation() {
  ChamberConfig cfg = getDefaultChamberConfig();
  char errBuf[128] = {0};

  // Inverted lower > setpoint
  cfg.humidityLower = 86.0f;
  cfg.humiditySetpoint = 85.0f;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject humidityLower > humiditySetpoint");

  // Inverted setpoint > upper
  cfg = getDefaultChamberConfig();
  cfg.humiditySetpoint = 92.0f;
  cfg.humidityUpper = 90.0f;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject humiditySetpoint > humidityUpper");

  // Out of range upper (> 100)
  cfg = getDefaultChamberConfig();
  cfg.humidityUpper = 101.0f;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject humidityUpper > 100.0");
}

void test_light_validation() {
  ChamberConfig cfg = getDefaultChamberConfig();
  char errBuf[128] = {0};

  // Inverted lower > setpoint
  cfg.lightLower = 7500;
  cfg.lightSetpoint = 7000;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject lightLower > lightSetpoint");

  // Inverted setpoint > upper
  cfg = getDefaultChamberConfig();
  cfg.lightSetpoint = 8500;
  cfg.lightUpper = 8000;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject lightSetpoint > lightUpper");

  // Out of range upper (> 20000)
  cfg = getDefaultChamberConfig();
  cfg.lightUpper = 25000;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject lightUpper > 20000");
}

void test_fans_and_timing_validation() {
  ChamberConfig cfg = getDefaultChamberConfig();
  char errBuf[128] = {0};

  // Fan speed > 100%
  cfg.intakeFanSpeed = 101;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject intakeFanSpeed > 100");

  cfg = getDefaultChamberConfig();
  cfg.exhaustFanSpeed = 120;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject exhaustFanSpeed > 100");

  // Timing > 3600
  cfg = getDefaultChamberConfig();
  cfg.blowerDelay = 3601;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject blowerDelay > 3600");

  cfg = getDefaultChamberConfig();
  cfg.mistOff = 4000;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject mistOff > 3600");
}

void test_schema_magic_and_identity() {
  ChamberConfig cfg = getDefaultChamberConfig();
  char errBuf[128] = {0};

  // Invalid magic
  cfg.magic = 0xDEADBEEF;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject invalid magic header");

  // Schema version mismatch
  cfg = getDefaultChamberConfig();
  cfg.schemaVersion = 99;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject unsupported schema version");

  // Invalid slaveKey
  cfg = getDefaultChamberConfig();
  strcpy(cfg.slaveKey, "invalid_chamber");
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject slaveKey without 'slave' prefix");

  cfg = getDefaultChamberConfig();
  cfg.slaveKey[0] = '\0';
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject empty slaveKey");

  // Invalid operating mode
  cfg = getDefaultChamberConfig();
  cfg.operatingMode = (OperatingMode)5;
  ASSERT_TEST(!validateChamberConfig(cfg, errBuf, sizeof(errBuf)), "Reject invalid operating mode value");
}

void test_checksum_and_dirty_checking() {
  ChamberConfig cfg1 = getDefaultChamberConfig();
  ChamberConfig cfg2 = getDefaultChamberConfig();

  ASSERT_TEST(isConfigEqual(cfg1, cfg2), "isConfigEqual returns true for identical configs");

  cfg2.tempSetpoint = 27.5f;
  ASSERT_TEST(!isConfigEqual(cfg1, cfg2), "isConfigEqual detects change in tempSetpoint");

  uint32_t crc1 = calculateConfigCRC32(&cfg1);
  cfg1.tempSetpoint = 29.0f;
  uint32_t crc2 = calculateConfigCRC32(&cfg1);
  ASSERT_TEST(crc1 != crc2, "calculateConfigCRC32 changes when struct field changes");
}

void test_atomic_rollback_simulation() {
  // Simulasikan state RAM aktif
  ChamberConfig activeConfig = getDefaultChamberConfig();
  ChamberConfig originalActive = activeConfig;

  // Kandidat konfigurasi tidak lengkap / invalid
  ChamberConfig badCandidate = getDefaultChamberConfig();
  badCandidate.tempLower = 35.0f;
  badCandidate.tempSetpoint = 25.0f; // Invalid: lower > setpoint

  char errBuf[128] = {0};
  bool candidateValid = validateChamberConfig(badCandidate, errBuf, sizeof(errBuf));
  ASSERT_TEST(!candidateValid, "Candidate fails validation");

  // Pola rollback: jika candidate tidak valid, activeConfig TIDAK BOLEH berubah
  if (candidateValid) {
    activeConfig = badCandidate;
  }

  ASSERT_TEST(isConfigEqual(activeConfig, originalActive), "Active config retained unmodified (atomic protection)");
}

void test_parse_and_validate_setpoint_payload() {
  ChamberConfig active = getDefaultChamberConfig();
  ChamberConfig candidate;
  char errBuf[128] = {0};
  uint32_t outVer = 0;

  // Case 1: Valid grouped JSON payload
  const char* validJson =
    "{\"version\":100,\"slaveKey\":\"slave1\","
    "\"temp\":{\"target\":27.5,\"lower\":25.0,\"upper\":29.0},"
    "\"humidity\":{\"target\":82.0,\"lower\":78.0,\"upper\":88.0},"
    "\"light\":{\"target\":7500,\"lower\":6500,\"upper\":8500},"
    "\"ventilation\":{\"intakeFanSpeed\":70,\"exhaustFanSpeed\":55},"
    "\"timing\":{\"blowerDelay\":45,\"mistOff\":40}}";

  bool ok = parseAndValidateSetpointPayload(validJson, active, candidate, errBuf, sizeof(errBuf), outVer);
  ASSERT_TEST(ok, "Parse and validate complete valid setpoint JSON payload");
  ASSERT_TEST(outVer == 100, "Extracts version 100 correctly");
  ASSERT_TEST(candidate.tempSetpoint == 27.5f, "Target temperature 27.5 applied");
  ASSERT_TEST(candidate.status == CONFIG_STATUS_CONFIRMED, "Status set to CONFIRMED");

  // Case 2: Reject older version when active is already confirmed
  active = candidate; // Sekarang v100 dan CONFIRMED
  const char* staleJson =
    "{\"version\":99,\"slaveKey\":\"slave1\","
    "\"temp\":{\"target\":27.5,\"lower\":25.0,\"upper\":29.0},"
    "\"humidity\":{\"target\":82.0,\"lower\":78.0,\"upper\":88.0},"
    "\"light\":{\"target\":7500,\"lower\":6500,\"upper\":8500},"
    "\"ventilation\":{\"intakeFanSpeed\":70,\"exhaustFanSpeed\":55},"
    "\"timing\":{\"blowerDelay\":45,\"mistOff\":40}}";
  bool staleOk = parseAndValidateSetpointPayload(staleJson, active, candidate, errBuf, sizeof(errBuf), outVer);
  ASSERT_TEST(!staleOk, "Reject stale older version (v99 < v100)");

  // Case 3: Reject wrong slaveKey
  const char* wrongSlaveJson =
    "{\"version\":101,\"slaveKey\":\"slave99\","
    "\"temp\":{\"target\":27.5,\"lower\":25.0,\"upper\":29.0},"
    "\"humidity\":{\"target\":82.0,\"lower\":78.0,\"upper\":88.0},"
    "\"light\":{\"target\":7500,\"lower\":6500,\"upper\":8500},"
    "\"ventilation\":{\"intakeFanSpeed\":70,\"exhaustFanSpeed\":55},"
    "\"timing\":{\"blowerDelay\":45,\"mistOff\":40}}";
  bool wrongSlaveOk = parseAndValidateSetpointPayload(wrongSlaveJson, active, candidate, errBuf, sizeof(errBuf), outVer);
  ASSERT_TEST(!wrongSlaveOk, "Reject mismatched slaveKey (slave99 vs slave1)");

  // Case 4: Reject incomplete payload (missing timing group)
  const char* incompleteJson =
    "{\"version\":102,\"slaveKey\":\"slave1\","
    "\"temp\":{\"target\":27.5,\"lower\":25.0,\"upper\":29.0},"
    "\"humidity\":{\"target\":82.0,\"lower\":78.0,\"upper\":88.0},"
    "\"light\":{\"target\":7500,\"lower\":6500,\"upper\":8500},"
    "\"ventilation\":{\"intakeFanSpeed\":70,\"exhaustFanSpeed\":55}}";
  bool incOk = parseAndValidateSetpointPayload(incompleteJson, active, candidate, errBuf, sizeof(errBuf), outVer);
  ASSERT_TEST(!incOk, "Reject incomplete payload missing timing parameters");

  // Case 5: Reject inverted temperature bound (lower > target)
  const char* invertedJson =
    "{\"version\":103,\"slaveKey\":\"slave1\","
    "\"temp\":{\"target\":26.0,\"lower\":28.0,\"upper\":30.0},"
    "\"humidity\":{\"target\":82.0,\"lower\":78.0,\"upper\":88.0},"
    "\"light\":{\"target\":7500,\"lower\":6500,\"upper\":8500},"
    "\"ventilation\":{\"intakeFanSpeed\":70,\"exhaustFanSpeed\":55},"
    "\"timing\":{\"blowerDelay\":45,\"mistOff\":40}}";
  bool invOk = parseAndValidateSetpointPayload(invertedJson, active, candidate, errBuf, sizeof(errBuf), outVer);
  ASSERT_TEST(!invOk, "Reject inverted temperature bound (tempLower > tempTarget)");

  // Case 6: Same version (v100), identical parameters -> ALLOW (Idempotent)
  bool sameIdenticalOk = parseAndValidateSetpointPayload(validJson, active, candidate, errBuf, sizeof(errBuf), outVer);
  ASSERT_TEST(sameIdenticalOk, "Same version with identical parameters allowed idempotently");

  // Case 7: Same version (v100), DIFFERENT parameters -> REJECT (Conflict)
  const char* sameConflictingJson =
    "{\"version\":100,\"slaveKey\":\"slave1\","
    "\"temp\":{\"target\":29.0,\"lower\":25.0,\"upper\":30.0}," // temp target changed from 27.5 to 29.0
    "\"humidity\":{\"target\":82.0,\"lower\":78.0,\"upper\":88.0},"
    "\"light\":{\"target\":7500,\"lower\":6500,\"upper\":8500},"
    "\"ventilation\":{\"intakeFanSpeed\":70,\"exhaustFanSpeed\":55},"
    "\"timing\":{\"blowerDelay\":45,\"mistOff\":40}}";
  bool conflictOk = parseAndValidateSetpointPayload(sameConflictingJson, active, candidate, errBuf, sizeof(errBuf), outVer);
  ASSERT_TEST(!conflictOk, "Reject conflicting configuration with same version number");
  ASSERT_TEST(strstr(errBuf, "Konflik versi") != NULL, "Conflict error message returned");

  // Case 8: Reject oversized payload (> 2048 bytes)
  std::string hugePayload = "{\"version\":105,\"slaveKey\":\"slave1\",\"padding\":\"";
  hugePayload.append(2100, 'X');
  hugePayload += "\",\"temp\":{\"target\":27.5,\"lower\":25.0,\"upper\":29.0},"
    "\"humidity\":{\"target\":82.0,\"lower\":78.0,\"upper\":88.0},"
    "\"light\":{\"target\":7500,\"lower\":6500,\"upper\":8500},"
    "\"ventilation\":{\"intakeFanSpeed\":70,\"exhaustFanSpeed\":55},"
    "\"timing\":{\"blowerDelay\":45,\"mistOff\":40}}";
  bool hugeOk = parseAndValidateSetpointPayload(hugePayload.c_str(), active, candidate, errBuf, sizeof(errBuf), outVer);
  ASSERT_TEST(!hugeOk, "Reject payload exceeding 2048 bytes size limit");
}

void test_parse_and_validate_mode_payload() {
  ChamberConfig active = getDefaultChamberConfig();
  active.operatingMode = MODE_MANUAL;
  active.modeVersion = 100;

  uint8_t outMode = MODE_MANUAL;
  uint32_t outVer = 0;
  bool isIdempotentSame = false;
  char errBuf[128] = {0};

  // Case 1: Valid AUTO mode payload
  const char* autoJson = "{\"slaveKey\":\"slave1\",\"mode\":\"auto\",\"version\":101,\"timestamp\":1792909000}";
  bool ok1 = parseAndValidateModePayload(autoJson, active, outMode, outVer, isIdempotentSame, errBuf, sizeof(errBuf));
  ASSERT_TEST(ok1, "Parse valid AUTO mode payload");
  ASSERT_TEST(outMode == MODE_AUTO, "Mode extracted as MODE_AUTO");
  ASSERT_TEST(outVer == 101, "Version extracted as 101");
  ASSERT_TEST(!isIdempotentSame, "Not idempotent (version incremented)");

  // Case 2: Valid MANUAL mode payload (case-insensitive)
  active.operatingMode = MODE_AUTO;
  active.modeVersion = 101;
  const char* manualJson = "{\"slaveKey\":\"slave1\",\"mode\":\"MaNuAl\",\"version\":102}";
  bool ok2 = parseAndValidateModePayload(manualJson, active, outMode, outVer, isIdempotentSame, errBuf, sizeof(errBuf));
  ASSERT_TEST(ok2, "Parse valid MANUAL mode payload case-insensitive");
  ASSERT_TEST(outMode == MODE_MANUAL, "Mode extracted as MODE_MANUAL");
  ASSERT_TEST(outVer == 102, "Version extracted as 102");

  // Case 3: Reject unknown mode
  const char* badModeJson = "{\"slaveKey\":\"slave1\",\"mode\":\"semi-auto\",\"version\":103}";
  bool badModeOk = parseAndValidateModePayload(badModeJson, active, outMode, outVer, isIdempotentSame, errBuf, sizeof(errBuf));
  ASSERT_TEST(!badModeOk, "Reject unknown mode 'semi-auto'");

  // Case 4: Reject older version (stale)
  const char* staleJson = "{\"slaveKey\":\"slave1\",\"mode\":\"manual\",\"version\":99}";
  bool staleOk = parseAndValidateModePayload(staleJson, active, outMode, outVer, isIdempotentSame, errBuf, sizeof(errBuf));
  ASSERT_TEST(!staleOk, "Reject older mode version (v99 < v101)");

  // Case 5: Same version, identical mode -> ALLOW (Idempotent)
  const char* sameIdenticalJson = "{\"slaveKey\":\"slave1\",\"mode\":\"auto\",\"version\":101}";
  bool idempOk = parseAndValidateModePayload(sameIdenticalJson, active, outMode, outVer, isIdempotentSame, errBuf, sizeof(errBuf));
  ASSERT_TEST(idempOk, "Same version with identical mode allowed idempotently");
  ASSERT_TEST(isIdempotentSame, "isIdempotentSame flag set to true");

  // Case 6: Same version, conflicting mode -> REJECT
  const char* conflictJson = "{\"slaveKey\":\"slave1\",\"mode\":\"manual\",\"version\":101}";
  bool conflictOk = parseAndValidateModePayload(conflictJson, active, outMode, outVer, isIdempotentSame, errBuf, sizeof(errBuf));
  ASSERT_TEST(!conflictOk, "Reject conflicting mode with same version number");
  ASSERT_TEST(strstr(errBuf, "Konflik versi") != NULL, "Mode conflict error message returned");

  // Case 7: Reject mismatched slaveKey
  const char* mismatchJson = "{\"slaveKey\":\"slave2\",\"mode\":\"auto\",\"version\":105}";
  bool mismatchOk = parseAndValidateModePayload(mismatchJson, active, outMode, outVer, isIdempotentSame, errBuf, sizeof(errBuf));
  ASSERT_TEST(!mismatchOk, "Reject mismatched slaveKey in mode payload");

  // Case 8: Reject non-positive version
  const char* zeroVerJson = "{\"slaveKey\":\"slave1\",\"mode\":\"auto\",\"version\":0}";
  bool zeroVerOk = parseAndValidateModePayload(zeroVerJson, active, outMode, outVer, isIdempotentSame, errBuf, sizeof(errBuf));
  ASSERT_TEST(!zeroVerOk, "Reject version 0");

  // Case 9: Reject oversized payload (> 1024 bytes)
  std::string hugeMode = "{\"slaveKey\":\"slave1\",\"mode\":\"auto\",\"version\":110,\"extra\":\"";
  hugeMode.append(1100, 'Z');
  hugeMode += "\"}";
  bool hugeModeOk = parseAndValidateModePayload(hugeMode.c_str(), active, outMode, outVer, isIdempotentSame, errBuf, sizeof(errBuf));
  ASSERT_TEST(!hugeModeOk, "Reject mode payload exceeding size limit");
}

int main() {
  std::cout << "========================================" << std::endl;
  std::cout << " RUNNING CHAMBER CONFIG UNIT TESTS" << std::endl;
  std::cout << "========================================" << std::endl;

  test_default_config();
  test_temperature_validation();
  test_humidity_validation();
  test_light_validation();
  test_fans_and_timing_validation();
  test_schema_magic_and_identity();
  test_checksum_and_dirty_checking();
  test_atomic_rollback_simulation();
  test_parse_and_validate_setpoint_payload();
  test_parse_and_validate_mode_payload();

  std::cout << "========================================" << std::endl;
  std::cout << " RESULTS: " << tests_passed << " / " << tests_run << " PASSED" << std::endl;
  std::cout << "========================================" << std::endl;

  return (tests_passed == tests_run) ? 0 : 1;
}

