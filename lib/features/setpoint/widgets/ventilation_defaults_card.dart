import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';

/// Card sisi kanan: 'AUTO mode defaults' yang menampilkan parameter aktif
/// untuk Firmware v2 (shared fan PWM & mist maker safety guard) secara read-only.
class VentilationDefaultsCard extends StatelessWidget {
  final int fanVentilationSpeed;
  final int fanCoolingSpeed;
  final int maxOnDurationSeconds;
  final int cooldownSeconds;

  const VentilationDefaultsCard({
    super.key,
    this.fanVentilationSpeed = 30,
    this.fanCoolingSpeed = 100,
    this.maxOnDurationSeconds = 60,
    this.cooldownSeconds = 120,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.lightBorder, width: 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'AUTO mode defaults',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Active saved parameters for shared fan & mist safety',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 22),
          _buildDefaultRow(
            label: 'Fan ventilation speed',
            valueText: '$fanVentilationSpeed %',
          ),
          const SizedBox(height: 16),
          _buildDefaultRow(
            label: 'Fan cooling speed',
            valueText: '$fanCoolingSpeed %',
          ),
          const SizedBox(height: 16),
          _buildDefaultRow(
            label: 'Mist max ON duration',
            valueText: '$maxOnDurationSeconds s',
          ),
          const SizedBox(height: 16),
          _buildDefaultRow(
            label: 'Mist cooldown',
            valueText: '$cooldownSeconds s',
          ),
        ],
      ),
    );
  }

  Widget _buildDefaultRow({
    required String label,
    required String valueText,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w400,
              color: AppColors.lightTextPrimary,
            ),
          ),
        ),
        Text(
          valueText,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.lightTextPrimary,
          ),
        ),
      ],
    );
  }
}
