import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_typography.dart';

/// Card untuk indikator Water Level
class WaterLevelCard extends StatelessWidget {
  final int percentage;
  final String status;
  final String subtitle;

  const WaterLevelCard({
    super.key,
    required this.percentage,
    required this.status,
    required this.subtitle,
  });

  bool get _isUnavailable {
    final s = status.toLowerCase();
    return s == 'belum ada data sensor' ||
        s == 'tidak terpasang' ||
        status == '--' ||
        s == 'unavailable' ||
        (s == 'offline' && percentage == 0);
  }

  @override
  Widget build(BuildContext context) {
    final unavailable = _isUnavailable;
    final isOffline = status.toLowerCase() == 'offline';
    final statusColor = (isOffline || unavailable)
        ? const Color(0xFF64748B)
        : AppColors.primary;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.lightBorder, width: 1.0),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Judul
          const Text(
            'Water Level',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 10),

          // Nilai Status & Persentase
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                status,
                key: const Key('dashboard_water_level_status'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
              Text(
                unavailable ? '-- %' : '$percentage %',
                key: const Key('dashboard_water_level_percentage'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.lightTextPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Progress Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: unavailable ? 0.0 : (percentage / 100.0).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: const Color(0xFFE2E8F0),
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
          ),
          const SizedBox(height: 10),

          // Subtitle
          Text(
            subtitle,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.lightTextSecondary,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}
