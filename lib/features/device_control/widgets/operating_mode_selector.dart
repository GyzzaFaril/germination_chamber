import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';

/// Komponen selector Operating mode (Global Mass Control)
/// Mendukung kondisi All Auto, All Manual, dan Mixed (kombinasi)
class OperatingModeSelector extends StatelessWidget {
  final bool isAllAuto;
  final bool isAllManual;
  final String? modeSyncStatus;
  final String? modeSyncError;
  final VoidCallback onSetAllAuto;
  final VoidCallback onSetAllManual;

  const OperatingModeSelector({
    super.key,
    required this.isAllAuto,
    required this.isAllManual,
    this.modeSyncStatus,
    this.modeSyncError,
    required this.onSetAllAuto,
    required this.onSetAllManual,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.lightBorder, width: 1.0),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 750;

          final labelWidget = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Operating mode',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.lightTextPrimary,
                ),
              ),
              if (modeSyncStatus != null) ...[
                const SizedBox(width: 8),
                _buildSyncBadge(),
              ],
            ],
          );

          final buttonsWidget = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildModeButton(
                title: 'AUTO',
                isActive: isAllAuto,
                onTap: onSetAllAuto,
              ),
              const SizedBox(width: 8),
              _buildModeButton(
                title: 'MANUAL',
                isActive: isAllManual,
                onTap: onSetAllManual,
              ),
            ],
          );

          String description;
          if (isAllAuto) {
            description =
                'Automatic rules active: sensor values and setpoints control the actuators.';
          } else if (isAllManual) {
            description =
                'Manual mode: automatic control is disabled while manual controls are active.';
          } else {
            description =
                'Mixed mode: some actuators are in manual control while others follow automatic rules.';
          }

          if (modeSyncError != null &&
              modeSyncError!.isNotEmpty &&
              (modeSyncStatus == 'REJECTED' ||
                  modeSyncStatus == 'TIMEOUT' ||
                  modeSyncStatus == 'FAILED')) {
            description += ' • Catatan sinkronisasi: $modeSyncError';
          }

          final descriptionWidget = Text(
            description,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.lightTextSecondary,
            ),
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    labelWidget,
                    buttonsWidget,
                  ],
                ),
                const SizedBox(height: 10),
                descriptionWidget,
              ],
            );
          }

          return Row(
            children: [
              labelWidget,
              const SizedBox(width: 24),
              buttonsWidget,
              const SizedBox(width: 24),
              Expanded(child: descriptionWidget),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSyncBadge() {
    if (modeSyncStatus == null) return const SizedBox.shrink();

    Color bgColor;
    Color textColor;
    String label;
    IconData icon;

    switch (modeSyncStatus) {
      case 'IN_SYNC':
        bgColor = const Color(0xFFDCFCE7);
        textColor = const Color(0xFF15803D);
        label = 'IN SYNC (ESP32)';
        icon = Icons.check_circle_outline_rounded;
        break;
      case 'PENDING':
        bgColor = const Color(0xFFDBEAFE);
        textColor = const Color(0xFF1D4ED8);
        label = 'SYNCING...';
        icon = Icons.sync_rounded;
        break;
      case 'REJECTED':
        bgColor = const Color(0xFFFEE2E2);
        textColor = const Color(0xFFB91C1C);
        label = 'REJECTED';
        icon = Icons.cancel_outlined;
        break;
      case 'TIMEOUT':
        bgColor = const Color(0xFFFEF3C7);
        textColor = const Color(0xFFB45309);
        label = 'TIMEOUT';
        icon = Icons.schedule_rounded;
        break;
      case 'FAILED':
        bgColor = const Color(0xFFFEE2E2);
        textColor = const Color(0xFFB91C1C);
        label = 'FAILED';
        icon = Icons.error_outline_rounded;
        break;
      default:
        bgColor = const Color(0xFFF1F5F9);
        textColor = const Color(0xFF64748B);
        label = 'UNCONFIRMED';
        icon = Icons.info_outline_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: textColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: textColor,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeButton({
    required String title,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
          decoration: BoxDecoration(
            color: isActive ? AppColors.primary : const Color(0xFFE2E8F0),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: isActive ? Colors.white : const Color(0xFF475569),
              letterSpacing: 0.3,
            ),
          ),
        ),
      ),
    );
  }
}
