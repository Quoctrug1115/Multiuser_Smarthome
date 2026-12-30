import 'package:flutter/material.dart';

import '../services/push_service.dart';
import '../theme/app_colors.dart';
import 'glass.dart';

/// Cho biết máy này có nhận được SOS khi app đã tắt hay không, để không ai
/// tưởng nhầm là đã được báo.
class PushStatusCard extends StatelessWidget {
  const PushStatusCard({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder(
      valueListenable: PushService.instance.status,
      builder: (context, status, _) {
        if (status == null) return const SizedBox.shrink();
        final isOn = status == PushStatus.on;
        final color = isOn
            ? AppColors.getPrimary(isDark)
            : AppColors.getDanger(isDark);
        return GlassCard(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: AppColors.getCard(isDark),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isOn
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
                color: color,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Nhận SOS khi app đã tắt: ${isOn ? 'đang bật' : 'chưa bật'}',
                      style: TextStyle(
                        color: AppColors.getTextPrimary(isDark),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      switch (status) {
                        PushStatus.on =>
                          'SOS và cảnh báo sức khỏe sẽ hiện trên máy này.',
                        PushStatus.blocked =>
                          'Điện thoại đang chặn thông báo của app. Hãy cho phép '
                              'trong phần cài đặt của điện thoại.',
                        PushStatus.off =>
                          'Máy này chỉ báo SOS khi app đang mở. Cần cài Firebase '
                              'cho app và máy chủ.',
                      },
                      style: TextStyle(
                        color: AppColors.getTextSecondary(isDark),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
