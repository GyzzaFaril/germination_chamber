import 'dart:io';
import 'package:flutter/foundation.dart';

/// Konfigurasi jaringan dan base URL terpusat untuk menghubungkan Flutter ke backend NestJS.
/// Mendukung konfigurasi otomatis untuk Windows Desktop, Android emulator, dan perangkat Android fisik via LAN IP.
class ApiConfig {
  ApiConfig._();

  /// Default port backend NestJS
  static const int defaultPort = 3000;

  /// Default IP host LAN untuk pengujian Android fisik (dapat dioverride via setCustomHost atau String.fromEnvironment)
  static String _customHost = const String.fromEnvironment(
    'BACKEND_HOST',
    defaultValue: '',
  );

  /// Mengizinkan pengubahan host backend secara dinamis pada runtime (misal dari menu Settings aplikasi)
  static void setCustomHost(String host) {
    _customHost = host.trim();
  }

  /// Mengembalikan hostname dasar backend sesuai platform yang sedang berjalan
  static String get host {
    if (_customHost.isNotEmpty) {
      return _customHost;
    }

    if (kIsWeb) {
      return '127.0.0.1';
    }

    if (Platform.isAndroid) {
      // PERHATIAN: 127.0.0.1 pada Android merujuk ke internal perangkat Android itu sendiri,
      // bukan komputer Mini PC/host. Untuk emulator standar Android Studio digunakan 10.0.2.2.
      // Untuk perangkat Android fisik di jaringan yang sama, gunakan IP LAN PC (misal: 192.168.1.x).
      // Default fallback jika belum disetel adalah 10.0.2.2 untuk emulator, atau 192.168.100.187 jika di LAN.
      return '10.0.2.2';
    }

    // Windows Desktop, macOS, Linux
    return '127.0.0.1';
  }

  /// Base URL lengkap yang mencakup prefix global '/api'
  static String get baseUrl {
    return 'http://$host:$defaultPort/api';
  }

  /// Timeout default untuk request HTTP
  static const Duration timeout = Duration(seconds: 10);
}
