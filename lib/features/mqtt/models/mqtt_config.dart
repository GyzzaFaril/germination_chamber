import 'dart:math';

/// Konfigurasi koneksi MQTT Broker yang fleksibel dan dapat dikonfigurasi.
class MqttConfig {
  /// Default Firmware v2 topic wildcard (excludes legacy `mygerminationchamber/data`
  /// to prevent external/legacy devices from contaminating `slave1` state).
  static const List<String> defaultTopics = [
    'GerminationChamber/#',
  ];

  final String host;
  final int port;
  final String topic;
  final List<String> topics;
  final String? username;
  final String? password;
  final bool useTls;
  final String clientId;
  final Duration keepAlivePeriod;

  MqttConfig({
    this.host = '127.0.0.1',
    this.port = 1883,
    String? topic,
    List<String>? topics,
    this.username,
    this.password,
    this.useTls = false,
    String? clientId,
    this.keepAlivePeriod = const Duration(seconds: 20),
  })  : topics = topics ?? (topic != null ? [topic] : defaultTopics),
        topic = topic ??
            (topics != null && topics.isNotEmpty
                ? topics.first
                : 'GerminationChamber/#'),
        clientId = clientId ?? generateUniqueClientId();

  const MqttConfig.custom({
    this.host = '127.0.0.1',
    this.port = 1883,
    this.topic = 'GerminationChamber/#',
    this.topics = defaultTopics,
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
    List<String>? topics,
    String? username,
    String? password,
    bool? useTls,
    String? clientId,
    Duration? keepAlivePeriod,
  }) {
    List<String>? effectiveTopics = topics;
    String? effectiveTopic = topic;
    if (topics != null && topic == null) {
      effectiveTopic = topics.isNotEmpty ? topics.first : this.topic;
    } else if (topic != null && topics == null) {
      effectiveTopics = [topic];
    }

    return MqttConfig(
      host: host ?? this.host,
      port: port ?? this.port,
      topic: effectiveTopic ?? this.topic,
      topics: effectiveTopics ?? this.topics,
      username: username ?? this.username,
      password: password ?? this.password,
      useTls: useTls ?? this.useTls,
      clientId: clientId ?? this.clientId,
      keepAlivePeriod: keepAlivePeriod ?? this.keepAlivePeriod,
    );
  }
}
