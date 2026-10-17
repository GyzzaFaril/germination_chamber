import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/responsive/responsive_context.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../devices/models/chamber_slave_data.dart';
import '../../devices/services/device_controller.dart';
import '../widgets/settings_header.dart';

/// Screen pengaturan Germination Chambers untuk mengelola daftar slave secara dinamis
class ChambersSettingsScreen extends StatelessWidget {
  const ChambersSettingsScreen({super.key});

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
              subtitle: 'Manage connected chamber slaves, display labels, and configurations',
              onBack: () => context.go(AppRoutes.settings),
            ),

            const Divider(
              height: 1,
              thickness: 1,
              color: AppColors.lightBorder,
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
                              ElevatedButton.icon(
                                key: const Key('add_chamber_button'),
                                onPressed: () => _showAddChamberDialog(context, controller),
                                icon: const Icon(Icons.add_rounded, size: 18),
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
                                    borderRadius: BorderRadius.circular(AppRadius.sm),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 20),

                          // Daftar Kartu Chamber Slaves
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: slaves.length,
                            separatorBuilder: (_, index) => const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final slave = slaves[index];
                              final isSelected = slave.slaveKey == controller.selectedSlaveKey;

                              return _buildChamberCard(
                                context: context,
                                slave: slave,
                                isSelected: isSelected,
                                controller: controller,
                              );
                            },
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
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Active',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: slave.isOnline
                            ? AppColors.success
                            : const Color(0xFF94A3B8),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      slave.statusLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: slave.isOnline
                            ? const Color(0xFF166534)
                            : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '•  Temp: ${slave.sensor.suhuAverage.toStringAsFixed(1)}°C  •  RH: ${slave.sensor.kelembabanAverage.toStringAsFixed(0)}%',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(width: 12),

          // Action Buttons: Select, Rename, Delete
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
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  child: const Text('Select'),
                ),

              const SizedBox(width: 8),

              IconButton(
                key: Key('rename_chamber_${slave.slaveKey}'),
                icon: const Icon(Icons.edit_outlined, size: 18),
                color: const Color(0xFF64748B),
                tooltip: 'Rename Chamber',
                onPressed: () => _showRenameChamberDialog(context, controller, slave),
              ),

              IconButton(
                key: Key('delete_chamber_${slave.slaveKey}'),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                color: const Color(0xFFEF4444),
                tooltip: 'Delete Chamber',
                onPressed: () => _showDeleteChamberDialog(context, controller, slave),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Dialog penambahan Chamber baru dengan validasi
  void _showAddChamberDialog(BuildContext context, DeviceController controller) {
    final nextDefaultKey = SlaveKeyValidator.generateNextAvailableKey(controller.availableSlaveKeys);
    final keyController = TextEditingController(text: nextDefaultKey);
    final nameController = TextEditingController(text: ChamberSlaveData.defaultDisplayName(nextDefaultKey));
    String? errorMessage;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              key: const Key('add_chamber_dialog'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
              title: const Text(
                'Add Germination Chamber',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 320, maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Slave Key',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('add_chamber_key_input'),
                      controller: keyController,
                      decoration: InputDecoration(
                        hintText: 'e.g. slave4',
                        helperText: 'Key unik untuk membedakan lemari di Mini PC',
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                      ),
                      onChanged: (_) {
                        if (errorMessage != null) {
                          setState(() => errorMessage = null);
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Display Name',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('add_chamber_name_input'),
                      controller: nameController,
                      decoration: InputDecoration(
                        hintText: 'e.g. Chamber 4',
                        helperText: 'Nama label untuk tampilan antarmuka',
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                      ),
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorMessage!,
                        style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  key: const Key('confirm_add_chamber_button'),
                  onPressed: () {
                    final key = keyController.text.trim();
                    final name = nameController.text.trim();

                    final validation = SlaveKeyValidator.validateKey(key, controller.availableSlaveKeys);
                    if (validation != null) {
                      setState(() => errorMessage = validation);
                      return;
                    }

                    controller.addSlave(
                      key: key,
                      displayName: name.isNotEmpty ? name : ChamberSlaveData.defaultDisplayName(key),
                    );
                    Navigator.of(dialogContext).pop();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Add Chamber'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Dialog ganti nama / rename
  void _showRenameChamberDialog(
    BuildContext context,
    DeviceController controller,
    ChamberSlaveData slave,
  ) {
    final nameController = TextEditingController(text: slave.displayName);

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          key: const Key('rename_chamber_dialog'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          title: Text(
            'Rename ${slave.displayName}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 320, maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Slave Key: ${slave.slaveKey} (tidak berubah)',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 12),
                const Text(
                  'New Display Name',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('rename_chamber_input'),
                  controller: nameController,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'Enter new name',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const Key('confirm_rename_chamber_button'),
              onPressed: () {
                final newName = nameController.text.trim();
                if (newName.isNotEmpty) {
                  controller.renameSlave(slave.slaveKey, newName);
                }
                Navigator.of(dialogContext).pop();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  /// Dialog konfirmasi penghapusan dengan safety guard
  void _showDeleteChamberDialog(
    BuildContext context,
    DeviceController controller,
    ChamberSlaveData slave,
  ) {
    if (controller.slaves.length <= 1) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cannot Delete Chamber'),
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

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          key: const Key('delete_chamber_dialog'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          title: Text(
            'Delete ${slave.displayName}?',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 320, maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Apakah Anda yakin ingin menghapus konfigurasi chamber "${slave.displayName}" (${slave.slaveKey})?',
                  style: const TextStyle(fontSize: 14, color: Color(0xFF334155)),
                ),
                if (isCurrentlySelected) ...[
                  const SizedBox(height: 12),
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
                        Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Chamber ini sedang dipilih sebagai chamber aktif. Sistem akan otomatis beralih ke chamber lain yang tersedia.',
                            style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const Key('confirm_delete_chamber_button'),
              onPressed: () {
                controller.removeSlave(slave.slaveKey);
                Navigator.of(dialogContext).pop();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
  }
}
