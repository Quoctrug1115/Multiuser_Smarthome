import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/energy_format.dart';
import '../glass.dart';

/// Tiền điện tháng này so với hạn mức, kèm dự báo cuối tháng.
class BudgetCard extends StatelessWidget {
  final JsonMap budget;

  /// null khi người xem không được sửa.
  final VoidCallback? onEdit;

  const BudgetCard({super.key, required this.budget, this.onEdit});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final used = budget['used_cost'] as num;
    final forecast = budget['forecast_cost'] as num?;
    final limit = budget['monthly_limit'] as num?;
    final isOver = budget['status'] == 'over';
    final percent = ((budget['percent'] as num?) ?? 0).floor();
    final danger = AppColors.getDanger(isDark);
    final muted = AppColors.getTextSecondary(isDark);

    return GlassCard(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isOver ? danger : AppColors.getBorder(isDark),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tiền điện tháng ${budget['month']}',
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Chỉ tính thiết bị trong app, không phải cả hóa đơn',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          _Line(
            label: 'Đã dùng (${formatKwh(budget['used_kwh'] as num)} kWh)',
            value: formatVnd(used),
          ),
          _Line(
            label: 'Dự báo cuối tháng',
            value: forecast == null
                ? 'Chưa đủ dữ liệu'
                : '~${formatVnd(forecast)}',
          ),
          _Line(
            label: 'Hạn mức',
            value: limit == null ? 'Chưa đặt' : formatVnd(limit),
          ),
          if (limit != null) ...[
            const SizedBox(height: 8),
            Semantics(
              label: 'Đã dùng $percent% hạn mức',
              excludeSemantics: true,
              child: Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: LinearProgressIndicator(
                        value: (percent / 100).clamp(0.0, 1.0),
                        minHeight: 8,
                        backgroundColor: AppColors.getBorder(isDark),
                        valueColor: AlwaysStoppedAnimation(
                          isOver ? danger : AppColors.getChart(isDark),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '$percent%',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(isDark),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isOver
                  ? 'Đã vượt hạn mức'
                  : forecast != null && forecast > limit
                  ? 'Có thể vượt hạn mức nếu dùng như 7 ngày qua'
                  : 'Còn ${formatVnd(limit - used)}',
              style: TextStyle(
                color: isOver ? danger : muted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ] else if (forecast == null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Cần ít nhất 3 ngày có số liệu trong tuần qua để dự báo.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
          if (onEdit != null) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: onEdit,
              child: Text(limit == null ? 'Đặt hạn mức' : 'Sửa hạn mức'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;

  const _Line({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.getTextSecondary(isDark),
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
