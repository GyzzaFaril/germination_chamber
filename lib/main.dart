import 'dart:async';
import 'package:flutter/material.dart';
import 'core/constants/app_constants.dart';
import 'core/routing/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/device_control/services/actuator_api_service.dart';
import 'features/device_control/services/device_control_controller.dart';
import 'features/devices/services/device_controller.dart';
import 'features/sensor/services/telemetry_service.dart';
import 'features/mqtt/services/mqtt_service.dart';
import 'features/settings/services/settings_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  DeviceControlController.instance.apiService = ActuatorApiService();
  TelemetryService.useMqttDataSource();

  // Sinkronisasi status chamber dari backend saat startup & aktifkan polling berkala
  DeviceController.instance.startPeriodicSync();
  unawaited(DeviceController.instance.syncChambersWithBackend());

  MqttService.instance.connect();
  runApp(const MainApp());
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsController.instance,
      builder: (context, _) {
        return MaterialApp.router(
          title: AppConstants.appName,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: SettingsController.instance.themeMode,
          locale: Locale(SettingsController.instance.languageCode),
          routerConfig: AppRouter.router,
        );
      },
    );
  }
}
