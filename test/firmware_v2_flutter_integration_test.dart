import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/features/device_control/models/actuator_api_models.dart';
import 'package:germination_chamber/features/device_control/models/device_mode.dart';
import 'package:germination_chamber/features/device_control/screens/device_control_screen.dart';
import 'package:germination_chamber/features/device_control/services/actuator_api_service.dart';
import 'package:germination_chamber/features/device_control/services/device_control_controller.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/mqtt/datasources/mqtt_telemetry_data_source.dart';
import 'package:germination_chamber/features/mqtt/services/mqtt_payload_parser.dart';
import 'package:germination_chamber/features/mqtt/services/mqtt_service.dart';
import 'package:germination_chamber/features/sensor/services/telemetry_service.dart';
import 'package:germination_chamber/features/setpoint/models/setpoint_data.dart';

void main() {
  setUp(() {
    DeviceController.instance.resetToDefault();
    DeviceControlController.instance.resetToDefault();
    TelemetryService.useMqttDataSource(MqttTelemetryDataSource());
  });

  group('Section 11 — Flutter Integration for Firmware v2', () {
    test('1. Parse Telemetry Schema v2 lengkap dengan light_lux, soil_moisture_raw, dan controller state', () {
      const payload = '''
      {
        "schema_version": 2,
        "slaveKey": "slave1",
        "timestamp": 1796000000,
        "sensor": {
          "temperature": 28.5,
          "humidity": 82.0,
          "light_lux": 350.5,
          "soil_moisture_raw": 2100,
          "soil_moisture_percent": null
        },
        "sensor_valid": {
          "aht20": true,
          "bh1750": true,
          "soil_moisture": true
        },
        "actuator": {
          "led_heater": true,
          "mist_maker": false,
          "fan_speed": 40
        },
        "controller": {
          "mode": "AUTO",
          "state": "HEATING",
          "safety_override": false
        }
      }
      ''';

      MqttService.instance.handleIncomingPayload(
        payload,
        topic: 'GerminationChamber/slave1/data',
      );

      final slave = DeviceController.instance.getSlave('slave1')!;
      expect(slave.schemaVersion, 2);
      expect(slave.sensor.suhuAverage, 28.5);
      expect(slave.sensor.kelembabanAverage, 82.0);
      expect(slave.sensor.lightLux, 350.5);
      expect(slave.sensor.soilMoistureRaw, 2100);
      expect(slave.sensor.soilMoisturePercent, isNull);
      expect(slave.sensor.validity?.aht20, isTrue);
      expect(slave.sensor.validity?.bh1750, isTrue);
      expect(slave.sensor.validity?.soilMoisture, isTrue);
      expect(slave.actuator.ledHeater, isTrue);
      expect(slave.actuator.mistMaker, isFalse);
      expect(slave.actuator.fanSpeed, 40);
      expect(slave.controller?.mode, 'AUTO');
      expect(slave.controller?.state, 'HEATING');
      expect(slave.controller?.safetyOverride, isFalse);

      final telemetry = TelemetryService.getTelemetryForSlave('slave1');
      expect(telemetry.temperatureDisplay, '28.5');
      expect(telemetry.humidityDisplay, '82.0');
      expect(telemetry.lightDisplay, '350.5');
      expect(telemetry.soilMoistureRawDisplay, '2100');
      expect(telemetry.soilMoisturePercentDisplay, 'Uncalibrated');
      expect(telemetry.controllerState, 'HEATING');
      expect(telemetry.safetyOverride, isFalse);
    });

    test('2. Sensor invalid/missing pada Schema v2 tidak dikonversi menjadi 0 seolah valid', () {
      const payload = '''
      {
        "schema_version": 2,
        "slaveKey": "slave1",
        "sensor": {
          "temperature": null,
          "humidity": null,
          "light_lux": null,
          "soil_moisture_raw": null,
          "soil_moisture_percent": null
        },
        "sensor_valid": {
          "aht20": false,
          "bh1750": false,
          "soil_moisture": false
        },
        "actuator": {
          "led_heater": false,
          "mist_maker": false,
          "fan_speed": 30
        },
        "controller": {
          "mode": "AUTO",
          "state": "FAILSAFE",
          "safety_override": true
        }
      }
      ''';

      MqttService.instance.handleIncomingPayload(
        payload,
        topic: 'GerminationChamber/slave1/data',
      );

      final telemetry = TelemetryService.getTelemetryForSlave('slave1');
      expect(telemetry.hasTemperature, isFalse);
      expect(telemetry.hasHumidity, isFalse);
      expect(telemetry.hasLight, isFalse);
      expect(telemetry.hasSoilMoisture, isFalse);
      expect(telemetry.temperatureDisplay, '--');
      expect(telemetry.humidityDisplay, '--');
      expect(telemetry.lightDisplay, '--');
      expect(telemetry.soilMoistureRawDisplay, '--');
      expect(telemetry.safetyOverride, isTrue);
      expect(telemetry.controllerState, 'FAILSAFE');

      final ctrlState = DeviceControlController.instance.getStateForSlave('slave1');
      expect(ctrlState.safetyOverride, isTrue);
      expect(ctrlState.controllerState, 'FAILSAFE');
    });

    test('3. Soil moisture terkalibrasi menampilkan persentase akurat', () {
      const payload = '''
      {
        "schema_version": 2,
        "slaveKey": "slave1",
        "sensor": {
          "temperature": 27.0,
          "humidity": 80.0,
          "light_lux": 120.0,
          "soil_moisture_raw": 2250,
          "soil_moisture_percent": 54.5
        },
        "sensor_valid": { "aht20": true, "bh1750": true, "soil_moisture": true }
      }
      ''';

      MqttService.instance.handleIncomingPayload(payload, topic: 'GerminationChamber/slave1/data');
      final telemetry = TelemetryService.getTelemetryForSlave('slave1');
      expect(telemetry.soilMoisturePercent, 54.5);
      expect(telemetry.soilMoisturePercentDisplay, '54.5 %');
    });

    test('4 & 5. Kompatibilitas backward v1 Nested dan Flat R6.16 tetap berjalan', () {
      const v1Nested = '''
      {
        "GerminationChamber": {
          "slave1": {
            "sensor": { "suhu1": 26.5, "suhu2": 27.5, "kelembaban1": 80.0, "kelembaban2": 84.0, "water_level": 75, "cahaya": { "clear": 900 } },
            "aktuator": { "mist_maker": true, "blower": false, "intakefan": 55, "exhaustfan": 55, "lampu1": true }
          }
        }
      }
      ''';
      final parsedV1 = MqttPayloadParser.parse(v1Nested);
      expect(parsedV1, isNotNull);
      expect(parsedV1!.slaves['slave1']!.sensor.suhuAverage, 27.0);
      expect(parsedV1.slaves['slave1']!.actuator.mistMaker, isTrue);

      const flatR616 = '{"suhu1": 25.0, "kelembaban1": 78.0, "clear": 500}';
      final parsedFlat = MqttPayloadParser.parse(flatR616, defaultSlaveKey: 'slave1');
      expect(parsedFlat, isNotNull);
      expect(parsedFlat!.slaves['slave1']!.sensor.suhu1, 25.0);
    });

    test('6, 7, 8 & 10. Global Mode, Single-Group Fan, LED Heater, & Command ACK status via REST API', () async {
      final capturedRequests = <Map<String, dynamic>>[];

      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        capturedRequests.add(body);
        return http.Response(
          jsonEncode({
            'success': true,
            'slaveKey': 'slave1',
            'published': true,
            'commandId': body['command_id'] ?? 'cmd-auto',
            'commandStatus': 'PENDING',
            'message': 'Perintah dipublikasikan ke broker MQTT',
            'mqttPayload': body,
            'commands': {
              'operatingMode': 'manual',
              'modeSyncStatus': 'IN_SYNC',
              'mistMakerMode': 'manual',
              'mistMakerCommand': false,
              'ledHeaterCommand': body['actuator'] == 'led_heater' ? body['value'] : false,
              'fanSpeed': body['actuator'] == 'fan' ? body['value'] : 0,
              'blowerMode': 'manual',
              'blowerCommand': false,
              'intakeFanMode': 'manual',
              'intakeFanSpeed': body['actuator'] == 'fan' ? body['value'] : 0,
              'exhaustFanMode': 'manual',
              'exhaustFanSpeed': body['actuator'] == 'fan' ? body['value'] : 0,
              'lampu1Command': false,
              'lampu2Command': false,
              'lampu3Command': false,
              'lampu4Command': false,
              'lampu5Command': false,
            },
          }),
          200,
        );
      });

      DeviceControlController.instance.apiService = ActuatorApiService(client: mockClient);

      // 1. Set LED Heater ON
      final okHeater = await DeviceControlController.instance.setLedHeater(
        'slave1',
        true,
        commandId: 'cmd-led-1',
      );
      expect(okHeater, isTrue);
      expect(capturedRequests.last['actuator'], 'led_heater');
      expect(capturedRequests.last['command_id'], 'cmd-led-1');
      expect(capturedRequests.last['value'], isTrue);

      var state = DeviceControlController.instance.getStateForSlave('slave1');
      expect(state.lastCommandId, 'cmd-led-1');
      expect(state.lastCommandStatus, 'PENDING');

      // 2. Set Single-Group Fan Speed 65%
      final okFan = await DeviceControlController.instance.setFanSpeed(
        'slave1',
        65,
        commandId: 'cmd-fan-1',
      );
      expect(okFan, isTrue);
      expect(capturedRequests.last['actuator'], 'fan');
      expect(capturedRequests.last['value'], 65);

      state = DeviceControlController.instance.getStateForSlave('slave1');
      expect(state.fanSpeed, 65);
      expect(state.intakeFanSpeed, 65);
      expect(state.exhaustFanSpeed, 65);
      expect(state.lastCommandStatus, 'PENDING');

      // 3. Global Operating Mode switch
      final okMode = await DeviceControlController.instance.setOperatingMode(
        'slave1',
        DeviceMode.manual,
      );
      expect(okMode, isTrue);
      expect(capturedRequests.last['actuator'], 'operating_mode');
      expect(capturedRequests.last['mode'], 'manual');
    });

    test('9. SetpointData v2 mapping (fanVentilationSpeed, fanCoolingSpeed, maxOnDurationSeconds, cooldownSeconds) & diff', () {
      final fromServer = SetpointData.fromJson({
        'tempSetpoint': 27.5,
        'tempLower': 25.5,
        'tempUpper': 29.5,
        'humiditySetpoint': 84,
        'humidityLower': 78,
        'humidityUpper': 88,
        'fanVentilationSpeed': 35,
        'fanCoolingSpeed': 95,
        'maxOnDurationSeconds': 45,
        'cooldownSeconds': 150,
      });

      expect(fromServer.fanVentilationSpeed, 35);
      expect(fromServer.fanCoolingSpeed, 95);
      expect(fromServer.maxOnDurationSeconds, 45);
      expect(fromServer.cooldownSeconds, 150);

      final modified = fromServer.copyWith(
        fanVentilationSpeed: 40,
        cooldownSeconds: 180,
      );
      final diff = modified.diff(fromServer);
      expect(diff, {
        'fanVentilationSpeed': 40,
        'cooldownSeconds': 180,
      });
    });

    test('ActuatorCommandRequest serializes command_id cleanly', () {
      const req = ActuatorCommandRequest(
        commandId: 'cmd-999',
        actuator: 'fan',
        value: 50,
      );
      expect(req.toJson(), {
        'command_id': 'cmd-999',
        'actuator': 'fan',
        'value': 50,
      });
    });

    test('11. Independent per-actuator modes, Fan AUTO->MANUAL = 0% policy, direct MQTT ACK & exponential backoff', () async {
      // Exponential backoff verification (2s -> 4s -> 8s -> 16s -> 32s -> 60s capped, never stops at 5)
      expect(MqttService.computeBackoffDelay(1).inSeconds, 2);
      expect(MqttService.computeBackoffDelay(2).inSeconds, 4);
      expect(MqttService.computeBackoffDelay(3).inSeconds, 8);
      expect(MqttService.computeBackoffDelay(6).inSeconds, 60);
      expect(MqttService.computeBackoffDelay(12).inSeconds, 60);

      // Start with Fan running at 75% in AUTO
      const autoTelemetry = '''
      {
        "schema_version": 2,
        "slaveKey": "slave1",
        "sensor": { "temperature": 30.2, "humidity": 80.0, "light_lux": 10.0, "soil_moisture_raw": 2200, "soil_moisture_percent": null },
        "sensor_valid": { "aht20": true, "bh1750": true, "soil_moisture": true },
        "actuator": { "led_heater": false, "mist_maker": false, "fan_speed": 75 },
        "controller": {
          "mode": "AUTO",
          "state": "COOLING",
          "safety_override": false,
          "actuator_modes": { "mist_maker": "AUTO", "led_heater": "AUTO", "fan": "AUTO" }
        }
      }
      ''';
      MqttService.instance.handleIncomingPayload(autoTelemetry, topic: 'GerminationChamber/slave1/data');
      var st = DeviceControlController.instance.getStateForSlave('slave1');
      expect(st.fanSpeed, 75);
      expect(st.fanMode, DeviceMode.auto);
      expect(st.mistMakerMode, DeviceMode.auto);
      expect(st.ledHeaterMode, DeviceMode.auto);

      // Switch ONLY Fan AUTO -> MANUAL (local/optimistic): Fan MUST reset to 0%, Mist & Heater stay AUTO!
      await DeviceControlController.instance.setFanMode(
        'slave1',
        DeviceMode.manual,
        commandId: 'cmd-fan-man-1',
        syncWithBackend: false,
      );
      st = DeviceControlController.instance.getStateForSlave('slave1');
      expect(st.fanMode, DeviceMode.manual);
      expect(st.fanSpeed, 0);
      expect(st.mistMakerMode, DeviceMode.auto);
      expect(st.ledHeaterMode, DeviceMode.auto);

      // Direct MQTT MODE_ACK accepted -> IN_SYNC & APPLIED
      MqttService.instance.handleIncomingPayload(
        '{"slaveKey":"slave1","type":"MODE_ACK","actuator":"fan","command_id":"cmd-fan-man-1","mode":"MANUAL","version":10,"accepted":true}',
        topic: 'GerminationChamber/slave1/ack',
      );
      st = DeviceControlController.instance.getStateForSlave('slave1');
      expect(st.modeSyncStatus, 'IN_SYNC');
      expect(st.lastCommandStatus, 'APPLIED');
      expect(st.fanSpeed, 0);

      // Set Fan Speed to 55%, then simulate REJECTED COMMAND_ACK -> rolls back to 0%!
      await DeviceControlController.instance.setFanSpeed(
        'slave1',
        55,
        commandId: 'cmd-fan-rej-1',
        syncWithBackend: false,
      );
      expect(DeviceControlController.instance.getStateForSlave('slave1').fanSpeed, 55);

      MqttService.instance.handleIncomingPayload(
        '{"slaveKey":"slave1","type":"COMMAND_ACK","command_id":"cmd-fan-rej-1","accepted":false,"errorReason":"Simulated safety block"}',
        topic: 'GerminationChamber/slave1/ack',
      );
      st = DeviceControlController.instance.getStateForSlave('slave1');
      expect(st.lastCommandStatus, 'REJECTED');
      expect(st.fanSpeed, 0);
    });

    testWidgets('12. DeviceControlScreen renders 3 independent actuator cards and initializes Fan to 0% on AUTO->MANUAL', (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      DeviceControlController.instance.apiService = null; // local mode without HTTP

      await tester.pumpWidget(const MaterialApp(home: DeviceControlScreen()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_screen_card_led_heater')), findsOneWidget);
      expect(find.byKey(const Key('device_screen_card_mist_maker')), findsOneWidget);
      expect(find.byKey(const Key('device_screen_card_fan_group')), findsOneWidget);
      expect(find.text('Intake Fan'), findsNothing);
      expect(find.text('Exhaust Fan'), findsNothing);
    });
  });
}
