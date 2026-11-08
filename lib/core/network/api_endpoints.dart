/// Definisi endpoint REST API NestJS yang akan datang
/// Disesuaikan dengan domain Monitoring, Kontrol Perangkat, Sensor, dan Settings
class ApiEndpoints {
  ApiEndpoints._();

  // Authentication & Session
  static const String login = '/auth/login';
  static const String logout = '/auth/logout';
  static const String profile = '/auth/profile';

  // Dashboard & Overview
  static const String dashboardSummary = '/dashboard/summary';

  // Monitoring & Telemetry
  static const String monitoringMetrics = '/monitoring/metrics';
  static const String monitoringLogs = '/monitoring/logs';
  static String chamberTelemetryLatest(String slaveKey) =>
      '/chambers/$slaveKey/telemetry/latest';
  static String chamberTelemetryHistory(String slaveKey, {String? range}) =>
      '/chambers/$slaveKey/telemetry/history${range != null ? '?range=$range' : ''}';
  static String chamberTelemetryReadings(String slaveKey, {int? limit}) =>
      '/chambers/$slaveKey/telemetry/readings${limit != null ? '?limit=$limit' : ''}';
  static String chamberSpectralLatest(String slaveKey) =>
      '/chambers/$slaveKey/spectral/latest';
  static String chamberSpectralHistory(String slaveKey, {String? range}) =>
      '/chambers/$slaveKey/spectral/history${range != null ? '?range=$range' : ''}';

  // Kontrol Perangkat (Device Control)
  static const String devices = '/devices';
  static String deviceDetail(String id) => '/devices/$id';
  static String deviceCommand(String id) => '/devices/$id/command';

  // Sensor
  static const String sensors = '/sensors';
  static String sensorDetail(String id) => '/sensors/$id';
  static String sensorTelemetry(String id) => '/sensors/$id/telemetry';

  // Chamber Management
  static const String chambers = '/chambers';
  static String chamberDetail(String slaveKey) => '/chambers/$slaveKey';
  static String chamberSetpoints(String slaveKey) => '/chambers/$slaveKey/setpoints';
  static String chamberActuators(String slaveKey) => '/chambers/$slaveKey/actuators';

  // Settings
  static const String settings = '/settings';
}
