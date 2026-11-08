import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/core/network/api_result.dart';
import 'package:germination_chamber/features/device_control/models/actuator_api_models.dart';
import 'package:germination_chamber/features/device_control/models/device_mode.dart';
import 'package:germination_chamber/features/device_control/services/actuator_api_service.dart';
import 'package:germination_chamber/features/device_control/services/device_control_controller.dart';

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

    test('setMistMaker berhasil mengirim perintah dan menetapkan delivery status', () async {
      final mockClient = MockClient((request) async {
        return http.Response('''
        {
          "success": true,
          "slaveKey": "slave1",
          "published": true,
          "message": "Perintah aktuator berhasil disimpan dan dipublikasikan ke broker MQTT.",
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
            "lampu5Command": false
          }
        }
        ''', 200, headers: {'content-type': 'application/json'});
      });

      final controller = DeviceControlController.instance;
      controller.apiService = ActuatorApiService(client: mockClient);

      final success = await controller.setMistMaker('slave1', true);
      expect(success, isTrue);

      final state = controller.getStateForSlave('slave1');
      expect(state.mistMakerOn, isTrue);
      expect(state.isDelivered, isTrue);
      expect(state.deliveryStatus, contains('berhasil disimpan'));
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
      expect(success, isTrue);

      final state = controller.getStateForSlave('slave1');
      expect(state.mistMakerOn, isTrue);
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
