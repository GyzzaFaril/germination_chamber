import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/features/control_setpoint/screens/control_setpoint_screen.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/setpoint/services/setpoint_api_service.dart';
import 'package:germination_chamber/features/setpoint/services/setpoint_protection.dart';

void main() {
  setUp(() {
    DeviceController.instance.resetToDefault();
    SetpointProtection.resetToDefault();
  });

  tearDown(() {
    DeviceController.instance.resetToDefault();
    SetpointProtection.resetToDefault();
  });

  Widget createTestWidget(SetpointApiService apiService) {
    return MaterialApp(
      home: ControlSetpointScreen(setpointApiService: apiService),
    );
  }

  group('ControlSetpointScreen Setpoint API Integration Tests', () {
    testWidgets('1. Memuat setpoint dari backend saat halaman dibuka',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final mockClient = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/chambers/slave1/setpoints') {
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'tempSetpoint': 29.5,
              'tempLower': 27.0,
              'tempUpper': 32.0,
              'humiditySetpoint': 88,
              'humidityLower': 82,
              'humidityUpper': 94,
              'lightSetpoint': 7500,
              'lightLower': 6500,
              'lightUpper': 8500,
              'intakeFanSpeed': 65,
              'exhaustFanSpeed': 55,
              'blowerDelay': 45,
              'mistOff': 35,
              'updatedAt': '2026-10-18T10:00:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final apiService = SetpointApiService(client: mockClient);
      await tester.pumpWidget(createTestWidget(apiService));
      await tester.pumpAndSettle();

      // Verifikasi bahwa nilai yang ditampilkan di textfield berasal dari response backend
      final tempField =
          tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input')));
      expect(tempField.controller?.text, '29.5');

      final humidityField = tester
          .widget<TextField>(find.byKey(const Key('humidity_setpoint_input')));
      expect(humidityField.controller?.text, '88');

      // Verifikasi cache memori tersinkron dengan nilai server
      final cached = SetpointProtection.getCacheForSlave('slave1');
      expect(cached.tempSetpoint, 29.5);
      expect(cached.humiditySetpoint, 88);
    });

    testWidgets('2. Menyimpan perubahan dan memverifikasi hanya field yang berubah dikirim via PATCH',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Map<String, dynamic>? capturedPatchBody;
      String? capturedPatchPath;

      final mockClient = MockClient((request) async {
        if (request.method == 'GET') {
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
              'updatedAt': '2026-10-18T10:00:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.method == 'PATCH') {
          capturedPatchPath = request.url.path;
          capturedPatchBody = jsonDecode(request.body) as Map<String, dynamic>;

          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'tempSetpoint': capturedPatchBody?['tempSetpoint'] ?? 28.0,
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
              'updatedAt': '2026-10-18T10:05:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Error', 500);
      });

      final apiService = SetpointApiService(client: mockClient);
      await tester.pumpWidget(createTestWidget(apiService));
      await tester.pumpAndSettle();

      // Awalnya tidak ada unsaved changes
      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);

      // Ubah suhu menggunakan tombol increment
      final incBtn = find.byKey(const Key('temp_setpoint_inc'));
      await tester.tap(incBtn);
      await tester.pumpAndSettle();

      // Sekarang ada unsaved changes banner dan sticky action bar
      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('setpoint_sticky_action_bar')),
          matching: find.textContaining('Unsaved changes'),
        ),
        findsOneWidget,
      );

      // Tekan tombol Apply changes
      final applyBtn = find.byKey(const Key('action_bar_apply_btn'));
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      // Verifikasi payload PATCH
      expect(capturedPatchPath, '/api/chambers/slave1/setpoints');
      expect(capturedPatchBody, isNotNull);
      expect(capturedPatchBody?.length, 1);
      expect(capturedPatchBody?['tempSetpoint'], 28.1);
      expect(capturedPatchBody?.containsKey('humiditySetpoint'), isFalse);

      // Verifikasi snackbar sukses muncul dan sticky action bar hilang
      expect(find.text('Setpoint changes applied successfully'), findsOneWidget);
      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);

      // Verifikasi cache lokal tersinkron
      expect(SetpointProtection.getCacheForSlave('slave1').tempSetpoint, 28.1);
    });

    testWidgets('3. Pergantian chamber memuat setpoint independen untuk slave1 dan slave2',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/chambers/slave1/setpoints') {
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
              'updatedAt': '2026-10-18T10:00:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path == '/api/chambers/slave2/setpoints') {
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave2',
              'tempSetpoint': 25.0,
              'tempLower': 23.0,
              'tempUpper': 27.0,
              'humiditySetpoint': 75,
              'humidityLower': 70,
              'humidityUpper': 80,
              'lightSetpoint': 5000,
              'lightLower': 4000,
              'lightUpper': 6000,
              'intakeFanSpeed': 50,
              'exhaustFanSpeed': 40,
              'blowerDelay': 30,
              'mistOff': 20,
              'updatedAt': '2026-10-18T10:00:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final apiService = SetpointApiService(client: mockClient);
      await tester.pumpWidget(createTestWidget(apiService));
      await tester.pumpAndSettle();

      // Awalnya di slave1 (temp = 28.0)
      final tempField1 =
          tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input')));
      expect(tempField1.controller?.text, '28.0');

      // Ganti chamber ke slave2
      DeviceController.instance.selectSlave('slave2');
      await tester.pumpAndSettle();

      // Sekarang di slave2 (temp = 25.0, humidity = 75)
      final tempField2 =
          tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input')));
      expect(tempField2.controller?.text, '25.0');
      final humidityField2 = tester
          .widget<TextField>(find.byKey(const Key('humidity_setpoint_input')));
      expect(humidityField2.controller?.text, '75');

      // Ganti kembali ke slave1
      DeviceController.instance.selectSlave('slave1');
      await tester.pumpAndSettle();

      // Kembali ke slave1 (temp tetap 28.0, tidak terkontaminasi oleh slave2)
      final tempField1Again =
          tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input')));
      expect(tempField1Again.controller?.text, '28.0');
    });

    testWidgets('4. Penanganan error backend 400 Bad Request saat penyimpanan',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final mockClient = MockClient((request) async {
        if (request.method == 'GET') {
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
              'updatedAt': '2026-10-18T10:00:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.method == 'PATCH') {
          return http.Response(
            jsonEncode({
              'statusCode': 400,
              'message': 'tempSetpoint harus berada dalam rentang 0.0 - 50.0 °C',
            }),
            400,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Error', 500);
      });

      final apiService = SetpointApiService(client: mockClient);
      await tester.pumpWidget(createTestWidget(apiService));
      await tester.pumpAndSettle();

      // Lakukan perubahan
      final incBtn = find.byKey(const Key('temp_setpoint_inc'));
      await tester.tap(incBtn);
      await tester.pumpAndSettle();

      // Simpan perubahan
      final applyBtn = find.byKey(const Key('action_bar_apply_btn'));
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      // Verifikasi pesan error muncul di banner
      expect(find.byKey(const Key('setpoint_error_banner')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('setpoint_error_banner')),
          matching: find.textContaining('tempSetpoint harus berada dalam rentang'),
        ),
        findsOneWidget,
      );

      // Verifikasi bahwa status perubahan belum tersimpan tetap dipertahankan
      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsOneWidget);
      expect(SetpointProtection.hasUnsavedChanges, isTrue);
    });

    testWidgets('5. Penanganan kegagalan jaringan (SocketException) dan retry simpan',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      bool shouldFail = true;

      final mockClient = MockClient((request) async {
        if (request.method == 'GET') {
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
              'updatedAt': '2026-10-18T10:00:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.method == 'PATCH') {
          if (shouldFail) {
            throw const SocketException('Connection refused');
          }
          return http.Response(
            jsonEncode({
              'slaveKey': 'slave1',
              'tempSetpoint': 28.1,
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
              'updatedAt': '2026-10-18T10:10:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Error', 500);
      });

      final apiService = SetpointApiService(client: mockClient);
      await tester.pumpWidget(createTestWidget(apiService));
      await tester.pumpAndSettle();

      // Ubah suhu
      final incBtn = find.byKey(const Key('temp_setpoint_inc'));
      await tester.tap(incBtn);
      await tester.pumpAndSettle();

      // Coba simpan saat jaringan error
      final applyBtn = find.byKey(const Key('action_bar_apply_btn'));
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      // Pesan error jaringan tampil di banner
      expect(find.byKey(const Key('setpoint_error_banner')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('setpoint_error_banner')),
          matching: find.textContaining('Tidak dapat terhubung'),
        ),
        findsOneWidget,
      );
      expect(SetpointProtection.hasUnsavedChanges, isTrue);

      // Sekarang pulihkan jaringan dan coba lagi
      shouldFail = false;
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      // Berhasil disimpan
      expect(find.text('Setpoint changes applied successfully'), findsOneWidget);
      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);
      expect(SetpointProtection.hasUnsavedChanges, isFalse);
    });
  });
}
