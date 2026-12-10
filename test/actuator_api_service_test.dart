import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/core/network/api_config.dart';
import 'package:germination_chamber/core/network/api_result.dart';
import 'package:germination_chamber/features/device_control/models/actuator_api_models.dart';
import 'package:germination_chamber/features/device_control/models/device_mode.dart';
import 'package:germination_chamber/features/device_control/services/actuator_api_service.dart';
import 'package:germination_chamber/features/device_control/services/device_control_controller.dart';
import 'package:germination_chamber/features/devices/services/chamber_api_service.dart';
import 'package:germination_chamber/features/setpoint/services/setpoint_api_service.dart';

const validPostResponseJson = '''
{
  "success": true,
  "slaveKey": "slave1",
  "published": true,
  "message": "Perintah aktuator berhasil disimpan dan dipublikasikan ke broker MQTT.",
  "mqttPayload": {
    "mist_maker": true
  },
  "commands": {
    "operatingMode": "auto",
    "mistMakerMode": "manual",
    "mistMakerCommand": true,
    "blowerMode": "auto",
    "blowerCommand": true,
    "intakeFanMode": "auto",
    "intakeFanSpeed": 60,
    "exhaustFanMode": "auto",
    "exhaustFanSpeed": 50,
    "lampu1Command": false,
    "lampu2Command": false,
    "lampu3Command": false,
    "lampu4Command": false,
    "lampu5Command": false,
    "updatedAt": "2026-10-17T12:06:00.000Z"
  }
}
''';

void main() {
  group('ActuatorApiService Tests', () {
    const validGetResponseJson = '''
    {
      "slaveKey": "slave1",
      "commands": {
        "operatingMode": "auto",
        "mistMakerMode": "auto",
        "mistMakerCommand": false,
        "blowerMode": "auto",
        "blowerCommand": true,
        "intakeFanMode": "auto",
        "intakeFanSpeed": 60,
        "exhaustFanMode": "auto",
        "exhaustFanSpeed": 50,
        "lampu1Command": false,
        "lampu2Command": false,
        "lampu3Command": false,
        "lampu4Command": false,
        "lampu5Command": false,
        "updatedAt": "2026-10-17T12:00:00.000Z"
      },
      "feedback": {
        "mistMakerState": true,
        "blowerState": false,
        "intakeFanSpeed": 65,
        "exhaustFanSpeed": 45,
        "lampu1State": true,
        "lampu2State": false,
        "lampu3State": false,
        "lampu4State": false,
        "lampu5State": false,
        "lastReported": "2026-10-17T12:05:00.000Z"
      }
    }
    ''';


    test('fetchActuators berhasil mem-parsing response 200 OK dengan benar', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/chambers/slave1/actuators');
        return http.Response(validGetResponseJson, 200, headers: {'content-type': 'application/json'});
      });

      final service = ActuatorApiService(client: mockClient);
      final result = await service.fetchActuators('slave1');

      expect(result.isSuccess, isTrue);
      final data = result.dataOrNull!;
      expect(data.slaveKey, 'slave1');
      expect(data.commands.operatingMode, 'auto');
      expect(data.commands.blowerCommand, isTrue);
      expect(data.commands.intakeFanSpeed, 60);
      expect(data.feedback.mistMakerState, isTrue);
      expect(data.feedback.intakeFanSpeed, 65);
      expect(data.feedback.lampState, isTrue);
    });

    test('fetchActuators menangani error 404 Kabinet tidak ditemukan', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'message': 'Kabinet slave99 tidak ditemukan', 'statusCode': 404}),
          404,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ActuatorApiService(client: mockClient);
      final result = await service.fetchActuators('slave99');

      expect(result.isFailure, isTrue);
      final failure = result as ApiFailure<ActuatorsGetResponse>;
      expect(failure.statusCode, 404);
      expect(failure.message, contains('tidak ditemukan'));
    });

    test('sendCommand berhasil mengirim perintah dan membaca response sukses', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/chambers/slave1/actuators');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['actuator'], 'mist_maker');
        expect(body['value'], true);

        return http.Response(validPostResponseJson, 200, headers: {'content-type': 'application/json'});
      });

      final service = ActuatorApiService(client: mockClient);
      final result = await service.sendCommand(
        'slave1',
        const ActuatorCommandRequest(actuator: 'mist_maker', value: true),
      );

      expect(result.isSuccess, isTrue);
      final data = result.dataOrNull!;
      expect(data.success, isTrue);
      expect(data.published, isTrue);
      expect(data.commands.mistMakerCommand, isTrue);
      expect(data.mqttPayload?['mist_maker'], isTrue);
    });

    test('sendCommand menangani respon 400 Bad Request dari backend', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'message': "Nilai 'intake_fan' harus berupa integer antara 0 dan 100",
            'statusCode': 400,
          }),
          400,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = ActuatorApiService(client: mockClient);
      final result = await service.sendCommand(
        'slave1',
        const ActuatorCommandRequest(actuator: 'intake_fan', value: 120),
      );

      expect(result.isFailure, isTrue);
      final failure = result as ApiFailure<ActuatorPostResponse>;
      expect(failure.statusCode, 400);
      expect(failure.message, contains('integer antara 0 dan 100'));
    });
  });

  group('DeviceControlController with ActuatorApiService Integration Tests', () {
    test('fetchActuators memperbarui target commands dan feedback fisik di controller', () async {
      final mockClient = MockClient((request) async {
        return http.Response('''
        {
          "slaveKey": "slave1",
          "commands": {
            "operatingMode": "manual",
            "mistMakerMode": "manual",
            "mistMakerCommand": true,
            "blowerMode": "manual",
            "blowerCommand": false,
            "intakeFanMode": "manual",
            "intakeFanSpeed": 80,
            "exhaustFanMode": "manual",
            "exhaustFanSpeed": 45,
            "lampu1Command": true,
            "lampu2Command": false,
            "lampu3Command": false,
            "lampu4Command": false,
            "lampu5Command": false,
            "updatedAt": "2026-10-17T12:00:00.000Z"
          },
          "feedback": {
            "mistMakerState": true,
            "blowerState": false,
            "intakeFanSpeed": 80,
            "exhaustFanSpeed": 45,
            "lampu1State": true,
            "lampu2State": false,
            "lampu3State": false,
            "lampu4State": false,
            "lampu5State": false,
            "lastReported": "2026-10-17T12:01:00.000Z"
          }
        }
        ''', 200, headers: {'content-type': 'application/json'});
      });

      final controller = DeviceControlController.instance;
      controller.resetToDefault();
      controller.apiService = ActuatorApiService(client: mockClient);

      final success = await controller.fetchActuators('slave1');
      expect(success, isTrue);

      final state = controller.getStateForSlave('slave1');
      expect(state.operatingMode, DeviceMode.manual);
      expect(state.mistMakerOn, isTrue);
      expect(state.intakeFanSpeed, 80);
      expect(state.mistMakerFeedback, isTrue);
      expect(state.intakeFanFeedback, 80);
      expect(state.isLoading, isFalse);
    });

    test('setMistMaker berhasil mengirim perintah dengan command_id v2 dan menetapkan delivery status', () async {
      Map<String, dynamic>? capturedBody;
      final mockClient = MockClient((request) async {
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'slaveKey': 'slave1',
            'published': true,
            'commandId': capturedBody?['command_id'],
            'commandStatus': 'PENDING',
            'message': 'Perintah aktuator berhasil disimpan dan dipublikasikan ke broker MQTT.',
            'commands': {
              'operatingMode': 'manual',
              'mistMakerMode': 'manual',
              'mistMakerCommand': true,
              'blowerMode': 'auto',
              'blowerCommand': false,
              'intakeFanMode': 'auto',
              'intakeFanSpeed': 30,
              'exhaustFanMode': 'auto',
              'exhaustFanSpeed': 30,
              'lampu1Command': false,
              'lampu2Command': false,
              'lampu3Command': false,
              'lampu4Command': false,
              'lampu5Command': false,
              'lastCommandId': capturedBody?['command_id'],
              'lastCommandStatus': 'PENDING',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final controller = DeviceControlController.instance;
      controller.resetToDefault();
      controller.apiService = ActuatorApiService(client: mockClient);

      final success = await controller.setMistMaker('slave1', true);
      expect(success, isTrue);
      expect(capturedBody?['command_id'], isA<String>());
      expect((capturedBody?['command_id'] as String).startsWith('cmd-'), isTrue);
      expect(capturedBody?['actuator'], 'mist_maker');
      expect(capturedBody?['value'], isTrue);

      final state = controller.getStateForSlave('slave1');
      expect(state.mistMakerOn, isTrue);
      expect(state.isDelivered, isTrue);
      expect(state.lastCommandId, capturedBody?['command_id']);
      expect(state.lastCommandStatus, 'PENDING');
      expect(state.deliveryStatus, contains('berhasil disimpan'));
    });

    test('[DEF-02] setMistMaker melakukan rollback dan menampilkan error bila status REJECTED', () async {
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'slaveKey': 'slave1',
            'published': true,
            'commandId': body['command_id'],
            'commandStatus': 'REJECTED',
            'message': 'Perintah ditolak oleh ESP32',
            'commands': {
              'operatingMode': 'manual',
              'mistMakerMode': 'manual',
              'mistMakerCommand': false,
              'blowerMode': 'auto',
              'blowerCommand': false,
              'intakeFanMode': 'auto',
              'intakeFanSpeed': 30,
              'exhaustFanMode': 'auto',
              'exhaustFanSpeed': 30,
              'lampu1Command': false,
              'lampu2Command': false,
              'lampu3Command': false,
              'lampu4Command': false,
              'lampu5Command': false,
              'lastCommandId': body['command_id'],
              'lastCommandStatus': 'REJECTED',
              'lastCommandError': 'Safety override: Mist Maker dalam masa cooldown',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final controller = DeviceControlController.instance;
      controller.resetToDefault();
      controller.apiService = ActuatorApiService(client: mockClient);

      final success = await controller.setMistMaker('slave1', true);
      expect(success, isFalse);

      final state = controller.getStateForSlave('slave1');
      expect(state.mistMakerOn, isFalse); // Rolled back
      expect(state.isDelivered, isFalse);
      expect(state.lastCommandStatus, 'REJECTED');
      expect(state.errorMessage, contains('cooldown'));
    });

    test('setMistMaker melakukan rollback state jika pengiriman ke API gagal', () async {
      // Kondisi awal: mistMakerOn = false
      final controller = DeviceControlController.instance;
      controller.resetToDefault();
      expect(controller.getStateForSlave('slave1').mistMakerOn, isFalse);

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'message': 'Koneksi ke database terputus', 'statusCode': 500}),
          500,
          headers: {'content-type': 'application/json'},
        );
      });

      controller.apiService = ActuatorApiService(client: mockClient);

      final success = await controller.setMistMaker('slave1', true);
      expect(success, isFalse);

      // State harus di-rollback ke false
      final state = controller.getStateForSlave('slave1');
      expect(state.mistMakerOn, isFalse);
      expect(state.errorMessage, contains('Koneksi ke database terputus'));
      expect(state.isDelivered, isFalse);
    });

    test('setIntakeFan dan setExhaustFan memperbarui target kecepatan fan dan mempertahankan nilai aktuator lain', () async {
      final controller = DeviceControlController.instance;
      controller.resetToDefault();

      // Set mist maker terlebih dahulu
      await controller.setMistMaker('slave1', true, syncWithBackend: false);
      expect(controller.getStateForSlave('slave1').mistMakerOn, isTrue);

      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['actuator'], 'intake_fan');
        expect(body['value'], 85);

        return http.Response(validPostResponseJson, 200, headers: {'content-type': 'application/json'});
      });

      controller.apiService = ActuatorApiService(client: mockClient);

      final success = await controller.setIntakeFan('slave1', 85);
      expect(success, isTrue);

      final state = controller.getStateForSlave('slave1');
      expect(state.intakeFanSpeed, 85);
      // Nilai aktuator lain (mistMakerOn dan blowerOn) HARUS tetap terjaga
      expect(state.mistMakerOn, isTrue);
      expect(state.blowerOn, isTrue);
    });

    test('penanganan kegagalan jaringan saat backend offline (SocketException)', () async {
      final controller = DeviceControlController.instance;
      controller.resetToDefault();
      expect(controller.getStateForSlave('slave1').intakeFanSpeed, 60);

      final mockClient = MockClient((request) async {
        throw const SocketException('Connection refused to localhost:3000');
      });

      controller.apiService = ActuatorApiService(client: mockClient);

      final success = await controller.setIntakeFan('slave1', 95);
      expect(success, isFalse);

      final state = controller.getStateForSlave('slave1');
      // Harus rollback ke 60
      expect(state.intakeFanSpeed, 60);
      expect(state.errorMessage, contains('Tidak dapat terhubung ke server backend'));
      expect(state.isDelivered, isFalse);
    });

    test('penanganan ketika broker MQTT tidak terhubung (published: false)', () async {
      final controller = DeviceControlController.instance;
      controller.resetToDefault();

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'slaveKey': 'slave1',
            'published': false,
            'message': 'Perintah aktuator berhasil disimpan di database, namun pengiriman ke broker MQTT gagal atau waktu tunggu habis.',
            'commands': {
              'operatingMode': 'auto',
              'mistMakerMode': 'manual',
              'mistMakerCommand': true,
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
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      controller.apiService = ActuatorApiService(client: mockClient);

      final success = await controller.setMistMaker('slave1', true);
      expect(success, isFalse); // DEF-02: tidak boleh optimistic success saat MQTT publish gagal

      final state = controller.getStateForSlave('slave1');
      // isDelivered harus false karena broker gagal mengirim
      expect(state.isDelivered, isFalse);
      expect(state.deliveryStatus, contains('pengiriman ke broker MQTT gagal'));
    });

    test('updateFromActuator memperbarui feedback fisik tanpa merusak target manual user', () {
      final controller = DeviceControlController.instance;
      controller.resetToDefault();

      // Dummy object aktuator dari paket MQTT
      final mockActuatorData = _MockActuatorPayload(
        mistMaker: true,
        blower: false,
        intakeFan: 90,
        exhaustFan: 35,
        lampu1: true,
        lampu: true,
      );

      controller.updateFromActuator('slave1', mockActuatorData);

      final state = controller.getStateForSlave('slave1');
      expect(state.mistMakerFeedback, isTrue);
      expect(state.blowerFeedback, isFalse);
      expect(state.intakeFanFeedback, 90);
      expect(state.exhaustFanFeedback, 35);
      expect(state.lampu1Feedback, isTrue);
      expect(state.lastFeedbackReported, isNotNull);
    });

    test('[Defect 01] ApiConfig menyertakan x-api-key secara terpusat tanpa hardcoded default dan menangani 401/403', () async {
      ApiConfig.clearRuntimeApiKey();
      addTearDown(ApiConfig.clearRuntimeApiKey);
      expect(ApiConfig.hasRuntimeApiKey, isFalse);
      expect(ApiConfig.writeHeaders().containsKey('x-api-key'), isFalse);

      // Tanpa API key saat backend mengaktifkan ApiKeyGuard -> 401 Unauthorized + rollback state
      final unauthClient = MockClient((request) async {
        expect(request.headers.containsKey('x-api-key'), isFalse);
        return http.Response(
          jsonEncode({
            'statusCode': 401,
            'message': 'API key tidak valid atau tidak disertakan pada header x-api-key',
          }),
          401,
          headers: {'content-type': 'application/json'},
        );
      });

      final controller = DeviceControlController.instance;
      controller.resetToDefault();
      controller.apiService = ActuatorApiService(client: unauthClient);

      final unauthOk = await controller.setMistMaker('slave1', true);
      expect(unauthOk, isFalse);
      expect(controller.getStateForSlave('slave1').mistMakerOn, isFalse);
      expect(controller.getStateForSlave('slave1').errorMessage, contains('x-api-key'));

      // 403 Forbidden juga ditangani dengan bersih
      final forbiddenService = SetpointApiService(
        client: MockClient((request) async => http.Response('{"message":"Forbidden"}', 403)),
      );
      final forbiddenRes = await forbiddenService.updateSetpoints('slave1', {'tempSetpoint': 27.5});
      expect(forbiddenRes.isFailure, isTrue);
      expect((forbiddenRes as ApiFailure).statusCode, 403);

      // Saat operator menyetel runtime API key di memori -> otomatis terlampir di seluruh service mutasi
      ApiConfig.setRuntimeApiKey('runtime-session-test-key');
      expect(ApiConfig.hasRuntimeApiKey, isTrue);

      final capturedHeaders = <String, String>{};
      final authClient = MockClient((request) async {
        capturedHeaders[request.url.path] = request.headers['x-api-key'] ?? '';
        if (request.url.path.contains('/setpoints')) {
          return http.Response(
            jsonEncode({'slaveKey': 'slave1', 'tempSetpoint': 27.5}),
            200,
          );
        }
        if (request.url.path.endsWith('/chambers')) {
          return http.Response(
            jsonEncode({'slaveKey': 'slave4', 'displayName': 'Chamber 4', 'isActive': true}),
            201,
          );
        }
        return http.Response(validPostResponseJson, 200);
      });

      await ActuatorApiService(client: authClient).sendCommand(
        'slave1',
        const ActuatorCommandRequest(commandId: 'cmd-auth-1', actuator: 'mist_maker', value: true),
      );
      await SetpointApiService(client: authClient)
          .updateSetpoints('slave1', {'tempSetpoint': 27.5});
      await ChamberApiService(client: authClient)
          .createChamber(slaveKey: 'slave4', displayName: 'Chamber 4');

      expect(capturedHeaders['/api/chambers/slave1/actuators'], 'runtime-session-test-key');
      expect(capturedHeaders['/api/chambers/slave1/setpoints'], 'runtime-session-test-key');
      expect(capturedHeaders['/api/chambers'], 'runtime-session-test-key');
    });

    test('[Defect 02] Kontrak panjang command_id 1..39 karakter ditegakkan tanpa pemotongan', () async {
      final cid1 = 'a';
      final cid39 = 'cmd-12345678901234567890123456789012345';
      final cid40 = 'cmd-123456789012345678901234567890123456';
      expect(cid1.length, 1);
      expect(cid39.length, 39);
      expect(cid40.length, 40);

      final sentIds = <String>[];
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentIds.add(body['command_id'] as String);
        return http.Response(validPostResponseJson, 200);
      });

      final controller = DeviceControlController.instance;
      controller.resetToDefault();
      controller.apiService = ActuatorApiService(client: mockClient);

      // 1-char diterima
      expect(await controller.setFanSpeed('slave1', 30, commandId: cid1), isTrue);
      // 39-char diterima utuh tanpa pemotongan
      expect(await controller.setFanSpeed('slave1', 45, commandId: cid39), isTrue);
      expect(sentIds, [cid1, cid39]);

      // 40-char & kosong ditolak tanpa mengirim HTTP atau memotong string
      expect(await controller.setFanSpeed('slave1', 90, commandId: cid40), isFalse);
      expect(await controller.setFanSpeed('slave1', 90, commandId: '   '), isFalse);
      expect(sentIds.length, 2);
      expect(controller.getStateForSlave('slave1').fanSpeed, 45);
      expect(
        controller.getStateForSlave('slave1').errorMessage,
        contains('1 hingga 39 karakter'),
      );

      // Direct ActuatorApiService call juga menolak >39 karakter
      final directFail = await ActuatorApiService(client: mockClient).sendCommand(
        'slave1',
        ActuatorCommandRequest(commandId: cid40, actuator: 'fan', value: 50),
      );
      expect(directFail.isFailure, isTrue);
      expect((directFail as ApiFailure).statusCode, 400);
    });

    test('[Defect 04] fetchActuators memetakan requestedActuators, actuatorModes, cmd.fanSpeed, dan lastReported null secara akurat', () async {
      // 1. Respon v2 lengkap saat dry-run: requested ON/100%, fisik OFF/0%, mode independen campuran, cmd.fanSpeed=0 vs legacy intakeFanSpeed=60
      final v2DryRunClient = MockClient((request) async {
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
              'modeSyncStatus': 'IN_SYNC',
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
                'mistMaker': true,
                'fanSpeed': 100,
              },
              'mistCooldownRemainingSec': 75,
              'mistOnElapsedSec': 0,
              'actuatorModes': {
                'mistMaker': 'AUTO',
                'ledHeater': 'AUTO',
                'fan': 'MANUAL',
              },
              'lastReported': '2026-12-07T12:00:00.000Z',
            },
          }),
          200,
        );
      });

      final controller = DeviceControlController.instance;
      controller.resetToDefault();
      controller.apiService = ActuatorApiService(client: v2DryRunClient);

      expect(await controller.fetchActuators('slave1'), isTrue);
      var state = controller.getStateForSlave('slave1');
      expect(state.fanSpeed, 0); // v2 cmd.fanSpeed (bukan legacy intakeFanSpeed 60!)
      expect(state.ledHeaterOn, isTrue); // v2 cmd.ledHeaterCommand (bukan legacy lampu1Command false!)
      expect(state.mistMakerMode, DeviceMode.auto);
      expect(state.ledHeaterMode, DeviceMode.auto);
      expect(state.fanMode, DeviceMode.manual);
      expect(state.reportedMistMakerMode, DeviceMode.auto);
      expect(state.reportedLedHeaterMode, DeviceMode.auto);
      expect(state.reportedFanMode, DeviceMode.manual);
      expect(state.requestedLedHeater, isTrue);
      expect(state.requestedMistMaker, isTrue);
      expect(state.requestedFanSpeed, 100);
      // Output fisik aktual tetap OFF / 0% (tidak tercampur dengan requestedActuators)
      expect(state.ledHeaterFeedback, isFalse);
      expect(state.mistMakerFeedback, isFalse);
      expect(state.fanSpeedFeedback, 0);
      expect(state.physicalOutputsEnabled, isFalse);
      expect(state.mistCooldownRemainingSec, 75);

      // 2. Cold load sebelum ESP32 pernah melapor (`lastReported: null`): feedback fisik wajib null
      final coldLoadClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'slaveKey': 'slave1',
            'commands': {
              'operatingMode': 'manual',
              'mistMakerMode': 'manual',
              'ledHeaterMode': 'manual',
              'fanMode': 'manual',
              'mistMakerCommand': true,
              'ledHeaterCommand': true,
              'fanSpeed': 80,
              'blowerMode': 'manual',
              'blowerCommand': false,
              'intakeFanMode': 'manual',
              'intakeFanSpeed': 80,
              'exhaustFanMode': 'manual',
              'exhaustFanSpeed': 80,
              'lampu1Command': true,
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
              'requestedActuators': null,
              'actuatorModes': null,
              'lastReported': null,
            },
          }),
          200,
        );
      });

      controller.apiService = ActuatorApiService(client: coldLoadClient);
      expect(await controller.fetchActuators('slave1'), isTrue);
      state = controller.getStateForSlave('slave1');
      expect(state.ledHeaterOn, isTrue);
      expect(state.fanSpeed, 80);
      expect(state.lastFeedbackReported, isNull);
      expect(state.ledHeaterFeedback, isNull);
      expect(state.mistMakerFeedback, isNull);
      expect(state.fanSpeedFeedback, isNull);
      expect(state.requestedLedHeater, isNull);
      expect(state.reportedFanMode, isNull);
    });
  });
}

class _MockActuatorPayload {
  final bool? mistMaker;
  final bool? blower;
  final int? intakeFan;
  final int? exhaustFan;
  final bool? lampu1;
  final bool? lampu2;
  final bool? lampu3;
  final bool? lampu4;
  final bool? lampu5;
  final bool? lampu;

  _MockActuatorPayload({
    this.mistMaker,
    this.blower,
    this.intakeFan,
    this.exhaustFan,
    this.lampu1,
    this.lampu,
  }) : lampu2 = false,
       lampu3 = false,
       lampu4 = false,
       lampu5 = false;
}
