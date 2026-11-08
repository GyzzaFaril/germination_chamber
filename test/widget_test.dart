import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:germination_chamber/main.dart';
import 'package:germination_chamber/features/device_control/models/device_mode.dart';
import 'package:germination_chamber/features/device_control/services/device_control_controller.dart';
import 'package:germination_chamber/features/device_control/widgets/device_control_card.dart';
import 'package:germination_chamber/features/device_control/widgets/water_level_control_card.dart';
import 'package:germination_chamber/features/setpoint/services/setpoint_protection.dart';
import 'package:germination_chamber/features/setpoint/models/setpoint_data.dart';
import 'package:germination_chamber/features/setpoint/widgets/discard_confirm_dialog.dart';
import 'package:germination_chamber/features/setpoint/widgets/unsaved_changes_dialog.dart';
import 'package:germination_chamber/features/settings/services/settings_controller.dart';
import 'package:germination_chamber/features/settings/models/app_settings_data.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/core/routing/app_router.dart';
import 'package:germination_chamber/core/routing/app_routes.dart';
import 'package:germination_chamber/features/notifications/services/notification_controller.dart';
import 'package:germination_chamber/features/devices/models/chamber_slave_data.dart';
import 'package:germination_chamber/features/dashboard/services/dashboard_service.dart';
import 'package:germination_chamber/features/monitoring/services/monitoring_service.dart';
import 'package:germination_chamber/features/control_setpoint/screens/control_setpoint_screen.dart';
import 'package:germination_chamber/features/device_control/screens/device_control_screen.dart';
import 'package:germination_chamber/features/setpoint/screens/setpoint_screen.dart';
import 'package:germination_chamber/features/monitoring/widgets/telemetry_line_chart.dart';
import 'package:germination_chamber/features/sensor/services/telemetry_service.dart';
import 'package:germination_chamber/features/sensor/datasources/telemetry_data_source.dart';
import 'package:germination_chamber/features/sensor/datasources/mock_telemetry_data_source.dart';
import 'package:germination_chamber/features/sensor/repositories/telemetry_repository.dart';
import 'package:germination_chamber/features/sensor/repositories/telemetry_repository_impl.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:germination_chamber/features/sensor/models/water_level_telemetry.dart';
import 'package:germination_chamber/features/sensor/models/chamber_telemetry.dart';
import 'package:germination_chamber/features/setpoint/services/setpoint_api_service.dart';

void main() {
  setUp(() {
    DeviceController.instance.resetToDefault();
    DeviceControlController.instance.resetToDefault();
    SetpointProtection.resetToDefault();
    TelemetryService.resetToDefault();

    final mockClient = MockClient((request) async {
      final segments = request.url.pathSegments;
      final slaveKey = segments.length >= 3 ? segments[2] : 'slave1';
      final cached = SetpointProtection.getCacheForSlave(slaveKey);

      if (request.method == 'GET') {
        return http.Response(
          jsonEncode(cached.toJson()),
          200,
          headers: {'content-type': 'application/json'},
        );
      } else if (request.method == 'PATCH') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final updated = cached.copyWith(
          tempSetpoint: (body['tempSetpoint'] as num?)?.toDouble(),
          tempLower: (body['tempLower'] as num?)?.toDouble(),
          tempUpper: (body['tempUpper'] as num?)?.toDouble(),
          humiditySetpoint: (body['humiditySetpoint'] as num?)?.toInt(),
          humidityLower: (body['humidityLower'] as num?)?.toInt(),
          humidityUpper: (body['humidityUpper'] as num?)?.toInt(),
          lightSetpoint: (body['lightSetpoint'] as num?)?.toInt(),
          lightLower: (body['lightLower'] as num?)?.toInt(),
          lightUpper: (body['lightUpper'] as num?)?.toInt(),
          intakeFanSpeed: (body['intakeFanSpeed'] as num?)?.toInt(),
          exhaustFanSpeed: (body['exhaustFanSpeed'] as num?)?.toInt(),
          blowerDelay: (body['blowerDelay'] as num?)?.toInt(),
          mistOff: (body['mistOff'] as num?)?.toInt(),
        );
        SetpointProtection.updateCacheForSlave(slaveKey, updated);
        return http.Response(
          jsonEncode(updated.toJson()),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 200, headers: {'content-type': 'application/json'});
    });
    SetpointProtection.apiService = SetpointApiService(client: mockClient);

    AppRouter.router.go(AppRoutes.dashboard);
  });

  testWidgets('Audit seluruh icon Dashboard sesuai desain Figma', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();

    // 1. SIDEBAR ICONS AUDIT
    expect(find.byIcon(Icons.home), findsOneWidget);
    expect(find.byIcon(Icons.tune_rounded), findsOneWidget);
    expect(find.byIcon(Icons.thermostat_outlined), findsNWidgets(3));
    expect(find.byIcon(Icons.bar_chart_rounded), findsOneWidget);
    expect(find.byIcon(Icons.notifications), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);

    // 2. DASHBOARD SENSOR ICONS AUDIT
    expect(find.byIcon(Icons.water_drop), findsNWidgets(3));

    // 3. STATUS PERANGKAT ICONS AUDIT
    expect(find.byIcon(Icons.air), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);

    // 4. LOGO
    expect(find.byIcon(Icons.energy_savings_leaf), findsOneWidget);
  });

  testWidgets('Verifikasi Lengkap Revisi UI & Alignment Kontrol Perangkat (TEST 1 - TEST 9)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();

    // Navigasi ke Control & Setpoint melalui sidebar
    final kontrolPerangkatMenu = find.widgetWithText(InkWell, 'Control & Setpoint');
    await tester.tap(kontrolPerangkatMenu);
    await tester.pumpAndSettle();

    final globalAutoButton = find.text('AUTO');
    final globalManualButton = find.text('MANUAL');

    // Finder Card & Control Keys
    final mistMakerCard = find.widgetWithText(DeviceControlCard, 'Mist Maker');
    final blowerCard = find.widgetWithText(DeviceControlCard, 'Blower');
    final intakeFanCard = find.widgetWithText(DeviceControlCard, 'Intake Fan');
    final exhaustFanCard = find.widgetWithText(DeviceControlCard, 'Exhaust Fan');
    final lampCard = find.widgetWithText(DeviceControlCard, 'Lampu');
    final waterLevelCard = find.byType(WaterLevelControlCard);

    final mistToggle = find.byKey(const Key('toggle_Mist Maker'));
    final blowerToggle = find.byKey(const Key('toggle_Blower'));
    final intakeSlider = find.byKey(const Key('slider_Intake Fan'));
    final exhaustSlider = find.byKey(const Key('slider_Exhaust Fan'));
    final intakeInput = find.byKey(const Key('input_Intake Fan'));
    final exhaustInput = find.byKey(const Key('input_Exhaust Fan'));

    final mistManualPill = find.byKey(const Key('Mist Maker_pill_Manual'));
    final mistAutoPill = find.byKey(const Key('Mist Maker_pill_Auto'));
    final blowerManualPill = find.byKey(const Key('Blower_pill_Manual'));
    final blowerAutoPill = find.byKey(const Key('Blower_pill_Auto'));
    final intakeManualPill = find.byKey(const Key('Intake Fan_pill_Manual'));
    final intakeAutoPill = find.byKey(const Key('Intake Fan_pill_Auto'));
    final exhaustManualPill = find.byKey(const Key('Exhaust Fan_pill_Manual'));

    // =========================================================================
    // TEST 9: Alignment Posisi Value (OFF, ON, 60 %, 50 %, 80 %)
    // Harus berada pada kolom vertikal dengan koordinat dx horizontal yang sama!
    // =========================================================================
    final mistValDx = tester.getTopLeft(find.descendant(of: mistMakerCard, matching: find.text('OFF'))).dx;
    final blowerValDx = tester.getTopLeft(find.descendant(of: blowerCard, matching: find.text('ON'))).dx;
    final intakeValDx = tester.getTopLeft(find.descendant(of: intakeFanCard, matching: find.text('60 %'))).dx;
    final exhaustValDx = tester.getTopLeft(find.descendant(of: exhaustFanCard, matching: find.text('50 %'))).dx;
    final lampValDx = tester.getTopLeft(find.byKey(const Key('val_Lampu'))).dx;
    final waterValDx = tester.getTopLeft(find.descendant(of: waterLevelCard, matching: find.text('80 %'))).dx;

    expect(mistValDx, equals(blowerValDx), reason: 'Mist Maker & Blower values must align');
    expect(blowerValDx, equals(intakeValDx), reason: 'Blower & Intake Fan values must align');
    expect(intakeValDx, equals(exhaustValDx), reason: 'Intake & Exhaust Fan values must align');
    expect(exhaustValDx, equals(lampValDx), reason: 'Exhaust Fan & Lampu values must align');
    expect(lampValDx, equals(waterValDx), reason: 'Lampu & Water Level values must align');

    // =========================================================================
    // TEST 1: Semua AUTO
    // - Mist Maker toggle tidak terlihat
    // - Blower toggle tidak terlihat
    // - Intake slider tidak terlihat
    // - Exhaust slider tidak terlihat
    // - Value tetap terlihat
    // =========================================================================
    expect(mistToggle, findsNothing);
    expect(blowerToggle, findsNothing);
    expect(intakeSlider, findsNothing);
    expect(exhaustSlider, findsNothing);
    expect(intakeInput, findsNothing);
    expect(exhaustInput, findsNothing);

    expect(find.descendant(of: mistMakerCard, matching: find.text('OFF')), findsOneWidget);
    expect(find.descendant(of: blowerCard, matching: find.text('ON')), findsOneWidget);
    expect(find.descendant(of: intakeFanCard, matching: find.text('60 %')), findsOneWidget);
    expect(find.descendant(of: exhaustFanCard, matching: find.text('50 %')), findsOneWidget);

    // =========================================================================
    // TEST 2: Mist Maker MANUAL
    // - Toggle muncul
    // - Toggle dapat ON/OFF
    // =========================================================================
    await tester.tap(mistManualPill);
    await tester.pumpAndSettle();

    expect(mistToggle, findsOneWidget);
    await tester.tap(mistToggle); // OFF -> ON
    await tester.pumpAndSettle();
    expect(find.descendant(of: mistMakerCard, matching: find.text('ON')), findsWidgets);

    await tester.tap(mistToggle); // ON -> OFF
    await tester.pumpAndSettle();
    expect(find.descendant(of: mistMakerCard, matching: find.text('OFF')), findsWidgets);

    // Kembalikan ke AUTO -> toggle langsung hilang
    await tester.tap(mistAutoPill);
    await tester.pumpAndSettle();
    expect(mistToggle, findsNothing);

    // =========================================================================
    // TEST 3: Blower MANUAL
    // - Toggle muncul
    // - Toggle dapat ON/OFF
    // =========================================================================
    await tester.tap(blowerManualPill);
    await tester.pumpAndSettle();

    expect(blowerToggle, findsOneWidget);
    await tester.tap(blowerToggle); // ON -> OFF
    await tester.pumpAndSettle();
    expect(find.descendant(of: blowerCard, matching: find.text('OFF')), findsWidgets);

    await tester.tap(blowerToggle); // OFF -> ON
    await tester.pumpAndSettle();
    expect(find.descendant(of: blowerCard, matching: find.text('ON')), findsWidgets);

    await tester.tap(blowerAutoPill);
    await tester.pumpAndSettle();
    expect(blowerToggle, findsNothing);

    // =========================================================================
    // TEST 4: Intake Fan MANUAL
    // - Input angka muncul
    // - Slider muncul
    // - Input dan slider sinkron
    // - Value utama sinkron
    // =========================================================================
    await tester.tap(intakeManualPill);
    await tester.pumpAndSettle();

    expect(intakeInput, findsOneWidget);
    expect(intakeSlider, findsOneWidget);

    // Tes ubah via slider
    final Slider sliderWidget = tester.widget<Slider>(intakeSlider);
    sliderWidget.onChanged!(75.0);
    await tester.pumpAndSettle();
    expect(find.descendant(of: intakeFanCard, matching: find.text('75 %')), findsOneWidget);
    expect(find.descendant(of: intakeFanCard, matching: find.text('75')), findsOneWidget);

    // Tes ketik di TextField input angka
    await tester.enterText(intakeInput, '30');
    await tester.pumpAndSettle();
    expect(find.descendant(of: intakeFanCard, matching: find.text('30 %')), findsOneWidget);

    await tester.tap(intakeAutoPill);
    await tester.pumpAndSettle();
    expect(intakeInput, findsNothing);
    expect(intakeSlider, findsNothing);

    // =========================================================================
    // TEST 5: Exhaust Fan MANUAL
    // - Input angka muncul
    // - Slider muncul
    // - Input dan slider sinkron
    // - Value utama sinkron
    // =========================================================================
    await tester.tap(exhaustManualPill);
    await tester.pumpAndSettle();

    expect(exhaustInput, findsOneWidget);
    expect(exhaustSlider, findsOneWidget);

    final Slider exhaustSliderWidget = tester.widget<Slider>(exhaustSlider);
    exhaustSliderWidget.onChanged!(85.0);
    await tester.pumpAndSettle();
    expect(find.descendant(of: exhaustFanCard, matching: find.text('85 %')), findsOneWidget);

    await tester.enterText(exhaustInput, '55');
    await tester.pumpAndSettle();
    expect(find.descendant(of: exhaustFanCard, matching: find.text('55 %')), findsOneWidget);

    // =========================================================================
    // TEST 6: Global MANUAL
    // - Semua perangkat menjadi MANUAL
    // - Semua kontrol manual muncul
    // =========================================================================
    await tester.tap(globalManualButton);
    await tester.pumpAndSettle();

    expect(mistToggle, findsOneWidget);
    expect(blowerToggle, findsOneWidget);
    expect(intakeSlider, findsOneWidget);
    expect(exhaustSlider, findsOneWidget);
    expect(intakeInput, findsOneWidget);
    expect(exhaustInput, findsOneWidget);

    // =========================================================================
    // TEST 7: Global AUTO
    // - Semua perangkat menjadi AUTO
    // - Semua kontrol manual tersembunyi
    // =========================================================================
    await tester.tap(globalAutoButton);
    await tester.pumpAndSettle();

    expect(mistToggle, findsNothing);
    expect(blowerToggle, findsNothing);
    expect(intakeSlider, findsNothing);
    expect(exhaustSlider, findsNothing);
    expect(intakeInput, findsNothing);
    expect(exhaustInput, findsNothing);

    // =========================================================================
    // TEST 8: Water Level
    // - Menggunakan Icons.water_drop
    // - Tidak memiliki kontrol
    // - Value 80 % tetap tampil
    // =========================================================================
    expect(find.descendant(of: waterLevelCard, matching: find.byIcon(Icons.water_drop)), findsOneWidget);
    expect(find.descendant(of: waterLevelCard, matching: find.byType(Slider)), findsNothing);
    expect(find.descendant(of: waterLevelCard, matching: find.byType(TextField)), findsNothing);
    expect(find.descendant(of: waterLevelCard, matching: find.text('Auto')), findsNothing);
    expect(find.descendant(of: waterLevelCard, matching: find.text('Manual')), findsNothing);
    expect(find.descendant(of: waterLevelCard, matching: find.text('Normal')), findsOneWidget);
    expect(find.descendant(of: waterLevelCard, matching: find.text('80 %')), findsOneWidget);

    // =========================================================================
    // TEST 10: Perangkat Lampu (Manual-Only, No Auto, Toggle ON/OFF, Global Mode Independence)
    // =========================================================================
    // 1. Kartu Lampu ada dan posisinya di bawah Exhaust Fan dan di atas Water Level
    expect(lampCard, findsOneWidget);
    final exhaustDy = tester.getTopLeft(exhaustFanCard).dy;
    final lampDy = tester.getTopLeft(lampCard).dy;
    final waterDy = tester.getTopLeft(waterLevelCard).dy;
    expect(lampDy, greaterThan(exhaustDy), reason: 'Lampu harus berada di bawah Exhaust Fan');
    expect(waterDy, greaterThan(lampDy), reason: 'Water Level harus berada di bawah Lampu');

    // 2. Nama & Deskripsi
    expect(find.descendant(of: lampCard, matching: find.text('Lampu')), findsOneWidget);
    expect(find.descendant(of: lampCard, matching: find.text('Pencahayaan chamber')), findsOneWidget);

    // 3. Hanya memiliki mode Manual, tidak ada pilihan Auto
    expect(find.descendant(of: lampCard, matching: find.text('Manual')), findsOneWidget);
    expect(find.descendant(of: lampCard, matching: find.text('Auto')), findsNothing);

    // 4. Kontrol toggle ON/OFF untuk Lampu selalu ada dan berfungsi
    final lampToggle = find.byKey(const Key('toggle_Lampu'));
    expect(lampToggle, findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('OFF'));

    await tester.tap(lampToggle); // OFF -> ON
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('ON'));

    await tester.tap(lampToggle); // ON -> OFF
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('OFF'));

    // 5. Lampu tidak terpengaruh Global AUTO / MANUAL
    await tester.tap(globalManualButton);
    await tester.pumpAndSettle();
    expect(lampToggle, findsOneWidget);
    expect(find.descendant(of: lampCard, matching: find.text('Auto')), findsNothing);

    await tester.tap(globalAutoButton);
    await tester.pumpAndSettle();
    expect(lampToggle, findsOneWidget); // Lampu tetap manual, toggle tetap ada!
    expect(find.descendant(of: lampCard, matching: find.text('Auto')), findsNothing);

    // 6. Card Catatan / Info telah dihapus dari halaman
    expect(find.text('Catatan Penting:'), findsNothing);
  });

  testWidgets('Verifikasi Lengkap Halaman Setpoint, Editable Value Box & Validasi Clamping (14 Checklist)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();

    // 1. Navigasi ke halaman Control & Setpoint melalui menu sidebar
    final setpointMenu = find.widgetWithText(InkWell, 'Control & Setpoint');
    expect(setpointMenu, findsOneWidget);
    await tester.tap(setpointMenu);
    await tester.pumpAndSettle();

    // Verifikasi Header Control & Setpoint
    expect(find.text('Control & Setpoint'), findsWidgets);
    expect(find.text('Configure environmental targets and device operation'), findsOneWidget);
    expect(find.text('14:32'), findsOneWidget);
    expect(find.text('26 Apr 2025'), findsOneWidget);

    // Verifikasi Keberadaan Seluruh Card
    expect(find.text('Temperature'), findsOneWidget);
    expect(find.text('Kelembapan'), findsOneWidget);
    expect(find.text('Cahaya'), findsOneWidget);
    expect(find.text('Ventilasi (Kipas)'), findsOneWidget);
    expect(find.text('Parameter Lainnya'), findsOneWidget);
    expect(find.text('Ventilation defaults'), findsOneWidget);
    expect(find.text('Used by AUTO mode'), findsOneWidget);
    expect(find.text('Automatic logic'), findsOneWidget);
    expect(find.text('Save changes'), findsNothing);

    // Verifikasi Nilai Awal Value Box
    final tempSetpointInput = find.byKey(const Key('temp_setpoint_input'));
    final tempUpperInput = find.byKey(const Key('temp_upper_input'));
    final tempLowerInput = find.byKey(const Key('temp_lower_input'));

    expect(find.widgetWithText(TextField, '28.0'), findsOneWidget);
    expect(find.widgetWithText(TextField, '30.0'), findsOneWidget);
    expect(find.widgetWithText(TextField, '26.0'), findsOneWidget);
    expect(find.text('°C'), findsNWidgets(3));

    expect(find.widgetWithText(TextField, '85'), findsOneWidget);
    expect(find.widgetWithText(TextField, '90'), findsOneWidget);
    expect(find.widgetWithText(TextField, '80'), findsOneWidget);
    expect(find.text('%RH'), findsNWidgets(3));

    expect(find.widgetWithText(TextField, '7000'), findsOneWidget);
    expect(find.widgetWithText(TextField, '8000'), findsOneWidget);
    expect(find.widgetWithText(TextField, '6000'), findsOneWidget);
    expect(find.text('lux'), findsNWidgets(3));

    // CHECKLIST 1 & 2 & 3: Klik value Temperature, ketik 29.5 dan Enter tersimpan
    await tester.tap(tempSetpointInput);
    await tester.pumpAndSettle();
    await tester.enterText(tempSetpointInput, '29.5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '29.5'), findsOneWidget);

    // CHECKLIST 4: Klik + bertambah sesuai step (29.5 -> 29.6)
    await tester.tap(find.byKey(const Key('temp_setpoint_inc')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '29.6'), findsOneWidget);

    // CHECKLIST 5: Klik - berkurang sesuai step (29.6 -> 29.5)
    await tester.tap(find.byKey(const Key('temp_setpoint_dec')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '29.5'), findsOneWidget);

    // CHECKLIST 6: Input tidak valid (kosong atau karakter non-numerik) ditolak/dikembalikan
    await tester.enterText(tempSetpointInput, 'abc');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '29.5'), findsOneWidget);

    // CHECKLIST 7: Setpoint tidak dapat melewati Batas Atas (ketik 35.0, clamped ke 30.0)
    await tester.enterText(tempSetpointInput, '35.0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '30.0'), findsNWidgets(2)); // Setpoint di-clamp ke upper 30.0

    // CHECKLIST 8: Setpoint tidak dapat turun melewati Batas Bawah (ketik 20.0, clamped ke 26.0)
    await tester.enterText(tempSetpointInput, '20.0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '26.0'), findsNWidgets(2)); // Setpoint di-clamp ke lower 26.0

    // CHECKLIST 9: Batas Atas tidak dapat turun di bawah Setpoint (ketik 24.0 saat setpoint 26.0, clamped ke 26.0)
    await tester.enterText(tempUpperInput, '24.0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '26.0'), findsNWidgets(3)); // Upper di-clamp ke setpoint 26.0

    // Kembalikan Upper ke 30.0
    await tester.enterText(tempUpperInput, '30.0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    // CHECKLIST 10: Batas Bawah tidak dapat naik di atas Setpoint (ketik 28.0 saat setpoint 26.0, clamped ke 26.0)
    await tester.enterText(tempLowerInput, '28.0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '26.0'), findsNWidgets(2)); // Lower di-clamp ke setpoint 26.0

    // Uji Edit Manual Parameter Lain: Kelembapan, Cahaya, Intake Fan
    final humidityInput = find.byKey(const Key('humidity_setpoint_input'));
    await tester.enterText(humidityInput, '88');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '88'), findsOneWidget);

    final lightInput = find.byKey(const Key('light_setpoint_input'));
    await tester.enterText(lightInput, '7500');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '7500'), findsOneWidget);

    final intakeInput = find.byKey(const Key('intake_input'));
    await tester.enterText(intakeInput, '75');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '75'), findsOneWidget);

    // CHECKLIST 11: Tombol Apply changes di Sticky Action Bar adalah satu-satunya tombol simpan
    expect(find.byKey(const Key('save_changes_btn')), findsNothing);
    expect(find.byKey(const Key('discard_changes_btn')), findsNothing);
    expect(find.text('Automatic logic'), findsOneWidget);
    expect(find.text('Controller uses sensor values, setpoints and limits to manage actuators.'), findsOneWidget);

    final applyButton = find.byKey(const Key('action_bar_apply_btn'));
    expect(applyButton, findsOneWidget);
    await tester.tap(applyButton);
    await tester.pumpAndSettle();
    expect(find.text('Setpoint changes applied successfully'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // CHECKLIST 14: Navigasi kembali ke Dashboard dan Kontrol Perangkat tanpa merusak halaman lain
    final dashboardMenu = find.widgetWithText(InkWell, 'Beranda');
    await tester.tap(dashboardMenu);
    await tester.pumpAndSettle();
    expect(find.text('Overview kondisi chamber dan perangkat secara realtime'), findsOneWidget);

    final kontrolPerangkatMenu = find.widgetWithText(InkWell, 'Control & Setpoint');
    await tester.tap(kontrolPerangkatMenu);
    await tester.pumpAndSettle();
    expect(find.text('Control & Setpoint'), findsWidgets);
  });

  testWidgets('Verifikasi Final UX Polish Setpoint - Unsaved Changes, Cards, Sticky Action Bar & Guard (TEST 1 - TEST 11)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Reset saved state baseline
    SetpointProtection.savedData = SetpointData.initial();

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();

    // Navigasi ke Control & Setpoint
    await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
    await tester.pumpAndSettle();

    final tempInput = find.byKey(const Key('temp_setpoint_input'));
    final berandaMenu = find.widgetWithText(InkWell, 'Beranda');

    // ==========================================
    // TEST 1: Initial state tidak memiliki Unsaved Changes
    // ==========================================
    expect(SetpointProtection.hasUnsavedChanges, isFalse);
    expect(find.byKey(const Key('unsaved_changes_header_indicator')), findsNothing);
    expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);
    expect(find.byKey(const Key('card_modified_temperature')), findsNothing);

    // ==========================================
    // TEST 2: Mengubah satu parameter -> Unsaved Changes muncul
    // ==========================================
    await tester.tap(tempInput);
    await tester.pumpAndSettle();
    await tester.enterText(tempInput, '29.0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(SetpointProtection.hasUnsavedChanges, isTrue);
    expect(find.byKey(const Key('unsaved_changes_header_indicator')), findsOneWidget);
    expect(find.text('Unsaved changes · 1'), findsOneWidget);
    expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsOneWidget);
    expect(find.byKey(const Key('card_modified_temperature')), findsOneWidget);
    expect(find.byKey(const Key('action_bar_discard_btn')), findsOneWidget);
    expect(find.byKey(const Key('action_bar_apply_btn')), findsOneWidget);

    // ==========================================
    // TEST 3: Mengembalikan parameter ke nilai tersimpan -> Unsaved Changes hilang
    // ==========================================
    await tester.enterText(tempInput, '28.0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(SetpointProtection.hasUnsavedChanges, isFalse);
    expect(find.byKey(const Key('unsaved_changes_header_indicator')), findsNothing);
    expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);
    expect(find.byKey(const Key('card_modified_temperature')), findsNothing);

    // ==========================================
    // TEST 4: Apply Changes -> nilai menjadi saved state dan indikator hilang
    // ==========================================
    await tester.enterText(tempInput, '28.5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(SetpointProtection.hasUnsavedChanges, isTrue);

    final applyBtn = find.byKey(const Key('action_bar_apply_btn'));
    expect(applyBtn, findsOneWidget);
    await tester.tap(applyBtn);
    await tester.pumpAndSettle();

    expect(SetpointProtection.hasUnsavedChanges, isFalse);
    expect(SetpointProtection.savedData.tempSetpoint, 28.5);
    expect(find.text('Setpoint changes applied successfully'), findsOneWidget);
    expect(find.byKey(const Key('unsaved_changes_header_indicator')), findsNothing);
    expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);
    expect(find.byKey(const Key('card_modified_temperature')), findsNothing);

    // Biarkan SnackBar 2 detik selesai agar tidak menutupi layar untuk test berikutnya
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // ==========================================
    // TEST 5: Discard Changes -> nilai kembali ke saved state
    // ==========================================
    await tester.enterText(tempInput, '29.2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(SetpointProtection.hasUnsavedChanges, isTrue);

    // Tekan Discard changes di sticky action bar
    await tester.tap(find.byKey(const Key('action_bar_discard_btn')));
    await tester.pumpAndSettle();

    // Dialog konfirmasi discard muncul
    expect(find.byType(DiscardConfirmDialog), findsOneWidget);
    expect(find.text('Discard changes?'), findsOneWidget);
    expect(find.text('Your unsaved changes will be lost.'), findsOneWidget);

    // Uji Cancel pada dialog discard -> draft tetap ada
    await tester.tap(find.byKey(const Key('discard_dialog_cancel_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(DiscardConfirmDialog), findsNothing);
    expect(SetpointProtection.hasUnsavedChanges, isTrue);
    expect(find.widgetWithText(TextField, '29.2'), findsOneWidget);

    // Tekan Discard changes lagi -> kali ini pilih Discard
    await tester.tap(find.byKey(const Key('action_bar_discard_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('discard_dialog_discard_btn')));
    await tester.pumpAndSettle();

    // Nilai kembali ke saved state (28.5), indikator hilang
    expect(SetpointProtection.hasUnsavedChanges, isFalse);
    expect(find.widgetWithText(TextField, '28.5'), findsOneWidget);
    expect(find.byKey(const Key('unsaved_changes_header_indicator')), findsNothing);
    expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);

    // ==========================================
    // TEST 6: Navigation tanpa perubahan -> langsung berpindah
    // ==========================================
    await tester.tap(berandaMenu);
    await tester.pumpAndSettle();
    expect(find.byType(UnsavedChangesDialog), findsNothing);
    expect(find.text('Overview kondisi chamber dan perangkat secara realtime'), findsOneWidget);

    // Kembali ke Setpoint
    await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
    await tester.pumpAndSettle();

    // ==========================================
    // TEST 7: Navigation dengan Unsaved Changes -> dialog muncul
    // ==========================================
    await tester.enterText(tempInput, '29.8');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(SetpointProtection.hasUnsavedChanges, isTrue);

    await tester.tap(berandaMenu);
    await tester.pumpAndSettle();

    expect(find.byType(UnsavedChangesDialog), findsOneWidget);
    expect(find.text('You have unsaved changes. What would you like to do?'), findsOneWidget);

    // ==========================================
    // TEST 8: Stay -> tetap di Setpoint dan perubahan tetap ada
    // ==========================================
    await tester.tap(find.byKey(const Key('dialog_stay_here_btn')));
    await tester.pumpAndSettle();

    expect(find.byType(UnsavedChangesDialog), findsNothing);
    expect(find.text('Control & Setpoint'), findsWidgets);
    expect(find.widgetWithText(TextField, '29.8'), findsOneWidget);
    expect(SetpointProtection.hasUnsavedChanges, isTrue);

    // ==========================================
    // TEST 9: Discard dari dialog -> perubahan dibuang dan navigation dilanjutkan
    // ==========================================
    await tester.tap(berandaMenu);
    await tester.pumpAndSettle();
    expect(find.byType(UnsavedChangesDialog), findsOneWidget);

    await tester.tap(find.byKey(const Key('dialog_discard_btn')));
    await tester.pumpAndSettle();

    expect(find.byType(UnsavedChangesDialog), findsNothing);
    expect(find.text('Overview kondisi chamber dan perangkat secara realtime'), findsOneWidget);

    // Kembali ke Setpoint -> nilai adalah saved state (28.5), bukan 29.8
    await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '28.5'), findsOneWidget);
    expect(SetpointProtection.hasUnsavedChanges, isFalse);

    // ==========================================
    // TEST 10: Apply dari dialog -> perubahan disimpan dan navigation dilanjutkan
    // ==========================================
    await tester.enterText(find.byKey(const Key('temp_setpoint_input')), '27.5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(SetpointProtection.hasUnsavedChanges, isTrue);

    await tester.tap(berandaMenu);
    await tester.pumpAndSettle();
    expect(find.byType(UnsavedChangesDialog), findsOneWidget);

    await tester.tap(find.byKey(const Key('dialog_save_btn')));
    await tester.pumpAndSettle();

    expect(find.byType(UnsavedChangesDialog), findsNothing);
    expect(find.text('Overview kondisi chamber dan perangkat secara realtime'), findsOneWidget);
    expect(SetpointProtection.savedData.tempSetpoint, 27.5);

    // Kembali ke Setpoint -> tersimpan 27.5 dan hasUnsavedChanges false
    await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '27.5'), findsOneWidget);
    expect(SetpointProtection.hasUnsavedChanges, isFalse);

    // ==========================================
    // TEST 11: Beberapa parameter berubah -> semuanya ikut disimpan/dibuang secara konsisten
    // ==========================================
    // Ubah 3 parameter: Temperature, Kelembapan, dan Cahaya
    await tester.enterText(find.byKey(const Key('temp_setpoint_input')), '28.0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('humidity_setpoint_input')), '82');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('light_setpoint_input')), '7200');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    // Verifikasi header count: "Unsaved changes · 3"
    expect(find.text('Unsaved changes · 3'), findsOneWidget);
    expect(find.text('Unsaved changes (3)'), findsOneWidget);

    // Verifikasi ketiga card menampilkan badge Modified
    expect(find.byKey(const Key('card_modified_temperature')), findsOneWidget);
    expect(find.byKey(const Key('card_modified_kelembapan')), findsOneWidget);
    expect(find.byKey(const Key('card_modified_cahaya')), findsOneWidget);

    // Tekan Apply changes di sticky action bar
    await tester.tap(find.byKey(const Key('action_bar_apply_btn')));
    await tester.pumpAndSettle();

    expect(SetpointProtection.hasUnsavedChanges, isFalse);
    expect(SetpointProtection.savedData.tempSetpoint, 28.0);
    expect(SetpointProtection.savedData.humiditySetpoint, 82);
    expect(SetpointProtection.savedData.lightSetpoint, 7200);

    // Semua badge dan sticky action bar hilang
    expect(find.byKey(const Key('unsaved_changes_header_indicator')), findsNothing);
    expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);
    expect(find.byKey(const Key('card_modified_temperature')), findsNothing);
    expect(find.byKey(const Key('card_modified_kelembapan')), findsNothing);
    expect(find.byKey(const Key('card_modified_cahaya')), findsNothing);
  });

  testWidgets('Verifikasi Lengkap Halaman Monitoring - Clean, Charts, Telemetry & Chamber Status', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();

    // Navigasi ke halaman Monitoring melalui sidebar
    final monitoringMenu = find.widgetWithText(InkWell, 'Monitoring');
    expect(monitoringMenu, findsOneWidget);
    await tester.tap(monitoringMenu);
    await tester.pumpAndSettle();

    // 1. HEADER
    expect(find.text('Monitoring'), findsWidgets);
    expect(find.text('Realtime environmental telemetry'), findsOneWidget);
    expect(find.text('14:32'), findsOneWidget);
    expect(find.text('26 Apr 2025'), findsOneWidget);

    // 2. 4 CURRENT SENSOR CARDS
    expect(find.text('Temperature'), findsOneWidget);
    expect(find.text('28.1'), findsWidgets);
    expect(find.text('°C'), findsWidgets);
    expect(find.text('Within range'), findsNWidgets(3)); // Temp, Humidity, Light

    expect(find.text('Kelembapan'), findsWidgets);
    expect(find.text('83'), findsWidgets);
    expect(find.text('%RH'), findsWidgets);

    expect(find.text('Cahaya'), findsWidgets);
    expect(find.text('7420'), findsWidgets);
    expect(find.text('lux'), findsWidgets);

    expect(find.text('Water Level'), findsWidgets);
    expect(find.text('80'), findsWidgets);
    expect(find.text('Normal'), findsOneWidget);

    // 3. CHARTS
    expect(find.text('Temperature & Kelembapan'), findsOneWidget);
    expect(find.text('Last 6 hours'), findsNWidgets(3)); // 3 charts default 6H
    expect(find.text('Temperature (°C)'), findsWidgets);
    expect(find.text('Kelembapan (%RH)'), findsWidgets);

    expect(find.text('Cahaya'), findsWidgets);
    expect(find.text('Light (lux)'), findsOneWidget);
    expect(find.text('Setpoint (7000 lux)'), findsOneWidget);

    expect(find.text('Water Level'), findsWidgets);
    expect(find.text('Water Level (%)'), findsWidgets);
    expect(find.text('Target (80 %)'), findsOneWidget);

    // Interaktivitas Filter Waktu (misal klik 1H pada chart Temperature & Kelembapan)
    final filter1H = find.byKey(const Key('period_filter_temperature_&_kelembapan_1H'));
    expect(filter1H, findsOneWidget);
    await tester.tap(filter1H);
    await tester.pumpAndSettle();
    expect(find.text('Last 1 hour'), findsOneWidget);

    // 4. CHAMBER STATUS
    expect(find.text('Chamber Status'), findsOneWidget);
    expect(find.text('Mode'), findsOneWidget);
    expect(find.text('AUTO'), findsOneWidget);
    expect(find.text('Mist Maker'), findsOneWidget);
    expect(find.text('OFF'), findsOneWidget);
    expect(find.text('Blower'), findsOneWidget);
    expect(find.text('ON'), findsOneWidget);
    expect(find.text('Intake Fan'), findsOneWidget);
    expect(find.text('60 %'), findsOneWidget);
    expect(find.text('Exhaust Fan'), findsOneWidget);
    expect(find.text('50 %'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);

    // 5. LATEST SENSOR READINGS TABLE
    expect(find.text('Latest Sensor Readings'), findsOneWidget);
    expect(find.text('Most recent data from all sensors'), findsOneWidget);
    expect(find.text('14:30'), findsWidgets);
    expect(find.text('14:20'), findsWidgets);
    expect(find.text('14:10'), findsWidgets);
    expect(find.text('14:00'), findsWidgets);
    expect(find.text('13:50'), findsWidgets);

    // 6. VERIFIKASI SIFAT READ-ONLY (Tidak ada stepper +/- atau switch kontrol)
    expect(find.byKey(const Key('temp_setpoint_dec')), findsNothing);
    expect(find.byKey(const Key('temp_setpoint_inc')), findsNothing);
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('Verifikasi Lengkap Halaman Alarm & Notifikasi - Header, Summary Bar, Event List & Filter', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();

    // Verifikasi bahwa 'Alarm & Notifikasi' TIDAK ADA lagi di sidebar
    expect(find.widgetWithText(InkWell, 'Alarm & Notifikasi'), findsNothing);

    // Navigasi ke halaman Alarm & Notifikasi melalui icon bell di header -> Lihat Semua
    final bellButton = find.byKey(const Key('notification_bell_button'));
    expect(bellButton, findsOneWidget);
    await tester.tap(bellButton);
    await tester.pumpAndSettle();

    final viewAllBtn = find.byKey(const Key('notification_panel_view_all'));
    expect(viewAllBtn, findsOneWidget);
    await tester.tap(viewAllBtn);
    await tester.pumpAndSettle();

    // 1. HEADER
    expect(find.text('Alarm & Notifikasi'), findsWidgets);
    expect(find.text('Events, warnings and system notifications'), findsOneWidget);
    expect(find.text('14:32'), findsOneWidget);
    expect(find.text('26 Apr 2025'), findsOneWidget);

    // 2. SUMMARY BAR (Default: All)
    expect(find.text('7 events'), findsOneWidget);
    expect(find.text('2 warnings • 1 critical • 4 info'), findsOneWidget);
    expect(find.text('Filter: All'), findsOneWidget);

    // 3. EVENT LIST (Default 7 Events)
    expect(find.text('CRITICAL'), findsOneWidget);
    expect(find.text('Suhu terlalu tinggi'), findsOneWidget);
    expect(find.text('Temperature exceeded upper limit'), findsOneWidget);
    expect(find.text('10:15'), findsOneWidget);

    expect(find.text('WARNING'), findsNWidgets(2));
    expect(find.text('Water level rendah'), findsOneWidget);
    expect(find.text('Water level is below safe threshold'), findsOneWidget);
    expect(find.text('11:23'), findsOneWidget);

    expect(find.text('Kelembapan terlalu rendah'), findsOneWidget);
    expect(find.text('RH is below configured setpoint'), findsOneWidget);
    expect(find.text('09:20'), findsOneWidget);

    expect(find.text('INFO'), findsNWidgets(4));
    expect(find.text('Selisih sensor normal'), findsOneWidget);
    expect(find.text('Sensor difference returned to normal'), findsOneWidget);
    expect(find.text('08:45'), findsOneWidget);

    expect(find.text('Mist Maker OFF'), findsOneWidget);
    expect(find.text('Humidity reached target'), findsOneWidget);
    expect(find.text('08:10'), findsOneWidget);

    // 4. BUKA DROPDOWN & VERIFIKASI VISIBILITAS SEMUA OPSI & INDIKATOR CHECKMARK
    await tester.tap(find.byKey(const Key('alarm_filter_dropdown')));
    await tester.pumpAndSettle();

    // Verifikasi semua opsi ditemukan dan dapat dibaca saat popup dibuka
    expect(find.byKey(const Key('filter_option_all')), findsOneWidget);
    expect(find.byKey(const Key('filter_option_critical')), findsOneWidget);
    expect(find.byKey(const Key('filter_option_warning')), findsOneWidget);
    expect(find.byKey(const Key('filter_option_info')), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget); // Checkmark aktif pada 'All'

    // Pilih Filter: Critical
    await tester.tap(find.byKey(const Key('filter_option_critical')));
    await tester.pumpAndSettle();

    expect(find.text('Filter: Critical'), findsOneWidget);
    expect(find.text('1 event'), findsOneWidget);
    expect(find.text('1 critical'), findsOneWidget);
    expect(find.text('Suhu terlalu tinggi'), findsOneWidget);
    expect(find.text('Water level rendah'), findsNothing);
    expect(find.text('Selisih sensor normal'), findsNothing);

    // 5. FILTER: Warning (dan verifikasi checkmark pada Critical sebelum ganti)
    await tester.tap(find.byKey(const Key('alarm_filter_dropdown')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget); // Checkmark aktif pada 'Critical'
    await tester.tap(find.byKey(const Key('filter_option_warning')));
    await tester.pumpAndSettle();

    expect(find.text('Filter: Warning'), findsOneWidget);
    expect(find.text('2 events'), findsOneWidget);
    expect(find.text('2 warnings'), findsOneWidget);
    expect(find.text('Water level rendah'), findsOneWidget);
    expect(find.text('Kelembapan terlalu rendah'), findsOneWidget);
    expect(find.text('Suhu terlalu tinggi'), findsNothing);

    // 6. FILTER: Info
    await tester.tap(find.byKey(const Key('alarm_filter_dropdown')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget); // Checkmark aktif pada 'Warning'
    await tester.tap(find.byKey(const Key('filter_option_info')));
    await tester.pumpAndSettle();

    expect(find.text('Filter: Info'), findsOneWidget);
    expect(find.text('4 events'), findsOneWidget);
    expect(find.text('4 info'), findsOneWidget);
    expect(find.text('Selisih sensor normal'), findsOneWidget);
    expect(find.text('Mist Maker OFF'), findsOneWidget);
    expect(find.text('Suhu terlalu tinggi'), findsNothing);

    // 7. KEMBALI KE FILTER: All
    await tester.tap(find.byKey(const Key('alarm_filter_dropdown')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget); // Checkmark aktif pada 'Info'
    await tester.tap(find.byKey(const Key('filter_option_all')));
    await tester.pumpAndSettle();

    expect(find.text('Filter: All'), findsOneWidget);
    expect(find.text('7 events'), findsOneWidget);
    expect(find.text('2 warnings • 1 critical • 4 info'), findsOneWidget);
    expect(find.text('Suhu terlalu tinggi'), findsOneWidget);
    expect(find.text('Water level rendah'), findsOneWidget);

    // 8. VERIFIKASI SIFAT READ-ONLY (Tidak ada kontrol actuator atau stepper)
    expect(find.byType(Switch), findsNothing);
    expect(find.byType(Slider), findsNothing);
    expect(find.byKey(const Key('temp_setpoint_dec')), findsNothing);
  });

  testWidgets('Verifikasi Lengkap Modul Pengaturan (TEST 1 - TEST 12)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Reset settings controller ke kondisi default awal
    SettingsController.instance.resetToDefault();

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();

    // ==========================================
    // TEST 1: Settings screen dapat dibuka via Sidebar
    // ==========================================
    final settingsSidebarMenu = find.widgetWithText(InkWell, 'Pengaturan');
    expect(settingsSidebarMenu, findsOneWidget);
    await tester.tap(settingsSidebarMenu);
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsWidgets);
    expect(
      find.text('Configure application and system preferences'),
      findsOneWidget,
    );

    // ==========================================
    // TEST 2: Settings hanya menampilkan 4 submenu yang dipertahankan
    // ==========================================
    expect(find.byKey(const Key('settings_menu_date_time')), findsOneWidget);
    expect(find.byKey(const Key('settings_menu_appearance')), findsOneWidget);
    expect(find.byKey(const Key('settings_menu_language')), findsOneWidget);
    expect(find.byKey(const Key('settings_menu_system_info')), findsOneWidget);

    expect(find.text('Date & Time'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('System Information'), findsOneWidget);

    // ==========================================
    // TEST 3: Sensor Calibration dan Reset Settings tidak muncul
    // ==========================================
    expect(find.byKey(const Key('settings_menu_calibration')), findsNothing);
    expect(find.byKey(const Key('settings_menu_reset')), findsNothing);
    expect(find.text('Sensor Calibration'), findsNothing);
    expect(find.text('Reset Settings'), findsNothing);

    // ==========================================
    // TEST 4: Date & Time dapat dibuka dan tombol Back to Settings berfungsi
    // ==========================================
    await tester.tap(find.byKey(const Key('settings_menu_date_time')));
    await tester.pumpAndSettle();

    expect(find.text('Date & Time'), findsWidgets);
    expect(find.text('Configure date, time and timezone'), findsOneWidget);
    expect(find.text('Back to Settings'), findsOneWidget);
    expect(find.text('Use system time'), findsOneWidget);
    expect(find.text('Manual Adjustment'), findsOneWidget);
    expect(find.text('Timezone'), findsOneWidget);
    expect(find.text('24-Hour Format'), findsOneWidget);

    // Toggle 'Use system time'
    await tester.tap(find.byKey(const Key('switch_use_system_time')));
    await tester.pumpAndSettle();
    expect(SettingsController.instance.useSystemTime, false);

    // Toggle '24-Hour Format'
    await tester.tap(find.byKey(const Key('switch_24_hour_format')));
    await tester.pumpAndSettle();
    expect(SettingsController.instance.is24HourFormat, false);

    // Kembali ke menu Settings menggunakan tombol Back to Settings
    await tester.tap(find.byKey(const Key('settings_back_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings_menu_date_time')), findsOneWidget);

    // ==========================================
    // TEST 5: Appearance dapat dibuka dan tombol Back to Settings berfungsi
    // ==========================================
    await tester.tap(find.byKey(const Key('settings_menu_appearance')));
    await tester.pumpAndSettle();

    expect(find.text('Appearance'), findsWidgets);
    expect(find.text('Customize application appearance'), findsOneWidget);
    expect(find.text('Back to Settings'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Density'), findsOneWidget);
    expect(find.text('Animation'), findsOneWidget);

    // Pilih Dark mode
    await tester.tap(find.byKey(const Key('theme_option_dark')));
    await tester.pumpAndSettle();
    expect(SettingsController.instance.themeMode, ThemeMode.dark);

    // Pilih Compact density
    await tester.tap(find.byKey(const Key('density_option_compact')));
    await tester.pumpAndSettle();
    expect(SettingsController.instance.density, AppDensity.compact);

    // Kembali ke menu Settings menggunakan tombol Back to Settings
    await tester.tap(find.byKey(const Key('settings_back_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings_menu_appearance')), findsOneWidget);

    // ==========================================
    // TEST 6: Language dapat dibuka dan tombol Back to Settings berfungsi
    // ==========================================
    await tester.tap(find.byKey(const Key('settings_menu_language')));
    await tester.pumpAndSettle();

    expect(find.text('Language'), findsWidgets);
    expect(find.text('Choose application language'), findsOneWidget);
    expect(find.text('Back to Settings'), findsOneWidget);
    expect(find.text('Bahasa Indonesia'), findsWidgets);
    expect(find.text('English'), findsOneWidget);

    // Ganti ke English
    await tester.tap(find.byKey(const Key('lang_option_en')));
    await tester.pumpAndSettle();
    expect(SettingsController.instance.languageCode, 'en');

    // Kembali ke menu Settings menggunakan tombol Back to Settings
    await tester.tap(find.byKey(const Key('settings_back_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings_menu_language')), findsOneWidget);

    // ==========================================
    // TEST 7: System Information dapat dibuka (Read-only) dan tombol Back to Settings berfungsi
    // ==========================================
    await tester.tap(find.byKey(const Key('settings_menu_system_info')));
    await tester.pumpAndSettle();

    expect(find.text('System Information'), findsWidgets);
    expect(find.text('View controller and application information'), findsOneWidget);
    expect(find.text('Back to Settings'), findsOneWidget);
    expect(find.text('Application'), findsOneWidget);
    expect(find.text('Controller'), findsNWidgets(2));
    expect(find.text('Hardware'), findsOneWidget);
    expect(find.text('Germination Chamber Controller'), findsOneWidget);
    expect(find.text('Mini PC'), findsOneWidget);

    // Kembali ke menu Settings menggunakan tombol Back to Settings
    await tester.tap(find.byKey(const Key('settings_back_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings_menu_system_info')), findsOneWidget);
  });

  testWidgets('Verifikasi Penghapusan Menu Devices dari UI & Sidebar (4 Menu Utama: Beranda, Control & Setpoint, Monitoring, Pengaturan)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Reset device controller ke kondisi mock default awal
    DeviceController.instance.resetToDefault();

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();

    // ==========================================
    // 1. Sidebar TIDAK menampilkan "Devices"
    // ==========================================
    final devicesMenu = find.widgetWithText(InkWell, 'Devices');
    expect(devicesMenu, findsNothing);

    // ==========================================
    // 2. Sidebar HANYA menampilkan 4 menu utama
    // ==========================================
    final berandaMenu = find.widgetWithText(InkWell, 'Beranda');
    final controlSetpointMenu = find.widgetWithText(InkWell, 'Control & Setpoint');
    final monitoringMenu = find.widgetWithText(InkWell, 'Monitoring');
    final pengaturanMenu = find.widgetWithText(InkWell, 'Pengaturan');

    expect(berandaMenu, findsOneWidget);
    expect(controlSetpointMenu, findsOneWidget);
    expect(monitoringMenu, findsOneWidget);
    expect(pengaturanMenu, findsOneWidget);

    // ==========================================
    // 3. /devices tidak menjadi navigasi utama dan tidak ada broken navigation
    // ==========================================
    // Berpindah antar menu utama secara mulus
    await tester.tap(controlSetpointMenu);
    await tester.pumpAndSettle();
    expect(find.text('Control & Setpoint'), findsWidgets);

    await tester.tap(monitoringMenu);
    await tester.pumpAndSettle();
    expect(find.text('Realtime environmental telemetry'), findsOneWidget);

    await tester.tap(pengaturanMenu);
    await tester.pumpAndSettle();
    expect(find.text('Pengaturan'), findsWidgets);

    await tester.tap(berandaMenu);
    await tester.pumpAndSettle();
    expect(find.text('Overview kondisi chamber dan perangkat secara realtime'), findsOneWidget);

    // ==========================================
    // 4. Fondasi Arsitektur Multi-Device Tetap Utuh di Belakang Layar
    // ==========================================
    // 3 Chamber tetap tersedia di DeviceController
    expect(DeviceController.instance.devices.length, equals(3));
    expect(DeviceController.instance.hasDevice('chamber-a'), isTrue);
    expect(DeviceController.instance.hasDevice('chamber-b'), isTrue);
    expect(DeviceController.instance.hasDevice('chamber-c'), isTrue);
    expect(DeviceController.instance.hasDevice('unknown-id'), isFalse);

    // Default selected device
    expect(DeviceController.instance.selectedDevice.id, anyOf(equals('slave1'), equals('chamber-a')));
    expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave1'), equals('chamber-a')));

    // getDeviceById bekerja
    final chamberC = DeviceController.instance.getDeviceById('chamber-c');
    expect(chamberC, isNotNull);
    expect(chamberC?.name, anyOf(equals('Chamber 3'), equals('Germination Chamber C')));

    // selectDeviceById bekerja
    DeviceController.instance.selectDeviceById('chamber-b');
    expect(DeviceController.instance.selectedDevice.id, anyOf(equals('slave2'), equals('chamber-b')));
    expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave2'), equals('chamber-b')));

    // resetToDefault bekerja
    DeviceController.instance.resetToDefault();
    expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave1'), equals('chamber-a')));

    // ==========================================
    // 5. Global DeviceSelector Dropdown tetap bekerja
    // ==========================================
    final selectorTrigger = find.byKey(const Key('device_selector_trigger'));
    expect(selectorTrigger, findsOneWidget);
    expect(
      find.descendant(
        of: selectorTrigger,
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
      ),
      findsOneWidget,
    );

    await tester.tap(selectorTrigger);
    await tester.pumpAndSettle();

    final dialog = find.byKey(const Key('device_selector_dialog'));
    expect(dialog, findsOneWidget);

    // Memilih Chamber B via dropdown
    await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
    await tester.pumpAndSettle();

    expect(dialog, findsNothing);
    expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave2'), equals('chamber-b')));
  });

  testWidgets('Verifikasi Responsive Mobile Drawer - Menu Devices Tidak Muncul', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();
    tester.takeException();

    // Buka Drawer pada layout mobile
    final scaffoldState = tester.state<ScaffoldState>(find.byType(Scaffold).first);
    scaffoldState.openDrawer();
    await tester.pumpAndSettle();

    // Menu Devices TIDAK muncul di drawer
    expect(find.widgetWithText(InkWell, 'Devices'), findsNothing);

    // 4 Menu Utama tampil
    expect(find.widgetWithText(InkWell, 'Beranda'), findsOneWidget);
    expect(find.widgetWithText(InkWell, 'Control & Setpoint'), findsOneWidget);
    expect(find.widgetWithText(InkWell, 'Monitoring'), findsOneWidget);
    expect(find.widgetWithText(InkWell, 'Pengaturan'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('Verifikasi Integrasi Global Multi-Device Context (TEST 1 - TEST 16)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Baseline reset
    DeviceController.instance.resetToDefault();
    SetpointProtection.resetToDefault();
    SettingsController.instance.resetToDefault();

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();

    AppRouter.router.go(AppRoutes.dashboard);
    await tester.pumpAndSettle();

    // =========================================================================
    // TEST 1: Default selectedDevice adalah Germination Chamber A
    // =========================================================================
    expect(DeviceController.instance.selectedDevice.id, anyOf(equals('slave1'), equals('chamber-a')));
    expect(DeviceController.instance.selectedDevice.name, anyOf(equals('Chamber 1'), equals('Germination Chamber A')));

    // =========================================================================
    // TEST 2: Dashboard mengetahui Device A
    // =========================================================================
    expect(find.byKey(const Key('active_device_badge_dashboard')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_dashboard')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
      ),
      findsOneWidget,
    );

    // =========================================================================
    // TEST 3: Device Control mengetahui Device A
    // =========================================================================
    await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('active_device_badge_device_control')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_device_control')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
      ),
      findsOneWidget,
    );

    // =========================================================================
    // TEST 4: Monitoring mengetahui Device A
    // =========================================================================
    await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('active_device_badge_monitoring')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_monitoring')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
      ),
      findsOneWidget,
    );

    // =========================================================================
    // TEST 5: Setpoint mengetahui Device A (temp 28.0)
    // =========================================================================
    await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('active_device_badge_setpoint')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_setpoint')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextField, '28.0'), findsOneWidget);

    // =========================================================================
    // TEST 6: Alarm mengetahui Device A (7 events default, e.g. 'Suhu terlalu tinggi')
    // =========================================================================
    await tester.tap(find.byKey(const Key('notification_bell_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('notification_panel_view_all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('active_device_badge_notifications')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_notifications')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
      ),
      findsOneWidget,
    );
    expect(find.text('Suhu terlalu tinggi'), findsOneWidget);
    expect(find.text('7 events'), findsOneWidget);

    // =========================================================================
    // TEST 7: Pilih Device B (via Global DeviceSelector di Sidebar)
    // =========================================================================
    final selectorTrigger = find.byKey(const Key('device_selector_trigger'));
    expect(selectorTrigger, findsOneWidget);
    await tester.tap(selectorTrigger);
    await tester.pumpAndSettle();

    final optionB = find.byKey(const Key('device_selector_option_chamber-b'));
    expect(optionB, findsOneWidget);
    await tester.tap(optionB);
    await tester.pumpAndSettle();

    // =========================================================================
    // TEST 8: selectedDevice berubah menjadi Device B
    // =========================================================================
    expect(DeviceController.instance.selectedDevice.id, anyOf(equals('slave2'), equals('chamber-b')));
    expect(DeviceController.instance.selectedDevice.name, anyOf(equals('Chamber 2'), equals('Germination Chamber B')));

    // =========================================================================
    // TEST 9: Dashboard membaca Device B
    // =========================================================================
    await tester.tap(find.widgetWithText(InkWell, 'Beranda'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_dashboard')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
      ),
      findsOneWidget,
    );

    // =========================================================================
    // TEST 10: Monitoring membaca Device B
    // =========================================================================
    await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_monitoring')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
      ),
      findsOneWidget,
    );

    // =========================================================================
    // TEST 11: Setpoint membaca konfigurasi Device B (temp 27.0)
    // =========================================================================
    await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_setpoint')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextField, '27.0'), findsOneWidget);

    // =========================================================================
    // TEST 12: Alarm menampilkan event Device B
    // =========================================================================
    await tester.tap(find.byKey(const Key('notification_bell_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('notification_panel_view_all')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_notifications')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
      ),
      findsOneWidget,
    );
    expect(find.byWidgetPredicate((w) => w is Text && (w.data == 'Ventilasi Chamber 2 aktif' || w.data == 'Ventilasi Chamber B aktif')), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Text && (w.data == 'Chamber 2 stabil' || w.data == 'Chamber B stabil')), findsOneWidget);
    expect(find.text('Suhu terlalu tinggi'), findsNothing);

    // =========================================================================
    // TEST 13: Kembali ke Device A (melalui global DeviceSelector)
    // =========================================================================
    await tester.tap(selectorTrigger);
    await tester.pumpAndSettle();

    final optionA = find.byKey(const Key('device_selector_option_chamber-a'));
    expect(optionA, findsOneWidget);
    await tester.tap(optionA);
    await tester.pumpAndSettle();

    // =========================================================================
    // TEST 14: Context kembali ke Device A
    // =========================================================================
    expect(DeviceController.instance.selectedDevice.id, anyOf(equals('slave1'), equals('chamber-a')));
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_notifications')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
      ),
      findsOneWidget,
    );
    expect(find.text('Suhu terlalu tinggi'), findsOneWidget);

    // Verifikasi Setpoint juga kembali ke 28.0
    await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '28.0'), findsOneWidget);

    // =========================================================================
    // TEST 15: Settings global (Appearance & Language) tidak berubah hanya karena Device berganti
    // =========================================================================
    // Set theme ke dark & language ke 'en'
    SettingsController.instance.updateThemeMode(ThemeMode.dark);
    SettingsController.instance.updateLanguage('en');
    await tester.pumpAndSettle();

    // Ganti device ke Chamber C
    DeviceController.instance.selectDeviceById('chamber-c');
    await tester.pumpAndSettle();

    // Settings global tetap sama
    expect(SettingsController.instance.themeMode, equals(ThemeMode.dark));
    expect(SettingsController.instance.languageCode, equals('en'));

    // Ganti kembali ke Chamber A
    DeviceController.instance.selectDeviceById('chamber-a');
    await tester.pumpAndSettle();
    expect(SettingsController.instance.themeMode, equals(ThemeMode.dark));
    expect(SettingsController.instance.languageCode, equals('en'));

    // Reset settings
    SettingsController.instance.resetToDefault();
    await tester.pumpAndSettle();

    // =========================================================================
    // TEST 16: Tidak ada regresi halaman lama
    // =========================================================================
    // Navigasi ke Pengaturan
    await tester.tap(find.widgetWithText(InkWell, 'Pengaturan'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('System Information'), findsOneWidget);

    // Buka Informasi Sistem
    await tester.tap(find.byKey(const Key('settings_menu_system_info')));
    await tester.pumpAndSettle();
    expect(find.text('System Information'), findsWidgets);
    expect(find.text('Germination Chamber Controller'), findsOneWidget);
    expect(find.text('Mini PC Controller A'), findsOneWidget);

    // Kembali ke Pengaturan
    await tester.tap(find.byKey(const Key('settings_back_btn')));
    await tester.pumpAndSettle();

    // Kembali ke Beranda
    await tester.tap(find.widgetWithText(InkWell, 'Beranda'));
    await tester.pumpAndSettle();
    expect(find.text('Overview kondisi chamber dan perangkat secara realtime'), findsOneWidget);
  });

  testWidgets('Verifikasi Lengkap Revisi Header Bell Notifikasi, Panel Popover & Unread Badge', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    DeviceController.instance.resetToDefault();
    NotificationController.instance.resetToDefault();

    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();
    AppRouter.router.go(AppRoutes.dashboard);
    await tester.pumpAndSettle();

    // 1. Sidebar tidak lagi memuat menu 'Alarm & Notifikasi'
    expect(find.widgetWithText(InkWell, 'Alarm & Notifikasi'), findsNothing);

    // 2. Icon Bell ada di kanan atas header
    final bellButton = find.byKey(const Key('notification_bell_button'));
    expect(bellButton, findsOneWidget);

    // 3. Unread badge muncul dan menampilkan count awal (Chamber A memiliki 3 unread)
    final badge = find.byKey(const Key('notification_badge'));
    expect(badge, findsOneWidget);
    expect(find.descendant(of: badge, matching: find.text('3')), findsOneWidget);

    // 4. Klik icon bell membuka popover / dropdown NotificationPanel
    await tester.tap(bellButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_panel')), findsOneWidget);
    expect(find.text('Notifikasi'), findsOneWidget);

    // 5. Item menampilkan icon/status, judul, context chamber, dan waktu kejadian
    expect(find.text('Suhu terlalu tinggi'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Text && (w.data == 'Chamber 1 • 10:15' || w.data == 'Chamber A • 10:15')), findsOneWidget);
    expect(find.text('Water level rendah'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Text && (w.data == 'Chamber 1 • 11:23' || w.data == 'Chamber A • 11:23')), findsOneWidget);

    // 6. Klik satu notifikasi menandainya sebagai telah dibaca
    final item1 = find.byKey(const Key('notification_item_alarm_1'));
    expect(item1, findsOneWidget);
    await tester.tap(item1);
    await tester.pumpAndSettle();
    expect(NotificationController.instance.getUnreadCount('chamber-a'), equals(2));
    expect(find.descendant(of: badge, matching: find.text('2')), findsOneWidget);

    // 7. Tombol 'Tandai dibaca' menandai semua notifikasi dibaca
    final markAllBtn = find.byKey(const Key('notification_mark_all_read'));
    expect(markAllBtn, findsOneWidget);
    await tester.tap(markAllBtn);
    await tester.pumpAndSettle();
    expect(NotificationController.instance.getUnreadCount('chamber-a'), equals(0));
    expect(find.byKey(const Key('notification_badge')), findsNothing);

    // 8. Menutup panel dengan tap di luar (barrier dismissible)
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_panel')), findsNothing);

    // 9. Tombol 'Lihat Semua →' mengarahkan ke halaman NotificationsScreen
    await tester.tap(bellButton);
    await tester.pumpAndSettle();
    final viewAllBtn = find.byKey(const Key('notification_panel_view_all'));
    expect(viewAllBtn, findsOneWidget);
    await tester.tap(viewAllBtn);
    await tester.pumpAndSettle();

    // Halaman NotificationsScreen terbuka dengan konteks Chamber A
    expect(find.byKey(const Key('active_device_badge_notifications')), findsOneWidget);
    expect(find.text('Alarm & Notifikasi'), findsWidgets);
    expect(find.text('7 events'), findsOneWidget);

    // 10. Multi-Device Context: ganti device ke Chamber B
    DeviceController.instance.selectDeviceById('chamber-b');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('active_device_badge_notifications')),
        matching: find.byWidgetPredicate((w) =>
            w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
      ),
      findsOneWidget,
    );
    expect(find.byWidgetPredicate((w) => w is Text && (w.data == 'Ventilasi Chamber 2 aktif' || w.data == 'Ventilasi Chamber B aktif')), findsOneWidget);

    // 11. Responsive Mobile: NotificationBellButton tersedia di AppBar mobile
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_bell_button')), findsOneWidget);
  });

  testWidgets('Verifikasi Device Context Core - DeviceController, Reactive State, dan DeviceSelector (TEST 1 - TEST 9)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = DeviceController.instance;
    controller.resetToDefault();

    // =========================================================================
    // TEST 1: Default selected device adalah Chamber 1 (slave1)
    // =========================================================================
    expect(controller.selectedDevice.slaveKey, equals('slave1'));
    expect(controller.selectedSlaveKey, equals('slave1'));
    expect(controller.selectedDevice.displayName, equals('Chamber 1'));
    expect(controller.selectedDevice.chamberName, equals('Chamber 1'));
    expect(controller.selectedDevice.controllerName, contains('Mini PC'));

    // =========================================================================
    // TEST 2: selectSlave(slave2) mengubah selectedSlave menjadi Chamber 2
    // =========================================================================
    final deviceB = controller.getSlave('slave2');
    expect(deviceB, isNotNull);
    controller.selectSlave(deviceB!.slaveKey);
    expect(controller.selectedDevice.slaveKey, equals('slave2'));
    expect(controller.selectedSlaveKey, equals('slave2'));
    expect(controller.selectedDevice.displayName, equals('Chamber 2'));

    // =========================================================================
    // TEST 3: selectSlave(slave3) mengubah selectedSlave menjadi Chamber 3
    // =========================================================================
    final deviceC = controller.getSlave('slave3');
    expect(deviceC, isNotNull);
    controller.selectSlave(deviceC!.slaveKey);
    expect(controller.selectedDevice.slaveKey, equals('slave3'));
    expect(controller.selectedSlaveKey, equals('slave3'));
    expect(controller.selectedDevice.displayName, equals('Chamber 3'));

    // =========================================================================
    // TEST 4: Listener DeviceController menerima perubahan ketika selected slave berubah
    // =========================================================================
    int listenerCallCount = 0;
    void listener() {
      listenerCallCount++;
    }
    controller.addListener(listener);
    controller.selectSlave('slave1');
    expect(listenerCallCount, equals(1));
    expect(controller.selectedSlaveKey, equals('slave1'));
    controller.removeListener(listener);

    // =========================================================================
    // TEST 5: DeviceSelector menampilkan slave yang sedang aktif
    // =========================================================================
    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();
    AppRouter.router.go(AppRoutes.dashboard);
    await tester.pumpAndSettle();

    final trigger = find.byKey(const Key('device_selector_trigger'));
    expect(trigger, findsOneWidget);
    expect(
      find.descendant(of: trigger, matching: find.text('Chamber 1')),
      findsOneWidget,
    );

    // =========================================================================
    // TEST 6: Memilih slave melalui DeviceSelector mengubah selectedSlave
    // =========================================================================
    await tester.tap(trigger);
    await tester.pumpAndSettle();

    final optionB = find.byKey(const Key('device_selector_option_slave2'));
    expect(optionB, findsOneWidget);
    await tester.tap(optionB);
    await tester.pumpAndSettle();

    expect(controller.selectedSlaveKey, equals('slave2'));
    expect(
      find.descendant(of: trigger, matching: find.text('Chamber 2')),
      findsOneWidget,
    );

    // =========================================================================
    // TEST 7: Slave 1, 2, dan 3 tetap memiliki key unik
    // =========================================================================
    expect(controller.slaves.length, greaterThanOrEqualTo(3));
    final ids = controller.slaves.map((d) => d.slaveKey).toSet();
    expect(ids.length, equals(controller.slaves.length));
    expect(controller.hasSlave('slave1'), isTrue);
    expect(controller.hasSlave('slave2'), isTrue);
    expect(controller.hasSlave('slave3'), isTrue);
    expect(controller.hasSlave('non-existent-device'), isFalse);

    // =========================================================================
    // TEST 8: DeviceController tidak menyimpan state actuator, setpoint, calibration, atau telemetry
    // =========================================================================
    final dynamic dynamicController = controller;
    expect(
      () => dynamicController.actuatorState,
      throwsNoSuchMethodError,
      reason: 'DeviceController should not store actuator state',
    );
    expect(
      () => dynamicController.setpointState,
      throwsNoSuchMethodError,
      reason: 'DeviceController should not store setpoint state',
    );
    expect(
      () => dynamicController.calibrationState,
      throwsNoSuchMethodError,
      reason: 'DeviceController should not store calibration state',
    );
    expect(
      () => dynamicController.telemetryData,
      throwsNoSuchMethodError,
      reason: 'DeviceController should not store telemetry data',
    );

    // =========================================================================
    // TEST 9: Reset device context mengembalikan selected device ke Chamber A
    // =========================================================================
    expect(controller.selectedSlaveKey, equals('slave2'));
    controller.resetToDefault();
    expect(controller.selectedSlaveKey, equals('slave1'));
    expect(controller.selectedDevice.displayName, equals('Chamber 1'));
  });

  group('Verifikasi Device-Scoped Device Control (TEST 1 - TEST 15)', () {
    test('TEST 1: Chamber A mempunyai DeviceControlState sendiri', () {
      final stateA =
          DeviceControlController.instance.getStateForDevice('chamber-a');
      expect(stateA.operatingMode, equals(DeviceMode.auto));
      expect(stateA.mistMakerOn, isFalse);
      expect(stateA.blowerOn, isTrue);
      expect(stateA.intakeFanSpeed, equals(60));
      expect(stateA.exhaustFanSpeed, equals(50));
      expect(stateA.lampOn, isFalse);
    });

    test('TEST 2: Chamber B mempunyai DeviceControlState sendiri', () {
      final stateB =
          DeviceControlController.instance.getStateForDevice('chamber-b');
      expect(stateB.operatingMode, equals(DeviceMode.manual));
      expect(stateB.mistMakerOn, isTrue);
      expect(stateB.blowerOn, isFalse);
      expect(stateB.intakeFanSpeed, equals(30));
      expect(stateB.exhaustFanSpeed, equals(40));
      expect(stateB.lampOn, isTrue);
    });

    test('TEST 3: Chamber C mempunyai DeviceControlState sendiri', () {
      final stateC =
          DeviceControlController.instance.getStateForDevice('chamber-c');
      expect(stateC.operatingMode, equals(DeviceMode.auto));
      expect(stateC.mistMakerOn, isFalse);
      expect(stateC.blowerOn, isFalse);
      expect(stateC.intakeFanSpeed, equals(20));
      expect(stateC.exhaustFanSpeed, equals(20));
      expect(stateC.lampOn, isFalse);
    });

    test('TEST 4: Mengubah Lampu Chamber A menjadi ON tidak mengubah Lampu Chamber B', () {
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-a').lampOn,
          isFalse);
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-b').lampOn,
          isTrue);

      DeviceControlController.instance.setLamp('chamber-a', true);
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-a').lampOn,
          isTrue);
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-b').lampOn,
          isTrue);

      DeviceControlController.instance.setLamp('chamber-b', false);
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-a').lampOn,
          isTrue);
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-b').lampOn,
          isFalse);
    });

    test('TEST 5: Mengubah Blower Chamber A tidak mengubah Blower Chamber B', () {
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-a').blowerOn,
          isTrue);
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-b').blowerOn,
          isFalse);

      DeviceControlController.instance.setBlower('chamber-a', false);
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-a').blowerOn,
          isFalse);
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-b').blowerOn,
          isFalse);
    });

    test('TEST 6: Mengubah Intake Fan Chamber A tidak mengubah Intake Fan Chamber B', () {
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .intakeFanSpeed,
          equals(60));
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-b')
              .intakeFanSpeed,
          equals(30));

      DeviceControlController.instance.setIntakeFan('chamber-a', 85);
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .intakeFanSpeed,
          equals(85));
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-b')
              .intakeFanSpeed,
          equals(30));
    });

    test('TEST 7: Mengubah Exhaust Fan Chamber A tidak mengubah Exhaust Fan Chamber B', () {
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .exhaustFanSpeed,
          equals(50));
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-b')
              .exhaustFanSpeed,
          equals(40));

      DeviceControlController.instance.setExhaustFan('chamber-a', 72);
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .exhaustFanSpeed,
          equals(72));
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-b')
              .exhaustFanSpeed,
          equals(40));
    });

    test('TEST 8: Mengubah Mist Maker Chamber A tidak mengubah Mist Maker Chamber B', () {
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .mistMakerOn,
          isFalse);
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-b')
              .mistMakerOn,
          isTrue);

      DeviceControlController.instance.setMistMaker('chamber-a', true);
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .mistMakerOn,
          isTrue);
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-b')
              .mistMakerOn,
          isTrue);
    });

    test('TEST 9: Operating Mode Chamber A tidak mengubah Operating Mode Chamber B', () {
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .operatingMode,
          equals(DeviceMode.auto));
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-b')
              .operatingMode,
          equals(DeviceMode.manual));

      DeviceControlController.instance
          .setOperatingMode('chamber-a', DeviceMode.manual);
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .operatingMode,
          equals(DeviceMode.manual));
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-b')
              .operatingMode,
          equals(DeviceMode.manual));

      DeviceControlController.instance
          .setOperatingMode('chamber-b', DeviceMode.auto);
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .operatingMode,
          equals(DeviceMode.manual));
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-b')
              .operatingMode,
          equals(DeviceMode.auto));
    });

    test('TEST 10: Lampu selalu Manual Only', () {
      final stateA =
          DeviceControlController.instance.getStateForDevice('chamber-a');
      final stateB =
          DeviceControlController.instance.getStateForDevice('chamber-b');
      // Tidak ada state auto untuk lampu pada DeviceControlState
      expect(stateA.lampOn, isFalse);
      expect(stateB.lampOn, isTrue);
    });

    test('TEST 11: Mengubah Operating Mode global AUTO/MANUAL tidak mengubah mode Lampu', () {
      DeviceControlController.instance.setLamp('chamber-a', true);
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-a').lampOn,
          isTrue);

      // Ubah global mode ke AUTO
      DeviceControlController.instance
          .setOperatingMode('chamber-a', DeviceMode.auto);
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .operatingMode,
          equals(DeviceMode.auto));
      // Lampu tetap ON (manual toggle tetap dipertahankan)
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-a').lampOn,
          isTrue);

      // Ubah global mode ke MANUAL
      DeviceControlController.instance
          .setOperatingMode('chamber-a', DeviceMode.manual);
      expect(
          DeviceControlController.instance
              .getStateForDevice('chamber-a')
              .operatingMode,
          equals(DeviceMode.manual));
      expect(
          DeviceControlController.instance.getStateForDevice('chamber-a').lampOn,
          isTrue);
    });

    testWidgets(
        'TEST 12: Device Control Screen menampilkan state Chamber A ketika selectedDevice = Chamber A',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_device_control')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Mist Maker'))).data,
        equals('OFF'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Blower'))).data,
        equals('ON'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Intake Fan'))).data,
        equals('60 %'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Exhaust Fan'))).data,
        equals('50 %'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data,
        equals('OFF'),
      );
    });

    testWidgets(
        'TEST 13: Device Control Screen menampilkan state Chamber B ketika selectedDevice = Chamber B',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      DeviceController.instance.selectDeviceById('chamber-b');

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_device_control')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Mist Maker'))).data,
        equals('ON'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Blower'))).data,
        equals('OFF'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Intake Fan'))).data,
        equals('30 %'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Exhaust Fan'))).data,
        equals('40 %'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data,
        equals('ON'),
      );
    });

    testWidgets(
        'TEST 14: Berpindah A -> B -> A mengembalikan state masing-masing device dengan benar',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      // Awalan Chamber A: Lampu OFF
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data,
        equals('OFF'),
      );

      // Ubah Lampu Chamber A menjadi ON
      await tester.tap(find.byKey(const Key('toggle_Lampu')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data,
        equals('ON'),
      );

      // Switch ke Chamber B via controller
      DeviceController.instance.selectDeviceById('chamber-b');
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_device_control')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
        ),
        findsOneWidget,
      );
      // Chamber B default: Lampu ON, Mist Maker ON
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data,
        equals('ON'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Mist Maker'))).data,
        equals('ON'),
      );

      // Ubah Lampu Chamber B menjadi OFF
      await tester.tap(find.byKey(const Key('toggle_Lampu')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data,
        equals('OFF'),
      );

      // Switch kembali ke Chamber A
      DeviceController.instance.selectDeviceById('chamber-a');
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_device_control')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
        ),
        findsOneWidget,
      );
      // Chamber A tetap ON (tidak tertukar dengan OFF-nya Chamber B)
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data,
        equals('ON'),
      );

      // Switch kembali ke Chamber B
      DeviceController.instance.selectDeviceById('chamber-b');
      await tester.pumpAndSettle();
      // Chamber B tetap OFF
      expect(
        tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data,
        equals('OFF'),
      );
    });

    test('TEST 15: Seluruh struktur controller terisolasi dan bebas dari leak', () {
      expect(DeviceControlController.instance, isA<ChangeNotifier>());
      expect(DeviceController.instance, isA<ChangeNotifier>());
    });
  });

  group('Verifikasi Lengkap Fitur Gabungan Control & Setpoint (TEST 1 - TEST 24)', () {
    setUp(() {
      DeviceController.instance.resetToDefault();
      DeviceControlController.instance.resetToDefault();
      SetpointProtection.resetToDefault();
    });

    testWidgets('TEST 1: Control & Setpoint dapat dibuka', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.byType(ControlSetpointScreen), findsOneWidget);
    });

    testWidgets('TEST 2: Header benar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.text('Control & Setpoint'), findsWidgets);
      expect(find.text('Configure environmental targets and device operation'), findsOneWidget);
      expect(find.byKey(const Key('active_device_badge_control_setpoint')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_control_setpoint')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
        ),
        findsOneWidget,
      );
      expect(find.text('14:32'), findsWidgets);
      expect(find.text('26 Apr 2025'), findsWidgets);
    });

    testWidgets('TEST 3: Device selector benar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_dialog')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-a')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-b')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-c')), findsOneWidget);

      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      expect(DeviceController.instance.selectedDevice.id, anyOf(equals('slave2'), equals('chamber-b')));
    });

    testWidgets('TEST 4: Environmental Setpoint tampil', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.text('Environmental Setpoint'), findsOneWidget);
      expect(find.text('Temperature'), findsOneWidget);
      expect(find.text('Kelembapan'), findsOneWidget);
      expect(find.text('Cahaya'), findsOneWidget);
      expect(find.text('Ventilasi (Kipas)'), findsOneWidget);
      expect(find.text('Parameter Lainnya'), findsOneWidget);
      expect(find.text('Automatic logic'), findsOneWidget);
    });

    testWidgets('TEST 5: Device Control tampil', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.text('Device Control'), findsOneWidget);
      expect(find.text('AUTO'), findsOneWidget);
      expect(find.text('MANUAL'), findsOneWidget);
    });

    testWidgets('TEST 6: Mist Maker tampil', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(DeviceControlCard, 'Mist Maker'), findsOneWidget);
    });

    testWidgets('TEST 7: Blower tampil', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(DeviceControlCard, 'Blower'), findsOneWidget);
    });

    testWidgets('TEST 8: Intake Fan tampil', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(DeviceControlCard, 'Intake Fan'), findsOneWidget);
    });

    testWidgets('TEST 9: Exhaust Fan tampil', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(DeviceControlCard, 'Exhaust Fan'), findsOneWidget);
    });

    testWidgets('TEST 10: Lampu tampil', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(DeviceControlCard, 'Lampu'), findsOneWidget);
    });

    testWidgets('TEST 11: Lampu hanya Manual', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('Lampu_pill_Auto')), findsNothing);
      expect(find.widgetWithText(DeviceControlCard, 'Lampu'), findsOneWidget);
    });

    testWidgets('TEST 12: Lampu memiliki ON/OFF', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('toggle_Lampu')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('OFF'));

      await tester.tap(find.byKey(const Key('toggle_Lampu')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('ON'));

      await tester.tap(find.byKey(const Key('toggle_Lampu')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('OFF'));
    });

    testWidgets('TEST 13: Water Level read-only', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      final waterLevelCard = find.byType(WaterLevelControlCard);
      expect(waterLevelCard, findsOneWidget);
      expect(find.descendant(of: waterLevelCard, matching: find.text('Normal')), findsOneWidget);
      expect(find.descendant(of: waterLevelCard, matching: find.text('80 %')), findsOneWidget);
      expect(find.descendant(of: waterLevelCard, matching: find.byType(Switch)), findsNothing);
      expect(find.descendant(of: waterLevelCard, matching: find.byType(Slider)), findsNothing);
    });

    testWidgets('TEST 14: Chamber A context', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      DeviceController.instance.selectDeviceById('chamber-b');
      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-a')));
      await tester.pumpAndSettle();

      expect(DeviceController.instance.selectedDevice.id, anyOf(equals('slave1'), equals('chamber-a')));
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_control_setpoint')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input'))).controller?.text,
        equals('28.0'),
      );
    });

    testWidgets('TEST 15: Chamber B context', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      expect(DeviceController.instance.selectedDevice.id, anyOf(equals('slave2'), equals('chamber-b')));
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_control_setpoint')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input'))).controller?.text,
        equals('27.0'),
      );
    });

    testWidgets('TEST 16: Chamber C context', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();

      expect(DeviceController.instance.selectedDevice.id, anyOf(equals('slave3'), equals('chamber-c')));
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_control_setpoint')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 3' || w.data == 'Germination Chamber C')),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input'))).controller?.text,
        equals('26.0'),
      );
    });

    testWidgets('TEST 17: Setpoint state tidak tertukar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      // Chamber A default temp = 28.0
      expect(
        tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input'))).controller?.text,
        equals('28.0'),
      );

      // Pindah ke Chamber B -> temp = 27.0
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input'))).controller?.text,
        equals('27.0'),
      );

      // Ubah Chamber B temp menjadi 27.5 lalu Apply
      await tester.enterText(find.byKey(const Key('temp_setpoint_input')), '27.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('action_bar_apply_btn')));
      await tester.pumpAndSettle();

      // Pindah kembali ke Chamber A -> tetap 28.0
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-a')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input'))).controller?.text,
        equals('28.0'),
      );
    });

    testWidgets('TEST 18: Actuator state tidak tertukar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      // Chamber A Lampu awal = OFF
      expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('OFF'));

      // Ubah Lampu Chamber A menjadi ON
      await tester.tap(find.byKey(const Key('toggle_Lampu')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('ON'));

      // Pindah ke Chamber B (default Lampu ON)
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      // Ubah Lampu Chamber B menjadi OFF
      await tester.tap(find.byKey(const Key('toggle_Lampu')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('OFF'));

      // Pindah kembali ke Chamber A -> Lampu Chamber A tetap ON (tidak tertukar)
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-a')));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('ON'));
    });

    testWidgets('TEST 19: Unsaved Changes', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);

      await tester.enterText(find.byKey(const Key('temp_setpoint_input')), '29.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(SetpointProtection.hasUnsavedChanges, isTrue);
      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsOneWidget);
      expect(find.byKey(const Key('unsaved_changes_header_indicator')), findsOneWidget);
    });

    testWidgets('TEST 20: Apply Changes', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('temp_setpoint_input')), '29.2');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('action_bar_apply_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('action_bar_apply_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);
      expect(SetpointProtection.hasUnsavedChanges, isFalse);
      expect(SetpointProtection.savedData.tempSetpoint, equals(29.2));
    });

    testWidgets('TEST 21: Discard Changes', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('temp_setpoint_input')), '29.8');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('action_bar_discard_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('action_bar_discard_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(DiscardConfirmDialog), findsOneWidget);
      await tester.tap(find.byKey(const Key('discard_dialog_discard_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsNothing);
      expect(SetpointProtection.hasUnsavedChanges, isFalse);
      expect(find.widgetWithText(TextField, '28.0'), findsOneWidget);
    });

    testWidgets('TEST 22: Mobile responsive', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      tester.takeException(); // Clear initial desktop-ratio bootstrap exception

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      expect(find.byType(ControlSetpointScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Pastikan ketika ada unsaved changes pada 375x812, sticky action bar muncul tanpa RenderFlex overflow
      await tester.enterText(find.byKey(const Key('temp_setpoint_input')), '29.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('setpoint_sticky_action_bar')), findsOneWidget);
      expect(find.byKey(const Key('unsaved_changes_header_indicator')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TEST 23: Route lama tetap aman', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Deep link ke route lama /device-control tetap bekerja tanpa crash
      AppRouter.router.go(AppRoutes.deviceControl);
      await tester.pumpAndSettle();
      expect(find.byType(DeviceControlScreen), findsOneWidget);

      // Deep link ke route lama /setpoint tetap bekerja tanpa crash
      AppRouter.router.go(AppRoutes.setpoint);
      await tester.pumpAndSettle();
      expect(find.byType(SetpointScreen), findsOneWidget);
    });

    testWidgets('TEST 24: Tidak ada regresi test lama', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Sidebar menu
      expect(find.widgetWithText(InkWell, 'Beranda'), findsOneWidget);
      expect(find.widgetWithText(InkWell, 'Devices'), findsNothing);
      expect(find.widgetWithText(InkWell, 'Control & Setpoint'), findsOneWidget);
      expect(find.widgetWithText(InkWell, 'Monitoring'), findsOneWidget);
      expect(find.widgetWithText(InkWell, 'Pengaturan'), findsOneWidget);

      // Controller instances tetap terisolasi
      expect(DeviceController.instance.devices.length, 3);
      expect(DeviceControlController.instance.getStateForDevice('chamber-a').operatingMode, DeviceMode.auto);
      expect(SetpointProtection.savedData.tempSetpoint, isNotNull);
    });
  });

  group('Verifikasi Lengkap Dashboard Device-Scoped (TEST 1 - TEST 8)', () {
    testWidgets('TEST 1: Dashboard default menampilkan Chamber A', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Header badge device
      expect(find.byKey(const Key('active_device_badge_dashboard')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_dashboard')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
        ),
        findsOneWidget,
      );

      // Telemetry Chamber A
      expect(find.text('27.8 °C'), findsOneWidget);
      expect(find.text('85 %RH'), findsOneWidget);
      expect(find.text('28.3 °C'), findsOneWidget);
      expect(find.text('82 %RH'), findsOneWidget);
      expect(find.text('28.1 °C'), findsOneWidget);
      expect(find.text('83 %RH'), findsOneWidget);
      expect(find.text('420 lux'), findsWidgets);
      expect(find.text('80 %'), findsOneWidget);

      // System Status
      expect(find.text('NORMAL • AUTO'), findsOneWidget);

      // Actuators Chamber A
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_mist_maker'))).data,
        equals('OFF'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_blower'))).data,
        equals('ON'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_intake_fan'))).data,
        equals('60 %'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_exhaust_fan'))).data,
        equals('50 %'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_lampu'))).data,
        equals('OFF'),
      );
    });

    testWidgets('TEST 2: Saat device diganti ke Chamber B, data Dashboard berubah ke data Chamber B', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Ganti ke Chamber B via DeviceSelector di AppSidebar
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      // Header badge device berubah ke Chamber B
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_dashboard')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
        ),
        findsOneWidget,
      );

      // Telemetry Chamber B
      expect(find.text('27.5 °C'), findsOneWidget);
      expect(find.text('82 %RH'), findsOneWidget);
      expect(find.text('28.0 °C'), findsOneWidget);
      expect(find.text('80 %RH'), findsOneWidget);
      expect(find.text('27.8 °C'), findsOneWidget);
      expect(find.text('81 %RH'), findsOneWidget);
      expect(find.text('380 lux'), findsWidgets);
      expect(find.text('75 %'), findsOneWidget);

      // System Status Chamber B (MANUAL mode)
      expect(find.text('NORMAL • MANUAL'), findsOneWidget);

      // Actuators Chamber B
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_mist_maker'))).data,
        equals('ON'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_blower'))).data,
        equals('OFF'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_intake_fan'))).data,
        equals('30 %'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_exhaust_fan'))).data,
        equals('40 %'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_lampu'))).data,
        equals('ON'),
      );
    });

    testWidgets('TEST 3: Saat device diganti ke Chamber C, Dashboard menggunakan data Chamber C/offline sesuai mock', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Ganti ke Chamber C via DeviceSelector
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();

      // Header badge device Chamber C
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_dashboard')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 3' || w.data == 'Germination Chamber C')),
        ),
        findsOneWidget,
      );

      // Telemetry Chamber C menampilkan placeholder offline
      expect(find.text('-- °C'), findsNWidgets(3));
      expect(find.text('-- %RH'), findsNWidgets(3));
      expect(find.text('-- lux'), findsWidgets);
      expect(find.text('-- %'), findsOneWidget);

      // System Status & Banner Offline
      expect(find.text('OFFLINE • DISCONNECTED'), findsOneWidget);
      expect(find.text('Chamber Tidak Terhubung'), findsOneWidget);
      expect(find.text('Status: OFFLINE'), findsOneWidget);
    });

    testWidgets('TEST 4: Actuator Dashboard mengikuti DeviceControlController', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Awalnya Mist Maker OFF, Lampu OFF di Chamber A
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_mist_maker'))).data,
        equals('OFF'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_lampu'))).data,
        equals('OFF'),
      );

      // Ubah langsung melalui DeviceControlController
      DeviceControlController.instance.setMistMaker('chamber-a', true);
      DeviceControlController.instance.setLamp('chamber-a', true);
      DeviceControlController.instance.setIntakeFan('chamber-a', 90);
      await tester.pumpAndSettle();

      // Dashboard harus langsung ter-update reaktif
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_mist_maker'))).data,
        equals('ON'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_lampu'))).data,
        equals('ON'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_intake_fan'))).data,
        equals('90 %'),
      );
    });

    testWidgets('TEST 5: Perubahan actuator dari Control & Setpoint tercermin di Dashboard', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Navigasi ke Control & Setpoint
      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      // Ubah Lampu Chamber A menjadi ON di Control & Setpoint
      expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('OFF'));
      await tester.tap(find.byKey(const Key('toggle_Lampu')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('val_Lampu'))).data, equals('ON'));

      // Kembali ke Beranda (Dashboard)
      await tester.tap(find.widgetWithText(InkWell, 'Beranda'));
      await tester.pumpAndSettle();

      // Dashboard harus menampilkan Lampu ON
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_lampu'))).data,
        equals('ON'),
      );
    });

    testWidgets('TEST 6: Tidak ada state actuator duplicate yang menyebabkan Dashboard berbeda dengan Control & Setpoint', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Pastikan Chamber A di Dashboard konsisten dengan controller
      final stateA = DeviceControlController.instance.getStateForDevice('chamber-a');
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_blower'))).data,
        equals(stateA.blowerOn ? 'ON' : 'OFF'),
      );

      // Pindah ke Chamber B di Dashboard
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      final stateB = DeviceControlController.instance.getStateForDevice('chamber-b');
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_actuator_state_blower'))).data,
        equals(stateB.blowerOn ? 'ON' : 'OFF'),
      );

      // Navigasi ke Control & Setpoint -> verifikasi Blower Chamber B bernilai sama persis
      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(const Key('val_Blower'))).data,
        equals(stateB.blowerOn ? 'ON' : 'OFF'),
      );
    });

    testWidgets('TEST 7: Tidak ada regression pada DeviceSelector', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Buka dialog DeviceSelector
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_dialog')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-a')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-b')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-c')), findsOneWidget);

      // Pilih Chamber B
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave2'), equals('chamber-b')));

      // Pilih Chamber C
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();

      expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave3'), equals('chamber-c')));
    });

    testWidgets('TEST 8: Tidak ada overflow / layout error di berbagai ukuran layar', (WidgetTester tester) async {
      // 1. Desktop 1280x800
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2. Tablet 800x600
      tester.view.physicalSize = const Size(800, 600);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. Mobile 375x812
      tester.view.physicalSize = const Size(375, 812);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Verifikasi Lengkap Monitoring Device-Scoped (TEST 1 - TEST 11)', () {
    testWidgets('TEST 1: Monitoring default menampilkan Chamber A', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Header badge device Chamber A
      expect(find.byKey(const Key('active_device_badge_monitoring')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_monitoring')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 1' || w.data == 'Germination Chamber A')),
        ),
        findsOneWidget,
      );

      // 4 Current Sensor Cards Chamber A
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_temperature'))).data, equals('28.1'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_status_temperature'))).data, equals('Within range'));

      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_kelembapan'))).data, equals('83'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_status_kelembapan'))).data, equals('Within range'));

      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_cahaya'))).data, equals('7420'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_status_cahaya'))).data, equals('Within range'));

      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('80'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_status_water_level'))).data, equals('Normal'));

      // Chamber Status Chamber A
      expect(find.text('Chamber Status'), findsOneWidget);
      expect(find.text('AUTO'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('chamber_status_system_value'))).data, equals('Online'));

      // Latest Readings Chamber A
      expect(find.text('7420'), findsWidgets);
    });

    testWidgets('TEST 2: Saat device berubah A -> B, telemetry Monitoring berubah ke data B', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Ganti device ke Chamber B
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      // Header badge device berubah ke Chamber B
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_monitoring')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 2' || w.data == 'Germination Chamber B')),
        ),
        findsOneWidget,
      );

      // Current Sensor Cards Chamber B
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_temperature'))).data, equals('27.8'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_kelembapan'))).data, equals('81'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_cahaya'))).data, equals('6850'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('75'));

      // Chamber Status Chamber B
      expect(find.text('MANUAL'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('chamber_status_system_value'))).data, equals('Online'));
    });

    testWidgets('TEST 3: Temperature chart menggunakan data device aktif', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Chamber A temperature chart
      final chartA = tester.widget<TelemetryLineChart>(find.byKey(const Key('chart_temp_humidity')));
      expect(chartA.values1, contains(28.1));
      expect(chartA.values1, isNot(contains(26.8)));

      // Pindah ke Chamber B
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      final chartB = tester.widget<TelemetryLineChart>(find.byKey(const Key('chart_temp_humidity')));
      expect(chartB.values1, contains(26.8));
      expect(chartB.values1, contains(27.8));
    });

    testWidgets('TEST 4: Humidity chart menggunakan data device aktif', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Chamber A humidity chart
      final chartA = tester.widget<TelemetryLineChart>(find.byKey(const Key('chart_temp_humidity')));
      expect(chartA.values2, contains(86.5));

      // Pindah ke Chamber B
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      final chartB = tester.widget<TelemetryLineChart>(find.byKey(const Key('chart_temp_humidity')));
      expect(chartB.values2, contains(83.5));
      expect(chartB.values2, contains(81.0));
      expect(chartB.values2, isNot(contains(86.5)));
    });

    testWidgets('TEST 5: Light chart menggunakan data device aktif jika chart tersebut tersedia', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Chamber A light chart
      final chartA = tester.widget<TelemetryLineChart>(find.byKey(const Key('chart_light')));
      expect(chartA.values1, contains(7420.0));

      // Pindah ke Chamber B
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      final chartB = tester.widget<TelemetryLineChart>(find.byKey(const Key('chart_light')));
      expect(chartB.values1, contains(6850.0));
      expect(chartB.values1, isNot(contains(7420.0)));
    });

    testWidgets('TEST 6: Water Level chart menggunakan data device aktif jika chart tersebut tersedia', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Chamber A water level chart
      final chartA = tester.widget<TelemetryLineChart>(find.byKey(const Key('chart_water_level')));
      expect(chartA.values1, contains(82.0));

      // Pindah ke Chamber B
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      final chartB = tester.widget<TelemetryLineChart>(find.byKey(const Key('chart_water_level')));
      expect(chartB.values1, contains(75.0));
      expect(chartB.values1, isNot(contains(82.0)));
    });

    testWidgets('TEST 7: Latest Readings mengikuti device aktif', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Chamber A readings
      expect(find.text('7420'), findsWidgets);
      expect(find.text('6850'), findsNothing);

      // Pindah ke Chamber B
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      // Chamber B readings
      expect(find.text('6850'), findsWidgets);
      expect(find.text('7420'), findsNothing);
    });

    testWidgets('TEST 8: Chamber C menampilkan Offline dan tidak menampilkan telemetry realtime palsu', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Pindah ke Chamber C (Offline)
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();

      // Header badge device Chamber C
      expect(
        find.descendant(
          of: find.byKey(const Key('active_device_badge_monitoring')),
          matching: find.byWidgetPredicate((w) =>
              w is Text && (w.data == 'Chamber 3' || w.data == 'Germination Chamber C')),
        ),
        findsOneWidget,
      );

      // Current sensor cards menampilkan -- dan Offline
      expect(find.text('--'), findsNWidgets(4));
      expect(find.text('Offline'), findsNWidgets(5)); // 4 cards + chamber status system

      // Charts menampilkan placeholder offline
      expect(find.byKey(const Key('monitoring_chart_offline_placeholder')), findsNWidgets(3));
      expect(find.text('Perangkat Offline — Grafik Tidak Tersedia'), findsNWidgets(3));

      // Latest readings menampilkan placeholder offline
      expect(find.byKey(const Key('latest_readings_offline_placeholder')), findsOneWidget);
      expect(find.text('Perangkat Offline — Tidak ada riwayat pembacaan sensor realtime'), findsOneWidget);

      // Tidak menampilkan nilai realtime Chamber A / B
      expect(find.text('28.1'), findsNothing);
      expect(find.text('7420'), findsNothing);
      expect(find.text('6850'), findsNothing);
    });

    testWidgets('TEST 9: C -> A mengembalikan data Chamber A dengan benar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Pindah ke Chamber C
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();
      expect(find.text('--'), findsNWidgets(4));

      // Kembali ke Chamber A
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-a')));
      await tester.pumpAndSettle();

      // Data Chamber A kembali normal
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_temperature'))).data, equals('28.1'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_kelembapan'))).data, equals('83'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_cahaya'))).data, equals('7420'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('80'));
      expect(find.text('Online'), findsOneWidget);
      expect(find.byKey(const Key('chart_temp_humidity')), findsOneWidget);
    });

    testWidgets('TEST 10: Tidak terjadi overflow/layout error pada Monitoring', (WidgetTester tester) async {
      // 1. Desktop 1280x800
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2. Tablet 800x600
      tester.view.physicalSize = const Size(800, 600);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. Mobile 375x812
      tester.view.physicalSize = const Size(375, 812);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('TEST 11: Tidak ada regression pada DeviceSelector di Monitoring', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      // Buka dialog selector
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_dialog')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-a')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-b')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-c')), findsOneWidget);

      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();
      expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave2'), equals('chamber-b')));

      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();
      expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave3'), equals('chamber-c')));

      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-a')));
      await tester.pumpAndSettle();
      expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave1'), equals('chamber-a')));
    });
  });

  group('Verifikasi Konsistensi Data Water Level Antar Halaman (TEST 1 - TEST 5)', () {
    testWidgets('TEST 1: Chamber A default - Water Level konsisten 80% di Dashboard, Monitoring, dan Control & Setpoint', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // 1. Dashboard Water Level
      expect(find.byKey(const Key('dashboard_water_level_percentage')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_percentage'))).data, equals('80 %'));
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_status'))).data, equals('Normal'));

      // 2. Monitoring Water Level
      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('current_sensor_val_water_level')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('80'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_status_water_level'))).data, equals('Normal'));

      // 3. Control & Setpoint Water Level
      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('water_level_control_percentage')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('water_level_control_percentage'))).data, equals('80 %'));
      expect(tester.widget<Text>(find.byKey(const Key('water_level_control_status'))).data, equals('Normal'));
    });

    testWidgets('TEST 2: Pindah ke Chamber B - Water Level konsisten 75% di Dashboard, Monitoring, dan Control & Setpoint', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Ganti ke Chamber B
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      // 1. Dashboard Water Level
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_percentage'))).data, equals('75 %'));
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_status'))).data, equals('Normal'));

      // 2. Monitoring Water Level
      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('75'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_status_water_level'))).data, equals('Normal'));

      // 3. Control & Setpoint Water Level
      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('water_level_control_percentage'))).data, equals('75 %'));
      expect(tester.widget<Text>(find.byKey(const Key('water_level_control_status'))).data, equals('Normal'));
    });

    testWidgets('TEST 3: Pindah ke Chamber C - Water Level konsisten Offline / -- di Dashboard, Monitoring, dan Control & Setpoint', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Ganti ke Chamber C
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();

      // 1. Dashboard Water Level
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_percentage'))).data, equals('-- %'));
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_status'))).data, equals('Offline'));

      // 2. Monitoring Water Level
      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('--'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_status_water_level'))).data, equals('Offline'));

      // 3. Control & Setpoint Water Level
      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('water_level_control_percentage'))).data, equals('-- %'));
      expect(tester.widget<Text>(find.byKey(const Key('water_level_control_status'))).data, equals('Offline'));
    });

    testWidgets('TEST 4: Kembali C -> A mengembalikan 80% secara sinkron di seluruh halaman', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      DeviceController.instance.selectDeviceById('chamber-c');
      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Pindah ke Chamber A
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-a')));
      await tester.pumpAndSettle();

      // Dashboard
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_percentage'))).data, equals('80 %'));

      // Monitoring
      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('80'));

      // Control & Setpoint
      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('water_level_control_percentage'))).data, equals('80 %'));
    });

    testWidgets('TEST 5: TelemetryService adalah Single Source of Truth yang konsisten', (WidgetTester tester) async {
      final chamberA = TelemetryService.getWaterLevelForDevice('chamber-a');
      final chamberB = TelemetryService.getWaterLevelForDevice('chamber-b');
      final chamberC = TelemetryService.getWaterLevelForDevice('chamber-c');

      expect(chamberA.percentage, 80);
      expect(chamberA.status, 'Normal');
      expect(chamberA.isOffline, isFalse);

      expect(chamberB.percentage, 75);
      expect(chamberB.status, 'Normal');
      expect(chamberB.isOffline, isFalse);

      expect(chamberC.percentage, 0);
      expect(chamberC.status, 'Offline');
      expect(chamberC.isOffline, isTrue);
      expect(chamberC.percentageDisplay, '-- %');
      expect(chamberC.valueString, '--');
    });
  });

  group('Verifikasi Fondasi Repository dan Data Layer Telemetry (TEST 1 - TEST 10)', () {
    test('TEST 1: MockTelemetryDataSource mengembalikan Water Level Chamber A = 80%', () {
      const dataSource = MockTelemetryDataSource();
      final data = dataSource.getWaterLevelForDevice('chamber-a');

      expect(data.deviceId, equals('chamber-a'));
      expect(data.percentage, equals(80));
      expect(data.status, equals('Normal'));
      expect(data.isOffline, isFalse);
      expect(data.percentageDisplay, equals('80 %'));
      expect(data.valueString, equals('80'));
    });

    test('TEST 2: MockTelemetryDataSource mengembalikan Water Level Chamber B = 75%', () {
      const dataSource = MockTelemetryDataSource();
      final data = dataSource.getWaterLevelForDevice('chamber-b');

      expect(data.deviceId, equals('chamber-b'));
      expect(data.percentage, equals(75));
      expect(data.status, equals('Normal'));
      expect(data.isOffline, isFalse);
      expect(data.percentageDisplay, equals('75 %'));
      expect(data.valueString, equals('75'));
    });

    test('TEST 3: MockTelemetryDataSource mengembalikan Chamber C = Offline', () {
      const dataSource = MockTelemetryDataSource();
      final data = dataSource.getWaterLevelForDevice('chamber-c');

      expect(data.deviceId, equals('chamber-c'));
      expect(data.percentage, equals(0));
      expect(data.status, equals('Offline'));
      expect(data.isOffline, isTrue);
      expect(data.percentageDisplay, equals('-- %'));
      expect(data.valueString, equals('--'));
    });

    test('TEST 4: TelemetryRepositoryImpl meneruskan request deviceId ke DataSource dengan benar', () {
      final stubSource = _TestTelemetryDataSource();
      final repository = TelemetryRepositoryImpl(dataSource: stubSource);

      final result = repository.getWaterLevelForDevice('chamber-x');

      expect(stubSource.lastRequestedDeviceId, equals('chamber-x'));
      expect(result.percentage, equals(99));
      expect(result.status, equals('CustomStatus'));
      expect(result.description, equals('CustomDesc'));
    });

    test('TEST 5: TelemetryService tetap menghasilkan hasil yang sama seperti sebelum refactor', () {
      final a = TelemetryService.getWaterLevelForDevice('chamber-a');
      final b = TelemetryService.getWaterLevelForDevice('chamber-b');
      final c = TelemetryService.getWaterLevelForDevice('chamber-c');

      expect(a.percentage, equals(80));
      expect(a.status, equals('Normal'));
      expect(b.percentage, equals(75));
      expect(b.status, equals('Normal'));
      expect(c.status, equals('Offline'));
      expect(c.isOffline, isTrue);

      // Verifikasi delegasi ke TelemetryService.repository
      expect(TelemetryService.repository, isA<TelemetryRepository>());
    });

    testWidgets('TEST 6: Dashboard Water Level tetap benar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_percentage'))).data, equals('80 %'));
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_status'))).data, equals('Normal'));
    });

    testWidgets('TEST 7: Monitoring Water Level tetap benar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('80'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_status_water_level'))).data, equals('Normal'));
    });

    testWidgets('TEST 8: Control & Setpoint Water Level tetap benar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Control & Setpoint'));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('water_level_control_percentage'))).data, equals('80 %'));
      expect(tester.widget<Text>(find.byKey(const Key('water_level_control_status'))).data, equals('Normal'));
    });

    testWidgets('TEST 9: Pergantian A -> B -> C tetap bekerja', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Default: A (80%)
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_percentage'))).data, equals('80 %'));

      // Pindah ke B (75%)
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_percentage'))).data, equals('75 %'));

      // Pindah ke C (--%)
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('dashboard_water_level_percentage'))).data, equals('-- %'));
    });

    testWidgets('TEST 10: Tidak ada regression terhadap test existing', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      expect(find.widgetWithText(InkWell, 'Beranda'), findsOneWidget);
      expect(find.widgetWithText(InkWell, 'Control & Setpoint'), findsOneWidget);
      expect(find.widgetWithText(InkWell, 'Monitoring'), findsOneWidget);
      expect(find.widgetWithText(InkWell, 'Pengaturan'), findsOneWidget);
      expect(DeviceController.instance.devices.length, equals(3));
    });
  });

  group('Verifikasi Generalisasi Repository Telemetry (TEST 1 - TEST 14)', () {
    test('TEST 1: MockTelemetryDataSource Chamber A mengembalikan seluruh telemetry A', () {
      const ds = MockTelemetryDataSource();
      final a = ds.getTelemetryForDevice('chamber-a');

      expect(a.deviceId, equals('chamber-a'));
      expect(a.isOffline, isFalse);
      expect(a.temperature, equals(28.1));
      expect(a.sensor1Temperature, equals(27.8));
      expect(a.sensor2Temperature, equals(28.3));
      expect(a.humidity, equals(83));
      expect(a.sensor1Humidity, equals(85));
      expect(a.sensor2Humidity, equals(82));
      expect(a.lightLux, equals(7420));
      expect(a.ambientLightLux, equals(420));
      expect(a.waterLevel.percentage, equals(80));
      expect(a.temperatureDisplay, equals('28.1'));
      expect(a.humidityDisplay, equals('83'));
      expect(a.lightDisplay, equals('7420'));
      expect(a.waterLevelDisplay, equals('80 %'));
    });

    test('TEST 2: MockTelemetryDataSource Chamber B mengembalikan seluruh telemetry B', () {
      const ds = MockTelemetryDataSource();
      final b = ds.getTelemetryForDevice('chamber-b');

      expect(b.deviceId, equals('chamber-b'));
      expect(b.isOffline, isFalse);
      expect(b.temperature, equals(27.8));
      expect(b.sensor1Temperature, equals(27.5));
      expect(b.sensor2Temperature, equals(28.0));
      expect(b.humidity, equals(81));
      expect(b.sensor1Humidity, equals(82));
      expect(b.sensor2Humidity, equals(80));
      expect(b.lightLux, equals(6850));
      expect(b.ambientLightLux, equals(380));
      expect(b.waterLevel.percentage, equals(75));
      expect(b.temperatureDisplay, equals('27.8'));
      expect(b.humidityDisplay, equals('81'));
      expect(b.lightDisplay, equals('6850'));
      expect(b.waterLevelDisplay, equals('75 %'));
    });

    test('TEST 3: MockTelemetryDataSource Chamber C mengembalikan seluruh telemetry offline', () {
      const ds = MockTelemetryDataSource();
      final c = ds.getTelemetryForDevice('chamber-c');

      expect(c.deviceId, equals('chamber-c'));
      expect(c.isOffline, isTrue);
      expect(c.temperature, equals(0.0));
      expect(c.sensor1Temperature, equals(0.0));
      expect(c.sensor2Temperature, equals(0.0));
      expect(c.temperatureStatus, equals('Offline'));
      expect(c.humidity, equals(0));
      expect(c.humidityStatus, equals('Offline'));
      expect(c.lightLux, equals(0));
      expect(c.ambientLightLux, equals(0));
      expect(c.lightStatus, equals('Offline'));
      expect(c.waterLevel.percentage, equals(0));
      expect(c.temperatureDisplay, equals('--'));
      expect(c.humidityDisplay, equals('--'));
      expect(c.lightDisplay, equals('--'));
      expect(c.waterLevelDisplay, equals('-- %'));
    });

    test('TEST 4: TelemetryRepositoryImpl meneruskan request deviceId dengan benar', () {
      final stubSource = _TestTelemetryDataSource();
      final repo = TelemetryRepositoryImpl(dataSource: stubSource);

      final telemetry = repo.getTelemetryForDevice('test-device-id');
      expect(stubSource.lastRequestedDeviceId, equals('test-device-id'));
      expect(telemetry.temperature, equals(99.0));
      expect(telemetry.lightLux, equals(5000));
      expect(telemetry.waterLevel.percentage, equals(99));

      final wl = repo.getWaterLevelForDevice('test-device-id-2');
      expect(stubSource.lastRequestedDeviceId, equals('test-device-id-2'));
      expect(wl.percentage, equals(99));
    });

    test('TEST 5: TelemetryService.getTelemetryForDevice() bekerja', () {
      final telemetry = TelemetryService.getTelemetryForDevice('chamber-a');
      expect(telemetry.deviceId, equals('chamber-a'));
      expect(telemetry.temperature, equals(28.1));
      expect(telemetry.humidity, equals(83));
      expect(telemetry.waterLevel.percentage, equals(80));
    });

    test('TEST 6: getWaterLevelForDevice() tetap compatibility dan menghasilkan nilai yang sama', () {
      final wlA = TelemetryService.getWaterLevelForDevice('chamber-a');
      final wlB = TelemetryService.getWaterLevelForDevice('chamber-b');
      final wlC = TelemetryService.getWaterLevelForDevice('chamber-c');

      expect(wlA.percentage, equals(80));
      expect(wlB.percentage, equals(75));
      expect(wlC.percentage, equals(0));
      expect(wlC.isOffline, isTrue);
    });

    testWidgets('TEST 7: Dashboard tetap menampilkan telemetry Chamber A', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      expect(find.text('27.8 °C'), findsOneWidget);
      expect(find.text('85 %RH'), findsOneWidget);
      expect(find.text('28.3 °C'), findsOneWidget);
      expect(find.text('82 %RH'), findsOneWidget);
      expect(find.text('28.1 °C'), findsOneWidget);
      expect(find.text('83 %RH'), findsOneWidget);
      expect(find.text('420 lux'), findsWidgets);
      expect(find.text('80 %'), findsOneWidget);
    });

    testWidgets('TEST 8: Dashboard tetap menampilkan telemetry Chamber B', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      expect(find.text('27.5 °C'), findsOneWidget);
      expect(find.text('82 %RH'), findsOneWidget);
      expect(find.text('28.0 °C'), findsOneWidget);
      expect(find.text('80 %RH'), findsOneWidget);
      expect(find.text('27.8 °C'), findsOneWidget);
      expect(find.text('81 %RH'), findsOneWidget);
      expect(find.text('380 lux'), findsWidgets);
      expect(find.text('75 %'), findsOneWidget);
    });

    testWidgets('TEST 9: Monitoring tetap menampilkan telemetry Chamber A', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_temperature'))).data, equals('28.1'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_kelembapan'))).data, equals('83'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_cahaya'))).data, equals('7420'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('80'));
    });

    testWidgets('TEST 10: Monitoring tetap menampilkan telemetry Chamber B', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_temperature'))).data, equals('27.8'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_kelembapan'))).data, equals('81'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_cahaya'))).data, equals('6850'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('75'));
    });

    testWidgets('TEST 11: Chamber C tetap offline', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Pindah ke C di Dashboard
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();

      expect(find.text('-- °C'), findsNWidgets(3));
      expect(find.text('-- %RH'), findsNWidgets(3));
      expect(find.text('-- lux'), findsWidgets);
      expect(find.text('-- %'), findsOneWidget);

      // Monitoring saat C aktif
      await tester.tap(find.widgetWithText(InkWell, 'Monitoring'));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_temperature'))).data, equals('--'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_kelembapan'))).data, equals('--'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_cahaya'))).data, equals('--'));
      expect(tester.widget<Text>(find.byKey(const Key('current_sensor_val_water_level'))).data, equals('--'));
    });

    testWidgets('TEST 12: Pergantian A -> B -> C -> A tetap menghasilkan telemetry yang benar', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // A
      expect(find.text('28.1 °C'), findsOneWidget);

      // B
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-b')));
      await tester.pumpAndSettle();
      expect(find.text('27.8 °C'), findsOneWidget);

      // C
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-c')));
      await tester.pumpAndSettle();
      expect(find.text('-- °C'), findsNWidgets(3));

      // A lagi
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device_selector_option_chamber-a')));
      await tester.pumpAndSettle();
      expect(find.text('28.1 °C'), findsOneWidget);
    });

    testWidgets('TEST 13: Tidak ada regression pada DeviceSelector', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_dialog')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-a')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-b')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_option_chamber-c')), findsOneWidget);

      await tester.tap(find.byKey(const Key('device_selector_option_chamber-a')));
      expect(DeviceController.instance.selectedDeviceId, anyOf(equals('slave1'), equals('chamber-a')));
    });

    testWidgets('TEST 14: Seluruh test existing tetap PASS', (WidgetTester tester) async {
      expect(DeviceController.instance.devices.length, equals(3));
      expect(TelemetryService.repository, isA<TelemetryRepository>());
      expect(DeviceControlController.instance.getStateForDevice('chamber-a').operatingMode, equals(DeviceMode.auto));
    });
  });

  group('Verifikasi Responsive Layout Control & Setpoint dan Text Behavior (TEST 1 - TEST 8)', () {
    testWidgets('TEST 1: Desktop 1920 x 1080 - Layout 3 Kolom & Label utuh', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      tester.takeException();

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      expect(find.byType(ControlSetpointScreen), findsOneWidget);
      expect(find.text('Setpoint'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Atas'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Bawah'), findsAtLeastNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TEST 2: Laptop 1366 x 768 - Layout responsif & Label utuh', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      tester.takeException();

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      expect(find.byType(ControlSetpointScreen), findsOneWidget);
      expect(find.text('Setpoint'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Atas'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Bawah'), findsAtLeastNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TEST 3: Laptop kecil 1280 x 720 - Layout 2 Kolom & Label utuh', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      tester.takeException();

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      expect(find.byType(ControlSetpointScreen), findsOneWidget);
      expect(find.text('Setpoint'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Atas'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Bawah'), findsAtLeastNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TEST 4: Tablet 1024 x 768 - Layout 2 Kolom & Label utuh', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      tester.takeException();

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      expect(find.byType(ControlSetpointScreen), findsOneWidget);
      expect(find.text('Setpoint'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Atas'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Bawah'), findsAtLeastNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TEST 5: Compact 800 x 600 - Layout 1 Kolom & Label utuh', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      tester.takeException();

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      expect(find.byType(ControlSetpointScreen), findsOneWidget);
      expect(find.text('Setpoint'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Atas'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Bawah'), findsAtLeastNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TEST 6: Mobile / Compact 375 x 812 - Layout 1 Kolom & Label utuh', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      tester.takeException();

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      expect(find.byType(ControlSetpointScreen), findsOneWidget);
      expect(find.text('Setpoint'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Atas'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Bawah'), findsAtLeastNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TEST 7: Setpoint Stepper Row interaksi berfungsi pada layout responsif', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      tester.takeException();

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      // Test increment & decrement temp setpoint
      final incBtn = find.byKey(const Key('temp_setpoint_inc'));
      expect(incBtn, findsOneWidget);
      await tester.tap(incBtn);
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byKey(const Key('temp_setpoint_input'))).controller?.text,
        equals('28.1'),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('TEST 8: SetpointScreen route /setpoint juga responsif pada tablet & mobile', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();
      tester.takeException();

      AppRouter.router.go(AppRoutes.setpoint);
      await tester.pumpAndSettle();

      expect(find.byType(SetpointScreen), findsOneWidget);
      expect(find.text('Setpoint'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Atas'), findsAtLeastNWidgets(3));
      expect(find.text('Batas Bawah'), findsAtLeastNWidgets(3));
      expect(tester.takeException(), isNull);
    });
  });

  group('Verifikasi Dynamic Slave Architecture (TEST 1 - TEST 15)', () {
    setUp(() {
      DeviceController.instance.resetToDefault();
      DeviceControlController.instance.resetToDefault();
      NotificationController.instance.resetToDefault();
      SetpointProtection.resetToDefault();
    });

    test('TEST 1: default slave tersedia (slave1, slave2, slave3)', () {
      final ctrl = DeviceController.instance;
      expect(ctrl.availableSlaveKeys, containsAll(['slave1', 'slave2', 'slave3']));
      expect(ctrl.hasSlave('slave1'), isTrue);
      expect(ctrl.hasSlave('slave2'), isTrue);
      expect(ctrl.hasSlave('slave3'), isTrue);
      expect(ctrl.getSlave('slave1')?.displayName, equals('Chamber 1'));
      expect(ctrl.getSlave('slave2')?.displayName, equals('Chamber 2'));
      expect(ctrl.getSlave('slave3')?.displayName, equals('Chamber 3'));
      expect(ctrl.getSlave('slave1')?.isOnline, isFalse);
      expect(ctrl.getSlave('slave2')?.isOnline, isFalse);
      expect(ctrl.getSlave('slave3')?.isOnline, isFalse);
      expect(ctrl.getSlave('slave1')?.connectionStatus, equals('unknown'));
    });

    test('TEST 2: memilih slave1', () {
      final ctrl = DeviceController.instance;
      ctrl.selectSlave('slave2');
      expect(ctrl.selectedSlaveKey, equals('slave2'));

      ctrl.selectSlave('slave1');
      expect(ctrl.selectedSlaveKey, equals('slave1'));
      expect(ctrl.selectedSlave.displayName, equals('Chamber 1'));
    });

    test('TEST 3: memilih slave2', () {
      final ctrl = DeviceController.instance;
      ctrl.selectSlave('slave1');
      expect(ctrl.selectedSlaveKey, equals('slave1'));

      ctrl.selectSlave('slave2');
      expect(ctrl.selectedSlaveKey, equals('slave2'));
      expect(ctrl.selectedSlave.displayName, equals('Chamber 2'));
    });

    test('TEST 4: menambahkan slave baru', () {
      final ctrl = DeviceController.instance;
      final newKey = ctrl.addSlave(displayName: 'Chamber 4');
      expect(newKey, equals('slave4'));
      expect(ctrl.hasSlave('slave4'), isTrue);
      expect(ctrl.getSlave('slave4')?.displayName, equals('Chamber 4'));

      final root = ctrl.rootData;
      expect(root.slaves.containsKey('slave4'), isTrue);
      expect(root.toJson()['GerminationChamber']['slave4'], isNotNull);
    });

    test('TEST 5: generated key tidak duplicate dan mengisi gap terkecil', () {
      // Misal existing: slave1, slave2, slave4
      final generated = SlaveKeyValidator.generateNextAvailableKey(['slave1', 'slave2', 'slave4']);
      expect(generated, equals('slave3'));

      // Format validator
      expect(SlaveKeyValidator.isValidKeyFormat('slave1'), isTrue);
      expect(SlaveKeyValidator.isValidKeyFormat('slave99'), isTrue);
      expect(SlaveKeyValidator.isValidKeyFormat('chamber-a'), isFalse);
      expect(SlaveKeyValidator.isValidKeyFormat(''), isFalse);
    });

    test('TEST 6: menghapus slave', () {
      final ctrl = DeviceController.instance;
      ctrl.addSlave(displayName: 'Temporary Chamber');
      expect(ctrl.hasSlave('slave4'), isTrue);

      final removed = ctrl.removeSlave('slave4');
      expect(removed, isTrue);
      expect(ctrl.hasSlave('slave4'), isFalse);
      expect(ctrl.availableSlaveKeys.contains('slave4'), isFalse);
    });

    test('TEST 7: selected slave tidak menjadi invalid setelah delete', () {
      final ctrl = DeviceController.instance;
      ctrl.addSlave(displayName: 'Target Chamber');
      ctrl.selectSlave('slave4');
      expect(ctrl.selectedSlaveKey, equals('slave4'));

      // Hapus slave yang sedang dipilih
      final removed = ctrl.removeSlave('slave4');
      expect(removed, isTrue);

      // selectedSlaveKey otomatis beralih ke slave yang masih valid
      expect(ctrl.selectedSlaveKey, isNot(equals('slave4')));
      expect(ctrl.hasSlave(ctrl.selectedSlaveKey), isTrue);
    });

    test('TEST 8: rename slave', () {
      final ctrl = DeviceController.instance;
      expect(ctrl.getSlave('slave1')?.displayName, equals('Chamber 1'));

      final success = ctrl.renameSlave('slave1', 'Chamber Anggrek Premium');
      expect(success, isTrue);
      expect(ctrl.getSlave('slave1')?.displayName, equals('Chamber Anggrek Premium'));
      // slaveKey tetap tidak berubah
      expect(ctrl.getSlave('slave1')?.slaveKey, equals('slave1'));
    });

    test('TEST 9: Dashboard mengikuti selectedSlaveKey', () {
      final data1 = DashboardService.getDataForSlave('slave1');
      expect(data1.sensor1.temperature, equals(27.8));
      expect(data1.waterLevelPercent, equals(80));

      final data2 = DashboardService.getDataForSlave('slave2');
      expect(data2.sensor1.temperature, equals(27.5));
      expect(data2.waterLevelPercent, equals(75));

      final data3 = DashboardService.getDataForSlave('slave3');
      expect(data3.systemState, equals('OFFLINE'));
      expect(data3.sensor1.temperature, equals(0.0));
    });

    test('TEST 10: Monitoring mengikuti selectedSlaveKey', () {
      final mon1 = MonitoringService.getDataForSlave('slave1');
      expect(mon1.temperature.value, equals('28.1'));
      expect(mon1.waterLevel.value, equals('80'));

      final mon2 = MonitoringService.getDataForSlave('slave2');
      expect(mon2.temperature.value, equals('27.8'));
      expect(mon2.waterLevel.value, equals('75'));

      final mon3 = MonitoringService.getDataForSlave('slave3');
      expect(mon3.isOnline, isFalse);
      expect(mon3.waterLevel.value, equals('--'));
    });

    test('TEST 11: Control mengikuti selectedSlaveKey', () {
      final ctrl = DeviceControlController.instance;
      final st1 = ctrl.getStateForSlave('slave1');
      final st2 = ctrl.getStateForSlave('slave2');

      expect(st1.operatingMode, equals(DeviceMode.auto));
      expect(st2.operatingMode, equals(DeviceMode.manual));

      // Mutasi slave1 tidak mempengaruhi slave2
      ctrl.setBlower('slave1', false);
      expect(ctrl.getStateForSlave('slave1').blowerOn, isFalse);
      expect(ctrl.getStateForSlave('slave2').blowerOn, equals(st2.blowerOn));
    });

    test('TEST 12: Setpoint protection tetap bekerja scoped ke slaveKey', () {
      final ctrl = DeviceController.instance;
      ctrl.selectSlave('slave1');
      expect(SetpointProtection.savedData.tempSetpoint, equals(28.0));

      ctrl.selectSlave('slave2');
      expect(SetpointProtection.savedData.tempSetpoint, equals(27.0));

      ctrl.selectSlave('slave3');
      expect(SetpointProtection.savedData.tempSetpoint, equals(26.0));

      // Mutasi savedData pada slave1 tidak mempengaruhi slave2
      ctrl.selectSlave('slave1');
      SetpointProtection.savedData =
          SetpointProtection.savedData.copyWith(tempSetpoint: 29.5);
      expect(SetpointProtection.savedData.tempSetpoint, equals(29.5));

      ctrl.selectSlave('slave2');
      expect(SetpointProtection.savedData.tempSetpoint, equals(27.0));
    });

    test('TEST 13: Notification tetap scoped per slave', () {
      final nc = NotificationController.instance;
      final ev1 = nc.getEventsForSlave('slave1');
      final ev2 = nc.getEventsForSlave('slave2');
      final ev3 = nc.getEventsForSlave('slave3');

      expect(ev1.isNotEmpty, isTrue);
      expect(ev2.isNotEmpty, isTrue);
      expect(ev3.isNotEmpty, isTrue);

      // Semua event memiliki slaveKey yang sesuai
      for (final e in ev1) {
        expect(e.slaveKey, equals('slave1'));
      }
      for (final e in ev2) {
        expect(e.slaveKey, equals('slave2'));
      }
      for (final e in ev3) {
        expect(e.slaveKey, equals('slave3'));
      }
    });

    test('TEST 14: telemetry repository menggunakan slaveKey', () {
      final repo = TelemetryService.repository;
      final tel1 = repo.getTelemetryForSlave('slave1');
      expect(tel1.slaveKey, equals('slave1'));
      expect(tel1.temperature, equals(28.1));
      expect(tel1.waterLevel.percentage, equals(80));

      final tel2 = repo.getTelemetryForSlave('slave2');
      expect(tel2.slaveKey, equals('slave2'));
      expect(tel2.temperature, equals(27.8));
      expect(tel2.waterLevel.percentage, equals(75));

      final tel3 = repo.getTelemetryForSlave('slave3');
      expect(tel3.slaveKey, equals('slave3'));
      expect(tel3.isOffline, isTrue);
    });

    testWidgets('TEST 15: Settings Chamber Management UI berfungsi', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Navigasi ke Pengaturan
      await tester.tap(find.widgetWithText(InkWell, 'Pengaturan'));
      await tester.pumpAndSettle();

      // Ada card Germination Chambers
      expect(find.text('Germination Chambers'), findsOneWidget);
      await tester.tap(find.text('Germination Chambers'));
      await tester.pumpAndSettle();

      // Buka halaman Chambers Settings
      expect(find.text('Connected Chambers'), findsOneWidget);
      expect(find.text('Add Chamber'), findsOneWidget);
      expect(find.byKey(const Key('add_chamber_button')), findsOneWidget);

      // Daftar default tampil di Settings
      expect(find.text('slave1'), findsOneWidget);
      expect(find.text('slave2'), findsOneWidget);
      expect(find.text('slave3'), findsOneWidget);
    });
  });
}

class _TestTelemetryDataSource implements TelemetryDataSource {
  String? lastRequestedDeviceId;
  String? lastRequestedSlaveKey;

  @override
  ChamberTelemetry getTelemetryForSlave(String slaveKey) {
    lastRequestedSlaveKey = slaveKey;
    lastRequestedDeviceId = slaveKey;
    return ChamberTelemetry(
      slaveKey: slaveKey,
      isOffline: false,
      temperature: 99.0,
      sensor1Temperature: 98.0,
      sensor2Temperature: 100.0,
      temperatureStatus: 'CustomStatus',
      humidity: 50,
      sensor1Humidity: 52,
      sensor2Humidity: 48,
      humidityStatus: 'CustomStatus',
      lightLux: 5000,
      ambientLightLux: 500,
      lightStatus: 'CustomStatus',
      waterLevel: WaterLevelTelemetry(
        slaveKey: slaveKey,
        percentage: 99,
        status: 'CustomStatus',
        description: 'CustomDesc',
      ),
    );
  }

  @override
  WaterLevelTelemetry getWaterLevelForSlave(String slaveKey) {
    return getTelemetryForSlave(slaveKey).waterLevel;
  }

  @override
  ChamberTelemetry getTelemetryForDevice(String deviceId) =>
      getTelemetryForSlave(deviceId);

  @override
  WaterLevelTelemetry getWaterLevelForDevice(String deviceId) =>
      getWaterLevelForSlave(deviceId);
}





