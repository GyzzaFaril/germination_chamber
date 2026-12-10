import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart' as mqtt;
import 'package:mqtt_client/mqtt_server_client.dart';
import '../../devices/services/device_controller.dart';
import '../../device_control/services/device_control_controller.dart';
import '../../sensor/services/telemetry_service.dart';
import '../models/mqtt_config.dart';
import '../models/mqtt_connection_state.dart';
import 'mqtt_payload_parser.dart';

/// Service untuk koneksi MQTT, langganan topik, dan penanganan payload realtime.
/// Bertindak sebagai single-point-of-contact antara broker MQTT dan state aplikasi.
class MqttService {
  MqttService._({MqttConfig? config, DeviceController? deviceController})
      : _config = config ?? MqttConfig(),
        _deviceController = deviceController ?? DeviceController.instance;

  static final MqttService instance = MqttService._();

  MqttConfig _config;
  final DeviceController _deviceController;

  MqttServerClient? _client;
  int _sessionToken = 0;
  final ValueNotifier<MqttConnectionState> _connectionState =
      ValueNotifier<MqttConnectionState>(MqttConnectionState.disconnected);

  final StreamController<String> _messageStreamController =
      StreamController<String>.broadcast();
  final StreamController<Map<String, dynamic>> _ackStreamController =
      StreamController<Map<String, dynamic>>.broadcast();

  Timer? _reconnectTimer;
  bool _isManualDisconnect = false;
  bool _directConnectionEnabled = false;
  int _reconnectAttempts = 0;
  static const Duration baseReconnectDelay = Duration(seconds: 2);
  static const Duration maxReconnectDelay = Duration(seconds: 60);

  /// Menunjukkan apakah koneksi MQTT langsung dari Flutter diizinkan.
  /// Secara default `false` pada arsitektur deployment lokal (Flutter berkomunikasi murni via REST API ke NestJS).
  bool get isDirectConnectionEnabled => _directConnectionEnabled;

  /// Hanya untuk pengujian terisolasi backward-compatibility pada unit test MQTT.
  /// Aplikasi operasional Flutter Windows TIDAK pernah mengaktifkan koneksi MQTT langsung.
  @visibleForTesting
  void setDirectConnectionEnabled(bool enabled) {
    _directConnectionEnabled = enabled;
    if (!enabled) {
      disconnect();
    }
  }

  /// Stream pesan ACK dari topik GerminationChamber/{slaveKey}/ack
  Stream<Map<String, dynamic>> get ackStream => _ackStreamController.stream;

  /// Jumlah percobaan reconnect saat ini
  @visibleForTesting
  int get reconnectAttempts => _reconnectAttempts;

  /// Perhitungan exponential backoff berkelanjutan dengan batas maksimum (2s -> 4s -> 8s -> ... -> 60s)
  @visibleForTesting
  static Duration computeBackoffDelay(int attempt) {
    final safeAttempt = attempt <= 1 ? 0 : (attempt - 1).clamp(0, 6);
    final secs = baseReconnectDelay.inSeconds * math.pow(2, safeAttempt).toInt();
    return Duration(
      seconds: secs.clamp(baseReconnectDelay.inSeconds, maxReconnectDelay.inSeconds),
    );
  }

  /// Konfigurasi aktif saat ini
  MqttConfig get config => _config;

  /// Client ID yang aktif untuk sesi koneksi saat ini
  String get activeClientId => _config.clientId;

  /// Session token saat ini (untuk verifikasi pengujian callback safety)
  @visibleForTesting
  int get sessionToken => _sessionToken;

  /// Timer reconnect aktif (untuk pengujian)
  @visibleForTesting
  Timer? get reconnectTimer => _reconnectTimer;

  /// ValueNotifier untuk status koneksi saat ini
  ValueListenable<MqttConnectionState> get connectionStateListenable =>
      _connectionState;

  MqttConnectionState get connectionState => _connectionState.value;

  /// Stream payload string mentah yang diterima
  Stream<String> get messageStream => _messageStreamController.stream;

  /// Mengubah konfigurasi broker
  void setConfig(MqttConfig newConfig) {
    _config = newConfig;
    if (!_directConnectionEnabled) {
      return;
    }
    if (_connectionState.value == MqttConnectionState.connected ||
        _connectionState.value == MqttConnectionState.connecting) {
      disconnect();
      connect();
    }
  }

  /// Memulai koneksi ke MQTT broker dengan proteksi idempotency ketat.
  /// Dinonaktifkan secara default pada arsitektur REST-only lokal.
  Future<bool> connect() async {
    if (!_directConnectionEnabled) {
      _cancelReconnect();
      _connectionState.value = MqttConnectionState.disconnected;
      debugPrint(
        '[MQTT] Direct MQTT connection disabled: Flutter operates exclusively via NestJS REST API.',
      );
      return false;
    }

    _isManualDisconnect = false;
    _cancelReconnect();

    // GUARD 1: Idempotency check. Jangan buat koneksi baru jika sudah connected atau sedang connecting
    if (_connectionState.value == MqttConnectionState.connected ||
        _connectionState.value == MqttConnectionState.connecting) {
      debugPrint('[MQTT] connect() diabaikan: status sudah ${_connectionState.value.name}');
      return _connectionState.value == MqttConnectionState.connected;
    }

    _connectionState.value = MqttConnectionState.connecting;

    // CLEANUP: Bersihkan client lama sebelum menginstansiasi yang baru
    _cleanupOldClient();

    // GENERATE CLIENT ID BARU: Setiap sesi koneksi/reconnect selalu mendapatkan clientId unik baru
    final clientId = MqttConfig.generateUniqueClientId();
    _config = _config.copyWith(clientId: clientId);

    final sessionToken = ++_sessionToken;

    debugPrint(
      '[MQTT] connecting: host=${_config.host}, port=${_config.port}, clientId=$clientId, topics=${_config.topics.join(", ")}',
    );

    try {
      final client = MqttServerClient(_config.host, clientId);
      client.port = _config.port;
      client.secure = _config.useTls;
      client.keepAlivePeriod = _config.keepAlivePeriod.inSeconds;
      client.autoReconnect = false; // Kelola reconnect secara eksplisit via MqttService
      client.logging(on: false);

      // Simpan reference client aktif
      _client = client;

      // CALLBACK SAFETY: Callback hanya berlaku jika client instance DAN session token masih aktif
      client.onConnected = () {
        if (_client != client || _sessionToken != sessionToken) return;
        _onConnected(clientId);
      };
      client.onDisconnected = () {
        if (_client != client || _sessionToken != sessionToken) return;
        _onDisconnected(clientId, client.connectionStatus);
      };
      client.onSubscribed = (topic) {
        if (_client != client || _sessionToken != sessionToken) return;
        debugPrint('[MQTT] subscribed: topic=$topic');
      };

      final connMessage = mqtt.MqttConnectMessage()
          .withClientIdentifier(clientId)
          .startClean();

      if (_config.username != null && _config.username!.isNotEmpty) {
        connMessage.authenticateAs(_config.username!, _config.password ?? '');
      }

      client.connectionMessage = connMessage;

      final status = await client.connect(_config.username, _config.password);

      // Pastikan client dan session token tidak digantikan saat await berlangsung
      if (_client != client || _sessionToken != sessionToken) {
        debugPrint('[MQTT] connect() diabaikan karena client telah digantikan saat in-flight.');
        return false;
      }

      if (status?.state == mqtt.MqttConnectionState.connected ||
          client.connectionStatus?.state == mqtt.MqttConnectionState.connected) {
        _cancelReconnect();
        _reconnectAttempts = 0;
        _connectionState.value = MqttConnectionState.connected;
        _subscribeToTopics(client, sessionToken);
        _listenToUpdates(client, sessionToken);
        return true;
      } else {
        final statusStr = client.connectionStatus?.state.toString().split('.').last ?? 'unknown';
        final returnCodeStr = client.connectionStatus?.returnCode.toString().split('.').last ?? 'none';
        debugPrint('[MQTT] error: Gagal terhubung (status=$statusStr, returnCode=$returnCodeStr)');
        _connectionState.value = MqttConnectionState.error;
        _scheduleReconnect();
        return false;
      }
    } on SocketException catch (e) {
      debugPrint('[MQTT] error: SocketException: $e');
      _connectionState.value = MqttConnectionState.error;
      _scheduleReconnect();
      return false;
    } catch (e, stack) {
      debugPrint('[MQTT] error: $e\n$stack');
      _connectionState.value = MqttConnectionState.error;
      _scheduleReconnect();
      return false;
    }
  }

  void _subscribeToTopics(MqttServerClient targetClient, int sessionToken) {
    if (_client != targetClient ||
        _sessionToken != sessionToken ||
        _connectionState.value != MqttConnectionState.connected) {
      return;
    }
    for (final topic in _config.topics) {
      targetClient.subscribe(topic, mqtt.MqttQos.atMostOnce);
    }
  }

  void _listenToUpdates(MqttServerClient targetClient, int sessionToken) {
    targetClient.updates?.listen(
      (List<mqtt.MqttReceivedMessage<mqtt.MqttMessage>> messages) {
        if (_client != targetClient || _sessionToken != sessionToken) return;
        for (final message in messages) {
          final recMess = message.payload;
          if (recMess is mqtt.MqttPublishMessage) {
            final payload = mqtt.MqttPublishPayload.bytesToStringAsString(
              recMess.payload.message,
            );
            handleIncomingPayload(payload, topic: message.topic);
          }
        }
      },
      onError: (error) {
        if (_client != targetClient || _sessionToken != sessionToken) return;
        debugPrint('[MQTT] error pada update stream: $error');
      },
    );
  }

  /// Mengecek apakah topic berasal dari kanal legacy yang harus diisolasi dari v2.
  static bool isLegacyTopic(String? topic) {
    if (topic == null || topic.isEmpty) return false;
    final trimmed = topic.trim();
    return trimmed == 'mygerminationchamber/data' ||
        trimmed.startsWith('mygerminationchamber/');
  }

  /// Mengecek apakah subtopik di bawah GerminationChamber/# bukan payload telemetri data
  /// (misalnya /ack, /control, /setpoint, /mode).
  static bool isNonTelemetrySubtopic(String? topic) {
    if (topic == null || topic.isEmpty) return false;
    final trimmed = topic.trim();
    return trimmed.endsWith('/ack') ||
        trimmed.endsWith('/control') ||
        trimmed.endsWith('/setpoint') ||
        trimmed.endsWith('/mode');
  }

  /// Ekstraksi slaveKey dari topic MQTT jika tersedia.
  /// Format yang didukung:
  /// - 'GerminationChamber/slaveX/data' atau 'GerminationChamber/slaveX' -> 'slaveX'
  /// Topik legacy 'mygerminationchamber/data' diisolasi (mengembalikan null).
  static String? extractSlaveKeyFromTopic(String? topic) {
    if (topic == null || topic.isEmpty) return null;
    final trimmed = topic.trim();
    if (isLegacyTopic(trimmed)) return null;

    final match = RegExp(r'GerminationChamber/([^/]+)').firstMatch(trimmed);
    if (match != null) {
      final key = match.group(1);
      if (key != null && key != '#' && key != '+') {
        return key;
      }
    }
    return null;
  }

  /// Memproses payload string mentah (baik dari jaringan MQTT maupun simulasi test)
  void handleIncomingPayload(String rawPayload, {String? topic}) {
    if (topic != null) {
      debugPrint('[MQTT] message received: topic=$topic');
    }

    // Isolasi topik legacy agar tidak menimpa state Firmware v2 (slave1)
    if (isLegacyTopic(topic)) {
      debugPrint(
        '[MQTT] Legacy topic "$topic" diabaikan agar tidak mencemari state Firmware v2.',
      );
      return;
    }

    // Tangani subtopik /ack secara langsung untuk memperbarui status perintah & mode tanpa polling
    if (topic != null && topic.trim().endsWith('/ack')) {
      try {
        final decoded = jsonDecode(rawPayload);
        if (decoded is Map) {
          final ackMap = Map<String, dynamic>.from(decoded);
          final ackSlave =
              (ackMap['slaveKey'] as String?) ?? extractSlaveKeyFromTopic(topic) ?? 'slave1';
          _ackStreamController.add(ackMap);
          DeviceControlController.instance.handleIncomingAck(ackSlave, ackMap);
        }
      } catch (e) {
        debugPrint('[MQTT] ACK JSON tidak valid, diabaikan: $e');
      }
      return;
    }

    // Abaikan subtopik non-telemetri lainnya (control/setpoint/mode) dari wildcard GerminationChamber/#
    if (isNonTelemetrySubtopic(topic)) {
      return;
    }

    debugPrint('[MQTT] message received: $rawPayload');
    _messageStreamController.add(rawPayload);

    final targetSlave = extractSlaveKeyFromTopic(topic) ?? 'slave1';

    // Parse menggunakan parser aman dengan target slave kontekstual dari topic
    final root = MqttPayloadParser.parse(
      rawPayload,
      defaultSlaveKey: targetSlave,
    );
    if (root != null) {
      TelemetryService.useMqttDataSource();
      // Perbarui realtime state di DeviceController
      _deviceController.updateFromRoot(root);
    } else {
      debugPrint('[MQTT] error: Payload diabaikan karena format tidak valid. State saat ini dipertahankan.');
    }
  }

  void _onConnected(String clientId) {
    _cancelReconnect();
    _reconnectAttempts = 0;
    debugPrint('[MQTT] connected: clientId=$clientId');
    _connectionState.value = MqttConnectionState.connected;
  }

  void _onDisconnected(String clientId, mqtt.MqttClientConnectionStatus? status) {
    final statusStr = status?.state.toString().split('.').last ?? 'unknown';
    final originStr = status?.disconnectionOrigin.toString().split('.').last ?? 'none';
    final returnCodeStr = status?.returnCode.toString().split('.').last ?? 'noneSpecified';
    debugPrint(
      '[MQTT] disconnected: clientId=$clientId, status=$statusStr, origin=$originStr, returnCode=$returnCodeStr',
    );
    if (_connectionState.value != MqttConnectionState.error) {
      _connectionState.value = MqttConnectionState.disconnected;
    }
    if (!_isManualDisconnect) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (!_directConnectionEnabled || _isManualDisconnect) return;

    // Jangan menjadwalkan reconnect jika sudah connected atau sedang connecting
    if (_connectionState.value == MqttConnectionState.connected ||
        _connectionState.value == MqttConnectionState.connecting) {
      return;
    }

    // Guard: jangan membuat timer reconnect tambahan jika sudah ada timer aktif
    if (_reconnectTimer != null && _reconnectTimer!.isActive) {
      return;
    }

    _reconnectAttempts++;
    final delay = computeBackoffDelay(_reconnectAttempts);
    debugPrint(
      '[MQTT] connecting: Menjadwalkan reconnect #$_reconnectAttempts dalam ${delay.inSeconds} detik (exponential backoff)...',
    );

    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!_isManualDisconnect &&
          _connectionState.value != MqttConnectionState.connected &&
          _connectionState.value != MqttConnectionState.connecting) {
        connect();
      }
    });
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _cleanupOldClient() {
    final oldClient = _client;
    _client = null;
    _sessionToken++;

    if (oldClient != null) {
      try {
        oldClient.onConnected = null;
        oldClient.onDisconnected = null;
        oldClient.onSubscribed = null;
        oldClient.onAutoReconnect = null;
        oldClient.disconnect();
      } catch (e) {
        debugPrint('[MQTT] error saat cleanup client lama: $e');
      }
    }
  }

  /// Memutus koneksi MQTT secara manual
  void disconnect() {
    _isManualDisconnect = true;
    _cancelReconnect();
    _cleanupOldClient();
    _connectionState.value = MqttConnectionState.disconnected;
  }

  void dispose() {
    disconnect();
    _messageStreamController.close();
    _ackStreamController.close();
    _connectionState.dispose();
  }
}
