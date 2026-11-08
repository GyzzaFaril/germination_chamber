import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../setpoint/services/setpoint_protection.dart';
import '../services/device_controller.dart';

/// Widget selector global untuk Germination Chamber / Slave yang aktif
class DeviceSelector extends StatelessWidget {
  final double? width;
  final bool compact;

  const DeviceSelector({
    super.key,
    this.width,
    this.compact = true,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DeviceController.instance,
      builder: (context, _) {
        final controller = DeviceController.instance;
        final selectedSlave = controller.selectedSlave;

        if (compact) {
          return SizedBox(
            width: width,
            height: 40,
            child: Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(
                  color: Color(0xFFE2E8F0),
                  width: 1.0,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('device_selector_trigger'),
                onTap: () => _showDeviceSelectionDialog(context, controller),
                hoverColor: const Color(0xFFF8FAFC),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize:
                        width == null ? MainAxisSize.min : MainAxisSize.max,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _statusColor(selectedSlave.connectionStatus),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          selectedSlave.displayName,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E293B),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '(${selectedSlave.slaveKey})',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(width: 4),
                      if (width != null) const Spacer(),
                      const Icon(
                        Icons.arrow_drop_down,
                        color: Color(0xFF64748B),
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return SizedBox(
          width: width,
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: const BorderSide(
                color: Color(0xFFE2E8F0),
                width: 1.0,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('device_selector_trigger'),
              onTap: () => _showDeviceSelectionDialog(context, controller),
              hoverColor: const Color(0xFFF8FAFC),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Device',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                              letterSpacing: 0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            selectedSlave.displayName,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1E293B),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${selectedSlave.slaveKey} · ',
                                ),
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Container(
                                    width: 7,
                                    height: 7,
                                    margin: const EdgeInsets.only(right: 5),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color:
                                          _statusColor(selectedSlave.connectionStatus),
                                    ),
                                  ),
                                ),
                                TextSpan(
                                  text: selectedSlave.statusLabel,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color:
                                        _statusTextColor(selectedSlave.connectionStatus),
                                  ),
                                ),
                              ],
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.arrow_drop_down,
                      color: Color(0xFF64748B),
                      size: 24,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Menampilkan popup dialog pemilihan Chamber aktif
  void _showDeviceSelectionDialog(
    BuildContext context,
    DeviceController controller,
  ) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (dialogContext) {
        return Dialog(
          key: const Key('device_selector_dialog'),
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 6,
          shadowColor: Colors.black.withValues(alpha: 0.12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(
              color: Color(0xFFE2E8F0),
              width: 1.0,
            ),
          ),
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Judul Dialog
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18),
                    child: Text(
                      'Select Device',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Divider(
                    height: 1,
                    thickness: 1,
                    color: Color(0xFFE2E8F0),
                  ),
                  const SizedBox(height: 6),

                  // Daftar Slaves
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: controller.slaves.map((slave) {
                          final isSelected =
                              slave.slaveKey == controller.selectedSlaveKey;
                          Widget itemWidget = Material(
                            color: isSelected
                                ? const Color(0xFFF0FDF4)
                                : Colors.transparent,
                            child: InkWell(
                              key: Key('device_selector_option_${slave.slaveKey}'),
                              onTap: () async {
                                if (slave.slaveKey != controller.selectedSlaveKey &&
                                    SetpointProtection.hasUnsavedChanges) {
                                  final proceed = await SetpointProtection
                                      .confirmNavigation(dialogContext);
                                  if (!proceed) {
                                    if (dialogContext.mounted) {
                                      Navigator.of(dialogContext).pop();
                                    }
                                    return;
                                  }
                                }
                                controller.selectSlave(slave.slaveKey);
                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop();
                                }
                              },
                              hoverColor: const Color(0xFFF8FAFC),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    // Checkmark untuk item terpilih
                                    SizedBox(
                                      width: 22,
                                      child: isSelected
                                          ? const Icon(
                                              Icons.check_rounded,
                                              size: 18,
                                              color: AppColors.primary,
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                    const SizedBox(width: 8),

                                    // Informasi Slave
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            slave.displayName,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: isSelected
                                                  ? FontWeight.w700
                                                  : FontWeight.w600,
                                              color: const Color(0xFF1E293B),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${slave.slaveKey} · Mini PC Controller',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),                                     // Status Badge
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _statusBadgeBg(slave.connectionStatus),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: _statusColor(slave.connectionStatus),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            slave.statusLabel,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: _statusBadgeText(slave.connectionStatus),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );

                          if (slave.slaveKey == 'slave1') {
                            itemWidget = KeyedSubtree(
                              key: const Key('device_selector_option_chamber-a'),
                              child: itemWidget,
                            );
                          } else if (slave.slaveKey == 'slave2') {
                            itemWidget = KeyedSubtree(
                              key: const Key('device_selector_option_chamber-b'),
                              child: itemWidget,
                            );
                          } else if (slave.slaveKey == 'slave3') {
                            itemWidget = KeyedSubtree(
                              key: const Key('device_selector_option_chamber-c'),
                              child: itemWidget,
                            );
                          }

                          return itemWidget;
                        }).toList(),
                      ),
                    ),
                  ),

                  const SizedBox(height: 6),
                  const Divider(
                    height: 1,
                    thickness: 1,
                    color: Color(0xFFE2E8F0),
                  ),
                  const SizedBox(height: 8),

                  // Tombol Tutup
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF64748B),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('Close'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'online':
        return AppColors.success;
      case 'unknown':
        return const Color(0xFFF59E0B);
      case 'offline':
      case 'inactive':
      default:
        return const Color(0xFF94A3B8);
    }
  }

  static Color _statusTextColor(String status) {
    switch (status.toLowerCase()) {
      case 'online':
        return AppColors.success;
      case 'unknown':
        return const Color(0xFFD97706);
      case 'offline':
      case 'inactive':
      default:
        return const Color(0xFF64748B);
    }
  }

  static Color _statusBadgeBg(String status) {
    switch (status.toLowerCase()) {
      case 'online':
        return const Color(0xFFDCFCE7);
      case 'unknown':
        return const Color(0xFFFEF3C7);
      case 'offline':
      case 'inactive':
      default:
        return const Color(0xFFF1F5F9);
    }
  }

  static Color _statusBadgeText(String status) {
    switch (status.toLowerCase()) {
      case 'online':
        return const Color(0xFF166534);
      case 'unknown':
        return const Color(0xFF92400E);
      case 'offline':
      case 'inactive':
      default:
        return const Color(0xFF64748B);
    }
  }
}
