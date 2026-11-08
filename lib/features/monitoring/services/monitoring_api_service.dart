import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../core/network/api_config.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/api_result.dart';
import '../models/monitoring_api_models.dart';

/// Service untuk komunikasi REST API Monitoring dengan backend NestJS
class MonitoringApiService {
  final http.Client _client;

  MonitoringApiService({http.Client? client})
      : _client = client ?? http.Client();

  /// Mengambil data telemetri sensor terbaru untuk satu chamber:
  /// GET /api/chambers/:slaveKey/telemetry/latest
  Future<ApiResult<LatestTelemetryDto?>> fetchLatestTelemetry(
    String slaveKey,
  ) async {
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}${ApiEndpoints.chamberTelemetryLatest(slaveKey)}',
    );

    try {
      final response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
        },
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        if (response.body.isEmpty || response.body.trim() == 'null') {
          return const ApiSuccess(null);
        }
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(LatestTelemetryDto.fromJson(decoded));
        } else if (decoded == null) {
          return const ApiSuccess(null);
        }
        return const ApiFailure(
          message: 'Format respon telemetri terbaru dari server tidak valid',
          statusCode: 200,
        );
      } else if (response.statusCode == 404) {
        return ApiFailure(
          message: 'Kabinet $slaveKey tidak ditemukan di database',
          statusCode: 404,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal memuat telemetri terbaru (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      debugPrint('[MonitoringApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[MonitoringApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan jaringan: $e',
      );
    }
  }

  /// Mengambil histori telemetri dengan downsampling bucket:
  /// GET /api/chambers/:slaveKey/telemetry/history?range=1h|6h|24h|7d
  Future<ApiResult<TelemetryHistoryResponse>> fetchTelemetryHistory(
    String slaveKey, {
    String range = '24h',
  }) async {
    final normalizedRange = range.trim().toLowerCase();
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}${ApiEndpoints.chamberTelemetryHistory(slaveKey, range: normalizedRange)}',
    );

    try {
      final response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
        },
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(TelemetryHistoryResponse.fromJson(decoded));
        }
        return const ApiFailure(
          message: 'Format respon histori telemetri tidak valid',
          statusCode: 200,
        );
      } else if (response.statusCode == 404) {
        return ApiFailure(
          message: 'Kabinet $slaveKey tidak ditemukan di database',
          statusCode: 404,
        );
      } else if (response.statusCode == 400) {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Rentang waktu tidak valid ($normalizedRange)';
        return ApiFailure(
          message: errorMsg,
          statusCode: 400,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal memuat histori telemetri (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      debugPrint('[MonitoringApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[MonitoringApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan jaringan: $e',
      );
    }
  }

  /// Mengambil daftar baris pembacaan telemetri mentah terbaru:
  /// GET /api/chambers/:slaveKey/telemetry/readings?limit=20
  Future<ApiResult<List<TelemetryReadingRowDto>>> fetchLatestReadings(
    String slaveKey, {
    int limit = 20,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}${ApiEndpoints.chamberTelemetryReadings(slaveKey, limit: limit)}',
    );

    try {
      final response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
        },
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is List) {
          final items = decoded
              .whereType<Map<String, dynamic>>()
              .map(TelemetryReadingRowDto.fromJson)
              .toList();
          return ApiSuccess(items);
        }
        return const ApiFailure(
          message: 'Format respon readings tidak valid (diharapkan list)',
          statusCode: 200,
        );
      } else if (response.statusCode == 404) {
        return ApiFailure(
          message: 'Kabinet $slaveKey tidak ditemukan di database',
          statusCode: 404,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal memuat pembacaan sensor (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      debugPrint('[MonitoringApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[MonitoringApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan jaringan: $e',
      );
    }
  }

  /// Mengambil data spektral AS7341 paling mutakhir:
  /// GET /api/chambers/:slaveKey/spectral/latest
  Future<ApiResult<LatestSpectralDto?>> fetchLatestSpectral(
    String slaveKey,
  ) async {
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}${ApiEndpoints.chamberSpectralLatest(slaveKey)}',
    );

    try {
      final response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
        },
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        if (response.body.isEmpty || response.body.trim() == 'null') {
          return const ApiSuccess(null);
        }
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(LatestSpectralDto.fromJson(decoded));
        } else if (decoded == null) {
          return const ApiSuccess(null);
        }
        return const ApiFailure(
          message: 'Format respon spektral terbaru tidak valid',
          statusCode: 200,
        );
      } else if (response.statusCode == 404) {
        return ApiFailure(
          message: 'Kabinet $slaveKey tidak ditemukan di database',
          statusCode: 404,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal memuat spektral terbaru (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      debugPrint('[MonitoringApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[MonitoringApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan jaringan: $e',
      );
    }
  }

  /// Mengambil histori data spektral dengan downsampling:
  /// GET /api/chambers/:slaveKey/spectral/history?range=1h|6h|24h|7d
  Future<ApiResult<SpectralHistoryResponse>> fetchSpectralHistory(
    String slaveKey, {
    String range = '24h',
  }) async {
    final normalizedRange = range.trim().toLowerCase();
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}${ApiEndpoints.chamberSpectralHistory(slaveKey, range: normalizedRange)}',
    );

    try {
      final response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
        },
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(SpectralHistoryResponse.fromJson(decoded));
        }
        return const ApiFailure(
          message: 'Format respon histori spektral tidak valid',
          statusCode: 200,
        );
      } else if (response.statusCode == 404) {
        return ApiFailure(
          message: 'Kabinet $slaveKey tidak ditemukan di database',
          statusCode: 404,
        );
      } else if (response.statusCode == 400) {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Rentang waktu spektral tidak valid ($normalizedRange)';
        return ApiFailure(
          message: errorMsg,
          statusCode: 400,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal memuat histori spektral (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      debugPrint('[MonitoringApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[MonitoringApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan jaringan: $e',
      );
    }
  }

  /// Helper untuk mengekstrak pesan error ramah pengguna dari respon JSON backend NestJS
  static String? _extractErrorMessage(String body) {
    try {
      final dynamic decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'];
        if (message is String) {
          return message;
        } else if (message is List) {
          return message.join(', ');
        }
      }
    } catch (_) {
      // Abaikan jika bukan JSON
    }
    return null;
  }
}
