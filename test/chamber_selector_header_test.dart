import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:germination_chamber/main.dart';
import 'package:germination_chamber/core/routing/app_router.dart';
import 'package:germination_chamber/core/routing/app_routes.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/devices/widgets/device_selector.dart';
import 'package:germination_chamber/features/device_control/services/device_control_controller.dart';
import 'package:germination_chamber/features/notifications/services/notification_controller.dart';
import 'package:germination_chamber/features/setpoint/services/setpoint_protection.dart';
import 'package:germination_chamber/shared/widgets/app_sidebar.dart';

void main() {
  setUp(() {
    DeviceController.instance.resetToDefault();
    DeviceControlController.instance.resetToDefault();
    NotificationController.instance.resetToDefault();
    SetpointProtection.resetToDefault();
  });

  group('Verifikasi Chamber Selector di Header Semua Halaman', () {
    // -------------------------------------------------------------------------
    // 1. Sidebar tidak memiliki DeviceSelector
    // -------------------------------------------------------------------------
    testWidgets('TEST 1: AppSidebar tidak memuat DeviceSelector', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppSidebar(currentLocation: AppRoutes.dashboard),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.descendant(of: find.byType(AppSidebar), matching: find.byType(DeviceSelector)), findsNothing);
      expect(find.descendant(of: find.byType(AppSidebar), matching: find.byKey(const Key('device_selector_trigger'))), findsNothing);
    });

    // -------------------------------------------------------------------------
    // 2. Beranda (Dashboard) - Desktop (1280x800)
    // -------------------------------------------------------------------------
    testWidgets('TEST 2: Beranda menampilkan tepat 1 Chamber Selector di header pada Desktop (1280x800)', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      AppRouter.router.go(AppRoutes.dashboard);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(find.byKey(const Key('active_device_badge_dashboard')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 3. Beranda (Dashboard) - Mobile (375x667)
    // -------------------------------------------------------------------------
    testWidgets('TEST 3: Beranda menampilkan tepat 1 Chamber Selector di header pada Mobile (375x667) tanpa overflow', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      AppRouter.router.go(AppRoutes.dashboard);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 4. Control & Setpoint - Desktop (1280x800)
    // -------------------------------------------------------------------------
    testWidgets('TEST 4: Control & Setpoint menampilkan tepat 1 Chamber Selector di header pada Desktop (1280x800)', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(find.byKey(const Key('active_device_badge_control_setpoint')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 5. Control & Setpoint - Mobile (375x667)
    // -------------------------------------------------------------------------
    testWidgets('TEST 5: Control & Setpoint menampilkan tepat 1 Chamber Selector di header pada Mobile (375x667) tanpa overflow', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 6. Monitoring - Desktop (1280x800)
    // -------------------------------------------------------------------------
    testWidgets('TEST 6: Monitoring menampilkan tepat 1 Chamber Selector di header pada Desktop (1280x800)', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      AppRouter.router.go(AppRoutes.monitoring);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(find.byKey(const Key('active_device_badge_monitoring')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 7. Monitoring - Mobile (375x667)
    // -------------------------------------------------------------------------
    testWidgets('TEST 7: Monitoring menampilkan tepat 1 Chamber Selector di header pada Mobile (375x667) tanpa overflow', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      AppRouter.router.go(AppRoutes.monitoring);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 8. Pengaturan (Settings) - Desktop (1280x800)
    // -------------------------------------------------------------------------
    testWidgets('TEST 8: Pengaturan menampilkan tepat 1 Chamber Selector di header pada Desktop (1280x800)', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      AppRouter.router.go(AppRoutes.settings);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 9. Pengaturan (Settings) - Mobile (375x667)
    // -------------------------------------------------------------------------
    testWidgets('TEST 9: Pengaturan menampilkan tepat 1 Chamber Selector di header pada Mobile (375x667) tanpa overflow', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      AppRouter.router.go(AppRoutes.settings);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 10. Konsistensi state pemilihan chamber lintas halaman
    // -------------------------------------------------------------------------
    testWidgets('TEST 10: Pemilihan chamber konsisten di seluruh halaman (Beranda, Control & Setpoint, Monitoring, Pengaturan)', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Buka Dashboard
      AppRouter.router.go(AppRoutes.dashboard);
      await tester.pumpAndSettle();

      expect(DeviceController.instance.selectedSlaveKey, equals('slave1'));

      // Buka dialog pemilihan chamber melalui selector trigger di header
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();

      // Pilih Chamber 2 (slave2)
      await tester.tap(find.byKey(const Key('device_selector_option_slave2')));
      await tester.pumpAndSettle();

      expect(DeviceController.instance.selectedSlaveKey, equals('slave2'));

      // Pindah ke Control & Setpoint: selector harus menampilkan Chamber 2
      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();
      expect(DeviceController.instance.selectedSlaveKey, equals('slave2'));
      expect(find.text('Chamber 2'), findsWidgets);

      // Pindah ke Monitoring: selector harus menampilkan Chamber 2
      AppRouter.router.go(AppRoutes.monitoring);
      await tester.pumpAndSettle();
      expect(DeviceController.instance.selectedSlaveKey, equals('slave2'));
      expect(find.text('Chamber 2'), findsWidgets);

      // Pindah ke Pengaturan: selector harus menampilkan Chamber 2
      AppRouter.router.go(AppRoutes.settings);
      await tester.pumpAndSettle();
      expect(DeviceController.instance.selectedSlaveKey, equals('slave2'));
      expect(find.text('Chamber 2'), findsWidgets);
    });

    // -------------------------------------------------------------------------
    // 11. Subhalaman Pengaturan: Tombol Back to Settings berfungsi dan selector tidak mengganggu
    // -------------------------------------------------------------------------
    testWidgets('TEST 11: Subhalaman Pengaturan memiliki tombol Back yang berfungsi dan layout tidak terganggu', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Buka subhalaman Appearance
      AppRouter.router.go(AppRoutes.settingsAppearance);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('settings_back_btn')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap tombol back
      await tester.tap(find.byKey(const Key('settings_back_btn')));
      await tester.pumpAndSettle();

      // Kembali ke menu Pengaturan utama
      expect(find.byKey(const Key('settings_menu_appearance')), findsOneWidget);
      expect(find.byKey(const Key('device_selector_trigger')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 12. SetpointProtection dialog konfirmasi saat ada perubahan belum disimpan
    // -------------------------------------------------------------------------
    testWidgets('TEST 12: SetpointProtection memicu dialog konfirmasi saat beralih chamber jika ada perubahan belum disimpan', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Buka Control & Setpoint
      AppRouter.router.go(AppRoutes.controlSetpoint);
      await tester.pumpAndSettle();

      // Klik tombol increment temp setpoint untuk memicu unsaved changes
      await tester.tap(find.byKey(const Key('temp_setpoint_inc')));
      await tester.pumpAndSettle();

      // Tap Device Selector di header
      await tester.tap(find.byKey(const Key('device_selector_trigger')));
      await tester.pumpAndSettle();

      // Tap Chamber 2
      await tester.tap(find.byKey(const Key('device_selector_option_slave2')));
      await tester.pumpAndSettle();

      // Muncul dialog konfirmasi Unsaved changes
      expect(find.byKey(const Key('dialog_stay_here_btn')), findsOneWidget);

      // Batalkan (Stay)
      await tester.tap(find.byKey(const Key('dialog_stay_here_btn')));
      await tester.pumpAndSettle();

      // Slave tidak berubah, tetap slave1
      expect(DeviceController.instance.selectedSlaveKey, equals('slave1'));
    });
  });
}
