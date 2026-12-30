import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../glass.dart';
import '../home/icon_orb.dart';
import 'level_badge.dart';

/// Số đo mới nhất của từng chỉ số; chạm để xem biểu đồ.
class KindGrid extends StatelessWidget {
  final JsonMap profile;
  final HealthKind selected;
  final bool isDark;
  final ValueChanged<HealthKind> onSelect;

  const KindGrid({
    super.key,
    required this.profile,
    required this.selected,
    required this.isDark,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= 340 ? 2 : 1;
        // Chỉ số đã có số đo đứng trước, để không phải cuộn qua các ô trống
        final kinds = [
          ...HealthKind.all.where((k) => _latest(k) != null),
          ...HealthKind.all.where((k) => _latest(k) == null && !k.sensorOnly),
        ];
        return Column(
          children: [
            for (var i = 0; i < kinds.length; i += columns)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                child: _row(context, kinds.skip(i).take(columns).toList()),
              ),
          ],
        );
      },
    );
  }

  Map? _latest(HealthKind k) => (profile['latest'] as Map?)?[k.key] as Map?;

  Widget _row(BuildContext context, List<HealthKind> kinds) {
    // Chiều cao tối thiểu theo cỡ chữ của điện thoại, vì người lớn tuổi hay để chữ to
    final height = MediaQuery.textScalerOf(context)
        .scale(kinds.any((k) => _latest(k) != null) ? 128 : 62);
    return Row(
      children: [
        for (final (i, k) in kinds.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: _tile(k, height)),
        ],
      ],
    );
  }

  Widget _tile(HealthKind k, double height) {
    final latest = _latest(k);
    final active = k.key == selected.key;
    final muted = AppColors.getTextSecondary(isDark);
    return Semantics(
      button: true,
      selected: active,
      child: GestureDetector(
        onTap: () => onSelect(k),
        child: GlassCard(
          padding: const EdgeInsets.all(14),
          decoration: AppColors.getCard(isDark).copyWith(
            border: Border.all(
              color: active
                  ? AppColors.getPrimary(isDark)
                  : AppColors.getBorder(isDark),
            ),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: height,
              minWidth: double.infinity,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconOrb(
                      icon: k.icon,
                      isDark: isDark,
                      active: active,
                      size: 34,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        k.label,
                        maxLines: 2,
                        style: TextStyle(
                          color: muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (latest == null)
                  Text('Chưa có số đo', style: TextStyle(color: muted))
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                          TextSpan(
                            text: formatHealthReading(latest),
                            style: TextStyle(
                              color: AppColors.getTextPrimary(isDark),
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                            ),
                            children: [
                              TextSpan(
                                text: ' ${k.unit}',
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (latest['source'] == 'simulated')
                        Text(
                          'Giả lập',
                          style: TextStyle(
                            color: muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      else
                        LevelBadge(
                          level: latest['level']?.toString(),
                          isDark: isDark,
                        ),
                      const SizedBox(height: 4),
                      Text(
                        formatHealthTime(latest['measured_at'].toString()),
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
