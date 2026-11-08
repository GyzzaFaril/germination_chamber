import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/features/setpoint/models/setpoint_data.dart';
import 'package:germination_chamber/features/setpoint/services/setpoint_api_service.dart';

void main() {
  group('SetpointData JSON & Diff Tests', () {
    test('fromJson & toJson serialization konsisten', () {
      final jsonMap = {
        'slaveKey': 'slave1',
        'tempSetpoint': 28.5,
        'tempLower': 26.0,
        'tempUpper': 30.0,
        'humiditySetpoint': 85,
        'humidityLower': 80,
        'humidityUpper': 90,
        'lightSetpoint': 7000,
        'lightLower': 6000,
        'lightUpper': 8000,
        'intakeFanSpeed': 60,
        'exhaustFanSpeed': 50,
        'blowerDelay': 60,
        'mistOff': 50,
      };

      final data = SetpointData.fromJson(jsonMap);
      expect(data.tempSetpoint, 28.5);
      expect(data.humiditySetpoint, 85);
      expect(data.lightSetpoint, 7000);

      final diff = data.diff(SetpointData.initial());
      // SetpointData.initial tempSetpoint = 28.0, data = 28.5 -> diff harus hanya tempSetpoint
      expect(diff, {'tempSetpoint': 28.5});
    });

    test('diff mengembalikan field yang berubah saja', () {
      final initial = SetpointData.initial();
      final modified = initial.copyWith(
        tempSetpoint: 29.0,
        humiditySetpoint: 80,
        intakeFanSpeed: 75,
      );

      final diff = modified.diff(initial);
      expect(diff.length, 3);
      expect(diff['tempSetpoint'], 29.0);
      expect(diff['humiditySetpoint'], 80);
      expect(diff['intakeFanSpeed'], 75);
      expect(diff.containsKey('tempLower'), isFalse);
    });
  });

  group('SetpointApiService Mock HTTP Tests', () {
    test('fetchSetpoints berhasil mengembalikan ApiSuccess', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/chambers/slave1/setpoints');

        return http.Response(
          jsonEncode({
            'slaveKey': 'slave1',
            'tempSetpoint': 28.0,
            'tempLower': 26.0,
            'tempUpper': 30.0,
            'humiditySetpoint': 85,
            'humidityLower': 80,
            'humidityUpper': 90,
            'lightSetpoint': 7000,
            'lightLower': 6000,
            'lightUpper': 8000,
            'intakeFanSpeed': 60,
            'exhaustFanSpeed': 50,
            'blowerDelay': 60,
            'mistOff': 50,
            'updatedAt': '2026-10-17T05:56:26.394Z',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = SetpointApiService(client: mockClient);
      final result = await service.fetchSetpoints('slave1');

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.tempSetpoint, 28.0);
    });

    test('fetchSetpoints menangani 404 Not Found dengan baik', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'statusCode': 404,
            'message': "Kabinet dengan key 'slave99' tidak ditemukan",
          }),
          404,
        );
      });

      final service = SetpointApiService(client: mockClient);
      final result = await service.fetchSetpoints('slave99');

      expect(result.isFailure, isTrue);
      result.when(
        success: (_) => fail('Seharusnya gagal'),
        failure: (message, statusCode) {
          expect(statusCode, 404);
          expect(message.contains('slave99'), isTrue);
        },
      );
    });

    test('updateSetpoints mengirim PATCH dengan body field yang berubah saja', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/api/chambers/slave1/setpoints');

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body, {'tempSetpoint': 28.5});

        return http.Response(
          jsonEncode({
            'slaveKey': 'slave1',
            'tempSetpoint': 28.5,
            'tempLower': 26.0,
            'tempUpper': 30.0,
            'humiditySetpoint': 85,
            'humidityLower': 80,
            'humidityUpper': 90,
            'lightSetpoint': 7000,
            'lightLower': 6000,
            'lightUpper': 8000,
            'intakeFanSpeed': 60,
            'exhaustFanSpeed': 50,
            'blowerDelay': 60,
            'mistOff': 50,
            'updatedAt': '2026-10-17T06:01:05.151Z',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = SetpointApiService(client: mockClient);
      final result = await service.updateSetpoints('slave1', {'tempSetpoint': 28.5});

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.tempSetpoint, 28.5);
    });

    test('updateSetpoints menangani error 400 Bad Request dari backend', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'statusCode': 400,
            'message': 'Batas bawah suhu tidak boleh lebih besar dari target suhu',
          }),
          400,
        );
      });

      final service = SetpointApiService(client: mockClient);
      final result = await service.updateSetpoints('slave1', {'tempLower': 29.5});

      expect(result.isFailure, isTrue);
      result.when(
        success: (_) => fail('Seharusnya gagal'),
        failure: (message, statusCode) {
          expect(statusCode, 400);
          expect(message.contains('Batas bawah suhu'), isTrue);
        },
      );
    });
  });
}
