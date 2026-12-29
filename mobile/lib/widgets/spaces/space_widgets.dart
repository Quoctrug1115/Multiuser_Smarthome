import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../glass.dart';

/// Thẻ đếm số nhà, phòng, thiết bị ở đầu màn hình.
class SpaceStatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final bool isDark;

  const SpaceStatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.getBorder(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 19),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: AppColors.getTextSecondary(isDark),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Nút lọc dạng viên thuốc.
class SpacePill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color color;
  final bool isDark;
  final VoidCallback onTap;

  const SpacePill({
    super.key,
    required this.label,
    required this.selected,
    required this.color,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.getTint(isDark, color, 0.2)
                : AppColors.getPanel(isDark),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? color : AppColors.getBorder(isDark),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? color : AppColors.getTextSecondary(isDark),
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Khung báo chưa có dữ liệu.
class SpaceEmptyBox extends StatelessWidget {
  final bool isDark;
  final String text;

  const SpaceEmptyBox({super.key, required this.isDark, required this.text});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.getBorder(isDark)),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: AppColors.getTextSecondary(isDark),
          fontSize: 13,
        ),
      ),
    );
  }
}
