/// Các cách bật/tắt để lọc; khóa khớp với máy chủ.
const activitySources = {
  'app': 'Bấm trên app',
  'button': 'Công tắc tại chỗ',
  'automation': 'Luật tự động',
  'scene': 'Kịch bản một chạm',
  'ai': 'Gợi ý AI',
  'away': 'Vắng nhà',
};

/// Một lần bật hoặc tắt thiết bị.
class ActivityItem {
  final String title;
  final String cause;
  final bool isOn;
  final DateTime time;

  const ActivityItem({
    required this.title,
    required this.cause,
    required this.isOn,
    required this.time,
  });

  factory ActivityItem.fromJson(Map json) => ActivityItem(
    title: [json['device'], ?json['room']].join(', '),
    cause: _cause(json),
    isOn: json['is_on'] == true,
    time: DateTime.parse(json['created_at'].toString()).toLocal(),
  );
}

String _cause(Map json) {
  final person = json['person'] ?? 'Một thành viên';
  final reason = json['reason'];
  return switch (json['source']) {
    'button' => 'Nhấn công tắc tại chỗ',
    'automation' =>
      'Luật "${json['rule'] ?? 'không rõ'}"${reason == null ? '' : ' ($reason)'}',
    'scene' => '$person chạy "${json['rule'] ?? 'kịch bản'}"',
    'ai' => '$person áp dụng gợi ý AI',
    'away' => 'Chế độ vắng nhà',
    _ => '$person bấm trên app',
  };
}

const _weekdays = [
  'Thứ Hai',
  'Thứ Ba',
  'Thứ Tư',
  'Thứ Năm',
  'Thứ Sáu',
  'Thứ Bảy',
  'Chủ Nhật',
];

String _two(int n) => '$n'.padLeft(2, '0');

String formatActivityDay(DateTime t) =>
    '${_weekdays[t.weekday - 1]}, ${_two(t.day)}/${_two(t.month)}/${t.year}';

String formatActivityClock(DateTime t) =>
    '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
