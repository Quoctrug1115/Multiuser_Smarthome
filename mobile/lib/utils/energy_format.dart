/// 1234567.4 -> "1.234.567 đ"
String formatVnd(num amount) =>
    '${amount.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')} đ';

String formatKwh(num kwh) {
  if (kwh > 0 && kwh < 0.01) return kwh.toStringAsFixed(4);
  if (kwh > 0 && kwh < 1) return kwh.toStringAsFixed(3);
  return kwh.toStringAsFixed(2);
}

/// Đọc số người Việt hay gõ: "500.000", "1.200", "9,5". Trống trả về null,
/// không phải số thì ném [FormatException]. Dấu chấm trước đúng ba chữ số được
/// coi là phân cách hàng nghìn.
double? parseAmount(String text) {
  final t = text.replaceAll(RegExp(r'[\sđ₫]', caseSensitive: false), '');
  if (t.isEmpty) return null;
  if (RegExp(r'^[1-9]\d{0,2}([.,]\d{3})+$').hasMatch(t)) {
    return double.parse(t.replaceAll(RegExp('[.,]'), ''));
  }
  if (RegExp(r'^[1-9]\d{0,2}(\.\d{3})+,\d+$').hasMatch(t)) {
    return double.parse(t.replaceAll('.', '').replaceAll(',', '.'));
  }
  if (RegExp(r'^\d+([.,]\d+)?$').hasMatch(t)) {
    return double.parse(t.replaceAll(',', '.'));
  }
  throw FormatException('"${text.trim()}" không phải là số');
}

/// Số để điền sẵn vào ô nhập: 2500.0 -> "2.500", 9.5 -> "9,5", null -> "".
String amountInput(num? value) {
  if (value == null) return '';
  final whole = formatVnd(value.truncate()).replaceAll(' đ', '');
  final rest = value.toStringAsFixed(2).split('.').last;
  final decimals = rest.replaceFirst(RegExp(r'0+$'), '');
  return decimals.isEmpty ? whole : '$whole,$decimals';
}
