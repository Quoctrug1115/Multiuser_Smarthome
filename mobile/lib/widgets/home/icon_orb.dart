import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

/// Biểu tượng trong vòng tròn. [on]: thiết bị đang bật; [active]: đang chọn.
class IconOrb extends StatelessWidget {
  final IconData icon;
  final bool isDark;
  final bool on;
  final bool active;
  final double size;

  const IconOrb({
    super.key,
    required this.icon,
    required this.isDark,
    this.on = false,
    this.active = false,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    final (background, ink) = on
        ? (AppColors.getOrbOn(isDark), AppColors.getOnLive(isDark))
        : active
        ? (AppColors.getPrimary(isDark), AppColors.getOnPrimary(isDark))
        : (AppColors.getOrb(isDark), AppColors.getOrbInk(isDark));

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: Icon(icon, color: ink, size: size * 0.5),
    );
  }
}
