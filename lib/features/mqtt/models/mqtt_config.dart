import 'dart:math';

/// Konfigurasi koneksi MQTT Broker yang fleksibel dan dapat dikonfigurasi.
class MqttConfig {
  final String host;
  final int port;
  final String topic;
  final String? username;
  final String? password;
  final bool useTls;
  final String clientId;
  final Duration keepAlivePeriod;

  MqttConfig({
    this.host = 'broker.hivemq.com',
    this.port = 1883,
    this.topic = 'GerminationChamber/#',
    this.username,
    this.password,
    this.useTls = false,
    String? clientId,
    this.keepAlivePeriod = const Duration(seconds: 20),
  }) : clientId = clientId ?? generateUniqueClientId();

  const MqttConfig.custom({
    this.host = 'broker.hivemq.com',
    this.port = 1883,
    this.topic = 'GerminationChamber/#',
    this.username,
    this.password,
    this.useTls = false,
    required this.clientId,
    this.keepAlivePeriod = const Duration(seconds: 20),
  });

  /// Menghasilkan Client ID unik untuk setiap sesi aplikasi: flutter_gc_[timestamp]_[random]
  static String generateUniqueClientId() {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final randomSuffix = Random().nextInt(10000).toString().padLeft(4, '0');
    return 'flutter_gc_${timestamp}_$randomSuffix';
  }

  MqttConfig copyWith({
    String? host,
    int? port,
    String? topic,
    String? username,
    String? password,
    bool? useTls,
    String? clientId,
    Duration? keepAlivePeriod,
  }) {
    return MqttConfig(
      host: host ?? this.host,
      port: port ?? this.port,
      topic: topic ?? this.topic,
      username: username ?? this.username,
      password: password ?? this.password,
      useTls: useTls ?? this.useTls,
      clientId: clientId ?? this.clientId,
      keepAlivePeriod: keepAlivePeriod ?? this.keepAlivePeriod,
    );
  }
}
