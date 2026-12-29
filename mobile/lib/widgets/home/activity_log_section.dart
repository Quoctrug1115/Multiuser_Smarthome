import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../glass.dart';

/// Nhật ký hoạt động trong phiên này.
class ActivityLogSection extends StatelessWidget {
  final bool isDark;
  final Color green;
  final List logs;
  final VoidCallback onClear;

  const ActivityLogSection({
    super.key,
    required this.isDark,
    required this.green,
    required this.logs,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.getBorder(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(Icons.history, color: green, size: 17),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Nhật ký hoạt động hệ thống',
                        style: TextStyle(
                          color: AppColors.getTextPrimary(isDark),
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (logs.isNotEmpty)
                InkWell(
                  onTap: () => onClear(),
                  child: Text(
                    'Xóa log',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(isDark),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (logs.isEmpty)
            Text(
              'Chưa có nhật ký hoạt động mới.',
              style: TextStyle(
                color: AppColors.getTextSecondary(isDark),
                fontSize: 12,
              ),
            )
          else
            ...logs
                .take(8)
                .map(
                  (log) => Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: RichText(
                      text: TextSpan(
                        style: const TextStyle(fontSize: 12),
                        children: [
                          TextSpan(
                            text: '[${log['time']}] ',
                            style: TextStyle(
                              color: green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          TextSpan(
                            text: log['message'],
                            style: TextStyle(
                              color: AppColors.getTextSecondary(isDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ],
      ),
    );
  }
}
