import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../utils/condition.dart';
import '../health/health_sheet.dart';

/// Các ô chọn điều kiện. Nhiều điều kiện thì phải đúng cùng lúc luật mới chạy.
class ConditionFields extends StatelessWidget {
  final List<RuleCondition> value;
  final ValueChanged<List<RuleCondition>> onChanged;

  const ConditionFields({
    super.key,
    required this.value,
    required this.onChanged,
  });

  void _set(int index, RuleCondition condition) =>
      onChanged([...value]..[index] = condition);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < value.length; i++) ...[
          if (i > 0)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'và',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(isDark),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Bỏ điều kiện ${i + 1}',
                  icon: Icon(
                    Icons.close,
                    size: 20,
                    color: AppColors.getDanger(isDark),
                  ),
                  onPressed: () => onChanged(removeCondition(value, i)),
                ),
              ],
            ),
          _fields(context, i),
          const SizedBox(height: 10),
        ],
        if (value.length < maxConditions)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => onChanged(addCondition(value)),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Thêm điều kiện'),
            ),
          ),
      ],
    );
  }

  Widget _fields(BuildContext context, int i) {
    final c = value[i];
    // Khóa theo loại chỉ số: đổi loại thì ô ngưỡng nhận giá trị gợi ý mới
    final key = '$i-${c.metric}-${value.length}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('metric-$key'),
          initialValue: c.metric,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Điều kiện'),
          items: [
            for (final m in metricOptions([...value]..removeAt(i)))
              DropdownMenuItem(value: m, child: Text(m)),
          ],
          onChanged: (m) => m == null ? null : _set(i, RuleCondition.of(m)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (c.isTime) ...[
              Expanded(
                child: _time(
                  context,
                  c.metric == rangeMetric ? 'Từ' : 'Hằng ngày lúc',
                  c.from,
                  (t) => _set(i, c.copyWith(from: t)),
                ),
              ),
              if (c.metric == rangeMetric) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _time(
                    context,
                    'Đến',
                    c.to,
                    (t) => _set(i, c.copyWith(to: t)),
                  ),
                ),
              ],
            ] else ...[
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('operator-$key'),
                  initialValue: c.operator,
                  decoration: const InputDecoration(labelText: 'So sánh'),
                  items: [
                    for (final o in ruleOperators)
                      DropdownMenuItem(value: o, child: Text(o)),
                  ],
                  onChanged: (o) => _set(i, c.copyWith(operator: o)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  key: ValueKey('threshold-$key'),
                  initialValue: c.threshold,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Ngưỡng'),
                  onChanged: (t) => _set(i, c.copyWith(threshold: t.trim())),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _time(
    BuildContext context,
    String label,
    String current,
    ValueChanged<String> onPicked,
  ) => OutlinedButton.icon(
    icon: const Icon(Icons.schedule, size: 18),
    label: Text('$label $current'),
    onPressed: () async {
      final picked = await pickHealthTime(context, current);
      if (picked != null) onPicked(picked);
    },
  );
}
