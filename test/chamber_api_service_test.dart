import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/features/devices/models/chamber_item.dart';
import 'package:germination_chamber/features/devices/services/chamber_api_service.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';

void main() {
  group('ChamberItem Model Tests', () {
    test('fromJson & toJson serialization konsisten', () {
      final json = {
        'slaveKey': 'slave1',
        'displayName': 'Chamber 1',
        'isActive': true,
        'createdAt': '2026-10-17T10:00:00.000Z',
        'updatedAt': '2026-10-17T10:00:00.000Z',
      };

      final item = ChamberItem.fromJson(json);
      expect(item.slaveKey, 'slave1');
      expect(item.displayName, 'Chamber 1');
      expect(item.isActive, isTrue);
      expect(item.createdAt, isNotNull);

      final output = item.toJson();
      expect(output['slaveKey'], 'slave1');
      expect(output['displayName'], 'Chamber 1');
      expect(output['isActive'], isTrue);
    });

    test('copyWith memperbarui nilai dengan benar', () {
      const item = ChamberItem(
        slaveKey: 'slave1',
        displayName: 'Chamber 1',
        isActive: true,
      );

      final updated = item.copyWith(
        displayName: 'Chamber Baru',
        isActive: false,
      );

      expect(updated.slaveKey, 'slave1');
      expect(updated.displayName, 'Chamber Baru');
      expect(updated.isActive, isFalse);
    });
  });

  group('ChamberApiService Mock HTTP Tests', () {
    test('fetchChambers berhasil mengambil daftar chamber', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/chambers');

        return http.Response(
          jsonEncode([
            {
              'slaveKey': 'slave1',
              'displayName': 'Chamber 1',
              'isActive': true,
              'createdAt': '2026-10-17T10:00:00.000Z',
              'updatedAt': '2026-10-17T10:00:00.000Z',
            },
            {
              'slaveKey': 'slave2',
              'displayName': 'Chamber 2',
              'isActive': true,
              'createdAt': '2026-10-17T10:00:00.000Z',
              'updatedAt': '2026-10-17T10:00:00.000Z',
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ChamberApiService(client: mockClient);
      final result = await service.fetchChambers();

      expect(result.isSuccess, isTrue);
      final list = result.dataOrNull!;
      expect(list.length, 2);
      expect(list[0].slaveKey, 'slave1');
      expect(list[1].slaveKey, 'slave2');
    });

    test('fetchChambers mendukung includeInactive=true', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/chambers');
        expect(request.url.queryParameters['includeInactive'], 'true');

        return http.Response(
          jsonEncode([
            {
              'slaveKey': 'slave1',
              'displayName': 'Chamber 1',
              'isActive': true,
            },
            {
              'slaveKey': 'slave2',
              'displayName': 'Chamber Nonaktif',
              'isActive': false,
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ChamberApiService(client: mockClient);
      final result = await service.fetchChambers(includeInactive: true);

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull!.length, 2);
      expect(result.dataOrNull![1].isActive, isFalse);
    });

    test('createChamber berhasil membuat chamber baru via POST', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/chambers');

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['slaveKey'], 'slave4');
        expect(body['displayName'], 'Chamber 4');
        expect(body['isActive'], isTrue);

        return http.Response(
          jsonEncode({
            'slaveKey': 'slave4',
            'displayName': 'Chamber 4',
            'isActive': true,
            'createdAt': '2026-10-17T10:30:00.000Z',
            'updatedAt': '2026-10-17T10:30:00.000Z',
          }),
          201,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ChamberApiService(client: mockClient);
      final result = await service.createChamber(
        slaveKey: 'slave4',
        displayName: 'Chamber 4',
      );

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.slaveKey, 'slave4');
      expect(result.dataOrNull?.displayName, 'Chamber 4');
    });

    test('createChamber menangani duplikasi slaveKey (409 Conflict)', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'statusCode': 409,
            'message': "Kabinet dengan slaveKey 'slave1' sudah terdaftar",
            'error': 'Conflict',
          }),
          409,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ChamberApiService(client: mockClient);
      final result = await service.createChamber(
        slaveKey: 'slave1',
        displayName: 'Chamber 1 Duplikat',
      );

      expect(result.isFailure, isTrue);
      result.when(
        success: (_) => fail('Seharusnya gagal conflict'),
        failure: (message, statusCode) {
          expect(statusCode, 409);
          expect(message.contains('sudah terdaftar'), isTrue);
        },
      );
    });

    test('createChamber menangani format slaveKey tidak valid (400 Bad Request)', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'statusCode': 400,
            'message': "slaveKey 'slave-invalid' tidak valid. Harus menggunakan format 'slave1', 'slave2', dst.",
            'error': 'Bad Request',
          }),
          400,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ChamberApiService(client: mockClient);
      final result = await service.createChamber(
        slaveKey: 'slave-invalid',
        displayName: 'Invalid',
      );

      expect(result.isFailure, isTrue);
      result.when(
        success: (_) => fail('Seharusnya gagal 400'),
        failure: (message, statusCode) {
          expect(statusCode, 400);
          expect(message.contains('tidak valid'), isTrue);
        },
      );
    });

    test('updateChamber mengubah nama chamber via PATCH', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/api/chambers/slave1');

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['displayName'], 'Chamber Anggrek');

        return http.Response(
          jsonEncode({
            'slaveKey': 'slave1',
            'displayName': 'Chamber Anggrek',
            'isActive': true,
            'updatedAt': '2026-10-17T10:35:00.000Z',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ChamberApiService(client: mockClient);
      final result = await service.updateChamber(
        'slave1',
        displayName: 'Chamber Anggrek',
      );

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.displayName, 'Chamber Anggrek');
    });

    test('deactivateChamber melakukan soft delete dengan isActive = false', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/api/chambers/slave2');

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['isActive'], isFalse);

        return http.Response(
          jsonEncode({
            'slaveKey': 'slave2',
            'displayName': 'Chamber 2',
            'isActive': false,
            'updatedAt': '2026-10-17T10:40:00.000Z',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ChamberApiService(client: mockClient);
      final result = await service.deactivateChamber('slave2');

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.isActive, isFalse);
    });

    test('deactivateChamber menangani 404 Not Found', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'statusCode': 404,
            'message': "Kabinet dengan key 'slave99' tidak ditemukan",
            'error': 'Not Found',
          }),
          404,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ChamberApiService(client: mockClient);
      final result = await service.deactivateChamber('slave99');

      expect(result.isFailure, isTrue);
      result.when(
        success: (_) => fail('Seharusnya gagal 404'),
        failure: (message, statusCode) {
          expect(statusCode, 404);
          expect(message.contains('slave99'), isTrue);
        },
      );
    });
  });

  group('DeviceController Integration with ChamberApiService', () {
    test('syncChambersWithBackend hanya memasukkan chamber aktif (Rule 8)', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode([
            {
              'slaveKey': 'slave1',
              'displayName': 'Chamber 1 Aktif',
              'isActive': true,
            },
            {
              'slaveKey': 'slave2',
              'displayName': 'Chamber 2 Nonaktif',
              'isActive': false,
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final ctrl = DeviceController.instance;
      ctrl.setApiService(ChamberApiService(client: mockClient));

      final syncResult = await ctrl.syncChambersWithBackend();
      expect(syncResult.isSuccess, isTrue);

      // Hanya slave1 yang aktif masuk ke daftar kontrol
      expect(ctrl.hasSlave('slave1'), isTrue);
      expect(ctrl.hasSlave('slave2'), isFalse);
      expect(ctrl.getSlave('slave1')?.displayName, 'Chamber 1 Aktif');
    });

    test('Chamber baru dari database tidak otomatis dianggap terhubung ke ESP32 (Rule 9)', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode([
            {
              'slaveKey': 'slave1',
              'displayName': 'Chamber 1',
              'isActive': true,
            },
            {
              'slaveKey': 'slave5',
              'displayName': 'Chamber Baru',
              'isActive': true,
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final ctrl = DeviceController.instance;
      ctrl.setApiService(ChamberApiService(client: mockClient));

      await ctrl.syncChambersWithBackend();

      expect(ctrl.hasSlave('slave5'), isTrue);
      final slave5 = ctrl.getSlave('slave5')!;
      // Rule 9: Baru dibuat di database -> Unknown sampai ESP32 menerbitkan telemetri
      expect(slave5.isOnline, isFalse);
      expect(slave5.statusLabel, 'Unknown');
      expect(slave5.sensor.suhu1, 0.0);
    });

    test('deactivateChamberViaApi mencegah penonaktifan jika hanya ada 1 chamber tersisa', () async {
      final ctrl = DeviceController.instance;
      ctrl.resetToDefault();

      // Hapus sampai sisa 1
      ctrl.removeSlave('slave2');
      ctrl.removeSlave('slave3');
      expect(ctrl.slaves.length, 1);

      final result = await ctrl.deactivateChamberViaApi('slave1');
      expect(result.isFailure, isTrue);
      result.when(
        success: (_) => fail('Seharusnya ditolak'),
        failure: (message, statusCode) {
          expect(message.contains('minimal 1 Chamber'), isTrue);
        },
      );
    });

    test('syncChambersWithBackend memetakan connectionStatus dan lastSeenAt dengan tepat', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode([
            {
              'slaveKey': 'slave1',
              'displayName': 'Chamber 1 Online',
              'isActive': true,
              'connectionStatus': 'online',
              'lastSeenAt': '2026-10-17T12:00:00.000Z',
            },
            {
              'slaveKey': 'slave2',
              'displayName': 'Chamber 2 Offline',
              'isActive': true,
              'connectionStatus': 'offline',
              'lastSeenAt': '2026-10-17T11:00:00.000Z',
            },
            {
              'slaveKey': 'slave3',
              'displayName': 'Chamber 3 Inactive',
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

      final syncResult = await ctrl.syncChambersWithBackend(includeInactive: true);
      expect(syncResult.isSuccess, isTrue);

      // Slave1: online
      final slave1 = ctrl.getSlave('slave1')!;
      expect(slave1.connectionStatus, 'online');
      expect(slave1.connectionStatusLabel, 'Online');
      expect(slave1.isOnline, isTrue);
      expect(slave1.lastSeenAt, DateTime.parse('2026-10-17T12:00:00.000Z'));

      // Slave2: offline
      final slave2 = ctrl.getSlave('slave2')!;
      expect(slave2.connectionStatus, 'offline');
      expect(slave2.connectionStatusLabel, 'Offline');
      expect(slave2.isOnline, isFalse);
      expect(slave2.lastSeenAt, DateTime.parse('2026-10-17T11:00:00.000Z'));

      // Inactive chambers disimpan di backendChambers
      expect(ctrl.backendChambers.length, 3);
      final inactive = ctrl.backendChambers.firstWhere((c) => c.slaveKey == 'slave3');
      expect(inactive.isActive, isFalse);
      expect(inactive.connectionStatus, ChamberConnectionStatus.inactive);
    });
  });
}

