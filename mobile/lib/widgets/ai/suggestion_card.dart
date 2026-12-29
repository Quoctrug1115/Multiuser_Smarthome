import 'package:flutter/material.dart';

import '../../models/smarthome_models.dart';
import '../../theme/app_colors.dart';
import '../glass.dart';

/// Một gợi ý AI, kèm nút áp dụng và bỏ qua.
class SuggestionCard extends StatelessWidget {
  final AiSuggestion sug;
  final bool isDark;
  final Color cyan;
  final Color green;
  final Color amber;
  final bool isBusy;
  final VoidCallback onApply;
  final VoidCallback onDismiss;

  const SuggestionCard({
    super.key,
    required this.sug,
    required this.isDark,
    required this.cyan,
    required this.green,
    required this.amber,
    required this.isBusy,
    required this.onApply,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final typeUpper = sug.suggestionType.trim().toUpperCase();
    final Color accentColor;
    final String typeLabel;

    if (typeUpper == 'ENERGY') {
      accentColor = green;
      typeLabel = '⚡ Tiết kiệm điện';
    } else if (typeUpper == 'COMFORT') {
      accentColor = amber;
      typeLabel = '🌡️ Tiện nghi cảm biến';
    } else {
      accentColor = cyan;
      typeLabel = '🕒 Thói quen sử dụng';
    }

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: accentColor.withOpacity(0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.getTint(isDark, accentColor, 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  typeLabel,
                  style: TextStyle(
                    color: accentColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.getPrimaryTint(isDark, 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Tin cậy ${sug.confidencePercent}%',
                  style: TextStyle(
                    color: cyan,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            sug.title,
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (sug.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              sug.description,
              style: TextStyle(
                color: AppColors.getTextSecondary(isDark),
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Thiết bị: ${sug.deviceName}${sug.roomName != null && sug.roomName!.isNotEmpty ? ' • ${sug.roomName}' : ''}',
            style: TextStyle(
              color: cyan,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: isBusy ? null : onDismiss,
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: AppColors.getBorder(isDark)),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    'Bỏ qua',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(isDark),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  onPressed: isBusy ? null : onApply,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: cyan,
                    foregroundColor: AppColors.getOnPrimary(isDark),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    isBusy
                        ? 'Đang xử lý...'
                        : (sug.isAutomation
                              ? '✓ Tạo kịch bản tự động'
                              : '✓ Áp dụng ngay'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
