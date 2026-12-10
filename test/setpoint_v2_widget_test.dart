import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/features/control_setpoint/screens/control_setpoint_screen.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/setpoint/models/setpoint_data.dart';
import 'package:germination_chamber/features/setpoint/screens/setpoint_screen.dart';
import 'package:germination_chamber/features/setpoint/services/setpoint_api_service.dart';
import 'package:germination_chamber/features/setpoint/services/setpoint_protection.dart';

Map<String, dynamic> _v2ApiResponse({
  double tempSetpoint = 28.0,
  double tempLower = 26.0,
  double tempUpper = 30.0,
  int humiditySetpoint = 85,
  int humidityLower = 80,
  int humidityUpper = 90,
  int fanVentilationSpeed = 35,
  int fanCoolingSpeed = 95,
  int maxOnDurationSeconds = 90,
  int cooldownSeconds = 180,
}) {
  return {
    'tempSetpoint': tempSetpoint,
    'tempLower': tempLower,
    'tempUpper': tempUpper,
    'humiditySetpoint': humiditySetpoint,
    'humidityLower': humidityLower,
    'humidityUpper': humidityUpper,
    'fanVentilationSpeed': fanVentilationSpeed,
    'fanCoolingSpeed': fanCoolingSpeed,
    'maxOnDurationSeconds': maxOnDurationSeconds,
    'cooldownSeconds': cooldownSeconds,
    'lightSetpoint': 7000,
    'lightLower': 6000,
    'lightUpper': 8000,
    'intakeFanSpeed': 60,
    'exhaustFanSpeed': 50,
    'blowerDelay': 60,
    'mistOff': 50,
  };
}

String _readFieldText(WidgetTester tester, Key inputKey) {
  final field = tester.widget<TextField>(find.byKey(inputKey));
  return field.controller!.text;
}

void main() {
  setUp(() {
    DeviceController.instance.selectSlave('slave1');
    SetpointProtection.updateCacheForSlave('slave1', SetpointData.initial());
    SetpointProtection.unregister();
  });

  group('SetpointScreen Firmware v2 UI & Validation', () {
    testWidgets(
      '1. Renders all Firmware v2 sections and hides legacy hardware controls',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final mockClient = MockClient((request) async {
          return http.Response(jsonEncode(_v2ApiResponse()), 200);
        });
        final apiService = SetpointApiService(client: mockClient);

        await tester.pumpWidget(
          MaterialApp(home: SetpointScreen(apiService: apiService)),
        );
        await tester.pumpAndSettle();

        // Firmware v2 sections & controls are visible
        expect(find.text('Temperature'), findsOneWidget);
        expect(find.text('Kelembapan'), findsOneWidget);
        expect(find.text('Ventilasi (Kipas)'), findsOneWidget);
        expect(find.text('Mist Maker Safety'), findsOneWidget);
        expect(find.text('AUTO mode defaults'), findsOneWidget);

        expect(find.byKey(const Key('temp_setpoint_input')), findsOneWidget);
        expect(find.byKey(const Key('temp_upper_input')), findsOneWidget);
        expect(find.byKey(const Key('temp_lower_input')), findsOneWidget);
        expect(find.byKey(const Key('humidity_setpoint_input')), findsOneWidget);
        expect(find.byKey(const Key('humidity_upper_input')), findsOneWidget);
        expect(find.byKey(const Key('humidity_lower_input')), findsOneWidget);
        expect(
          find.byKey(const Key('fan_ventilation_speed_input')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('fan_cooling_speed_input')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('mist_max_on_input')), findsOneWidget);
        expect(find.byKey(const Key('mist_cooldown_input')), findsOneWidget);

        // Loaded API values reflected accurately
        expect(_readFieldText(tester, const Key('temp_setpoint_input')), '28.0');
        expect(
          _readFieldText(tester, const Key('fan_ventilation_speed_input')),
          '35',
        );
        expect(
          _readFieldText(tester, const Key('fan_cooling_speed_input')),
          '95',
        );
        expect(_readFieldText(tester, const Key('mist_max_on_input')), '90');
        expect(_readFieldText(tester, const Key('mist_cooldown_input')), '180');

        // Legacy controls are NOT exposed
        expect(find.text('Cahaya'), findsNothing);
        expect(find.text('Parameter Lainnya'), findsNothing);
        expect(find.byKey(const Key('light_setpoint_input')), findsNothing);
        expect(find.byKey(const Key('intake_input')), findsNothing);
        expect(find.byKey(const Key('exhaust_input')), findsNothing);
        expect(find.byKey(const Key('delay_blower_input')), findsNothing);
        expect(find.byKey(const Key('mist_off_input')), findsNothing);
      },
    );

    testWidgets(
      '2. Rejects fanCoolingSpeed < fanVentilationSpeed without silent clamping',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        int patchCount = 0;
        final mockClient = MockClient((request) async {
          if (request.method == 'PATCH') patchCount++;
          return http.Response(jsonEncode(_v2ApiResponse()), 200);
        });
        final apiService = SetpointApiService(client: mockClient);

        await tester.pumpWidget(
          MaterialApp(home: SetpointScreen(apiService: apiService)),
        );
        await tester.pumpAndSettle();

        // Enter fanCoolingSpeed = 20 (< fanVentilationSpeed = 35)
        await tester.enterText(
          find.byKey(const Key('fan_cooling_speed_input')),
          '20',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        // Value is NOT silently clamped back to 35
        expect(
          _readFieldText(tester, const Key('fan_cooling_speed_input')),
          '20',
        );

        // Validation error banner is visible and Apply is disabled
        expect(
          find.byKey(const Key('setpoint_validation_error_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining('must be >= ventilation speed'),
          findsWidgets,
        );

        final applyBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('action_bar_apply_btn')),
        );
        expect(applyBtn.onPressed, isNull);
        expect(patchCount, 0);

        // Correcting cooling speed to 80 clears validation errors
        await tester.enterText(
          find.byKey(const Key('fan_cooling_speed_input')),
          '80',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('setpoint_validation_error_banner')),
          findsNothing,
        );
        final enabledApplyBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('action_bar_apply_btn')),
        );
        expect(enabledApplyBtn.onPressed, isNotNull);
      },
    );

    testWidgets(
      '3. Validates Mist Maker safety bounds (5..600s and 0..3600s) without clamping',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final mockClient = MockClient((request) async {
          return http.Response(jsonEncode(_v2ApiResponse()), 200);
        });
        final apiService = SetpointApiService(client: mockClient);

        await tester.pumpWidget(
          MaterialApp(home: SetpointScreen(apiService: apiService)),
        );
        await tester.pumpAndSettle();

        // Invalid maxOnDurationSeconds = 2 (< 5)
        await tester.enterText(
          find.byKey(const Key('mist_max_on_input')),
          '2',
        );
        await tester.pumpAndSettle();

        expect(_readFieldText(tester, const Key('mist_max_on_input')), '2');
        expect(
          find.textContaining('must be between 5 and 600 s'),
          findsWidgets,
        );

        // Invalid cooldownSeconds = 4000 (> 3600)
        await tester.enterText(
          find.byKey(const Key('mist_cooldown_input')),
          '4000',
        );
        await tester.pumpAndSettle();

        expect(_readFieldText(tester, const Key('mist_cooldown_input')), '4000');
        expect(
          find.textContaining('must be between 0 and 3600 s'),
          findsWidgets,
        );

        // Discard restores saved state and clears errors
        await tester.tap(find.byKey(const Key('action_bar_discard_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();

        expect(_readFieldText(tester, const Key('mist_max_on_input')), '90');
        expect(_readFieldText(tester, const Key('mist_cooldown_input')), '180');
        expect(
          find.byKey(const Key('setpoint_validation_error_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      '4. Sends partial PATCH diff only for modified v2 fields on Apply',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        Map<String, dynamic>? capturedPatch;
        final serverState = _v2ApiResponse();

        final mockClient = MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response(jsonEncode(serverState), 200);
          }
          if (request.method == 'PATCH') {
            capturedPatch = jsonDecode(request.body) as Map<String, dynamic>;
            serverState.addAll(capturedPatch!);
            return http.Response(jsonEncode(serverState), 200);
          }
          return http.Response('Not found', 404);
        });
        final apiService = SetpointApiService(client: mockClient);

        await tester.pumpWidget(
          MaterialApp(home: SetpointScreen(apiService: apiService)),
        );
        await tester.pumpAndSettle();

        // Increment fanVentilationSpeed (+5: 35 -> 40) & mistMaxOn (+5: 90 -> 95)
        await tester.tap(find.byKey(const Key('fan_ventilation_speed_inc')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('mist_max_on_inc')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('action_bar_apply_btn')));
        await tester.pumpAndSettle();

        expect(capturedPatch, isNotNull);
        expect(capturedPatch, {
          'fanVentilationSpeed': 40,
          'maxOnDurationSeconds': 95,
        });
        expect(
          find.byKey(const Key('setpoint_sticky_action_bar')),
          findsNothing,
        );
      },
    );
  });

  group('ControlSetpointScreen Firmware v2 UI & Validation', () {
    testWidgets(
      '5. Displays v2 setpoints + 3 actual actuators and blocks invalid temperature bounds',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        Map<String, dynamic>? capturedPatch;
        final serverState = _v2ApiResponse();

        final mockClient = MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response(jsonEncode(serverState), 200);
          }
          if (request.method == 'PATCH') {
            capturedPatch = jsonDecode(request.body) as Map<String, dynamic>;
            serverState.addAll(capturedPatch!);
            return http.Response(jsonEncode(serverState), 200);
          }
          return http.Response('Not found', 404);
        });
        final apiService = SetpointApiService(client: mockClient);

        await tester.pumpWidget(
          MaterialApp(
            home: ControlSetpointScreen(setpointApiService: apiService),
          ),
        );
        await tester.pumpAndSettle();

        // 4 v2 Setpoint sections visible
        expect(find.text('Temperature'), findsOneWidget);
        expect(find.text('Kelembapan'), findsOneWidget);
        expect(find.text('Ventilasi (Kipas)'), findsOneWidget);
        expect(find.text('Mist Maker Safety'), findsOneWidget);

        // 3 actual actuators visible, legacy actuators hidden
        expect(find.text('LED Heater'), findsOneWidget);
        expect(find.text('Mist Maker'), findsOneWidget);
        expect(find.text('Fan'), findsOneWidget);
        expect(find.text('Blower'), findsNothing);
        expect(find.text('Intake Fan'), findsNothing);
        expect(find.text('Exhaust Fan'), findsNothing);
        expect(find.text('Water Level'), findsNothing);

        // Enter invalid tempLower = 32.0 (> tempSetpoint = 28.0) -> no silent clamping
        await tester.enterText(
          find.byKey(const Key('temp_lower_input')),
          '32.0',
        );
        await tester.pumpAndSettle();

        expect(_readFieldText(tester, const Key('temp_lower_input')), '32.0');
        expect(
          find.byKey(const Key('setpoint_validation_error_banner')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<ElevatedButton>(
                find.byKey(const Key('action_bar_apply_btn')),
              )
              .onPressed,
          isNull,
        );

        // Fix tempLower back to 25.0 and save -> partial PATCH sends only tempLower
        await tester.enterText(
          find.byKey(const Key('temp_lower_input')),
          '25.0',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('action_bar_apply_btn')));
        await tester.pumpAndSettle();

        expect(capturedPatch, {'tempLower': 25.0});
      },
    );
  });
}
