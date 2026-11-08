import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/network/api_result.dart';
import '../../../core/responsive/responsive_context.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../devices/models/chamber_item.dart';
import '../../devices/models/chamber_slave_data.dart';
import '../../devices/services/chamber_api_service.dart';
import '../../devices/services/device_controller.dart';
import '../widgets/settings_header.dart';


/// Screen pengaturan Germination Chambers untuk mengelola daftar slave secara dinamis
/// Terintegrasi dengan REST API NestJS dan database MySQL
class ChambersSettingsScreen extends StatefulWidget {
  const ChambersSettingsScreen({super.key});

  @override
  State<ChambersSettingsScreen> createState() => _ChambersSettingsScreenState();
}

class _ChambersSettingsScreenState extends State<ChambersSettingsScreen> {
  bool _isSyncing = false;
  String? _syncError;
  Timer? _periodicSyncTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncChambers();
      _startPeriodicSync();
    });
  }

  @override
  void dispose() {
    _periodicSyncTimer?.cancel();
    super.dispose();
  }

  /// Memulai sinkronisasi status berkala (setiap 10 detik) secara non-blocking
  void _startPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      // Background sync tanpa mengubah _isSyncing (tidak memblokir UI)
      DeviceController.instance.syncChambersWithBackend(includeInactive: true);
    });
  }

  Future<void> _syncChambers() async {
    if (!mounted) return;
    setState(() {
      _isSyncing = true;
      _syncError = null;
    });

    final result = await DeviceController.instance.syncChambersWithBackend(
      includeInactive: true,
    );

    if (!mounted) return;
    setState(() {
      _isSyncing = false;
      if (result is ApiFailure) {
        _syncError = (result as ApiFailure).message;
      }
    });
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
            // 1. Header Konsisten dengan Tombol Back
            SettingsHeader(
              title: 'Germination Chambers',
              subtitle:
                  'Manage connected chamber slaves, display labels, and configurations',
              onBack: () => context.go(AppRoutes.settings),
            ),

            const Divider(
              height: 1,
              thickness: 1,
              color: AppColors.lightBorder,
            ),

            if (_isSyncing)
              const LinearProgressIndicator(
                minHeight: 2.5,
                backgroundColor: Color(0xFFE2E8F0),
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
              ),

            // 2. Konten Utama
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isDesktop ? 28.0 : 16.0,
                vertical: isDesktop ? 24.0 : 16.0,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: ListenableBuilder(
                    listenable: DeviceController.instance,
                    builder: (context, _) {
                      final controller = DeviceController.instance;
                      final slaves = controller.slaves;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Error banner jika gagal sinkronisasi dari server
                          if (_syncError != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              margin: const EdgeInsets.only(bottom: 20),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius:
                                    BorderRadius.circular(AppRadius.sm),
                                border: Border.all(
                                  color: const Color(0xFFFECACA),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.error_outline_rounded,
                                    color: Color(0xFFDC2626),
                                    size: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      _syncError!,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: Color(0xFF991B1B),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _syncChambers,
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFFDC2626),
                                      textStyle: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    child: const Text('Coba Lagi'),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          // Action Bar: Judul Section & Tombol Add Chamber
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Connected Chambers',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${slaves.length} chambers registered on Mini PC Controller',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    onPressed:
                                        _isSyncing ? null : _syncChambers,
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 20,
                                    ),
                                    color: const Color(0xFF64748B),
                                    tooltip: 'Refresh Chambers',
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton.icon(
                                    key: const Key('add_chamber_button'),
                                    onPressed: () => _showAddChamberDialog(
                                        context, controller),
                                    icon: const Icon(Icons.add_rounded,
                                        size: 18),
                                    label: const Text('Add Chamber'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 12,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                            AppRadius.sm),
                                      ),
                                      textStyle: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),

                          const SizedBox(height: 20),

                          // Daftar Kartu Chamber Slaves
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: slaves.length,
                            separatorBuilder: (_, index) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final slave = slaves[index];
                              final isSelected =
                                  slave.slaveKey == controller.selectedSlaveKey;

                              return _buildChamberCard(
                                context: context,
                                slave: slave,
                                isSelected: isSelected,
                                controller: controller,
                              );
                            },
                          ),

                          // Bagian Inactive Chambers jika ada di backend
                          Builder(builder: (context) {
                            final inactiveChambers = controller.backendChambers
                                .where((c) => !c.isActive)
                                .toList();
                            if (inactiveChambers.isEmpty) {
                              return const SizedBox.shrink();
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 28),
                                const Row(
                                  children: [
                                    Icon(Icons.archive_outlined,
                                        size: 16, color: Color(0xFF64748B)),
                                    SizedBox(width: 6),
                                    Text(
                                      'Inactive Chambers',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                ListView.separated(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: inactiveChambers.length,
                                  separatorBuilder: (_, index) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (context, index) {
                                    return _buildInactiveChamberCard(
                                      context: context,
                                      chamber: inactiveChambers[index],
                                      controller: controller,
                                    );
                                  },
                                ),
                              ],
                            );
                          }),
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

  Widget _buildChamberCard({
    required BuildContext context,
    required ChamberSlaveData slave,
    required bool isSelected,
    required DeviceController controller,
  }) {
    return Container(
      key: Key('chamber_item_${slave.slaveKey}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: isSelected ? AppColors.primary : const Color(0xFFE2E8F0),
          width: isSelected ? 1.5 : 1.0,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x05000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: [
          // Icon Container
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: isSelected
                  ? const Color(0xFFF0FDF4)
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected
                    ? const Color(0xFFBBF7D0)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Icon(
              Icons.meeting_room_outlined,
              color: isSelected ? AppColors.primary : const Color(0xFF64748B),
              size: 22,
            ),
          ),

          const SizedBox(width: 14),

          // Detail Slave
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      slave.displayName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Monospace key badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Text(
                        slave.slaveKey,
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),

                    if (isSelected) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Selected',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(width: 8),
                    _buildConnectionBadge(slave.connectionStatus),
                  ],
                ),
                const SizedBox(height: 5),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.access_time_rounded,
                            size: 13, color: Color(0xFF94A3B8)),
                        const SizedBox(width: 4),
                        Text(
                          'Terakhir: ${_formatLastSeen(slave.lastSeenAt)}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      slave.hasSensorData
                          ? '•  Temp: ${slave.sensor.suhuAverage.toStringAsFixed(1)}°C  •  RH: ${slave.sensor.kelembabanAverage.toStringAsFixed(0)}%'
                          : '•  Belum ada data sensor',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),


          const SizedBox(width: 12),

          // Action Buttons: Select, Rename, Deactivate
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isSelected)
                OutlinedButton(
                  key: Key('select_chamber_${slave.slaveKey}'),
                  onPressed: () => controller.selectSlave(slave.slaveKey),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    textStyle: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  child: const Text('Select'),
                ),

              const SizedBox(width: 8),

              IconButton(
                key: Key('rename_chamber_${slave.slaveKey}'),
                icon: const Icon(Icons.edit_outlined, size: 18),
                color: const Color(0xFF64748B),
                tooltip: 'Rename Chamber',
                onPressed: () =>
                    _showRenameChamberDialog(context, controller, slave),
              ),

              IconButton(
                key: Key('delete_chamber_${slave.slaveKey}'),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                color: const Color(0xFFEF4444),
                tooltip: 'Deactivate Chamber',
                onPressed: () =>
                    _showDeleteChamberDialog(context, controller, slave),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Membangun kartu untuk chamber yang berada dalam status nonaktif di database
  Widget _buildInactiveChamberCard({
    required BuildContext context,
    required ChamberItem chamber,
    required DeviceController controller,
  }) {
    return Container(
      key: Key('inactive_chamber_${chamber.slaveKey}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.meeting_room_outlined,
              color: Color(0xFF94A3B8),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      chamber.displayName,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Text(
                        chamber.slaveKey,
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildConnectionBadge('inactive'),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.access_time_rounded,
                        size: 13, color: Color(0xFF94A3B8)),
                    const SizedBox(width: 4),
                    Text(
                      'Terakhir: ${_formatLastSeen(chamber.lastSeenAt)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            key: Key('reactivate_chamber_${chamber.slaveKey}'),
            icon: const Icon(Icons.refresh_rounded, size: 14),
            label: const Text('Aktifkan'),
            onPressed: () async {
              final api = ChamberApiService();
              final res = await api.updateChamber(
                chamber.slaveKey,
                isActive: true,
              );
              if (res.isSuccess) {
                await controller.syncChambersWithBackend(includeInactive: true);
              }
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: Color(0xFFCBD5E1)),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              textStyle:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  /// Badge status koneksi yang menampilkan Online, Offline, Unknown, atau Inactive
  Widget _buildConnectionBadge(String status) {
    Color bg;
    Color border;
    Color text;
    Color dot;
    String label;

    switch (status.toLowerCase()) {
      case 'online':
        bg = const Color(0xFFDCFCE7);
        border = const Color(0xFF86EFAC);
        text = const Color(0xFF15803D);
        dot = const Color(0xFF22C55E);
        label = 'Online';
        break;
      case 'offline':
        bg = const Color(0xFFFEE2E2);
        border = const Color(0xFFFCA5A5);
        text = const Color(0xFFB91C1C);
        dot = const Color(0xFFEF4444);
        label = 'Offline';
        break;
      case 'inactive':
        bg = const Color(0xFFF1F5F9);
        border = const Color(0xFFCBD5E1);
        text = const Color(0xFF64748B);
        dot = const Color(0xFF94A3B8);
        label = 'Inactive';
        break;
      case 'unknown':
      default:
        bg = const Color(0xFFFEF3C7);
        border = const Color(0xFFFDE68A);
        text = const Color(0xFFB45309);
        dot = const Color(0xFFF59E0B);
        label = 'Unknown';
        break;
    }

    return Container(
      key: Key('connection_badge_${status.toLowerCase()}'),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dot,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: text,
            ),
          ),
        ],
      ),
    );
  }

  /// Formatter waktu terakhir terlihat yang ramah pengguna
  String _formatLastSeen(DateTime? lastSeen) {
    if (lastSeen == null) {
      return 'Belum pernah terlihat';
    }
    final local = lastSeen.toLocal();
    final timeStr =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}:${local.second.toString().padLeft(2, '0')}';
    final dateStr =
        '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}';

    final diff = DateTime.now().difference(local);
    if (diff.inSeconds >= 0 && diff.inSeconds < 15) {
      return 'Baru saja ($timeStr)';
    } else if (diff.inMinutes >= 0 && diff.inMinutes < 60) {
      return '${diff.inMinutes}m lalu ($timeStr)';
    }
    return '$dateStr $timeStr';
  }

  /// Dialog penambahan Chamber baru dengan integrasi REST API NestJS
  void _showAddChamberDialog(
      BuildContext context, DeviceController controller) {

    final nextDefaultKey = SlaveKeyValidator.generateNextAvailableKey(
        controller.availableSlaveKeys);
    final keyController = TextEditingController(text: nextDefaultKey);
    final nameController = TextEditingController(
        text: ChamberSlaveData.defaultDisplayName(nextDefaultKey));
    String? errorMessage;
    bool isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              key: const Key('add_chamber_dialog'),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md)),
              title: const Text(
                'Add Germination Chamber',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              content: ConstrainedBox(
                constraints:
                    const BoxConstraints(minWidth: 320, maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Slave Key',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155)),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('add_chamber_key_input'),
                      controller: keyController,
                      enabled: !isSubmitting,
                      decoration: InputDecoration(
                        hintText: 'e.g. slave4',
                        helperText:
                            'Key unik lemari (format: slave1, slave2, dst)',
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6)),
                      ),
                      onChanged: (_) {
                        if (errorMessage != null) {
                          setDialogState(() => errorMessage = null);
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Display Name',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155)),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('add_chamber_name_input'),
                      controller: nameController,
                      enabled: !isSubmitting,
                      decoration: InputDecoration(
                        hintText: 'e.g. Chamber 4',
                        helperText: 'Nama label untuk tampilan antarmuka',
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6)),
                      ),
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorMessage!,
                        style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  key: const Key('confirm_add_chamber_button'),
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final key = keyController.text.trim();
                          final name = nameController.text.trim();

                          final validation = SlaveKeyValidator.validateKey(
                              key, controller.availableSlaveKeys);
                          if (validation != null) {
                            setDialogState(() => errorMessage = validation);
                            return;
                          }

                          setDialogState(() {
                            isSubmitting = true;
                            errorMessage = null;
                          });

                          final displayName = name.isNotEmpty
                              ? name
                              : ChamberSlaveData.defaultDisplayName(key);

                          final result =
                              await controller.createChamberViaApi(
                            slaveKey: key,
                            displayName: displayName,
                          );

                          if (!dialogContext.mounted) return;

                          if (result is ApiSuccess) {
                            Navigator.of(dialogContext).pop();
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Chamber "$displayName" ($key) berhasil ditambahkan.',
                                  ),
                                  backgroundColor: AppColors.success,
                                ),
                              );
                            }
                          } else if (result is ApiFailure) {
                            setDialogState(() {
                              isSubmitting = false;
                              errorMessage = (result as ApiFailure).message;
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Text('Add Chamber'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Dialog ganti nama / rename dengan integrasi REST API NestJS
  void _showRenameChamberDialog(
    BuildContext context,
    DeviceController controller,
    ChamberSlaveData slave,
  ) {
    final nameController = TextEditingController(text: slave.displayName);
    String? errorMessage;
    bool isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              key: const Key('rename_chamber_dialog'),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md)),
              title: Text(
                'Rename ${slave.displayName}',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              content: ConstrainedBox(
                constraints:
                    const BoxConstraints(minWidth: 320, maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Slave Key: ${slave.slaveKey} (tidak berubah)',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'New Display Name',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155)),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('rename_chamber_input'),
                      controller: nameController,
                      autofocus: true,
                      enabled: !isSubmitting,
                      decoration: InputDecoration(
                        hintText: 'Enter new name',
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6)),
                      ),
                      onChanged: (_) {
                        if (errorMessage != null) {
                          setDialogState(() => errorMessage = null);
                        }
                      },
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorMessage!,
                        style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  key: const Key('confirm_rename_chamber_button'),
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final newName = nameController.text.trim();
                          if (newName.isEmpty) {
                            setDialogState(() =>
                                errorMessage = 'Nama chamber tidak boleh kosong');
                            return;
                          }

                          setDialogState(() {
                            isSubmitting = true;
                            errorMessage = null;
                          });

                          final result = await controller.renameChamberViaApi(
                            slave.slaveKey,
                            newName,
                          );

                          if (!dialogContext.mounted) return;

                          if (result is ApiSuccess) {
                            Navigator.of(dialogContext).pop();
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Nama chamber berhasil diperbarui menjadi "$newName".',
                                  ),
                                  backgroundColor: AppColors.success,
                                ),
                              );
                            }
                          } else if (result is ApiFailure) {
                            setDialogState(() {
                              isSubmitting = false;
                              errorMessage = (result as ApiFailure).message;
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Dialog konfirmasi penonaktifan chamber (soft delete) dengan penjelasan aman
  void _showDeleteChamberDialog(
    BuildContext context,
    DeviceController controller,
    ChamberSlaveData slave,
  ) {
    if (controller.slaves.length <= 1) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cannot Deactivate Chamber'),
          content: const Text(
            'Sistem membutuhkan minimal 1 Chamber yang aktif dan terdaftar.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    final isCurrentlySelected = slave.slaveKey == controller.selectedSlaveKey;
    String? errorMessage;
    bool isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              key: const Key('delete_chamber_dialog'),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md)),
              title: Text(
                'Deactivate ${slave.displayName}?',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              content: ConstrainedBox(
                constraints:
                    const BoxConstraints(minWidth: 320, maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Apakah Anda yakin ingin menonaktifkan chamber "${slave.displayName}" (${slave.slaveKey})?',
                      style: const TextStyle(
                          fontSize: 14, color: Color(0xFF334155)),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline_rounded,
                              color: Color(0xFF64748B), size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Chamber akan dinonaktifkan (soft delete). Riwayat sensor, data spektral, dan log alarm tetap tersimpan secara aman di database.',
                              style: TextStyle(
                                  fontSize: 12, color: Color(0xFF475569)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isCurrentlySelected) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.warning_amber_rounded,
                                color: Color(0xFFD97706), size: 18),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Chamber ini sedang dipilih sebagai chamber aktif. Sistem akan otomatis beralih ke chamber lain yang tersedia.',
                                style: TextStyle(
                                    fontSize: 12, color: Color(0xFF92400E)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorMessage!,
                        style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  key: const Key('confirm_delete_chamber_button'),
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          setDialogState(() {
                            isSubmitting = true;
                            errorMessage = null;
                          });

                          final result = await controller
                              .deactivateChamberViaApi(slave.slaveKey);

                          if (!dialogContext.mounted) return;

                          if (result is ApiSuccess) {
                            Navigator.of(dialogContext).pop();
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Chamber "${slave.displayName}" berhasil dinonaktifkan.',
                                  ),
                                  backgroundColor: AppColors.success,
                                ),
                              );
                            }
                          } else if (result is ApiFailure) {
                            setDialogState(() {
                              isSubmitting = false;
                              errorMessage = (result as ApiFailure).message;
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                  ),
                  child: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Text('Deactivate'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
