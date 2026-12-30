import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../glass.dart';

/// So tuần này với mức thường ngày của chính người đó. Chưa có số đo thì không
/// hiện. [version] tăng lên thì tải lại.
class TrendsSection extends StatefulWidget {
  final JsonMap profile;
  final int version;
  final bool isDark;

  const TrendsSection({
    super.key,
    required this.profile,
    required this.version,
    required this.isDark,
  });

  @override
  State<TrendsSection> createState() => _TrendsSectionState();
}

class _TrendsSectionState extends State<TrendsSection> {
  static const _directions = {
    'higher': (Icons.arrow_upward, 'Cao hơn thường ngày'),
    'lower': (Icons.arrow_downward, 'Thấp hơn thường ngày'),
    'steady': (Icons.drag_handle, 'Như thường ngày'),
  };

  JsonList _trends = const [];
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(TrendsSection old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final trends = await ApiService().getHealthTrends(
        widget.profile['id'].toString(),
      );
      if (mounted && request == _request) setState(() => _trends = trends);
    } catch (e) {
      // Phần tham khảo thêm: các phần chính của màn hình đã báo lỗi mạng
      debugPrint('Không tải được xu hướng: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_trends.isEmpty) return const SizedBox.shrink();
    final isDark = widget.isDark;
    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 13,
    );
    final waiting = [
      for (final t in _trends)
        if (t['direction'] == 'not_enough') HealthKind.of(t['kind']).label,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        padding: const EdgeInsets.all(16),
        decoration: AppColors.getCard(isDark),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Xu hướng 7 ngày qua',
              style: TextStyle(
                color: AppColors.getTextPrimary(isDark),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'So trung bình tuần này với 4 tuần trước đó của chính người này. '
              'Đây không phải chẩn đoán.',
              style: muted,
            ),
            for (final t in _trends)
              if (t['direction'] != 'not_enough') _row(t, isDark, muted),
            if (waiting.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Chưa đủ số đo để so sánh: ${waiting.join(', ')}. Cần ít nhất '
                '3 ngày đo trong tuần này và 5 ngày đo trong 4 tuần trước.',
                style: muted,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(JsonMap trend, bool isDark, TextStyle muted) {
    final kind = HealthKind.of(trend['kind']);
    final (icon, text) = _directions[trend['direction']]!;
    final color = trend['direction'] == 'steady'
        ? AppColors.getTextSecondary(isDark)
        : AppColors.getPrimary(isDark);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 20),
        Text(
          '${kind.label} ${formatHealthReading(trend['recent'])} ${kind.unit}',
          style: TextStyle(
            color: AppColors.getTextPrimary(isDark),
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 12,
          runSpacing: 2,
          children: [
            Text(
              'Thường ngày ${formatHealthReading(trend['usual'])} ${kind.unit}',
              style: muted,
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    text,
                    style: TextStyle(
                      color: color,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
