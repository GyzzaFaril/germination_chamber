import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart' as mqtt;
import 'package:mqtt_client/mqtt_server_client.dart';
import '../../devices/services/device_controller.dart';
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

  Timer? _reconnectTimer;
  bool _isManualDisconnect = false;
  int _reconnectAttempts = 0;
  static const int _maxReconnectAttempts = 5;
  static const Duration _reconnectDelay = Duration(seconds: 5);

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
    if (_connectionState.value == MqttConnectionState.connected ||
        _connectionState.value == MqttConnectionState.connecting) {
      disconnect();
      connect();
    }
  }

  /// Memulai koneksi ke MQTT broker dengan proteksi idempotency ketat
  Future<bool> connect() async {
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
      '[MQTT] connecting: host=${_config.host}, port=${_config.port}, clientId=$clientId, topic=${_config.topic}',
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
        _subscribeToTopic(client, sessionToken);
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

  void _subscribeToTopic(MqttServerClient targetClient, int sessionToken) {
    if (_client != targetClient ||
        _sessionToken != sessionToken ||
        _connectionState.value != MqttConnectionState.connected) {
      return;
    }
    targetClient.subscribe(_config.topic, mqtt.MqttQos.atMostOnce);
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

  /// Memproses payload string mentah (baik dari jaringan MQTT maupun simulasi test)
  void handleIncomingPayload(String rawPayload, {String? topic}) {
    if (topic != null) {
      debugPrint('[MQTT] message received: topic=$topic');
    }
    debugPrint('[MQTT] message received: $rawPayload');
    _messageStreamController.add(rawPayload);

    // Parse menggunakan parser aman
    final root = MqttPayloadParser.parse(rawPayload);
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
    if (_isManualDisconnect) return;

    // Jangan menjadwalkan reconnect jika sudah connected atau sedang connecting
    if (_connectionState.value == MqttConnectionState.connected ||
        _connectionState.value == MqttConnectionState.connecting) {
      return;
    }

    // Guard: jangan membuat timer reconnect tambahan jika sudah ada timer aktif
    if (_reconnectTimer != null && _reconnectTimer!.isActive) {
      return;
    }

    if (_reconnectAttempts >= _maxReconnectAttempts) {
      debugPrint('[MQTT] error: Telah mencapai batas maksimum reconnect ($_maxReconnectAttempts). Berhenti mencoba otomatis.');
      return;
    }

    _reconnectAttempts++;
    debugPrint('[MQTT] connecting: Menjadwalkan reconnect #$_reconnectAttempts dalam ${_reconnectDelay.inSeconds} detik...');

    _reconnectTimer = Timer(_reconnectDelay, () {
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
    _connectionState.dispose();
  }
}
