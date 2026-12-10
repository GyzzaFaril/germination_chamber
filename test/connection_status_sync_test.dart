import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:germination_chamber/features/dashboard/screens/dashboard_screen.dart';
import 'package:germination_chamber/features/devices/models/chamber_item.dart';
import 'package:germination_chamber/features/devices/models/chamber_slave_data.dart';
import 'package:germination_chamber/features/devices/services/chamber_api_service.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/devices/widgets/device_selector.dart';
import 'package:germination_chamber/features/monitoring/screens/monitoring_screen.dart';
import 'package:germination_chamber/features/monitoring/services/monitoring_api_service.dart';
import 'package:germination_chamber/features/sensor/services/telemetry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    DeviceController.instance.resetToDefault();
    DeviceController.instance.stopPeriodicSync();
    TelemetryService.useMqttDataSource();
  });

  tearDown(() {
    DeviceController.instance.stopPeriodicSync();
    DeviceController.instance.resetToDefault();
    TelemetryService.resetToDefault();
  });

  group('A & B: Backend Connection Status & Startup Synchronization', () {
    test('Initial boot: slave1, slave2, slave3 berstatus Unknown dan isOnline = false', () {
      final ctrl = DeviceController.instance;
      expect(ctrl.getSlave('slave1')?.isOnline, isFalse);
      expect(ctrl.getSlave('slave1')?.connectionStatus, 'unknown');
      expect(ctrl.getSlave('slave1')?.statusLabel, 'Unknown');
      expect(ctrl.getSlave('slave1')?.hasSensorData, isFalse);

      expect(ctrl.getSlave('slave2')?.isOnline, isFalse);
      expect(ctrl.getSlave('slave2')?.connectionStatus, 'unknown');
      expect(ctrl.getSlave('slave2')?.statusLabel, 'Unknown');
      expect(ctrl.getSlave('slave2')?.hasSensorData, isFalse);
    });

    test('syncChambersWithBackend sukses memetakan connectionStatus (online, offline, unknown, inactive)', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode([
            {
              'slaveKey': 'slave1',
              'displayName': 'Chamber 1 (Online)',
              'isActive': true,
              'connectionStatus': 'online',
              'lastSeenAt': DateTime.now().toIso8601String(),
            },
            {
              'slaveKey': 'slave2',
              'displayName': 'Chamber 2 (Offline)',
              'isActive': true,
              'connectionStatus': 'offline',
              'lastSeenAt': DateTime.now().subtract(const Duration(seconds: 40)).toIso8601String(),
            },
            {
              'slaveKey': 'slave3',
              'displayName': 'Chamber 3 (Unknown)',
              'isActive': true,
              'connectionStatus': 'unknown',
              'lastSeenAt': null,
            },
            {
              'slaveKey': 'slave4',
              'displayName': 'Chamber 4 (Inactive)',
              'isActive': false,
              'connectionStatus': 'inactive',
              'lastSeenAt': null,
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final ctrl = DeviceController.instance;
      ctrl.setApiService(ChamberApiService(client: mockClient));

      final res = await ctrl.syncChambersWithBackend(includeInactive: true);
      expect(res.isSuccess, isTrue);

      // slave1: online
      final slave1 = ctrl.getSlave('slave1')!;
      expect(slave1.isOnline, isTrue);
      expect(slave1.connectionStatus, 'online');
      expect(slave1.statusLabel, 'Online');

      // slave2: offline
      final slave2 = ctrl.getSlave('slave2')!;
      expect(slave2.isOnline, isFalse);
      expect(slave2.connectionStatus, 'offline');
      expect(slave2.statusLabel, 'Offline');

      // slave3: unknown
      final slave3 = ctrl.getSlave('slave3')!;
      expect(slave3.isOnline, isFalse);
      expect(slave3.connectionStatus, 'unknown');
      expect(slave3.statusLabel, 'Unknown');

      // slave4: inactive tidak dimasukkan ke daftar slaves operasional
      expect(ctrl.hasSlave('slave4'), isFalse);

      // Tapi ada di backendChambers
      final backend4 = ctrl.backendChambers.firstWhere((c) => c.slaveKey == 'slave4');
      expect(backend4.isActive, isFalse);
      expect(backend4.connectionStatus, ChamberConnectionStatus.inactive);
    });

    test('syncChambersWithBackend menangani kegagalan API secara anggun tanpa merusak state', () async {
      final mockClient = MockClient((request) async {
        return http.Response('Internal Server Error', 500);
      });

      final ctrl = DeviceController.instance;
      ctrl.setApiService(ChamberApiService(client: mockClient));

      final res = await ctrl.syncChambersWithBackend();
      expect(res.isFailure, isTrue);
      expect(ctrl.syncError, isNotNull);
      expect(ctrl.isLoadingChambers, isFalse);

      // Slaves lokal tetap utuh
      expect(ctrl.hasSlave('slave1'), isTrue);
      expect(ctrl.hasSlave('slave2'), isTrue);
    });
  });

  group('C: Riwayat Telemetry tidak memaksakan connectionStatus menjadi Online', () {
    test('updateSlaveSensorFromLatestTelemetry mengupdate data sensor tanpa mengubah status Offline/Unknown ke Online', () {
      final ctrl = DeviceController.instance;
      // Inisialisasi slave1 dengan status offline dari backend
      ctrl.updateFromEntry(
        ChamberItem(
          slaveKey: 'slave1',
          displayName: 'Chamber 1',
          isActive: true,
          connectionStatus: ChamberConnectionStatus.offline,
          lastSeenAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      );

      expect(ctrl.getSlave('slave1')?.isOnline, isFalse);
      expect(ctrl.getSlave('slave1')?.connectionStatus, 'offline');

      // Update dari latest telemetry endpoint
      ctrl.updateSlaveSensorFromLatestTelemetry(
        slaveKey: 'slave1',
        suhu1: 28.5,
        suhu2: 28.9,
        kelembaban1: 82.0,
        kelembaban2: 84.0,
        waterLevel: 75,
        cahaya: 7200,
      );

      final slave1 = ctrl.getSlave('slave1')!;
      // hasSensorData harus true
      expect(slave1.hasSensorData, isTrue);
      expect(slave1.sensor.suhu1, 28.5);
      expect(slave1.sensor.suhu2, 28.9);

      // Tapi connectionStatus HARUS TETAP offline dan isOnline HARUS TETAP false
      expect(slave1.isOnline, isFalse);
      expect(slave1.connectionStatus, 'offline');
      expect(slave1.statusLabel, 'Offline');
    });

    test('Chamber nonaktif tidak dapat diubah menjadi Online oleh MQTT atau telemetry', () {
      final ctrl = DeviceController.instance;
      ctrl.updateFromEntry(
        const ChamberItem(
          slaveKey: 'slave1',
          displayName: 'Chamber 1',
          isActive: false,
          connectionStatus: ChamberConnectionStatus.inactive,
        ),
      );

      // Simulasikan payload MQTT masuk untuk chamber yang inactive
      ctrl.updateFromRoot(
        GerminationChamberRoot(
          slaves: {
            'slave1': const ChamberSlaveData(
              slaveKey: 'slave1',
              displayName: 'Chamber 1',
              sensor: SlaveSensorData(
                suhu1: 0.0,
                suhu2: 0.0,
                kelembaban1: 0.0,
                kelembaban2: 0.0,
                waterLevel: 0,
                cahaya: 0,
              ),
              actuator: SlaveActuatorData(
                mistMaker: false,
                blower: false,
                intakeFan: 0,
                exhaustFan: 0,
                lampu: false,
              ),
              isOnline: true,
              connectionStatus: 'online',
            ),
          },
        ),
      );

      expect(ctrl.hasSlave('slave1'), isFalse);
    });
  });

  group('D: Periodic Sync & Guard Anti-Overlap', () {
    test('startPeriodicSync memulai timer dan stopPeriodicSync membatalkannya', () {
      final ctrl = DeviceController.instance;
      expect(ctrl.isPeriodicSyncRunning, isFalse);

      ctrl.startPeriodicSync(interval: const Duration(milliseconds: 50));
      expect(ctrl.isPeriodicSyncRunning, isTrue);

      ctrl.stopPeriodicSync();
      expect(ctrl.isPeriodicSyncRunning, isFalse);
    });

    test('Guard _isSyncing mencegah request bertumpuk saat sync sedang in-flight', () async {
      final completer = Completer<http.Response>();
      final mockClient = MockClient((request) async => completer.future);

      final ctrl = DeviceController.instance;
      ctrl.setApiService(ChamberApiService(client: mockClient));

      // Panggilan pertama: in-flight
      final future1 = ctrl.syncChambersWithBackend();
      expect(ctrl.isLoadingChambers, isTrue);

      // Panggilan kedua: diselesaikan instan oleh guard tanpa memicu request baru ke backend
      final future2 = ctrl.syncChambersWithBackend();
      final res2 = await future2;
      expect(res2.isSuccess, isTrue);

      // Selesaikan panggilan pertama
      completer.complete(
        http.Response(
          jsonEncode([
            {
              'slaveKey': 'slave1',
              'displayName': 'Chamber 1',
              'isActive': true,
              'connectionStatus': 'online',
            }
          ]),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );

      final res1 = await future1;
      expect(res1.isSuccess, isTrue);
      expect(ctrl.isLoadingChambers, isFalse);
    });
  });

  group('E & F: Operational UI Empty State & Device Selector', () {
    testWidgets('DeviceSelector menampilkan status dot dan label sesuai backend connectionStatus', (tester) async {
      final ctrl = DeviceController.instance;
      ctrl.updateFromEntry(
        const ChamberItem(
          slaveKey: 'slave1',
          displayName: 'Chamber 1',
          isActive: true,
          connectionStatus: ChamberConnectionStatus.online,
        ),
      );
      ctrl.updateFromEntry(
        const ChamberItem(
          slaveKey: 'slave2',
          displayName: 'Chamber 2',
          isActive: true,
          connectionStatus: ChamberConnectionStatus.offline,
        ),
      );
      ctrl.updateFromEntry(
        const ChamberItem(
          slaveKey: 'slave3',
          displayName: 'Chamber 3',
          isActive: true,
          connectionStatus: ChamberConnectionStatus.unknown,
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DeviceSelector(compact: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Buka modal dialog DeviceSelector
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();

      // Pastikan label Online, Offline, dan Unknown dari backend muncul pada dialog pilihan
      expect(find.text('Online'), findsWidgets);
      expect(find.text('Offline'), findsWidgets);
      expect(find.text('Unknown'), findsWidgets);
    });

    testWidgets('DashboardScreen menampilkan placeholder kosong yang jelas jika sensor belum ada data', (tester) async {
      final mockClient = MockClient((request) async {
        return http.Response('{"message":"No telemetry found"}', 404);
      });
      final service = MonitoringApiService(client: mockClient);

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(apiService: service),
        ),
      );
      await tester.pumpAndSettle();

      // Kartu sensor v2 harus menampilkan state kosong '--' dengan satuan masing-masing, bukan data dummy
      expect(find.text('--'), findsNWidgets(4));
      expect(find.text('°C'), findsOneWidget);
      expect(find.text('%RH'), findsOneWidget);
      expect(find.text('lux'), findsOneWidget);
      expect(find.text('ADC'), findsOneWidget);
      expect(find.textContaining('Belum ada data'), findsWidgets);
    });

    testWidgets('MonitoringScreen menampilkan placeholder kosong untuk grafik ketika history API kosong', (tester) async {
      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/telemetry/latest')) {
          return http.Response('{"message":"Not found"}', 404);
        } else if (request.url.path.contains('/telemetry/readings')) {
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        } else {
          return http.Response(
            '{"slaveKey":"slave1","range":"6h","bucketSeconds":300,"count":0,"data":[]}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }
      });
      final service = MonitoringApiService(client: mockClient);

      await tester.pumpWidget(
        MaterialApp(
          home: MonitoringScreen(apiService: service),
        ),
      );
      await tester.pumpAndSettle();

      // Tidak ada data riwayat grafik dan perangkat offline -> placeholder offline tidak tersedia
      expect(find.text('Perangkat Offline — Grafik Tidak Tersedia'), findsWidgets);
      expect(find.text('Perangkat Offline — Tidak ada riwayat pembacaan sensor realtime'), findsOneWidget);
    });
  });
}
