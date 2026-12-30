import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

/// Nhãn mức của một số đo. Luôn có chữ, không chỉ dựa vào màu.
class LevelBadge extends StatelessWidget {
  final String? level;
  final bool isDark;

  const LevelBadge({super.key, required this.level, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final (text, background, ink) = switch (level) {
      'urgent' => (
        'Mức khẩn',
        AppColors.getTint(isDark, AppColors.getDanger(isDark), 0.12),
        AppColors.getDanger(isDark),
      ),
      'notice' => (
        'Cần chú ý',
        isDark ? AppColors.getLive(isDark) : const Color(0xFFFDF0D2),
        isDark ? AppColors.getOnLive(isDark) : AppColors.getLiveInk(isDark),
      ),
      'normal' => (
        'Trong ngưỡng',
        AppColors.getPrimarySoft(isDark),
        AppColors.getPrimary(isDark),
      ),
      _ => (
        'Chưa đặt ngưỡng',
        AppColors.getBackground(isDark),
        AppColors.getTextSecondary(isDark),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(color: ink, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}
