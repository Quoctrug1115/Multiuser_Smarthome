import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../glass.dart';
import 'icon_orb.dart';

/// Gợi ý nhanh theo số liệu cảm biến hiện tại.
class AiHintBanner extends StatelessWidget {
  final bool isDark;
  final double? temperature;
  final double? humidity;
  final double? lux;

  const AiHintBanner({
    super.key,
    required this.isDark,
    required this.temperature,
    required this.humidity,
    required this.lux,
  });

  @override
  Widget build(BuildContext context) {
    final temp = temperature;
    final hum = humidity;
    final luxVal = lux;

    final hint = (temp == null || hum == null || luxVal == null)
        ? 'Đang chờ dữ liệu cảm biến từ ESP32 qua MQTT...'
        : temp > 31
        ? 'Nhiệt độ phòng đạt ${temp.toStringAsFixed(1)}°C. Đề xuất bật quạt hoặc điều hòa làm mát.'
        : luxVal < 250
        ? 'Cường độ ánh sáng thấp (${luxVal.toStringAsFixed(0)} lx). Đề xuất bật đèn chiếu sáng.'
        : 'Môi trường ổn định (${temp.toStringAsFixed(1)}°C • ${hum.toStringAsFixed(0)}%). Hệ thống AI đang giám sát.';

    return GlassCard(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: AppColors.getPrimary(isDark).withOpacity(0.45),
        ),
      ),
      child: Row(
        children: [
          IconOrb(icon: Icons.psychology_alt, isDark: isDark),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              hint,
              style: TextStyle(
                color: AppColors.getTextSecondary(isDark),
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
