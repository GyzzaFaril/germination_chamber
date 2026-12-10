import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import '../../../core/network/api_config.dart';
import '../../../core/responsive/responsive_context.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../widgets/settings_header.dart';

/// Sub-screen Pengaturan Koneksi Backend Lokal & Operator API Key (In-Memory Only).
/// - Default Windows Desktop: `http://127.0.0.1:3000/api` (REST-only, Direct MQTT Disabled).
/// - API Key disimpan MURNI di RAM (`ApiConfig.setRuntimeApiKey`) tanpa pernah ditulis ke
///   SharedPreferences, file lokal, atau source code, dan wajib dimasukkan ulang setelah aplikasi restart.
class ConnectionSettingsScreen extends StatefulWidget {
  final http.Client? httpClient;

  const ConnectionSettingsScreen({super.key, this.httpClient});

  @override
  State<ConnectionSettingsScreen> createState() =>
      _ConnectionSettingsScreenState();
}

class _ConnectionSettingsScreenState extends State<ConnectionSettingsScreen> {
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  late final TextEditingController _apiKeyController;
  bool _obscureApiKey = true;
  bool _isTestingConnection = false;
  String? _feedbackMessage;
  bool _feedbackIsError = false;

  @override
  void initState() {
    super.initState();
    _hostController = TextEditingController(text: ApiConfig.host);
    _portController = TextEditingController(text: ApiConfig.port.toString());
    _apiKeyController = TextEditingController();
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  void _applyEndpointConfig() {
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim());
    if (host.isEmpty || port == null || port < 1 || port > 65535) {
      setState(() {
        _feedbackIsError = true;
        _feedbackMessage =
            'Host tidak boleh kosong dan Port harus berupa angka antara 1 hingga 65535.';
      });
      return;
    }

    ApiConfig.setCustomHost(host);
    ApiConfig.setCustomPort(port);
    setState(() {
      _feedbackIsError = false;
      _feedbackMessage = 'Endpoint REST diperbarui ke ${ApiConfig.baseUrl}';
    });
  }

  void _resetEndpointToLocalhost() {
    ApiConfig.resetHostToDefault();
    _hostController.text = ApiConfig.host;
    _portController.text = ApiConfig.port.toString();
    setState(() {
      _feedbackIsError = false;
      _feedbackMessage =
          'Endpoint dikembalikan ke default localhost (${ApiConfig.baseUrl}).';
    });
  }

  void _applyInMemoryApiKey() {
    final key = _apiKeyController.text.trim();
    if (key.isEmpty) {
      setState(() {
        _feedbackIsError = true;
        _feedbackMessage = 'Masukkan API Key terlebih dahulu sebelum menerapkan.';
      });
      return;
    }

    ApiConfig.setRuntimeApiKey(key);
    _apiKeyController.clear();
    setState(() {
      _feedbackIsError = false;
      _feedbackMessage =
          'API Key disimpan di memori RAM sesi aktif. Key tidak ditulis ke disk dan akan terhapus saat aplikasi ditutup.';
    });
  }

  void _clearInMemoryApiKey() {
    ApiConfig.clearRuntimeApiKey();
    _apiKeyController.clear();
    setState(() {
      _feedbackIsError = false;
      _feedbackMessage = 'API Key sesi telah dihapus dari memori.';
    });
  }

  Future<void> _testBackendConnection() async {
    setState(() {
      _isTestingConnection = true;
      _feedbackMessage = null;
    });

    final client = widget.httpClient ?? http.Client();
    final uri = Uri.parse('${ApiConfig.baseUrl}/chambers');
    try {
      final response = await client
          .get(uri, headers: ApiConfig.readHeaders())
          .timeout(ApiConfig.timeout);

      if (!mounted) return;
      if (response.statusCode == 200) {
        ApiConfig.recordHttpOutcome(statusCode: 200);
        int chamberCount = 0;
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is List) chamberCount = decoded.length;
        } catch (_) {}
        setState(() {
          _isTestingConnection = false;
          _feedbackIsError = false;
          _feedbackMessage =
              'Terhubung ke NestJS (${ApiConfig.baseUrl}) • $chamberCount chamber aktif ditemukan • ${ApiConfig.hasRuntimeApiKey ? "API Key siap untuk kontrol" : "Mode baca-saja (API Key belum disetel)"}';
        });
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        ApiConfig.recordHttpOutcome(statusCode: response.statusCode);
        setState(() {
          _isTestingConnection = false;
          _feedbackIsError = true;
          _feedbackMessage =
              'Backend menolak autentikasi (${response.statusCode}). Periksa API Key Anda.';
        });
      } else {
        setState(() {
          _isTestingConnection = false;
          _feedbackIsError = true;
          _feedbackMessage =
              'Backend merespons dengan status HTTP ${response.statusCode}.';
        });
      }
    } on SocketException {
      ApiConfig.recordHttpOutcome(networkError: true);
      if (!mounted) return;
      setState(() {
        _isTestingConnection = false;
        _feedbackIsError = true;
        _feedbackMessage =
            'Tidak dapat terhubung ke ${ApiConfig.baseUrl}. Pastikan layanan NestJS lokal sedang berjalan.';
      });
    } on TimeoutException {
      ApiConfig.recordHttpOutcome(networkError: true);
      if (!mounted) return;
      setState(() {
        _isTestingConnection = false;
        _feedbackIsError = true;
        _feedbackMessage =
            'Waktu tunggu habis saat menghubungi ${ApiConfig.baseUrl}.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTestingConnection = false;
        _feedbackIsError = true;
        _feedbackMessage = 'Gagal memeriksa koneksi: $e';
      });
    } finally {
      if (widget.httpClient == null) {
        client.close();
      }
    }
  }

  (String, Color, Color) _resolveAuthBadge(ApiAuthSessionStatus status) {
    switch (status) {
      case ApiAuthSessionStatus.authenticatedOk:
        return (
          'API Key Active & Verified (In-Memory)',
          const Color(0xFF15803D),
          const Color(0xFFF0FDF4),
        );
      case ApiAuthSessionStatus.configuredReady:
        return (
          'API Key Configured in Memory (Ready)',
          const Color(0xFF0369A1),
          const Color(0xFFF0F9FF),
        );
      case ApiAuthSessionStatus.unauthorized:
        return (
          'Authentication Rejected (401/403)',
          const Color(0xFFB91C1C),
          const Color(0xFFFEF2F2),
        );
      case ApiAuthSessionStatus.unreachable:
        return (
          'Backend Unreachable',
          const Color(0xFFB45309),
          const Color(0xFFFFFBEB),
        );
      case ApiAuthSessionStatus.unconfigured:
        return (
          'No API Key Set (Read-Only Mode)',
          const Color(0xFF475569),
          const Color(0xFFF1F5F9),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = context.isDesktop;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsHeader(
              title: 'Server & Authentication',
              subtitle:
                  'Configure local NestJS REST connection and session API Key',
              onBack: () => context.go(AppRoutes.settings),
            ),
            const Divider(
              height: 1,
              thickness: 1,
              color: AppColors.lightBorder,
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isDesktop ? 28.0 : 16.0,
                vertical: isDesktop ? 24.0 : 16.0,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      ApiConfig.revision,
                      ApiConfig.sessionStatus,
                    ]),
                    builder: (context, _) {
                      final (badgeText, badgeFg, badgeBg) =
                          _resolveAuthBadge(ApiConfig.sessionStatus.value);

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. Status Arsitektur & Sesi
                          Container(
                            key: const Key('connection_settings_status_card'),
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: AppRadius.borderMd,
                              border: Border.all(color: AppColors.lightBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const Text(
                                      'Local Deployment Status',
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.lightTextPrimary,
                                      ),
                                    ),
                                    Container(
                                      key: const Key('connection_auth_status_badge'),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: badgeBg,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        badgeText,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: badgeFg,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Active Base URL: ${ApiConfig.baseUrl}',
                                  key: const Key('connection_active_base_url'),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.lightTextPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Transport Mode: REST-Only via NestJS (Direct Flutter MQTT Disabled)',
                                  key: Key('connection_transport_mode_label'),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.lightTextSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          if (_feedbackMessage != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              key: const Key('connection_feedback_banner'),
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                color: _feedbackIsError
                                    ? const Color(0xFFFEF2F2)
                                    : const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _feedbackIsError
                                      ? const Color(0xFFFCA5A5)
                                      : const Color(0xFFBBF7D0),
                                ),
                              ),
                              child: Text(
                                _feedbackMessage!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: _feedbackIsError
                                      ? const Color(0xFFB91C1C)
                                      : const Color(0xFF15803D),
                                ),
                              ),
                            ),
                          ],

                          const SizedBox(height: 16),

                          // 2. Operator In-Memory API Key Card
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: AppRadius.borderMd,
                              border: Border.all(color: AppColors.lightBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Operator Session API Key (In-Memory Only)',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.lightTextPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Required for state-changing commands (Actuators, Setpoints, Chamber Management). Held strictly in RAM and cleared automatically when the application exits.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.lightTextSecondary,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                TextField(
                                  key: const Key('connection_api_key_input'),
                                  controller: _apiKeyController,
                                  obscureText: _obscureApiKey,
                                  decoration: InputDecoration(
                                    labelText: 'x-api-key',
                                    hintText: ApiConfig.hasRuntimeApiKey
                                        ? 'API Key aktif di memori (masukkan nilai baru untuk mengganti)'
                                        : 'Masukkan API Key operator lokal',
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                    suffixIcon: IconButton(
                                      tooltip: _obscureApiKey
                                          ? 'Show API Key'
                                          : 'Hide API Key',
                                      onPressed: () {
                                        setState(() {
                                          _obscureApiKey = !_obscureApiKey;
                                        });
                                      },
                                      icon: Icon(
                                        _obscureApiKey
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    ElevatedButton.icon(
                                      key: const Key('connection_apply_api_key_btn'),
                                      onPressed: _applyInMemoryApiKey,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.primary,
                                        foregroundColor: Colors.white,
                                      ),
                                      icon: const Icon(Icons.key_rounded, size: 17),
                                      label: const Text('Apply Session Key'),
                                    ),
                                    OutlinedButton.icon(
                                      key: const Key('connection_clear_api_key_btn'),
                                      onPressed: ApiConfig.hasRuntimeApiKey
                                          ? _clearInMemoryApiKey
                                          : null,
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 17,
                                      ),
                                      label: const Text('Clear Key from Memory'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 16),

                          // 3. Backend Endpoint Configuration Card
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: AppRadius.borderMd,
                              border: Border.all(color: AppColors.lightBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'NestJS Local REST Endpoint',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.lightTextPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Windows Desktop defaults to loopback 127.0.0.1:3000.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.lightTextSecondary,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: TextField(
                                        key: const Key('connection_host_input'),
                                        controller: _hostController,
                                        decoration: const InputDecoration(
                                          labelText: 'Host',
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      flex: 1,
                                      child: TextField(
                                        key: const Key('connection_port_input'),
                                        controller: _portController,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                          labelText: 'Port',
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    ElevatedButton.icon(
                                      key: const Key('connection_save_endpoint_btn'),
                                      onPressed: _applyEndpointConfig,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.primary,
                                        foregroundColor: Colors.white,
                                      ),
                                      icon: const Icon(Icons.save_outlined, size: 17),
                                      label: const Text('Update Endpoint'),
                                    ),
                                    OutlinedButton(
                                      key: const Key('connection_reset_localhost_btn'),
                                      onPressed: _resetEndpointToLocalhost,
                                      child: const Text('Reset to 127.0.0.1:3000'),
                                    ),
                                    OutlinedButton.icon(
                                      key: const Key('connection_test_btn'),
                                      onPressed: _isTestingConnection
                                          ? null
                                          : _testBackendConnection,
                                      icon: const Icon(
                                        Icons.network_check_rounded,
                                        size: 17,
                                      ),
                                      label: Text(
                                        _isTestingConnection
                                            ? 'Testing...'
                                            : 'Test Connection',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
