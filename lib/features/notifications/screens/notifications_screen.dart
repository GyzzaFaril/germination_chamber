import 'package:flutter/material.dart';
import '../../../core/responsive/responsive_context.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../models/alarm_event.dart';
import '../widgets/alarm_event_card.dart';
import '../widgets/alarm_summary_card.dart';
import '../../devices/services/device_controller.dart';
import '../../devices/widgets/device_selector.dart';
import '../services/notification_controller.dart';
import '../widgets/notification_bell_button.dart';

/// Screen utama untuk modul Alarm & Notifikasi
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String _selectedFilter = 'All';

  List<AlarmEvent> get _events =>
      NotificationController.instance.getEventsForSlave(DeviceController.instance.selectedSlaveKey);

  List<AlarmEvent> get _filteredEvents {
    switch (_selectedFilter) {
      case 'Critical':
        return _events.where((e) => e.level == AlarmLevel.critical).toList();
      case 'Warning':
        return _events.where((e) => e.level == AlarmLevel.warning).toList();
      case 'Info':
        return _events.where((e) => e.level == AlarmLevel.info).toList();
      case 'All':
      default:
        return _events;
    }
  }

  int get _criticalCount =>
      _events.where((e) => e.level == AlarmLevel.critical).length;

  int get _warningCount =>
      _events.where((e) => e.level == AlarmLevel.warning).length;

  int get _infoCount =>
      _events.where((e) => e.level == AlarmLevel.info).length;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        DeviceController.instance,
        NotificationController.instance,
      ]),
      builder: (context, _) {
        final isDesktop = context.isDesktop;
        final displayedEvents = _filteredEvents;

        return Scaffold(
          backgroundColor: const Color(0xFFF8FAFC),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Header Konsisten
                _buildHeader(context),

            const Divider(
              height: 1,
              thickness: 1,
              color: AppColors.lightBorder,
            ),

            // 2. Konten Utama: Summary Bar + Event List
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isDesktop ? 28.0 : 16.0,
                vertical: isDesktop ? 22.0 : 16.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Summary Bar
                  AlarmSummaryCard(
                    totalCount: displayedEvents.length,
                    criticalCount: _criticalCount,
                    warningCount: _warningCount,
                    infoCount: _infoCount,
                    selectedFilter: _selectedFilter,
                    onFilterChanged: (filter) {
                      setState(() {
                        _selectedFilter = filter;
                      });
                    },
                  ),

                  const SizedBox(height: 14),

                  // Daftar Event Card
                  if (displayedEvents.isEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      alignment: Alignment.center,
                      child: Text(
                        'Tidak ada kejadian untuk kategori $_selectedFilter',
                        style: const TextStyle(
                          color: AppColors.lightTextMuted,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ] else ...[
                    for (int i = 0; i < displayedEvents.length; i++) ...[
                      AlarmEventCard(event: displayedEvents[i]),
                      if (i < displayedEvents.length - 1)
                        const SizedBox(height: 12),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  },
);
  }

  /// Header Alarm & Notifikasi yang konsisten dengan halaman lain
  Widget _buildHeader(BuildContext context) {
    final isDesktop = context.isDesktop;

    return Container(
      color: Colors.white,
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 28.0 : 16.0,
        vertical: 18.0,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Judul & Subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    const Text(
                      'Alarm & Notifikasi',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: AppColors.lightTextPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    Container(
                      key: const Key('active_device_badge_notifications'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Text(
                        DeviceController.instance.selectedSlave.displayName,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Events, warnings and system notifications',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.lightTextSecondary,
                    fontSize: 12,
                  ),
                ),
                if (!isDesktop) ...[
                  const SizedBox(height: 10),
                  const DeviceSelector(compact: true),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),

          // Aksi Kanan: Bell Notifikasi + Waktu & Tanggal
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (isDesktop) ...[
                const DeviceSelector(compact: true),
                const SizedBox(width: 14),
                const NotificationBellButton(),
                const SizedBox(width: 16),
              ],
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    '14:32',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '26 Apr 2025',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.lightTextSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
