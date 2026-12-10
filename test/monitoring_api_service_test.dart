import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/core/network/api_result.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/dashboard/screens/dashboard_screen.dart';
import 'package:germination_chamber/features/monitoring/models/monitoring_api_models.dart';
import 'package:germination_chamber/features/monitoring/screens/monitoring_screen.dart';
import 'package:germination_chamber/features/monitoring/services/monitoring_api_service.dart';

void main() {
  setUp(() {
    DeviceController.instance.resetToDefault();
  });

  group('Monitoring API DTO Serialization Tests', () {
    test('LatestTelemetryDto serialization dan deserialization konsisten', () {
      final jsonMap = {
        'slaveKey': 'slave1',
        'suhu1': 28.1,
        'suhu2': 28.5,
        'suhuAvg': 28.3,
        'kelembaban1': 82.0,
        'kelembaban2': 84.0,
        'kelembabanAvg': 83.0,
        'cahayaRawClear': 7420,
        'waterLevel': 80,
        'recordedAt': '2026-10-17T11:20:00.000Z',
      };

      final dto = LatestTelemetryDto.fromJson(jsonMap);
      expect(dto.slaveKey, 'slave1');
      expect(dto.suhu1, 28.1);
      expect(dto.suhu2, 28.5);
      expect(dto.suhuAvg, 28.3);
      expect(dto.kelembaban1, 82.0);
      expect(dto.kelembaban2, 84.0);
      expect(dto.kelembabanAvg, 83.0);
      expect(dto.cahayaRawClear, 7420);
      expect(dto.waterLevel, 80);

      final outJson = dto.toJson();
      expect(outJson['slaveKey'], 'slave1');
      expect(outJson['cahayaRawClear'], 7420);
      expect(outJson['waterLevel'], 80);
    });

    test('TelemetryPointDto toTelemetryPoint formatting sesuai rentang waktu', () {
      final pointDto = TelemetryPointDto(
        timestamp: DateTime(2026, 10, 17, 14, 30),
        suhu1: 27.8,
        suhu2: 28.2,
        suhuAvg: 28.0,
        kelembaban1: 80.0,
        kelembaban2: 82.0,
        kelembabanAvg: 81.0,
        cahayaRawClear: 6850,
        waterLevel: 75,
        sampleCount: 12,
      );

      final pointShort = pointDto.toTelemetryPoint(period: '1H');
      expect(pointShort.timeLabel, '14:30');
      expect(pointShort.temperature, 28.0);
      expect(pointShort.humidity, 81.0);
      expect(pointShort.light, 6850.0);
      expect(pointShort.waterLevel, 75.0);

      final pointLong = pointDto.toTelemetryPoint(period: '7D');
      expect(pointLong.timeLabel, '17 14:30');
    });

    test('TelemetryReadingRowDto toSensorReadingRow formatting benar', () {
      final rowDto = TelemetryReadingRowDto(
        id: 101,
        slaveKey: 'slave1',
        suhu1: 28.0,
        suhu2: 28.2,
        suhuAvg: 28.1,
        kelembaban1: 82.0,
        kelembaban2: 84.0,
        kelembabanAvg: 83.0,
        cahayaRawClear: 7420,
        waterLevel: 80,
        recordedAt: DateTime(2026, 10, 17, 14, 30, 45),
      );

      final row = rowDto.toSensorReadingRow();
      expect(row.time, '14:30:45');
      expect(row.temperature, '28.1');
      expect(row.humidity, '83');
      expect(row.light, '7420'); // Nilai count mentah dari sensor cahaya AS7341
      expect(row.waterLevel, '80');
    });

    test('LatestSpectralDto dan SpectralPointDto serialization benar', () {
      final spectralMap = {
        'slaveKey': 'slave1',
        'f1_415nm': 110,
        'f2_445nm': 220,
        'f3_480nm': 330,
        'f4_515nm': 440,
        'f5_555nm': 550,
        'f6_590nm': 660,
        'f7_630nm': 770,
        'f8_680nm': 880,
        'clearChannel': 5000,
        'nirChannel': 1200,
        'recordedAt': '2026-10-17T11:20:00.000Z',
      };

      final spectral = LatestSpectralDto.fromJson(spectralMap);
      expect(spectral.slaveKey, 'slave1');
      expect(spectral.f1_415nm, 110);
      expect(spectral.f8_680nm, 880);
      expect(spectral.clearChannel, 5000);
      expect(spectral.nirChannel, 1200);
    });
  });

  group('MonitoringApiService Endpoint Tests', () {
    test('fetchLatestTelemetry mengembalikan data jika tersedia (200 OK)', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/chambers/slave1/telemetry/latest');

        return http.Response(
          jsonEncode({
            'slaveKey': 'slave1',
            'suhu1': 28.1,
            'suhu2': 28.5,
            'suhuAvg': 28.3,
            'kelembaban1': 82.0,
            'kelembaban2': 84.0,
            'kelembabanAvg': 83.0,
            'cahayaRawClear': 7420,
            'waterLevel': 80,
            'recordedAt': '2026-10-17T11:20:00.000Z',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = MonitoringApiService(client: mockClient);
      final result = await service.fetchLatestTelemetry('slave1');

      expect(result.isSuccess, isTrue);
      final data = (result as ApiSuccess<LatestTelemetryDto?>).data;
      expect(data, isNotNull);
      expect(data!.slaveKey, 'slave1');
      expect(data.suhuAvg, 28.3);
      expect(data.kelembabanAvg, 83.0);
      expect(data.cahayaRawClear, 7420);
      expect(data.waterLevel, 80);
    });

    test('fetchLatestTelemetry mengembalikan null jika data di database kosong (200 null)', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/chambers/slave1/telemetry/latest');
        return http.Response('null', 200, headers: {'content-type': 'application/json'});
      });

      final service = MonitoringApiService(client: mockClient);
      final result = await service.fetchLatestTelemetry('slave1');

      expect(result.isSuccess, isTrue);
      final data = (result as ApiSuccess<LatestTelemetryDto?>).data;
      expect(data, isNull);
    });

    test('fetchLatestTelemetry mengembalikan ApiFailure 404 jika chamber tidak ditemukan', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.path, '/api/chambers/slave99/telemetry/latest');
        return http.Response(
          jsonEncode({
            'statusCode': 404,
            'message': 'Kabinet dengan key slave99 tidak ditemukan',
          }),
          404,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = MonitoringApiService(client: mockClient);
      final result = await service.fetchLatestTelemetry('slave99');

      expect(result.isFailure, isTrue);
      final failure = result as ApiFailure<LatestTelemetryDto?>;
      expect(failure.statusCode, 404);
      expect(failure.message, contains('tidak ditemukan'));
    });

    test('fetchLatestTelemetry menangani kegagalan database 500', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'statusCode': 500,
            'message': 'Gagal mengambil data telemetri dari database',
          }),
          500,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = MonitoringApiService(client: mockClient);
      final result = await service.fetchLatestTelemetry('slave1');

      expect(result.isFailure, isTrue);
      final failure = result as ApiFailure<LatestTelemetryDto?>;
      expect(failure.statusCode, 500);
      expect(failure.message, contains('database'));
    });

    test('fetchLatestTelemetry menangani SocketException (jaringan putus)', () async {
      final mockClient = MockClient((request) async {
        throw const SocketException('Connection refused');
      });

      final service = MonitoringApiService(client: mockClient);
      final result = await service.fetchLatestTelemetry('slave1');

      expect(result.isFailure, isTrue);
      final failure = result as ApiFailure<LatestTelemetryDto?>;
      expect(failure.message, contains('Tidak dapat terhubung'));
    });

    test('fetchTelemetryHistory mengembalikan histori data downsampled (200 OK)', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/chambers/slave1/telemetry/history');
        expect(request.url.queryParameters['range'], '1h');

        return http.Response(
          jsonEncode({
            'slaveKey': 'slave1',
            'range': '1h',
            'bucketSeconds': 60,
            'count': 2,
            'data': [
              {
                'timestamp': '2026-10-17T11:19:00.000Z',
                'suhu1': 28.0,
                'suhu2': 28.4,
                'suhuAvg': 28.2,
                'kelembaban1': 82.0,
                'kelembaban2': 84.0,
                'kelembabanAvg': 83.0,
                'cahayaRawClear': 7400,
                'waterLevel': 80,
                'sampleCount': 12,
              },
              {
                'timestamp': '2026-10-17T11:20:00.000Z',
                'suhu1': 28.1,
                'suhu2': 28.5,
                'suhuAvg': 28.3,
                'kelembaban1': 82.0,
                'kelembaban2': 84.0,
                'kelembabanAvg': 83.0,
                'cahayaRawClear': 7420,
                'waterLevel': 80,
                'sampleCount': 12,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = MonitoringApiService(client: mockClient);
      final result = await service.fetchTelemetryHistory('slave1', range: '1h');

      expect(result.isSuccess, isTrue);
      final history = (result as ApiSuccess<TelemetryHistoryResponse>).data;
      expect(history.slaveKey, 'slave1');
      expect(history.range, '1h');
      expect(history.count, 2);
      expect(history.data.length, 2);
      expect(history.data.first.suhuAvg, 28.2);
      expect(history.data.last.cahayaRawClear, 7420);
    });

    test('fetchTelemetryHistory mengembalikan 400 untuk rentang tidak valid', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.queryParameters['range'], 'invalid_range');
        return http.Response(
          jsonEncode({
            'statusCode': 400,
            'message': "Rentang waktu 'invalid_range' tidak valid. Gunakan salah satu dari: 1h, 6h, 24h, atau 7d.",
          }),
          400,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = MonitoringApiService(client: mockClient);
      final result = await service.fetchTelemetryHistory('slave1', range: 'invalid_range');

      expect(result.isFailure, isTrue);
      final failure = result as ApiFailure<TelemetryHistoryResponse>;
      expect(failure.statusCode, 400);
      expect(failure.message, contains('tidak valid'));
    });

    test('fetchLatestReadings mengembalikan daftar baris pembacaan terbaru (200 OK)', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/chambers/slave1/telemetry/readings');
        expect(request.url.queryParameters['limit'], '5');

        return http.Response(
          jsonEncode([
            {
              'id': 1002,
              'slaveKey': 'slave1',
              'suhu1': 28.1,
              'suhu2': 28.5,
              'suhuAvg': 28.3,
              'kelembaban1': 82.0,
              'kelembaban2': 84.0,
              'kelembabanAvg': 83.0,
              'cahayaRawClear': 7420,
              'waterLevel': 80,
              'recordedAt': '2026-10-17T11:20:00.000Z',
            },
            {
              'id': 1001,
              'slaveKey': 'slave1',
              'suhu1': 28.0,
              'suhu2': 28.4,
              'suhuAvg': 28.2,
              'kelembaban1': 82.0,
              'kelembaban2': 84.0,
              'kelembabanAvg': 83.0,
              'cahayaRawClear': 7410,
              'waterLevel': 80,
              'recordedAt': '2026-10-17T11:19:55.000Z',
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = MonitoringApiService(client: mockClient);
      final result = await service.fetchLatestReadings('slave1', limit: 5);

      expect(result.isSuccess, isTrue);
      final items = (result as ApiSuccess<List<TelemetryReadingRowDto>>).data;
      expect(items.length, 2);
      expect(items[0].id, 1002);
      expect(items[0].suhuAvg, 28.3);
      expect(items[1].cahayaRawClear, 7410);
    });

    test('fetchLatestSpectral & fetchSpectralHistory berhasil mengambil data spektral AS7341', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/spectral/latest')) {
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'f1_415nm': 110,
              'f2_445nm': 220,
              'f3_480nm': 330,
              'f4_515nm': 440,
              'f5_555nm': 550,
              'f6_590nm': 660,
              'f7_630nm': 770,
              'f8_680nm': 880,
              'clearChannel': 5000,
              'nirChannel': 1200,
              'recordedAt': '2026-10-17T11:20:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else {
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'range': '24h',
              'bucketSeconds': 900,
              'count': 1,
              'data': [
                {
                  'timestamp': '2026-10-17T11:00:00.000Z',
                  'f1_415nm': 105,
                  'f2_445nm': 215,
                  'f3_480nm': 325,
                  'f4_515nm': 435,
                  'f5_555nm': 545,
                  'f6_590nm': 655,
                  'f7_630nm': 765,
                  'f8_680nm': 875,
                  'clearChannel': 4900,
                  'nirChannel': 1180,
                  'sampleCount': 180,
                }
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
      });

      final service = MonitoringApiService(client: mockClient);
      final latest = await service.fetchLatestSpectral('slave1');
      expect(latest.isSuccess, isTrue);
      expect((latest as ApiSuccess<LatestSpectralDto?>).data!.clearChannel, 5000);

      final history = await service.fetchSpectralHistory('slave1', range: '24h');
      expect(history.isSuccess, isTrue);
      expect((history as ApiSuccess<SpectralHistoryResponse>).data.count, 1);
    });
  });

  group('Widget Integration Tests - Dashboard & Monitoring REST API', () {
    testWidgets('DashboardScreen memuat telemetri dari MonitoringApiService dan memperbarui UI', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'slaveKey': 'slave1',
            'suhu1': 29.4,
            'suhu2': 29.8,
            'suhuAvg': 29.6,
            'kelembaban1': 86.0,
            'kelembaban2': 88.0,
            'kelembabanAvg': 87.0,
            'cahayaRawClear': 8150,
            'waterLevel': 85,
            'recordedAt': '2026-10-17T18:30:00.000Z',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = MonitoringApiService(client: mockClient);

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(apiService: service),
        ),
      );

      // Biarkan Future selesai dan setState dipanggil
      await tester.pumpAndSettle();

      // Verifikasi sensor data terbaru terintegrasi ke kartu Dashboard v2
      expect(find.text('29.6'), findsOneWidget); // Temperature
      expect(find.text('87'), findsOneWidget); // Humidity
      expect(find.text('8150'), findsOneWidget); // Light lux
      expect(find.text('Water Level'), findsNothing); // Tidak ada Water Level di v2
    });

    testWidgets('MonitoringScreen memuat histori telemetri dan tabel readings dari MonitoringApiService', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/telemetry/latest')) {
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'suhu1': 28.1,
              'suhu2': 28.5,
              'suhuAvg': 28.3,
              'kelembaban1': 82.0,
              'kelembaban2': 84.0,
              'kelembabanAvg': 83.0,
              'cahayaRawClear': 7420,
              'waterLevel': 80,
              'recordedAt': '2026-10-17T11:20:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.contains('/telemetry/readings')) {
          return http.Response(
            jsonEncode([
              {
                'id': 1,
                'slaveKey': 'slave1',
                'suhu1': 28.1,
                'suhu2': 28.5,
                'suhuAvg': 28.3,
                'kelembaban1': 82.0,
                'kelembaban2': 84.0,
                'kelembabanAvg': 83.0,
                'cahayaRawClear': 7420,
                'waterLevel': 80,
                'recordedAt': '2026-10-17T11:20:00.000Z',
              }
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else {
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'range': '6h',
              'bucketSeconds': 300,
              'count': 1,
              'data': [
                {
                  'timestamp': '2026-10-17T11:00:00.000Z',
                  'suhu1': 28.0,
                  'suhu2': 28.4,
                  'suhuAvg': 28.2,
                  'kelembaban1': 82.0,
                  'kelembaban2': 84.0,
                  'kelembabanAvg': 83.0,
                  'cahayaRawClear': 7400,
                  'waterLevel': 80,
                  'sampleCount': 60,
                }
              ],
            }),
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

      // Verifikasi pembacaan dari tabel readings tampil
      expect(find.text('28.3'), findsNWidgets(2)); // Card dan row tabel
      expect(find.text('7420'), findsNWidgets(2)); // Card dan row tabel
      expect(find.text('Latest Sensor Readings'), findsOneWidget);
    });

    test('[Defect 05] LatestTelemetryDto & TelemetryPointDto membedakan JSON null dari numerik 0 serta memetakan lightLux & soilMoistureRaw', () {
      final nullLatest = LatestTelemetryDto.fromJson({
        'slaveKey': 'slave1',
        'suhu1': null,
        'suhu2': null,
        'suhuAvg': null,
        'kelembaban1': null,
        'kelembaban2': null,
        'kelembabanAvg': null,
        'cahayaRawClear': null,
        'lightLux': null,
        'soilMoistureRaw': null,
        'soilMoisturePercent': null,
        'waterLevel': null,
        'aht20Valid': false,
        'bh1750Valid': false,
        'soilValid': false,
        'schemaVersion': 2,
        'recordedAt': '2026-12-07T10:00:00.000Z',
      });
      expect(nullLatest.suhu1, isNull);
      expect(nullLatest.suhuAvg, isNull);
      expect(nullLatest.kelembabanAvg, isNull);
      expect(nullLatest.cahayaRawClear, isNull);
      expect(nullLatest.lightLux, isNull);
      expect(nullLatest.soilMoistureRaw, isNull);
      expect(nullLatest.waterLevel, isNull);

      final zeroLatest = LatestTelemetryDto.fromJson({
        'slaveKey': 'slave1',
        'suhu1': 0.0,
        'suhuAvg': 0.0,
        'kelembaban1': 0.0,
        'kelembabanAvg': 0.0,
        'cahayaRawClear': 0,
        'lightLux': 0.0,
        'soilMoistureRaw': 2387,
        'soilMoisturePercent': null,
        'aht20Valid': true,
        'bh1750Valid': true,
        'soilValid': true,
        'schemaVersion': 2,
        'recordedAt': '2026-12-07T10:01:00.000Z',
      });
      expect(zeroLatest.suhuAvg, 0.0);
      expect(zeroLatest.kelembabanAvg, 0.0);
      expect(zeroLatest.lightLux, 0.0);
      expect(zeroLatest.soilMoistureRaw, 2387);
      expect(zeroLatest.soilMoisturePercent, isNull);

      final nullPointDto = TelemetryPointDto.fromJson({
        'timestamp': '2026-12-07T10:00:00.000Z',
        'suhu1': null,
        'suhuAvg': null,
        'kelembaban1': null,
        'kelembabanAvg': null,
        'cahayaRawClear': null,
        'lightLux': null,
        'soilMoistureRaw': null,
        'waterLevel': null,
        'sampleCount': 4,
      });
      final nullPoint = nullPointDto.toTelemetryPoint(period: '1H');
      expect(nullPoint.temperature, isNull);
      expect(nullPoint.humidity, isNull);
      expect(nullPoint.light, isNull);
      expect(nullPoint.soilMoistureRaw, isNull);

      final v2ZeroPointDto = TelemetryPointDto.fromJson({
        'timestamp': '2026-12-07T10:01:00.000Z',
        'suhu1': 0.0,
        'suhuAvg': 0.0,
        'kelembaban1': 0.0,
        'kelembabanAvg': 0.0,
        'cahayaRawClear': 3,
        'lightLux': 3.33,
        'soilMoistureRaw': 2410,
        'waterLevel': null,
        'sampleCount': 6,
      });
      final v2ZeroPoint = v2ZeroPointDto.toTelemetryPoint(period: '1H');
      expect(v2ZeroPoint.temperature, 0.0);
      expect(v2ZeroPoint.humidity, 0.0);
      expect(v2ZeroPoint.light, closeTo(3.33, 0.001));
      expect(v2ZeroPoint.soilMoistureRaw, 2410);
      expect(v2ZeroPoint.waterLevel, isNull);
    });

    testWidgets('[Defect 05] MonitoringScreen merender grafik campuran bucket NULL dan nilai numerik (termasuk 0.0) tanpa crash', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1920, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/telemetry/latest')) {
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'suhu1': 0.0,
              'suhuAvg': 0.0,
              'kelembaban1': 0.0,
              'kelembabanAvg': 0.0,
              'cahayaRawClear': 0,
              'lightLux': 0.0,
              'soilMoistureRaw': 2387,
              'soilMoisturePercent': null,
              'aht20Valid': true,
              'bh1750Valid': true,
              'soilValid': true,
              'schemaVersion': 2,
              'recordedAt': '2026-12-07T11:20:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.contains('/telemetry/readings')) {
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        } else {
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'range': '6h',
              'bucketSeconds': 300,
              'count': 4,
              'data': [
                {
                  'timestamp': '2026-12-07T11:00:00.000Z',
                  'suhuAvg': 26.5,
                  'kelembabanAvg': 82.0,
                  'lightLux': 12.5,
                  'soilMoistureRaw': 2380,
                  'sampleCount': 10,
                },
                {
                  'timestamp': '2026-12-07T11:05:00.000Z',
                  'suhuAvg': null,
                  'kelembabanAvg': null,
                  'lightLux': null,
                  'soilMoistureRaw': null,
                  'sampleCount': 5,
                },
                {
                  'timestamp': '2026-12-07T11:10:00.000Z',
                  'suhuAvg': 0.0,
                  'kelembabanAvg': 0.0,
                  'lightLux': 0.0,
                  'soilMoistureRaw': 2387,
                  'sampleCount': 10,
                },
                {
                  'timestamp': '2026-12-07T11:15:00.000Z',
                  'suhuAvg': 27.1,
                  'kelembabanAvg': 84.0,
                  'lightLux': 15.25,
                  'soilMoistureRaw': 2390,
                  'sampleCount': 10,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
      });

      DeviceController.instance.updateSlaveSensorFromLatestTelemetry(
        slaveKey: 'slave1',
        suhu1: 0.0,
        suhu2: null,
        kelembaban1: 0.0,
        kelembaban2: null,
        waterLevel: null,
        cahaya: 0,
        lightLux: 0.0,
        soilMoistureRaw: 2387,
        aht20Valid: true,
        bh1750Valid: true,
        soilValid: true,
        schemaVersion: 2,
        isOnline: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MonitoringScreen(apiService: MonitoringApiService(client: mockClient)),
        ),
      );
      await tester.pumpAndSettle();

      // Nilai nol yang sah (0.0 °C, 0.0 %RH, 0.00 lux) tampil sebagai angka nol, BUKAN '--'
      expect(find.text('0.0'), findsNWidgets(2));
      expect(find.text('0.00'), findsOneWidget);
      expect(find.text('2387'), findsOneWidget);

      // Kedua grafik tetap dirender tanpa exception meskipun ada bucket null di tengah
      expect(find.byKey(const Key('chart_temp_humidity')), findsOneWidget);
      expect(find.byKey(const Key('chart_light')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
