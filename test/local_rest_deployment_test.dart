import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/core/network/api_config.dart';
import 'package:germination_chamber/core/network/rest_screen_poller.dart';
import 'package:germination_chamber/features/dashboard/screens/dashboard_screen.dart';
import 'package:germination_chamber/features/device_control/services/actuator_api_service.dart';
import 'package:germination_chamber/features/device_control/services/device_control_controller.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/monitoring/services/monitoring_api_service.dart';
import 'package:germination_chamber/features/mqtt/models/mqtt_config.dart';
import 'package:germination_chamber/features/mqtt/models/mqtt_connection_state.dart';
import 'package:germination_chamber/features/mqtt/services/mqtt_service.dart';
import 'package:germination_chamber/features/sensor/services/telemetry_service.dart';
import 'package:germination_chamber/features/settings/screens/connection_settings_screen.dart';

void main() {
  setUp(() {
    ApiConfig.resetHostToDefault();
    ApiConfig.clearRuntimeApiKey();
    MqttService.instance.setDirectConnectionEnabled(false);
    DeviceController.instance.resetToDefault();
    DeviceControlController.instance.resetToDefault();
    TelemetryService.resetToDefault();
  });

  tearDown(() {
    ApiConfig.resetHostToDefault();
    ApiConfig.clearRuntimeApiKey();
    MqttService.instance.setDirectConnectionEnabled(false);
    DeviceControlController.instance.apiService = null;
    DeviceController.instance.resetToDefault();
    DeviceControlController.instance.resetToDefault();
    TelemetryService.resetToDefault();
  });

  group('Phase 5 — Flutter Windows REST-Only Local Deployment', () {
    test('1. Operational Flutter disables direct MQTT completely and removes all public HiveMQ defaults', () async {
      expect(MqttConfig().host, '127.0.0.1');
      expect(MqttConfig().host, isNot(contains('hivemq')));
      expect(MqttService.instance.isDirectConnectionEnabled, isFalse);

      final connected = await MqttService.instance.connect();
      expect(connected, isFalse);
      expect(MqttService.instance.connectionState, MqttConnectionState.disconnected);
      expect(MqttService.instance.reconnectTimer, isNull);
    });

    test('2. ApiConfig defaults to http://127.0.0.1:3000/api, keeps API Key in-memory only, and never leaks x-api-key to read or external requests', () {
      expect(ApiConfig.baseUrl, 'http://127.0.0.1:3000/api');
      expect(ApiConfig.hasRuntimeApiKey, isFalse);

      ApiConfig.setRuntimeApiKey('local-session-secret-key');
      expect(ApiConfig.hasRuntimeApiKey, isTrue);
      expect(ApiConfig.sessionStatus.value, ApiAuthSessionStatus.configuredReady);

      // GET headers never include x-api-key
      expect(ApiConfig.readHeaders().containsKey('x-api-key'), isFalse);

      // Mutation headers include x-api-key ONLY for trusted NestJS backend URI
      final trustedUri = Uri.parse('http://127.0.0.1:3000/api/chambers/slave1/actuators');
      expect(
        ApiConfig.writeHeaders(targetUri: trustedUri)['x-api-key'],
        'local-session-secret-key',
      );

      // Unrelated external URI NEVER receives x-api-key
      final externalUri = Uri.parse('http://192.168.2.50:8080/external/webhook');
      expect(
        ApiConfig.writeHeaders(targetUri: externalUri).containsKey('x-api-key'),
        isFalse,
      );

      ApiConfig.clearRuntimeApiKey();
      expect(ApiConfig.hasRuntimeApiKey, isFalse);
      expect(ApiConfig.sessionStatus.value, ApiAuthSessionStatus.unconfigured);
    });

    testWidgets('3. RestScreenPoller prevents overlapping requests and cancels cleanly on dispose', (tester) async {
      int activeConcurrent = 0;
      int maxObservedConcurrent = 0;
      int completedCycles = 0;

      late RestScreenPoller poller;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, _) {
            return const SizedBox.shrink();
          },
        ),
      );

      poller = RestScreenPoller(
        interval: const Duration(seconds: 5),
        onPoll: () async {
          activeConcurrent++;
          if (activeConcurrent > maxObservedConcurrent) {
            maxObservedConcurrent = activeConcurrent;
          }
          // Simulasikan request lambat 8 detik (> interval 5 detik)
          await Future<void>.delayed(const Duration(seconds: 8));
          completedCycles++;
          activeConcurrent--;
        },
      )..start();

      // Setelah 6 detik: siklus #1 baru berjalan 1 detik (belum boleh ada siklus #2 tumpang tindih!)
      await tester.pump(const Duration(seconds: 6));
      expect(activeConcurrent, 1);
      expect(maxObservedConcurrent, 1);
      expect(completedCycles, 0);

      // Setelah +8 detik lagi: siklus #1 selesai (di t=13s), siklus #2 baru dijadwalkan di t=18s
      await tester.pump(const Duration(seconds: 8));
      expect(completedCycles, 1);
      expect(maxObservedConcurrent, 1);

      poller.dispose();
    });

    testWidgets('4. ConnectionSettingsScreen manages in-memory API Key, tests connection, and clears key from RAM', (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockHttp = MockClient((req) async {
        expect(req.url.toString(), 'http://127.0.0.1:3000/api/chambers');
        expect(req.headers.containsKey('x-api-key'), isFalse);
        return http.Response(
          jsonEncode([
            {'slaveKey': 'slave1', 'displayName': 'Chamber 1', 'isActive': true},
          ]),
          200,
        );
      });

      await tester.pumpWidget(
        MaterialApp(home: ConnectionSettingsScreen(httpClient: mockHttp)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Active Base URL: http://127.0.0.1:3000/api'), findsOneWidget);
      expect(find.text('No API Key Set (Read-Only Mode)'), findsOneWidget);

      // Enter API Key and apply to in-memory session
      await tester.enterText(
        find.byKey(const Key('connection_api_key_input')),
        'operator-ram-only-key',
      );
      await tester.tap(find.byKey(const Key('connection_apply_api_key_btn')));
      await tester.pumpAndSettle();

      expect(ApiConfig.hasRuntimeApiKey, isTrue);
      expect(find.text('API Key Configured in Memory (Ready)'), findsOneWidget);

      // Test backend connection
      await tester.tap(find.byKey(const Key('connection_test_btn')));
      await tester.pumpAndSettle();
      expect(find.text('API Key Active & Verified (In-Memory)'), findsOneWidget);

      // Clear API Key from memory
      await tester.tap(find.byKey(const Key('connection_clear_api_key_btn')));
      await tester.pumpAndSettle();
      expect(ApiConfig.hasRuntimeApiKey, isFalse);
      expect(find.text('No API Key Set (Read-Only Mode)'), findsOneWidget);
    });

    testWidgets('5. DashboardScreen updates sensor telemetry and independent actuator feedback purely via 5s REST polling without MQTT', (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int telemetryCalls = 0;
      int actuatorCalls = 0;

      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/telemetry/latest')) {
          telemetryCalls++;
          final temp = telemetryCalls == 1 ? 26.2 : 28.4;
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'suhu1': temp,
              'suhuAvg': temp,
              'kelembaban1': 84.5,
              'kelembabanAvg': 84.5,
              'lightLux': 12.34,
              'soilMoistureRaw': 2350,
              'soilMoisturePercent': null,
              'aht20Valid': true,
              'bh1750Valid': true,
              'soilValid': true,
              'schemaVersion': 2,
              'recordedAt': '2026-12-08T11:00:00.000Z',
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/actuators')) {
          actuatorCalls++;
          final fanSpd = actuatorCalls == 1 ? 30 : 100;
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'commands': {
                'operatingMode': 'manual',
                'mistMakerMode': 'auto',
                'ledHeaterMode': 'auto',
                'fanMode': 'manual',
                'mistMakerCommand': false,
                'ledHeaterCommand': false,
                'fanSpeed': fanSpd,
                'blowerMode': 'auto',
                'blowerCommand': false,
                'intakeFanMode': 'manual',
                'intakeFanSpeed': fanSpd,
                'exhaustFanMode': 'manual',
                'exhaustFanSpeed': fanSpd,
                'lampu1Command': false,
                'lampu2Command': false,
                'lampu3Command': false,
                'lampu4Command': false,
                'lampu5Command': false,
                'lastCommandId': 'cmd-rest-poll-1',
                'lastCommandStatus': actuatorCalls == 1 ? 'PENDING' : 'APPLIED',
              },
              'feedback': {
                'mistMakerState': false,
                'ledHeaterState': false,
                'fanSpeed': fanSpd,
                'blowerState': false,
                'intakeFanSpeed': fanSpd,
                'exhaustFanSpeed': fanSpd,
                'lampu1State': false,
                'lampu2State': false,
                'lampu3State': false,
                'lampu4State': false,
                'lampu5State': false,
                'controllerMode': 'MANUAL',
                'controllerState': 'NORMAL',
                'safetyOverride': false,
                'physicalOutputsEnabled': true,
                'actuatorModes': {
                  'mistMaker': 'AUTO',
                  'ledHeater': 'AUTO',
                  'fan': 'MANUAL',
                },
                'lastReported': '2026-12-08T11:00:00.000Z',
              },
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      DeviceController.instance.updateSlaveSensorFromLatestTelemetry(
        slaveKey: 'slave1',
        suhu1: 26.2,
        suhu2: null,
        kelembaban1: 84.5,
        kelembaban2: null,
        waterLevel: null,
        cahaya: 12,
        lightLux: 12.34,
        soilMoistureRaw: 2350,
        aht20Valid: true,
        bh1750Valid: true,
        soilValid: true,
        schemaVersion: 2,
        isOnline: true,
      );
      DeviceControlController.instance.apiService =
          ActuatorApiService(client: mockHttp);

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(
            apiService: MonitoringApiService(client: mockHttp),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Siklus awal (t=0s): 26.2 °C, Fan 30 %, mode independen AUTO / AUTO / MANUAL, tanpa MQTT
      expect(MqttService.instance.isDirectConnectionEnabled, isFalse);
      expect(find.text('26.2'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_fan_group'))).data,
        '30 %',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_mode_fan_group'))).data,
        'MANUAL',
      );

      // Majukan waktu 5 detik -> polling REST berikutnya berjalan otomatis
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(telemetryCalls, greaterThanOrEqualTo(2));
      expect(actuatorCalls, greaterThanOrEqualTo(2));
      expect(find.text('28.4'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_fan_group'))).data,
        '100 %',
      );
      expect(
        DeviceControlController.instance.getStateForSlave('slave1').lastCommandStatus,
        'APPLIED',
      );
    });
  });
}
