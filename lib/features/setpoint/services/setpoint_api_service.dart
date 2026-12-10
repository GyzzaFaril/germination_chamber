import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../core/network/api_config.dart';
import '../../../core/network/api_result.dart';
import '../models/setpoint_data.dart';

/// Service untuk komunikasi REST API Setpoint dengan backend NestJS
class SetpointApiService {
  final http.Client _client;

  SetpointApiService({http.Client? client}) : _client = client ?? http.Client();

  /// Mengambil data setpoint dari backend: GET /api/chambers/:slaveKey/setpoints
  Future<ApiResult<SetpointData>> fetchSetpoints(String slaveKey) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/chambers/$slaveKey/setpoints');

    try {
      final response = await _client.get(
        uri,
        headers: ApiConfig.readHeaders(),
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(SetpointData.fromJson(decoded));
        }
        return const ApiFailure(
          message: 'Format respon dari server tidak valid',
          statusCode: 200,
        );
      } else if (response.statusCode == 401 || response.statusCode == 403) {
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
            'Gagal memuat setpoint (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      ApiConfig.recordHttpOutcome(networkError: true);
      debugPrint('[SetpointApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      ApiConfig.recordHttpOutcome(networkError: true);
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[SetpointApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan jaringan: $e',
      );
    }
  }

  /// Memperbarui sebagian konfigurasi setpoint: PATCH /api/chambers/:slaveKey/setpoints
  /// [changedFields] hanya memuat field yang nilainya berbeda dari server
  Future<ApiResult<SetpointData>> updateSetpoints(
    String slaveKey,
    Map<String, dynamic> changedFields,
  ) async {
    if (changedFields.isEmpty) {
      return const ApiFailure(message: 'Tidak ada perubahan field untuk disimpan');
    }

    final uri = Uri.parse('${ApiConfig.baseUrl}/chambers/$slaveKey/setpoints');

    try {
      final response = await _client.patch(
        uri,
        headers: ApiConfig.writeHeaders(targetUri: uri),
        body: jsonEncode(changedFields),
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        ApiConfig.recordHttpOutcome(statusCode: 200);
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(SetpointData.fromJson(decoded));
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
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal menyimpan setpoint (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      ApiConfig.recordHttpOutcome(networkError: true);
      debugPrint('[SetpointApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      ApiConfig.recordHttpOutcome(networkError: true);
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[SetpointApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan saat menyimpan: $e',
      );
    }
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
