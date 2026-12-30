import 'package:flutter/material.dart';

/// Một loại chỉ số sức khỏe; [key] khớp với máy chủ.
class HealthKind {
  final String key;
  final String label;
  final String unit;
  final IconData icon;
  final String example;

  /// Chỉ đo được bằng cảm biến, không nhập tay.
  final bool sensorOnly;

  const HealthKind(
    this.key,
    this.label,
    this.unit,
    this.icon,
    this.example, {
    this.sensorOnly = false,
  });

  bool get isPressure => key == 'blood_pressure';

  static const all = [
    HealthKind(
      'blood_pressure',
      'Huyết áp',
      'mmHg',
      Icons.favorite_outline,
      '120',
    ),
    HealthKind(
      'heart_rate',
      'Nhịp tim',
      'nhịp/phút',
      Icons.monitor_heart_outlined,
      '72',
    ),
    HealthKind('spo2', 'SpO2', '%', Icons.air, '98'),
    HealthKind(
      'temperature',
      'Nhiệt độ cơ thể',
      '°C',
      Icons.thermostat,
      '36,8',
    ),
    HealthKind(
      'glucose',
      'Đường huyết',
      'mmol/L',
      Icons.water_drop_outlined,
      '5,6',
    ),
    HealthKind('weight', 'Cân nặng', 'kg', Icons.monitor_weight_outlined, '60'),
    HealthKind(
      'skin_temperature',
      'Nhiệt độ da',
      '°C',
      Icons.back_hand_outlined,
      '34',
      sensorOnly: true,
    ),
  ];

  static HealthKind of(Object? key) =>
      all.firstWhere((k) => k.key == key, orElse: () => all.first);
}

/// Ghi chú về nơi lấy số đo; số nhập tay thì không cần ghi.
String? healthSourceText(Object? source) => switch (source) {
  'esp32' => 'Cảm biến ESP32, chỉ tham khảo',
  'document' => 'Chép từ giấy khám',
  'simulated' => 'Giả lập, không phải số đo thật',
  _ => null,
};

const healthSexLabels = {'male': 'Nam', 'female': 'Nữ', 'other': 'Khác'};

/// Tên cảm biến theo phòng, ví dụ "Phòng khách (QTRUNG000001)".
String healthChipLabel(Map chip) => '${chip['rooms']}'.isEmpty
    ? '${chip['chip_id']}'
    : '${chip['rooms']} (${chip['chip_id']})';

/// 36.8 -> "36,8"; 120.0 -> "120".
String formatHealthNumber(num value) {
  final text = value.toStringAsFixed(1);
  return (text.endsWith('.0') ? text.substring(0, text.length - 2) : text)
      .replaceAll('.', ',');
}

/// Số viên có thể lẻ tới một phần tư: 12.0 -> "12", 0.25 -> "0,25".
String formatPills(num count) => count
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'\.?0+$'), '')
    .replaceAll('.', ',');

/// "Còn 12 viên, đủ đến 05/01/2027"; null khi không theo dõi số viên.
String? medicationStockText(Map m) {
  final stock = m['stock'];
  if (stock is! num) return null;
  final left = 'Còn ${formatPills(stock)} viên';
  if (m['is_active'] != true) return left;
  final until = m['covered_until'];
  if (until != null) {
    return '$left, đủ đến ${formatHealthDate(DateTime.parse('$until'))}';
  }
  return stock < (m['per_dose'] as num)
      ? '$left, không đủ cho lần uống tới'
      : '$left, đủ hơn một năm';
}

String formatHealthReading(Map reading) {
  final value = formatHealthNumber(reading['value'] as num);
  final low = reading['value2'];
  return low is num ? '$value/${formatHealthNumber(low)}' : value;
}

String _two(int n) => n.toString().padLeft(2, '0');

String formatHealthDate(DateTime d) =>
    '${_two(d.day)}/${_two(d.month)}/${d.year}';

/// "2027-01-10", dạng máy chủ nhận.
String isoDay(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

String formatHealthTime(String iso) {
  final t = DateTime.parse(iso).toLocal();
  return '${_two(t.hour)}:${_two(t.minute)} ${formatHealthDate(t)}';
}

String formatHealthClock(String iso) {
  final t = DateTime.parse(iso).toLocal();
  return '${_two(t.hour)}:${_two(t.minute)}';
}

/// Thứ tự khớp với các bit trong `days` của thuốc: bit 0 là thứ Hai.
const weekdayLabels = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

String formatWeekdays(int days) => days == 127
    ? 'Hằng ngày'
    : [
        for (final (i, label) in weekdayLabels.indexed)
          if (days & (1 << i) != 0) label,
      ].join(', ');

/// Đọc số người dùng gõ, nhận cả dấu phẩy lẫn dấu chấm.
/// Trống trả về null, không phải số thì ném [FormatException].
double? parseHealthNumber(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final value = double.tryParse(trimmed.replaceAll(',', '.'));
  if (value == null || !value.isFinite) {
    throw FormatException('"$trimmed" không phải là số');
  }
  return value;
}

/// "2/3/1950" -> "1950-03-02". Ngày không có thật (31/2) thì ném lỗi.
String parseHealthBirthDate(String text) {
  final parts = text.trim().split(RegExp(r'[/\-. ]+')).map(int.tryParse);
  if (parts.length == 3 && !parts.contains(null)) {
    final [day, month, year] = parts.cast<int>().toList();
    final date = DateTime(year, month, day);
    if (year >= 1900 && date.day == day && date.month == month) {
      return '$year-${_two(month)}-${_two(day)}';
    }
  }
  throw const FormatException('Ngày sinh phải theo dạng 25/12/1960');
}

/// Lời báo cho người dùng, bỏ phần tên lớp lỗi của Dart.
String healthErrorText(Object error) => error is FormatException
    ? error.message
    : error.toString().replaceFirst('Exception: ', '');
