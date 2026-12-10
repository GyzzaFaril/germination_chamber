import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/features/dashboard/screens/dashboard_screen.dart';
import 'package:germination_chamber/features/dashboard/widgets/water_level_card.dart';
import 'package:germination_chamber/features/device_control/services/actuator_api_service.dart';
import 'package:germination_chamber/features/device_control/services/device_control_controller.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/monitoring/screens/monitoring_screen.dart';
import 'package:germination_chamber/features/monitoring/services/monitoring_api_service.dart';
import 'package:germination_chamber/features/mqtt/models/mqtt_config.dart';
import 'package:germination_chamber/features/mqtt/services/mqtt_service.dart';
import 'package:germination_chamber/features/sensor/services/telemetry_service.dart';

const String _actualLiveV2Payload = '''
{
  "schema_version": 2,
  "slaveKey": "slave1",
  "timestamp": 635,
  "sensor": {
    "temperature": 25.3,
    "humidity": 97.8,
    "light_lux": 3.33,
    "soil_moisture_raw": 2387,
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
    "fan_speed": 100
  },
  "controller": {
    "mode": "AUTO",
    "state": "COOLING",
    "safety_override": false
  }
}
''';

const String _legacyExternalPayload = '''
{
  "suhu1": 99.9,
  "kelembaban1": 11.1,
  "water_level": 80,
  "clear": 7420,
  "mist_maker": true,
  "blower": true,
  "intakefan": 45,
  "exhaustfan": 55
}
''';

MonitoringApiService _emptyMonitoringApi() {
  final client = MockClient((request) async {
    if (request.url.path.endsWith('/telemetry/latest')) {
      return http.Response('null', 200);
    }
    if (request.url.path.endsWith('/telemetry/history')) {
      return http.Response(
        jsonEncode({
          'slaveKey': 'slave1',
          'range': '6h',
          'bucketSeconds': 300,
          'count': 0,
          'data': [],
        }),
        200,
      );
    }
    if (request.url.path.endsWith('/telemetry/readings')) {
      return http.Response('[]', 200);
    }
    return http.Response('{}', 200);
  });
  return MonitoringApiService(client: client);
}

void main() {
  setUp(() {
    DeviceController.instance.resetToDefault();
    DeviceControlController.instance.resetToDefault();
    TelemetryService.resetToDefault();
    DeviceController.instance.selectSlave('slave1');
  });

  tearDown(() {
    DeviceController.instance.resetToDefault();
    DeviceControlController.instance.resetToDefault();
    TelemetryService.resetToDefault();
  });

  group('MQTT Legacy Topic Isolation & Firmware v2 Mapping', () {
    test('1. Default MqttConfig excludes legacy mygerminationchamber/data topic', () {
      expect(MqttConfig.defaultTopics, contains('GerminationChamber/#'));
      expect(
        MqttConfig.defaultTopics,
        isNot(contains('mygerminationchamber/data')),
      );
      expect(MqttService.isLegacyTopic('mygerminationchamber/data'), isTrue);
      expect(
        MqttService.extractSlaveKeyFromTopic('mygerminationchamber/data'),
        isNull,
      );
    });

    test('2. Legacy topic mygerminationchamber/data cannot contaminate v2 slave1 state', () {
      // First ingest live v2 telemetry on GerminationChamber/slave1/data
      MqttService.instance.handleIncomingPayload(
        _actualLiveV2Payload,
        topic: 'GerminationChamber/slave1/data',
      );

      final before = DeviceController.instance.getSlave('slave1')!;
      expect(before.schemaVersion, 2);
      expect(before.sensor.suhu1, closeTo(25.3, 0.01));
      expect(before.sensor.kelembaban1, closeTo(97.8, 0.01));
      expect(before.sensor.lightLux, closeTo(3.33, 0.01));
      expect(before.sensor.soilMoistureRaw, 2387);
      expect(before.sensor.soilMoisturePercent, isNull);

      // Now receive legacy message on mygerminationchamber/data
      MqttService.instance.handleIncomingPayload(
        _legacyExternalPayload,
        topic: 'mygerminationchamber/data',
      );

      // Also attempt legacy v1 payload on GerminationChamber/slave1/data
      MqttService.instance.handleIncomingPayload(
        _legacyExternalPayload,
        topic: 'GerminationChamber/slave1/data',
      );

      // v2 state MUST remain completely intact
      final after = DeviceController.instance.getSlave('slave1')!;
      expect(after.schemaVersion, 2);
      expect(after.sensor.suhu1, closeTo(25.3, 0.01));
      expect(after.sensor.kelembaban1, closeTo(97.8, 0.01));
      expect(after.sensor.lightLux, closeTo(3.33, 0.01));
      expect(after.sensor.soilMoistureRaw, 2387);
      expect(after.sensor.soilMoisturePercent, isNull);
      expect(after.actuator.ledHeater, isTrue);
      expect(after.actuator.mistMaker, isFalse);
      expect(after.actuator.fanSpeed, 100);
      expect(after.controller?.mode, 'AUTO');
      expect(after.controller?.state, 'COOLING');
      expect(after.controller?.safetyOverride, isFalse);
    });
  });

  group('DashboardScreen Firmware v2 Hardware Alignment', () {
    testWidgets(
      '3. Renders live v2 sensors, uncalibrated soil, 3 actuators, controller status, and no fake Water Level',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        MqttService.instance.handleIncomingPayload(
          _actualLiveV2Payload,
          topic: 'GerminationChamber/slave1/data',
        );

        await tester.pumpWidget(
          MaterialApp(home: DashboardScreen(apiService: _emptyMonitoringApi())),
        );
        await tester.pumpAndSettle();

        // 4 actual v2 sensors
        expect(find.text('25.3'), findsOneWidget);
        expect(find.text('97.8'), findsOneWidget);
        expect(find.text('3.33'), findsOneWidget);
        expect(find.text('2387'), findsOneWidget);
        expect(find.text('Uncalibrated'), findsOneWidget);

        // 3 actual v2 actuators
        expect(find.text('LED Heater'), findsOneWidget);
        expect(find.text('Mist Maker'), findsOneWidget);
        expect(find.text('Fan Group'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_led_heater'))).data,
          'ON',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_mist_maker'))).data,
          'OFF',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_fan_group'))).data,
          '100 %',
        );

        // Controller status
        expect(find.text('Controller Status'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_controller_mode'))).data,
          'AUTO',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_controller_state'))).data,
          'COOLING',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_safety_override'))).data,
          'Normal',
        );

        // Legacy widgets & actuators MUST NOT appear
        expect(find.byType(WaterLevelCard), findsNothing);
        expect(find.text('Water Level'), findsNothing);
        expect(find.text('Blower'), findsNothing);
        expect(find.text('Intake Fan'), findsNothing);
        expect(find.text('Exhaust Fan'), findsNothing);
        expect(find.text('Sensor 1'), findsNothing);
        expect(find.text('Sensor 2'), findsNothing);
      },
    );

    testWidgets(
      '4. Displays Safety Override ACTIVE and Sensor Invalid without fabricating zeros',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        const safetyPayload = '''
{
  "schema_version": 2,
  "slaveKey": "slave1",
  "timestamp": 700,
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
    "fan_speed": 100
  },
  "controller": {
    "mode": "AUTO",
    "state": "SAFETY_OVERRIDE",
    "safety_override": true
  }
}
''';

        MqttService.instance.handleIncomingPayload(
          safetyPayload,
          topic: 'GerminationChamber/slave1/data',
        );

        await tester.pumpWidget(
          MaterialApp(home: DashboardScreen(apiService: _emptyMonitoringApi())),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_safety_override'))).data,
          'ACTIVE',
        );
        expect(find.text('Safety Override Aktif'), findsOneWidget);
        expect(find.text('Sensor Invalid'), findsNWidgets(4));
        expect(find.text('--'), findsNWidgets(4));
      },
    );
  });

  group('MonitoringScreen Firmware v2 Hardware Alignment', () {
    testWidgets(
      '5. Displays v2 sensors, empty chart placeholders (no fake history), v2 status card, and no Water Level/7000 lux',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        MqttService.instance.handleIncomingPayload(
          _actualLiveV2Payload,
          topic: 'GerminationChamber/slave1/data',
        );

        await tester.pumpWidget(
          MaterialApp(home: MonitoringScreen(apiService: _emptyMonitoringApi())),
        );
        await tester.pumpAndSettle();

        // 4 v2 sensor cards
        expect(find.text('25.3'), findsOneWidget);
        expect(find.text('97.8'), findsOneWidget);
        expect(find.text('3.33'), findsOneWidget);
        expect(find.text('2387'), findsOneWidget);
        expect(find.text('Uncalibrated'), findsOneWidget);

        // Empty chart state (no fabricated static points)
        expect(
          find.byKey(const Key('monitoring_chart_empty_placeholder')),
          findsNWidgets(2),
        );

        // v2 Chamber & Controller Status card
        expect(find.text('Chamber & Controller Status'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('chamber_status_led_heater_value'))).data,
          'ON',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('chamber_status_mist_maker_value'))).data,
          'OFF',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('chamber_status_fan_group_value'))).data,
          '100 %',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('chamber_status_controller_state_value'))).data,
          'COOLING',
        );

        // Legacy UI elements MUST NOT exist
        expect(find.text('Water Level'), findsNothing);
        expect(find.text('Target (80 %)'), findsNothing);
        expect(find.text('Setpoint (7000 lux)'), findsNothing);
        expect(find.text('Blower'), findsNothing);
        expect(find.text('Intake Fan'), findsNothing);
        expect(find.text('Exhaust Fan'), findsNothing);
      },
    );

    testWidgets(
      '6. Dry-Run telemetry shows physical actuators OFF/0% and DRY-RUN indicator despite requested ON',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        const dryRunPayload = '''
{
  "schema_version": 2,
  "slaveKey": "slave1",
  "timestamp": 710,
  "sensor": {
    "temperature": 25.3,
    "humidity": 90.0,
    "light_lux": 3.33,
    "soil_moisture_raw": 2387,
    "soil_moisture_percent": null
  },
  "sensor_valid": {
    "aht20": true,
    "bh1750": true,
    "soil_moisture": true
  },
  "actuator": {
    "led_heater": false,
    "mist_maker": false,
    "fan_speed": 0
  },
  "actuator_requested": {
    "led_heater": true,
    "mist_maker": true,
    "fan_speed": 100
  },
  "controller": {
    "mode": "AUTO",
    "state": "HEATING",
    "safety_override": false,
    "physical_outputs_enabled": false,
    "mist_cooldown_remaining_sec": 85,
    "mist_on_elapsed_sec": 0
  }
}
''';

        MqttService.instance.handleIncomingPayload(
          dryRunPayload,
          topic: 'GerminationChamber/slave1/data',
        );

        await tester.pumpWidget(
          MaterialApp(home: DashboardScreen(apiService: _emptyMonitoringApi())),
        );
        await tester.pumpAndSettle();

        // Physical actuator cards MUST show OFF / OFF / 0 % (NOT requested ON / 100 %)
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_led_heater'))).data,
          'OFF',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_mist_maker'))).data,
          'OFF',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_fan_group'))).data,
          '0 %',
        );

        // DRY-RUN indicator, banner, requested targets, and Mist Cooldown MUST be visible
        expect(find.byKey(const Key('dashboard_dry_run_indicator')), findsOneWidget);
        expect(find.text('DRY-RUN (Disabled)'), findsOneWidget);
        expect(find.byKey(const Key('dashboard_dry_run_banner')), findsOneWidget);
        expect(find.text('DRY-RUN — PHYSICAL OUTPUTS DISABLED'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_mist_cooldown_remaining'))).data,
          '85s',
        );
      },
    );

    testWidgets(
      '7. [Defect 03 & 04] Dashboard menampilkan mode independen per aktuator (Mist AUTO, LED AUTO, Fan MANUAL) baik via MQTT maupun cold REST load tanpa mencampur requested vs physical output',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // Simulasikan cold load REST API sebelum paket MQTT pertama tiba:
        // Mist Maker = AUTO, LED Heater = AUTO, Fan Group = MANUAL, dry-run physicalOutputsEnabled = false,
        // requestedActuators = LED ON / Mist OFF / Fan 100%, actual physical outputs = OFF / OFF / 0%
        final restActuatorClient = MockClient((request) async {
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'commands': {
                'operatingMode': 'manual',
                'mistMakerMode': 'auto',
                'ledHeaterMode': 'auto',
                'fanMode': 'manual',
                'mistMakerCommand': false,
                'ledHeaterCommand': true,
                'fanSpeed': 0,
                'blowerMode': 'auto',
                'blowerCommand': false,
                'intakeFanMode': 'auto',
                'intakeFanSpeed': 60,
                'exhaustFanMode': 'auto',
                'exhaustFanSpeed': 50,
                'lampu1Command': false,
                'lampu2Command': false,
                'lampu3Command': false,
                'lampu4Command': false,
                'lampu5Command': false,
              },
              'feedback': {
                'mistMakerState': false,
                'ledHeaterState': false,
                'fanSpeed': 0,
                'blowerState': false,
                'intakeFanSpeed': 0,
                'exhaustFanSpeed': 0,
                'lampu1State': false,
                'lampu2State': false,
                'lampu3State': false,
                'lampu4State': false,
                'lampu5State': false,
                'controllerMode': 'MANUAL',
                'controllerState': 'HEATING',
                'safetyOverride': false,
                'physicalOutputsEnabled': false,
                'requestedActuators': {
                  'ledHeater': true,
                  'mistMaker': false,
                  'fanSpeed': 100,
                },
                'mistCooldownRemainingSec': 40,
                'actuatorModes': {
                  'mistMaker': 'AUTO',
                  'ledHeater': 'AUTO',
                  'fan': 'MANUAL',
                },
                'lastReported': '2026-12-07T12:15:00.000Z',
              },
            }),
            200,
          );
        });

        TelemetryService.useMqttDataSource();
        DeviceControlController.instance.apiService =
            ActuatorApiService(client: restActuatorClient);
        await DeviceControlController.instance.fetchActuators('slave1');

        await tester.pumpWidget(
          MaterialApp(home: DashboardScreen(apiService: _emptyMonitoringApi())),
        );
        await tester.pumpAndSettle();

        // Ketiga kartu aktuator wajib menampilkan mode masing-masing secara independen (BUKAN global MANUAL!)
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_mode_led_heater'))).data,
          'AUTO',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_mode_mist_maker'))).data,
          'AUTO',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_mode_fan_group'))).data,
          'MANUAL',
        );

        // Output fisik tetap OFF / OFF / 0 % sedangkan requestedActuatorSummary tampil di banner Dry-Run
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_led_heater'))).data,
          'OFF',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_mist_maker'))).data,
          'OFF',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_fan_group'))).data,
          '0 %',
        );
        expect(find.byKey(const Key('dashboard_dry_run_banner')), findsOneWidget);
        expect(
          find.textContaining('Requested: LED ON • Mist OFF • Fan 100%'),
          findsOneWidget,
        );

        // Sekarang kirim paket MQTT live dengan mode independen yang berbeda (Mist MANUAL, LED AUTO, Fan AUTO)
        const mixedMqttPayload = '''
{
  "schema_version": 2,
  "slaveKey": "slave1",
  "timestamp": 720,
  "sensor": {
    "temperature": 27.0,
    "humidity": 83.0,
    "light_lux": 10.50,
    "soil_moisture_raw": 2300,
    "soil_moisture_percent": null
  },
  "sensor_valid": {
    "aht20": true,
    "bh1750": true,
    "soil_moisture": true
  },
  "actuator": {
    "led_heater": false,
    "mist_maker": true,
    "fan_speed": 30
  },
  "controller": {
    "mode": "MANUAL",
    "state": "NORMAL",
    "safety_override": false,
    "physical_outputs_enabled": true,
    "actuator_modes": {
      "mist_maker": "MANUAL",
      "led_heater": "AUTO",
      "fan": "AUTO"
    }
  }
}
''';
        MqttService.instance.handleIncomingPayload(
          mixedMqttPayload,
          topic: 'GerminationChamber/slave1/data',
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_mode_mist_maker'))).data,
          'MANUAL',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_mode_led_heater'))).data,
          'AUTO',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_actuator_mode_fan_group'))).data,
          'AUTO',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('dashboard_controller_mode'))).data,
          'MIXED',
        );
      },
    );
  });
}
