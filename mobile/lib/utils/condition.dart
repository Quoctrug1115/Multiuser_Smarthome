/// Dựng câu điều kiện (IF) của luật tự động từ các ô chọn.
/// Máy chủ đọc lại chính câu này. Cùng cách ghép với web (utils/condition.ts).
library;

const timeMetric = 'Theo giờ';
const rangeMetric = 'Khung giờ';
const ruleOperators = ['>', '<', '>=', '<=', '=='];
const maxConditions = 4;

/// Chỉ số cảm biến kèm toán tử và ngưỡng gợi ý.
const sensorMetrics = {
  'Nhiệt độ': ('>', '30'),
  'Độ ẩm': ('>', '80'),
  'Ánh sáng': ('<', '300'),
  'Chuyển động': ('==', '1'),
};

class RuleCondition {
  final String metric;
  final String operator;
  final String threshold;

  /// Giờ chạy, hoặc đầu khung giờ.
  final String from;
  final String to;

  const RuleCondition({
    required this.metric,
    required this.operator,
    required this.threshold,
    required this.from,
    this.to = '23:00',
  });

  factory RuleCondition.of(String metric) {
    final (operator, threshold) = sensorMetrics[metric] ?? ('>', '30');
    return RuleCondition(
      metric: metric,
      operator: operator,
      threshold: threshold,
      from: metric == timeMetric ? '23:00' : '18:00',
    );
  }

  bool get isTime => metric == timeMetric || metric == rangeMetric;

  RuleCondition copyWith({
    String? metric,
    String? operator,
    String? threshold,
    String? from,
    String? to,
  }) => RuleCondition(
    metric: metric ?? this.metric,
    operator: operator ?? this.operator,
    threshold: threshold ?? this.threshold,
    from: from ?? this.from,
    to: to ?? this.to,
  );

  String get text => switch (metric) {
    timeMetric => 'Thời gian đạt $from',
    rangeMetric => 'từ $from đến $to',
    _ => '$metric $operator $threshold',
  };
}

String conditionText(List<RuleCondition> all) =>
    all.map((c) => c.text).join(' và ');

/// Lựa chọn hợp lệ cho một ô: cả luật chỉ có một điều kiện về giờ, và khung giờ
/// phải đi kèm cảm biến.
List<String> metricOptions(List<RuleCondition> others) {
  final hasTime = others.any((c) => c.isTime);
  return [
    ...sensorMetrics.keys,
    if (!hasTime) timeMetric,
    if (!hasTime && others.isNotEmpty) rangeMetric,
  ];
}

List<RuleCondition> addCondition(List<RuleCondition> all) {
  final used = {for (final c in all) c.metric};
  final next = metricOptions(all).firstWhere((m) => !used.contains(m));
  return [...all, RuleCondition.of(next)];
}

/// Còn lại mỗi khung giờ thì đổi thành giờ chạy, vì khung giờ không đứng một
/// mình được.
List<RuleCondition> removeCondition(List<RuleCondition> all, int index) {
  final rest = [...all]..removeAt(index);
  return rest.length == 1 && rest.first.metric == rangeMetric
      ? [rest.first.copyWith(metric: timeMetric)]
      : rest;
}
