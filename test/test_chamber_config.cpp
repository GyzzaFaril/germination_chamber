#include <iostream>
#include <cassert>
#include <cstring>
#include <string>
#include "../esp32script/chamber_config.h"

static int tests_run = 0;
static int tests_passed = 0;

#define ASSERT_TEST(cond, msg) do { \
  tests_run++; \
  if (!(cond)) { \
    std::cerr << "FAIL: " << msg << " (Line " << __LINE__ << ")" << std::endl; \
  } else { \
    tests_passed++; \
    std::cout << "PASS: " << msg << std::endl; \
  } \
} while(0)

void test_default_and_validation() {
  ChamberConfig cfg = getDefaultChamberConfig();
  char err[160] = {0};

  ASSERT_TEST(cfg.magic == CONFIG_MAGIC, "Default config has valid CONFIG_MAGIC");
  ASSERT_TEST(cfg.schemaVersion == 2, "Default config schema version is v2");
  ASSERT_TEST(cfg.operatingMode == MODE_AUTO, "Default operating mode is AUTO");
  ASSERT_TEST(strcmp(cfg.slaveKey, "slave1") == 0, "Default slaveKey is slave1");
  ASSERT_TEST(validateChamberConfig(cfg, err, sizeof(err)), "Default config passes validation");

  // Inverted temp
  ChamberConfig bad = cfg;
  bad.tempLower = 31.0f;
  ASSERT_TEST(!validateChamberConfig(bad, err, sizeof(err)), "Reject tempLower > tempSetpoint");

  // Inverted humidity
  bad = cfg;
  bad.humidityUpper = 70.0f;
  ASSERT_TEST(!validateChamberConfig(bad, err, sizeof(err)), "Reject humidityUpper < humiditySetpoint");

  // Fan cooling < ventilation
  bad = cfg;
  bad.fanVentilationSpeed = 80;
  bad.fanCoolingSpeed = 50;
  ASSERT_TEST(!validateChamberConfig(bad, err, sizeof(err)), "Reject fanCoolingSpeed < fanVentilationSpeed");

  // Mist max ON out of range
  bad = cfg;
  bad.mistMaxOnDurationSec = 2;
  ASSERT_TEST(!validateChamberConfig(bad, err, sizeof(err)), "Reject mistMaxOnDurationSec < 5s");

  bad = cfg;
  bad.mistMaxOnDurationSec = 700;
  ASSERT_TEST(!validateChamberConfig(bad, err, sizeof(err)), "Reject mistMaxOnDurationSec > 600s");

  // Bad schema version
  bad = cfg;
  bad.schemaVersion = 1;
  ASSERT_TEST(!validateChamberConfig(bad, err, sizeof(err)), "Reject mismatched schemaVersion");

  // CRC32 sensitivity
  uint32_t crc1 = calculateConfigCRC32(&cfg);
  ChamberConfig mod = cfg;
  mod.tempSetpoint = 27.5f;
  uint32_t crc2 = calculateConfigCRC32(&mod);
  ASSERT_TEST(crc1 != crc2, "CRC32 changes when config field changes");
}

void test_setpoint_payload_v2_and_v1_compat() {
  ChamberConfig active = getDefaultChamberConfig();
  ChamberConfig out;
  char err[160] = {0};
  uint32_t ver = 0;

  // V2 payload
  const char* v2Json =
      "{\"version\":10,\"slaveKey\":\"slave1\","
      "\"temperature\":{\"target\":27.5,\"lower\":25.0,\"upper\":29.5},"
      "\"humidity\":{\"target\":82,\"lower\":75,\"upper\":88},"
      "\"ventilation\":{\"fan_ventilation_speed\":25,\"fan_cooling_speed\":90},"
      "\"mist_maker\":{\"max_on_duration_seconds\":45,\"cooldown_seconds\":90}}";

  ASSERT_TEST(parseAndValidateSetpointPayload(v2Json, active, out, err, sizeof(err), ver),
              "Parse valid v2 setpoint payload");
  ASSERT_TEST(ver == 10 && out.configVersion == 10, "Setpoint version 10 extracted");
  ASSERT_TEST(out.fanVentilationSpeed == 25 && out.fanCoolingSpeed == 90, "Shared fan speeds parsed");
  ASSERT_TEST(out.mistMaxOnDurationSec == 45 && out.mistCooldownSec == 90, "Mist safety durations parsed");
  ASSERT_TEST(out.status == CONFIG_STATUS_CONFIRMED, "Status upgraded to CONFIRMED");

  // Reject stale version
  active = out;
  const char* staleJson =
      "{\"version\":9,\"slaveKey\":\"slave1\","
      "\"temperature\":{\"target\":28.0,\"lower\":26.0,\"upper\":30.0},"
      "\"humidity\":{\"target\":85,\"lower\":80,\"upper\":90},"
      "\"ventilation\":{\"fan_ventilation_speed\":30,\"fan_cooling_speed\":100},"
      "\"mist_maker\":{\"max_on_duration_seconds\":60,\"cooldown_seconds\":120}}";
  ASSERT_TEST(!parseAndValidateSetpointPayload(staleJson, active, out, err, sizeof(err), ver),
              "Reject stale setpoint version v9 < v10");

  // V1 transition compatibility payload
  const char* v1Json =
      "{\"version\":11,\"slaveKey\":\"slave1\","
      "\"temp\":{\"target\":28.0,\"lower\":26.0,\"upper\":30.0},"
      "\"humidity\":{\"target\":85,\"lower\":80,\"upper\":90},"
      "\"ventilation\":{\"intakeFanSpeed\":40,\"exhaustFanSpeed\":50},"
      "\"timing\":{\"blowerDelay\":60,\"mistOff\":150}}";
  ASSERT_TEST(parseAndValidateSetpointPayload(v1Json, active, out, err, sizeof(err), ver),
              "Parse v1 legacy transition setpoint payload");
  ASSERT_TEST(out.fanVentilationSpeed == 50 && out.mistCooldownSec == 150,
              "Legacy fields mapped cleanly to v2 config");
}

void test_mode_and_command_payloads() {
  ChamberConfig active = getDefaultChamberConfig();
  uint8_t outMode = MODE_AUTO;
  uint32_t outVer = 0;
  bool isIdemp = false;
  char err[160] = {0};

  // Mode MANUAL
  const char* mJson = "{\"slaveKey\":\"slave1\",\"mode\":\"MANUAL\",\"version\":2,\"timestamp\":1796000000}";
  ASSERT_TEST(parseAndValidateModePayload(mJson, active, outMode, outVer, isIdemp, err, sizeof(err)),
              "Parse valid MANUAL mode payload");
  ASSERT_TEST(outMode == MODE_MANUAL && outVer == 2 && !isIdemp, "MANUAL mode v2 extracted");

  // Mode persistence & idempotency
  active.operatingMode = MODE_MANUAL;
  active.modeVersion = 2;
  ASSERT_TEST(parseAndValidateModePayload(mJson, active, outMode, outVer, isIdemp, err, sizeof(err)),
              "Accept idempotent mode v2");
  ASSERT_TEST(isIdemp == true, "Idempotent flag set true");

  // Reject bad mode
  const char* badMode = "{\"slaveKey\":\"slave1\",\"mode\":\"TURBO\",\"version\":3}";
  ASSERT_TEST(!parseAndValidateModePayload(badMode, active, outMode, outVer, isIdemp, err, sizeof(err)),
              "Reject invalid mode 'TURBO'");

  // Valid manual commands
  ValidatedManualCommand cmd;
  ASSERT_TEST(parseAndValidateCommandPayload("{\"command_id\":\"cmd-001\",\"actuator\":\"led_heater\",\"value\":true}", cmd, err, sizeof(err)),
              "Parse led_heater command");
  ASSERT_TEST(cmd.target == ACTUATOR_LED_HEATER && cmd.boolValue == true && strcmp(cmd.commandId, "cmd-001") == 0,
              "led_heater command fields valid");

  ASSERT_TEST(parseAndValidateCommandPayload("{\"command_id\":\"cmd-002\",\"actuator\":\"mist_maker\",\"value\":false}", cmd, err, sizeof(err)),
              "Parse mist_maker command");
  ASSERT_TEST(cmd.target == ACTUATOR_MIST_MAKER && cmd.boolValue == false, "mist_maker command fields valid");

  ASSERT_TEST(parseAndValidateCommandPayload("{\"command_id\":\"cmd-003\",\"actuator\":\"fan\",\"value\":65}", cmd, err, sizeof(err)),
              "Parse fan command");
  ASSERT_TEST(cmd.target == ACTUATOR_FAN && cmd.fanSpeed == 65, "fan speed 65 parsed");

  // Command rejections
  ASSERT_TEST(!parseAndValidateCommandPayload("{\"command_id\":\"cmd-004\",\"actuator\":\"fan\",\"value\":120}", cmd, err, sizeof(err)),
              "Reject fan speed > 100");
  ASSERT_TEST(!parseAndValidateCommandPayload("{\"command_id\":\"cmd-005\",\"actuator\":\"blower\",\"value\":true}", cmd, err, sizeof(err)),
              "Reject unsupported legacy actuator 'blower'");
  ASSERT_TEST(!parseAndValidateCommandPayload("{\"actuator\":\"fan\",\"value\":50}", cmd, err, sizeof(err)),
              "Reject command missing command_id");

  // Duplicate command detection
  CommandDeduplicator dedup;
  dedup.reset();
  ASSERT_TEST(!dedup.isDuplicate("cmd-001"), "Fresh command_id is not duplicate");
  dedup.record("cmd-001");
  ASSERT_TEST(dedup.isDuplicate("cmd-001"), "Recorded command_id detected as duplicate");
  ASSERT_TEST(!dedup.isDuplicate("cmd-002"), "Different command_id is not duplicate");

  // Independent per-actuator mode payload parsing
  ChamberConfig baseCfg = getDefaultChamberConfig();
  ASSERT_TEST(baseCfg.mistMakerMode == MODE_AUTO && baseCfg.ledHeaterMode == MODE_AUTO && baseCfg.fanMode == MODE_AUTO,
              "Default config initializes all 3 per-actuator modes to AUTO");

  ValidatedModeCommand mCmd;
  bool mIdemp = false;
  ASSERT_TEST(parseAndValidateActuatorModePayload(
                  "{\"command_id\":\"cmd-m1\",\"slaveKey\":\"slave1\",\"actuator\":\"fan\",\"mode\":\"MANUAL\",\"version\":5}",
                  baseCfg, mCmd, mIdemp, err, sizeof(err)),
              "Parse per-actuator fan MANUAL mode payload");
  ASSERT_TEST(!mCmd.isGlobal && mCmd.target == ACTUATOR_FAN && mCmd.mode == MODE_MANUAL && mCmd.version == 5,
              "Parsed fan mode fields accurate");

  ASSERT_TEST(parseAndValidateActuatorModePayload(
                  "{\"command_id\":\"cmd-m2\",\"actuator\":\"mist_maker\",\"mode\":\"MANUAL\"}",
                  baseCfg, mCmd, mIdemp, err, sizeof(err)),
              "Parse pure command_id per-actuator mode payload without version");
  ASSERT_TEST(!mCmd.isGlobal && mCmd.target == ACTUATOR_MIST_MAKER && strcmp(mCmd.commandId, "cmd-m2") == 0,
              "Pure command_id mode fields accurate");

  ASSERT_TEST(!parseAndValidateActuatorModePayload(
                  "{\"command_id\":\"cmd-m3\",\"actuator\":\"blower\",\"mode\":\"MANUAL\"}",
                  baseCfg, mCmd, mIdemp, err, sizeof(err)),
              "Reject unsupported legacy actuator 'blower' in mode payload");
}

void test_command_id_length_contract() {
  ChamberConfig baseCfg = getDefaultChamberConfig();
  ValidatedManualCommand cmd;
  ValidatedModeCommand mCmd;
  bool mIdemp = false;
  char err[160] = {0};

  // 1. Minimum valid length = 1 character
  ASSERT_TEST(parseAndValidateCommandPayload(
                  "{\"command_id\":\"x\",\"actuator\":\"fan\",\"value\":25}",
                  cmd, err, sizeof(err)),
              "Accept 1-char minimum valid command_id in /control");
  ASSERT_TEST(strcmp(cmd.commandId, "x") == 0 && strlen(cmd.commandId) == 1 && cmd.commandId[1] == '\0',
              "1-char command_id null-terminated accurately");

  ASSERT_TEST(parseAndValidateActuatorModePayload(
                  "{\"command_id\":\"m\",\"actuator\":\"fan\",\"mode\":\"MANUAL\"}",
                  baseCfg, mCmd, mIdemp, err, sizeof(err)),
              "Accept 1-char minimum valid command_id in /mode");
  ASSERT_TEST(strcmp(mCmd.commandId, "m") == 0 && mCmd.commandId[1] == '\0',
              "1-char mode command_id null-terminated accurately");

  // 2. Maximum valid length = 39 characters (exact MAX_COMMAND_ID_LEN)
  const std::string cid39A = "cmd-1234567890123456789012345678901234A"; // 39 chars
  const std::string cid39B = "cmd-1234567890123456789012345678901234B"; // differs only at 39th char
  ASSERT_TEST(cid39A.size() == 39 && cid39B.size() == 39, "Test fixtures are exact 39 chars");

  const std::string ctrl39 = "{\"command_id\":\"" + cid39A + "\",\"actuator\":\"led_heater\",\"value\":true}";
  ASSERT_TEST(parseAndValidateCommandPayload(ctrl39.c_str(), cmd, err, sizeof(err)),
              "Accept exact 39-char command_id in /control");
  ASSERT_TEST(strlen(cmd.commandId) == 39 && cmd.commandId[39] == '\0' && cid39A == cmd.commandId,
              "39-char /control command_id preserved without truncation and null-terminated at index 39");

  const std::string mode39 = "{\"command_id\":\"" + cid39A + "\",\"actuator\":\"fan\",\"mode\":\"MANUAL\",\"version\":6}";
  ASSERT_TEST(parseAndValidateActuatorModePayload(mode39.c_str(), baseCfg, mCmd, mIdemp, err, sizeof(err)),
              "Accept exact 39-char command_id in /mode");
  ASSERT_TEST(strlen(mCmd.commandId) == 39 && mCmd.commandId[39] == '\0' && cid39A == mCmd.commandId,
              "39-char /mode command_id preserved without truncation and null-terminated at index 39");

  // 3. Invalid lengths: 0 chars and >= 40 chars MUST be rejected without truncation
  const std::string cid40 = cid39A + "Z"; // 40 chars
  ASSERT_TEST(cid40.size() == 40, "40-char test fixture length verified");

  ASSERT_TEST(!parseAndValidateCommandPayload(
                  "{\"command_id\":\"\",\"actuator\":\"fan\",\"value\":10}",
                  cmd, err, sizeof(err)),
              "Reject empty 0-char command_id in /control");

  const std::string ctrl40 = "{\"command_id\":\"" + cid40 + "\",\"actuator\":\"fan\",\"value\":10}";
  ASSERT_TEST(!parseAndValidateCommandPayload(ctrl40.c_str(), cmd, err, sizeof(err)),
              "Reject 40-char (>39) command_id in /control");
  ASSERT_TEST(cmd.commandId[0] == '\0', "Rejected 40-char /control command_id is NOT truncated into outCmd");

  const std::string mode40 = "{\"command_id\":\"" + cid40 + "\",\"actuator\":\"fan\",\"mode\":\"MANUAL\"}";
  ASSERT_TEST(!parseAndValidateActuatorModePayload(mode40.c_str(), baseCfg, mCmd, mIdemp, err, sizeof(err)),
              "Reject 40-char (>39) command_id in /mode");
  ASSERT_TEST(mCmd.commandId[0] == '\0', "Rejected 40-char /mode command_id is NOT truncated into outCmd");

  // 4. Deduplicator boundary behavior at 39 vs 40 characters
  CommandDeduplicator dedup;
  dedup.reset();
  dedup.record(cid40.c_str()); // Overlong must be ignored, never truncated to cid39A!
  ASSERT_TEST(!dedup.isDuplicate(cid39A.c_str()),
              "Rejected 40-char ID does not poison 39-char prefix in CommandDeduplicator");

  dedup.record(cid39A.c_str());
  ASSERT_TEST(dedup.isDuplicate(cid39A.c_str()),
              "Exact 39-char command_id detected as duplicate after recording");
  ASSERT_TEST(!dedup.isDuplicate(cid39B.c_str()),
              "39-char command_id differing at 39th char is NOT falsely treated as duplicate");
  ASSERT_TEST(!dedup.isDuplicate(cid40.c_str()),
              "40-char command_id sharing 39-char prefix is NOT matched as duplicate");
}

int main() {
  std::cout << "========================================" << std::endl;
  std::cout << " RUNNING CHAMBER CONFIG V2 UNIT TESTS   " << std::endl;
  std::cout << "========================================" << std::endl;

  test_default_and_validation();
  test_setpoint_payload_v2_and_v1_compat();
  test_mode_and_command_payloads();
  test_command_id_length_contract();

  std::cout << "========================================" << std::endl;
  std::cout << " RESULTS: " << tests_passed << " / " << tests_run << " PASSED" << std::endl;
  std::cout << "========================================" << std::endl;
  return (tests_passed == tests_run) ? 0 : 1;
}
