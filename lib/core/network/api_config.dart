import 'dart:io';
import 'package:flutter/foundation.dart';

/// Status koneksi & autentikasi REST API sesi aktif (in-memory).
enum ApiAuthSessionStatus {
  /// Belum ada API key yang dimasukkan pada sesi ini (hanya endpoint GET yang diizinkan).
  unconfigured,

  /// API key sudah disetel di memori sesi dan siap dilampirkan ke endpoint mutasi.
  configuredReady,

  /// Permintaan mutasi atau verifikasi berhasil diterima oleh backend.
  authenticatedOk,

  /// Backend menolak `x-api-key` dengan HTTP 401 atau 403.
  unauthorized,

  /// Server backend lokal tidak dapat dihubungi (offline / timeout).
  unreachable,
}

/// Konfigurasi jaringan dan base URL terpusat untuk menghubungkan Flutter ke backend NestJS lokal.
/// Windows Desktop secara default terhubung ke loopback `http://127.0.0.1:3000/api`.
class ApiConfig {
  ApiConfig._();

  /// Default port backend NestJS
  static const int defaultPort = 3000;

  /// Override host runtime (default kosong -> menggunakan loopback 127.0.0.1 pada Windows Desktop)
  static String _customHost = const String.fromEnvironment(
    'BACKEND_HOST',
    defaultValue: '',
  );

  static int _customPort = defaultPort;

  /// API Key runtime (STRICTLY IN-MEMORY SESSION ONLY — TIDAK pernah disimpan ke SharedPreferences,
  /// file lokal, atau di-hardcode ke source/binary; otomatis hilang saat proses aplikasi keluar).
  static String? _runtimeApiKey;

  /// Notifier reaktif agar UI Settings & indikator status langsung terbarui saat host/key berubah.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Status koneksi & autentikasi REST terakhir yang diamati pada sesi ini.
  static final ValueNotifier<ApiAuthSessionStatus> sessionStatus =
      ValueNotifier<ApiAuthSessionStatus>(ApiAuthSessionStatus.unconfigured);

  static void _bumpRevision() {
    revision.value++;
  }

  /// Mengizinkan pengubahan host backend secara dinamis pada runtime (default Windows: 127.0.0.1)
  static void setCustomHost(String host) {
    _customHost = host.trim();
    _bumpRevision();
  }

  /// Mengizinkan pengubahan port backend pada runtime (default: 3000)
  static void setCustomPort(int port) {
    if (port >= 1 && port <= 65535) {
      _customPort = port;
      _bumpRevision();
    }
  }

  /// Mengembalikan host & port ke default localhost (`127.0.0.1:3000`)
  static void resetHostToDefault() {
    _customHost = '';
    _customPort = defaultPort;
    _bumpRevision();
  }

  /// Menyimpan API key operator secara runtime HANYA di memori RAM sesi aktif.
  static void setRuntimeApiKey(String? apiKey) {
    final trimmed = apiKey?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      _runtimeApiKey = null;
      sessionStatus.value = ApiAuthSessionStatus.unconfigured;
    } else {
      _runtimeApiKey = trimmed;
      sessionStatus.value = ApiAuthSessionStatus.configuredReady;
    }
    _bumpRevision();
  }

  /// Menghapus API key runtime dari memori sesi aktif.
  static void clearRuntimeApiKey() {
    _runtimeApiKey = null;
    sessionStatus.value = ApiAuthSessionStatus.unconfigured;
    _bumpRevision();
  }

  /// Mencatat hasil autentikasi/koneksi HTTP dari service REST NestJS.
  static void recordHttpOutcome({int? statusCode, bool networkError = false}) {
    if (networkError) {
      sessionStatus.value = ApiAuthSessionStatus.unreachable;
      return;
    }
    if (statusCode == 401 || statusCode == 403) {
      sessionStatus.value = ApiAuthSessionStatus.unauthorized;
      return;
    }
    if (statusCode != null && statusCode >= 200 && statusCode < 300) {
      sessionStatus.value = hasRuntimeApiKey
          ? ApiAuthSessionStatus.authenticatedOk
          : ApiAuthSessionStatus.unconfigured;
    }
  }

  /// Menunjukkan apakah sesi aktif memiliki API key runtime yang terkonfigurasi di memori.
  static bool get hasRuntimeApiKey =>
      _runtimeApiKey != null && _runtimeApiKey!.isNotEmpty;

  /// Port aktif backend NestJS
  static int get port => _customPort;

  /// Mengembalikan hostname dasar backend sesuai platform yang sedang berjalan
  static String get host {
    if (_customHost.isNotEmpty) {
      return _customHost;
    }

    if (kIsWeb) {
      return '127.0.0.1';
    }

    if (Platform.isAndroid) {
      return '10.0.2.2';
    }

    // Windows Desktop, macOS, Linux -> Loopback localhost
    return '127.0.0.1';
  }

  /// Base URL lengkap yang mencakup prefix global '/api'
  static String get baseUrl {
    return 'http://$host:$_customPort/api';
  }

  /// Memastikan API Key hanya dikirim ke endpoint NestJS aplikasi ini, tidak pernah ke layanan lain.
  static bool isTrustedBackendUri(Uri uri) {
    final configured = Uri.tryParse(baseUrl);
    if (configured == null) return false;
    return uri.scheme == configured.scheme &&
        uri.host == configured.host &&
        uri.port == configured.port &&
        uri.path.startsWith('/api');
  }

  /// Header HTTP terpusat untuk endpoint pembacaan (GET) — tidak mengirim `x-api-key` saat tidak diperlukan.
  static Map<String, String> readHeaders() {
    return const <String, String>{
      'Accept': 'application/json',
    };
  }

  /// Header HTTP terpusat untuk endpoint mutasi terproteksi (POST / PATCH / PUT / DELETE) ke NestJS.
  /// Melampirkan `x-api-key` dari memori sesi HANYA untuk URI backend NestJS yang cocok.
  static Map<String, String> writeHeaders({Uri? targetUri}) {
    final allowKey = _runtimeApiKey != null &&
        _runtimeApiKey!.isNotEmpty &&
        (targetUri == null || isTrustedBackendUri(targetUri));
    return <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (allowKey) 'x-api-key': _runtimeApiKey!,
    };
  }

  /// Timeout default untuk request HTTP
  static const Duration timeout = Duration(seconds: 10);
}
