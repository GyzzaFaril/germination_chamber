import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../core/network/api_config.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/api_result.dart';
import '../models/actuator_api_models.dart';

/// Service untuk komunikasi REST API Kontrol Aktuator dengan backend NestJS
class ActuatorApiService {
  final http.Client _client;

  ActuatorApiService({http.Client? client}) : _client = client ?? http.Client();

  /// Mengambil target perintah tersimpan dan feedback terakhir: GET /api/chambers/:slaveKey/actuators
  Future<ApiResult<ActuatorsGetResponse>> fetchActuators(String slaveKey) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}${ApiEndpoints.chamberActuators(slaveKey)}');

    try {
      final response = await _client.get(
        uri,
        headers: ApiConfig.readHeaders(),
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        ApiConfig.recordHttpOutcome(statusCode: 200);
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(ActuatorsGetResponse.fromJson(decoded));
        }
        return const ApiFailure(
          message: 'Format respon dari server tidak valid',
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
            'Gagal memuat data aktuator (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      ApiConfig.recordHttpOutcome(networkError: true);
      debugPrint('[ActuatorApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      ApiConfig.recordHttpOutcome(networkError: true);
      return const ApiFailure(
        message: 'Waktu tunggu koneksi ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[ActuatorApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan sistem: $e',
      );
    }
  }

  /// Mengirim perintah kontrol aktuator: POST /api/chambers/:slaveKey/actuators
  Future<ApiResult<ActuatorPostResponse>> sendCommand(
    String slaveKey,
    ActuatorCommandRequest request,
  ) async {
    if (request.commandId != null) {
      final trimmedCid = request.commandId!.trim();
      if (trimmedCid.isEmpty ||
          trimmedCid.length > ActuatorCommandRequest.maxCommandIdLength) {
        return const ApiFailure(
          message: "Panjang 'command_id' harus antara 1 hingga 39 karakter",
          statusCode: 400,
        );
      }
    }

    final uri = Uri.parse('${ApiConfig.baseUrl}${ApiEndpoints.chamberActuators(slaveKey)}');

    try {
      final body = jsonEncode(request.toJson());
      final response = await _client.post(
        uri,
        headers: ApiConfig.writeHeaders(targetUri: uri),
        body: body,
      ).timeout(ApiConfig.timeout);

      if (response.statusCode == 200) {
        ApiConfig.recordHttpOutcome(statusCode: 200);
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return ApiSuccess(ActuatorPostResponse.fromJson(decoded));
        }
        return const ApiFailure(
          message: 'Format respon sukses tidak valid',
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
      } else if (response.statusCode == 400) {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Perintah aktuator tidak valid';
        return ApiFailure(
          message: errorMsg,
          statusCode: 400,
        );
      } else if (response.statusCode == 404) {
        return ApiFailure(
          message: 'Kabinet $slaveKey tidak ditemukan',
          statusCode: 404,
        );
      } else {
        final errorMsg = _extractErrorMessage(response.body) ??
            'Gagal mengirim perintah (${response.statusCode})';
        return ApiFailure(
          message: errorMsg,
          statusCode: response.statusCode,
        );
      }
    } on SocketException catch (e) {
      debugPrint('[ActuatorApiService] SocketException: $e');
      return const ApiFailure(
        message: 'Tidak dapat terhubung ke server backend NestJS',
      );
    } on TimeoutException {
      ApiConfig.recordHttpOutcome(networkError: true);
      return const ApiFailure(
        message: 'Waktu tunggu pengiriman ke server habis (timeout)',
      );
    } catch (e) {
      debugPrint('[ActuatorApiService] Exception: $e');
      return ApiFailure(
        message: 'Terjadi kesalahan saat mengirim perintah: $e',
      );
    }
  }

  String? _extractErrorMessage(String responseBody) {
    try {
      final dynamic decoded = jsonDecode(responseBody);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'];
        if (message is String) {
          return message;
        } else if (message is List && message.isNotEmpty) {
          return message.first.toString();
        }
      }
    } catch (_) {}
    return null;
  }
}
