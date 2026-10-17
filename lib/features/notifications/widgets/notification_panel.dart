import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../models/alarm_event.dart';
import '../services/notification_controller.dart';
import '../../devices/services/device_controller.dart';

/// Dropdown panel notifikasi yang muncul saat icon bell diklik di header.
class NotificationPanel extends StatelessWidget {
  final VoidCallback onViewAll;

  const NotificationPanel({
    super.key,
    required this.onViewAll,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final panelWidth = screenWidth < 440 ? (screenWidth - 24) : 390.0;

    return ListenableBuilder(
      listenable: Listenable.merge([
        NotificationController.instance,
        DeviceController.instance,
      ]),
      builder: (context, _) {
        final events = NotificationController.instance.allEvents;
        final unreadCount = NotificationController.instance.totalUnreadCount;

        return Container(
          key: const Key('notification_panel'),
          width: panelWidth,
          constraints: const BoxConstraints(maxHeight: 460),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Header Panel
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Notifikasi',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.lightTextPrimary,
                            ),
                          ),
                          if (unreadCount > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Text(
                                '$unreadCount',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (unreadCount > 0)
                      InkWell(
                        key: const Key('notification_mark_all_read'),
                        onTap: () {
                          NotificationController.instance.markAllAsRead();
                        },
                        borderRadius: BorderRadius.circular(4),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          child: Text(
                            'Tandai dibaca',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),

              // 2. Daftar Notifikasi
              Flexible(
                child: events.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: Text(
                            'Tidak ada notifikasi',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.lightTextSecondary,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: events.length,
                        separatorBuilder: (context, index) => const Divider(
                          height: 1,
                          thickness: 1,
                          color: Color(0xFFF1F5F9),
                        ),
                        itemBuilder: (context, index) {
                          final event = events[index];
                          return _buildNotificationItem(event);
                        },
                      ),
              ),

              const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),

              // 3. Footer "Lihat Semua →"
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('notification_panel_view_all'),
                  onTap: onViewAll,
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    alignment: Alignment.center,
                    child: const Text(
                      'Lihat Semua →',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNotificationItem(AlarmEvent event) {
    IconData icon;
    Color iconColor;
    Color iconBg;

    switch (event.level) {
      case AlarmLevel.critical:
        icon = Icons.error_outline_rounded;
        iconColor = const Color(0xFFDC2626);
        iconBg = const Color(0xFFFEE2E2);
        break;
      case AlarmLevel.warning:
        icon = Icons.warning_amber_rounded;
        iconColor = const Color(0xFFD97706);
        iconBg = const Color(0xFFFEF3C7);
        break;
      case AlarmLevel.info:
        icon = Icons.info_outline_rounded;
        iconColor = const Color(0xFF475569);
        iconBg = const Color(0xFFF1F5F9);
        break;
    }

    return Material(
      color: event.isRead ? Colors.white : const Color(0xFFF8FAFC),
      child: InkWell(
        key: Key('notification_item_${event.id}'),
        onTap: () {
          NotificationController.instance.markAsRead(event.id);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Icon Status
              Container(
                width: 32,
                height: 32,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  color: iconBg,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(icon, size: 16, color: iconColor),
                ),
              ),
              const SizedBox(width: 10),

              // Konten Notifikasi
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: event.isRead ? FontWeight.w500 : FontWeight.w700,
                        color: AppColors.lightTextPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${event.deviceName} • ${event.time}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.lightTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),

              // Indikator Belum Dibaca
              if (!event.isRead) ...[
                const SizedBox(width: 8),
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 6),
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
