import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../services/notification_controller.dart';
import '../../devices/services/device_controller.dart';
import 'notification_panel.dart';

/// Tombol lonceng notifikasi untuk header dengan indikator badge unread count.
class NotificationBellButton extends StatelessWidget {
  final bool isLight;

  const NotificationBellButton({
    super.key,
    this.isLight = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        NotificationController.instance,
        DeviceController.instance,
      ]),
      builder: (context, _) {
        final currentSlaveKey = DeviceController.instance.selectedSlaveKey;
        final unreadCount = NotificationController.instance.getUnreadCount(currentSlaveKey);

        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('notification_bell_button'),
                borderRadius: BorderRadius.circular(20),
                onTap: () => _openNotificationPanel(context),
                hoverColor: isLight
                    ? Colors.white.withValues(alpha: 0.12)
                    : const Color(0xFFF1F5F9),
                child: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Icon(
                    Icons.notifications,
                    size: 22,
                    color: isLight ? Colors.white : AppColors.lightTextPrimary,
                  ),
                ),
              ),
            ),

            // Badge angka notifikasi yang belum dibaca
            if (unreadCount > 0)
              Positioned(
                top: 2,
                right: 2,
                child: IgnorePointer(
                  child: Container(
                    key: const Key('notification_badge'),
                    padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626), // Merah peringatan
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isLight ? AppColors.primary : Colors.white,
                        width: 1.5,
                      ),
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 16,
                      minHeight: 16,
                    ),
                    child: Center(
                      child: Text(
                        unreadCount > 99 ? '99+' : '$unreadCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  void _openNotificationPanel(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 768;

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.04),
      barrierDismissible: true,
      builder: (dialogContext) {
        return Stack(
          children: [
            Positioned(
              top: isDesktop ? 64.0 : (kToolbarHeight + 8.0),
              right: isDesktop ? 28.0 : 12.0,
              child: Material(
                color: Colors.transparent,
                child: NotificationPanel(
                  onViewAll: () {
                    Navigator.of(dialogContext).pop();
                    GoRouter.of(context).go(AppRoutes.notifications);
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
