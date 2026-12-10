import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../core/network/api_config.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/api_result.dart';
import '../models/chamber_item.dart';

/// Service untuk komunikasi REST API Chamber Management dengan backend NestJS
class ChamberApiService {
  final http.Client _client;

  ChamberApiService({http.Client? client}) : _client = client ?? http.Client();

  /// Mengambil daftar seluruh chamber: GET /api/chambers (atau ?includeInactive=true)
  Future<ApiResult<List<ChamberItem>>> fetchChambers({
    bool includeInactive = false,
  }) async {
    final path = includeInactive
        ? '${ApiEndpoints.chambers}?includeInactive=true'
        : ApiEndpoints.chambers;
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');

    try {
      final response = await _client.get(
        uri,
        headers: ApiConfig.readHeaders(),
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        ApiConfig.recordHttpOutcome(statusCode: 200);
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is List) {
          final items = decoded
              .whereType<Map<String, dynamic>>()
              .map((json) => ChamberItem.fromJson(json))
              .toList();
          return ApiSuccess(items);
        }
        return const ApiFailure(
          message: 'Format respon dari server tidak valid (diharapkan list)',
          statusCode: 200,
        );
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        ApiConfig.recordHttpOutcome(statusCode: response.statusCode);
        final errorMsg = _extractErrorMessage(response.body) ??
            'Autentikasi API ditolak (${response.statusCode}): periksa konfigurasi x-api-key';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal memuat daftar chamber (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      ApiConfig.recordHttpOutcome(networkError: true);
      debugPrint('[ChamberApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      ApiConfig.recordHttpOutcome(networkError: true);
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[ChamberApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan jaringan: $e',
      );
    }
  }

  /// Mengambil detail satu chamber: GET /api/chambers/:slaveKey
  Future<ApiResult<ChamberItem>> getChamber(String slaveKey) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}${ApiEndpoints.chamberDetail(slaveKey)}');

    try {
      final response = await _client.get(
        uri,
        headers: ApiConfig.readHeaders(),
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(ChamberItem.fromJson(decoded));
        }
        return const ApiFailure(
          message: 'Format respon detail chamber tidak valid',
          statusCode: 200,
        );
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        ApiConfig.recordHttpOutcome(statusCode: response.statusCode);
        final errorMsg = _extractErrorMessage(response.body) ??
            'Autentikasi API ditolak (${response.statusCode}): periksa konfigurasi x-api-key';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      } else if (response.statusCode == 404) {
        return ApiFailure(
          message: 'Kabinet $slaveKey tidak ditemukan di database',
          statusCode: 404,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal mengambil detail chamber (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      ApiConfig.recordHttpOutcome(networkError: true);
      debugPrint('[ChamberApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      ApiConfig.recordHttpOutcome(networkError: true);
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[ChamberApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan jaringan: $e',
      );
    }
  }

  /// Membuat chamber baru: POST /api/chambers
  Future<ApiResult<ChamberItem>> createChamber({
    required String slaveKey,
    required String displayName,
    bool isActive = true,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}${ApiEndpoints.chambers}');

    final payload = {
      'slaveKey': slaveKey.trim(),
      'displayName': displayName.trim(),
      'isActive': isActive,
    };

    try {
      final response = await _client.patchOrPost(
        uri,
        isPost: true,
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(ChamberItem.fromJson(decoded));
        }
        return ApiFailure(
          message: 'Format respon dari server tidak valid',
          statusCode: response.statusCode,
        );
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        ApiConfig.recordHttpOutcome(statusCode: response.statusCode);
        final errorMsg = _extractErrorMessage(response.body) ??
            'Autentikasi API ditolak (${response.statusCode}): header x-api-key tidak valid atau belum disetel';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      } else if (response.statusCode == 409) {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Kabinet dengan slaveKey "$slaveKey" sudah terdaftar';
        return ApiFailure(
          message: errorMsg,
          statusCode: 409,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal membuat chamber (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      ApiConfig.recordHttpOutcome(networkError: true);
      debugPrint('[ChamberApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      ApiConfig.recordHttpOutcome(networkError: true);
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[ChamberApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan saat membuat chamber: $e',
      );
    }
  }

  /// Memperbarui nama dan/atau status aktif chamber: PATCH /api/chambers/:slaveKey
  Future<ApiResult<ChamberItem>> updateChamber(
    String slaveKey, {
    String? displayName,
    bool? isActive,
  }) async {
    final payload = <String, dynamic>{};
    if (displayName != null) {
      payload['displayName'] = displayName.trim();
    }
    if (isActive != null) {
      payload['isActive'] = isActive;
    }

    if (payload.isEmpty) {
      return const ApiFailure(
        message: 'Tidak ada data perubahan yang dikirim',
      );
    }

    final uri = Uri.parse('${ApiConfig.baseUrl}${ApiEndpoints.chamberDetail(slaveKey)}');

    try {
      final response = await _client.patchOrPost(
        uri,
        isPost: false,
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(ChamberItem.fromJson(decoded));
        }
        return const ApiFailure(
          message: 'Format respon dari server tidak valid',
          statusCode: 200,
        );
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        ApiConfig.recordHttpOutcome(statusCode: response.statusCode);
        final errorMsg = _extractErrorMessage(response.body) ??
            'Autentikasi API ditolak (${response.statusCode}): header x-api-key tidak valid atau belum disetel';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      } else if (response.statusCode == 404) {
        return ApiFailure(
          message: 'Kabinet $slaveKey tidak ditemukan di database',
          statusCode: 404,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal memperbarui chamber (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      ApiConfig.recordHttpOutcome(networkError: true);
      debugPrint('[ChamberApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      ApiConfig.recordHttpOutcome(networkError: true);
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[ChamberApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan saat menyimpan perubahan: $e',
      );
    }
  }

  /// Menonaktifkan chamber (soft delete: is_active = false)
  Future<ApiResult<ChamberItem>> deactivateChamber(String slaveKey) async {
    return updateChamber(slaveKey, isActive: false);
  }

  String? _extractErrorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded.containsKey('message')) {
        final msg = decoded['message'];
        if (msg is List) {
          return msg.join(', ');
        }
        return msg.toString();
      }
    } catch (_) {}
    return null;
  }
}

extension _HttpClientExt on http.Client {
  Future<http.Response> patchOrPost(
    Uri uri, {
    required bool isPost,
    required String body,
  }) {
    final headers = ApiConfig.writeHeaders(targetUri: uri);
    if (isPost) {
      return post(uri, headers: headers, body: body).timeout(ApiConfig.timeout);
    } else {
      return patch(uri, headers: headers, body: body).timeout(ApiConfig.timeout);
    }
  }
}
