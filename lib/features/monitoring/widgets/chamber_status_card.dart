import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';

/// Card informasi read-only untuk status aktuator & controller Firmware v2:
/// - Controller: Mode (AUTO/MANUAL), State (NORMAL/COOLING/HEATING/...), Safety Override, System
/// - Actuators: LED Heater, Mist Maker, Fan Group (Shared Intake & Exhaust PWM)
class ChamberStatusCard extends StatelessWidget {
  final String mode;
  final String ledHeater;
  final String mistMaker;
  final String fanSpeed;
  final String controllerState;
  final bool safetyOverride;
  final bool physicalOutputsEnabled;
  final int? mistCooldownRemainingSec;
  final String system;
  final String? lastTelemetry;

  // Legacy optional constructor parameters retained only for source compatibility
  final String blower;
  final String intakeFan;
  final String exhaustFan;

  const ChamberStatusCard({
    super.key,
    this.mode = 'AUTO',
    this.ledHeater = 'OFF',
    this.mistMaker = 'OFF',
    String? fanSpeed,
    this.controllerState = 'NORMAL',
    this.safetyOverride = false,
    this.physicalOutputsEnabled = true,
    this.mistCooldownRemainingSec,
    this.system = 'Online',
    this.lastTelemetry,
    this.blower = 'OFF',
    this.intakeFan = '0 %',
    this.exhaustFan = '0 %',
  }) : fanSpeed = fanSpeed ?? intakeFan;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('chamber_status_card_v2'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.borderMd,
        border: Border.all(
          color: safetyOverride
              ? const Color(0xFFFCA5A5)
              : AppColors.lightBorder,
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.tune_outlined,
                size: 20,
                color: AppColors.lightTextPrimary,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Chamber & Controller Status',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.lightTextPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 460;

              final controllerCol = [
                _buildStatusRow(
                  label: 'Mode',
                  valueWidget: _buildBadge(
                    key: const Key('chamber_status_mode_value'),
                    text: mode,
                    bgColor: const Color(0xFFF0FDF4),
                    textColor: AppColors.primary,
                    borderColor: const Color(0xFFBBF7D0),
                  ),
                ),
                const SizedBox(height: 14),
                _buildStatusRow(
                  label: 'Controller State',
                  valueWidget: _buildBadge(
                    key: const Key('chamber_status_controller_state_value'),
                    text: controllerState,
                    bgColor: safetyOverride
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFF1F5F9),
                    textColor: safetyOverride
                        ? const Color(0xFFDC2626)
                        : AppColors.lightTextPrimary,
                    borderColor: safetyOverride
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                const SizedBox(height: 14),
                _buildStatusRow(
                  label: 'Safety Override',
                  valueWidget: _buildBadge(
                    key: const Key('chamber_status_safety_override_value'),
                    text: safetyOverride ? 'ACTIVE' : 'Normal',
                    bgColor: safetyOverride
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFF0FDF4),
                    textColor: safetyOverride
                        ? const Color(0xFFDC2626)
                        : AppColors.primary,
                    borderColor: safetyOverride
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFBBF7D0),
                  ),
                ),
                if (!physicalOutputsEnabled) ...[
                  const SizedBox(height: 14),
                  _buildStatusRow(
                    label: 'Outputs',
                    valueWidget: _buildBadge(
                      key: const Key('chamber_status_dry_run_value'),
                      text: 'DRY-RUN (Disabled)',
                      bgColor: const Color(0xFFFFFBEB),
                      textColor: const Color(0xFFD97706),
                      borderColor: const Color(0xFFFDE68A),
                    ),
                  ),
                ],
                if ((mistCooldownRemainingSec ?? 0) > 0) ...[
                  const SizedBox(height: 14),
                  _buildStatusRow(
                    label: 'Mist Cooldown',
                    valueWidget: _buildBadge(
                      key: const Key('chamber_status_mist_cooldown_value'),
                      text: '${mistCooldownRemainingSec}s',
                      bgColor: const Color(0xFFFFFBEB),
                      textColor: const Color(0xFFD97706),
                      borderColor: const Color(0xFFFDE68A),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _buildStatusRow(
                  label: 'System',
                  valueWidget: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 7,
                        color: system.toLowerCase() == 'online'
                            ? AppColors.primary
                            : (system.toLowerCase() == 'unknown'
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF64748B)),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        system,
                        key: const Key('chamber_status_system_value'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: system.toLowerCase() == 'online'
                              ? AppColors.primary
                              : (system.toLowerCase() == 'unknown'
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF64748B)),
                        ),
                      ),
                    ],
                  ),
                ),
              ];

              final actuatorCol = [
                _buildStatusRow(
                  label: 'LED Heater',
                  valueWidget: _buildBadge(
                    key: const Key('chamber_status_led_heater_value'),
                    text: ledHeater,
                    bgColor: ledHeater == 'ON'
                        ? const Color(0xFFFEF3C7)
                        : const Color(0xFFF1F5F9),
                    textColor: ledHeater == 'ON'
                        ? const Color(0xFFD97706)
                        : AppColors.lightTextSecondary,
                    borderColor: ledHeater == 'ON'
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                const SizedBox(height: 14),
                _buildStatusRow(
                  label: 'Mist Maker',
                  valueWidget: _buildBadge(
                    key: const Key('chamber_status_mist_maker_value'),
                    text: mistMaker,
                    bgColor: mistMaker == 'ON'
                        ? const Color(0xFFF0FDF4)
                        : const Color(0xFFF1F5F9),
                    textColor: mistMaker == 'ON'
                        ? AppColors.primary
                        : AppColors.lightTextSecondary,
                    borderColor: mistMaker == 'ON'
                        ? const Color(0xFFBBF7D0)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                const SizedBox(height: 14),
                _buildStatusRow(
                  label: 'Fan Group',
                  valueWidget: Text(
                    fanSpeed,
                    key: const Key('chamber_status_fan_group_value'),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.lightTextPrimary,
                    ),
                  ),
                ),
                if (lastTelemetry != null) ...[
                  const SizedBox(height: 14),
                  _buildStatusRow(
                    label: 'Last Telemetry',
                    valueWidget: Text(
                      lastTelemetry!,
                      key: const Key('chamber_status_last_telemetry_value'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.lightTextSecondary,
                      ),
                    ),
                  ),
                ],
              ];

              if (isNarrow) {
                return Column(
                  children: [
                    ...controllerCol,
                    const SizedBox(height: 14),
                    const Divider(height: 1, color: AppColors.lightBorder),
                    const SizedBox(height: 14),
                    ...actuatorCol,
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Column(children: controllerCol)),
                  const SizedBox(width: 28),
                  Expanded(child: Column(children: actuatorCol)),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildStatusRow({
    required String label,
    required Widget valueWidget,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.lightTextSecondary,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(child: valueWidget),
      ],
    );
  }

  Widget _buildBadge({
    Key? key,
    required String text,
    required Color bgColor,
    required Color textColor,
    required Color borderColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor, width: 1.0),
      ),
      child: Text(
        text,
        key: key,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}
